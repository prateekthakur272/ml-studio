package router_test

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/encoding/protowire"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
	"github.com/prateekthakur272/ml-studio/binder/internal/router"
	"github.com/prateekthakur272/ml-studio/binder/internal/supervisor"
)

const appToken = "application-token-of-at-least-32-characters"

// The test binary doubles as the service: `-fake-service <mode> --socket|--tcp`.
func TestMain(m *testing.M) {
	if len(os.Args) > 2 && os.Args[1] == "-fake-service" {
		fakeService(os.Args[2], os.Args[3:])
		return
	}
	os.Exit(m.Run())
}

func fakeService(mode string, args []string) {
	switch mode {
	case "exit":
		os.Exit(7)
	case "complain":
		fmt.Fprintln(os.Stderr, "runtime is not set up: no interpreter at /x/.venv/bin/python")
		os.Exit(3)
	case "silent":
		_, _ = io.Copy(io.Discard, os.Stdin)
		return
	}
	token := os.Getenv(supervisor.TokenEnv)
	network, address := "tcp", "127.0.0.1:0"
	if args[0] == "--socket" {
		network, address = "unix", args[1]
	}
	listener, err := net.Listen(network, address)
	if err != nil {
		os.Exit(2)
	}
	server := grpc.NewServer(grpc.ForceServerCodec(router.Codec{}),
		grpc.UnknownServiceHandler(func(_ any, stream grpc.ServerStream) error {
			md, _ := metadata.FromIncomingContext(stream.Context())
			if got := md.Get(router.TokenHeader); len(got) != 1 || got[0] != token {
				return status.Error(codes.Unauthenticated, "service: wrong token")
			}
			method, _ := grpc.MethodFromServerStream(stream)
			var request router.Frame
			if err := stream.RecvMsg(&request); err != nil {
				return err
			}
			switch method[strings.LastIndex(method, "/")+1:] {
			case "Echo":
				_ = stream.SendHeader(metadata.Pairs("x-seen", strings.Join(md.Get("x-request"), ",")))
				stream.SetTrailer(metadata.Pairs("x-pid", strconv.Itoa(os.Getpid())))
				return stream.SendMsg(&request)
			case "Count":
				for i := range 3 {
					if err := stream.SendMsg(&router.Frame{Data: []byte{byte(i)}}); err != nil {
						return err
					}
				}
				return nil
			case "Fail":
				stream.SetTrailer(metadata.Pairs(router.ErrorHeader, "ARTIFACT_CORRUPT"))
				return status.Error(codes.InvalidArgument, "that file is broken")
			case "Crash":
				os.Exit(3)
			case "Hold":
				if err := stream.SendMsg(&router.Frame{Data: []byte("held")}); err != nil {
					return err
				}
				<-stream.Context().Done()
				return status.FromContextError(stream.Context().Err()).Err()
			case "Wait":
				// Reports cancellation by creating the file named in the request.
				<-stream.Context().Done()
				_ = os.WriteFile(string(request.Data), []byte("cancelled"), 0o600)
				return status.FromContextError(stream.Context().Err()).Err()
			}
			return status.Error(codes.Unimplemented, "no such method")
		}))
	port := 0
	if tcp, ok := listener.Addr().(*net.TCPAddr); ok {
		port = tcp.Port
	}
	ready, _ := json.Marshal(map[string]any{"event": "ready", "port": port})
	go func() { _ = server.Serve(listener) }()
	out := bufio.NewWriter(os.Stdout)
	fmt.Fprintln(out, "starting up") // ordinary output before the handshake
	fmt.Fprintln(out, string(ready))
	_ = out.Flush()
	_, _ = io.Copy(io.Discard, os.Stdin)
	server.Stop()
}

type harness struct {
	t    *testing.T
	conn *grpc.ClientConn
	mu   sync.Mutex
	logs []string
}

// omitAppCommand leaves the app-wide command out of the manifest (a test sets
// it for one test, so those tests do not run in parallel).
var omitAppCommand bool

const singletonLines = "instances = \"singleton\"\n"

func start(t *testing.T, mode string, adjust ...func(*config.Service, *supervisor.Policy)) *harness {
	t.Helper()
	return startWith(t, mode, singletonLines, adjust...)
}

func startWith(t *testing.T, mode, instances string,
	adjust ...func(*config.Service, *supervisor.Policy)) *harness {
	t.Helper()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	spec := &config.Service{
		Name:         "fake",
		Command:      []string{self, "-fake-service", mode},
		Interfaces:   []string{"test.Fake"},
		StartTimeout: 20 * time.Second,
	}
	policy := supervisor.Policy{
		Backoff: []time.Duration{0}, MaxCrashes: 3, Window: time.Minute, StopTimeout: 2 * time.Second,
	}
	for _, change := range adjust {
		change(spec, &policy)
	}
	manifestPath := filepath.Join(t.TempDir(), "services.toml")
	command := fmt.Sprintf("command = [%q, \"-fake-service\", %q]\n", self, mode)
	if omitAppCommand {
		command = ""
	}
	text := fmt.Sprintf("manifest_version = 1\n[services.fake]\n"+instances+command+
		"interfaces = [\"test.Fake\"]\nstart_timeout = %q\n",
		spec.StartTimeout.String())
	if err := os.WriteFile(manifestPath, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	manifest, err := config.Load(manifestPath)
	if err != nil {
		t.Fatal(err)
	}
	h := &harness{t: t}
	routes := router.New(appToken, manifest, policy, func(format string, args ...any) {
		h.mu.Lock()
		defer h.mu.Unlock()
		h.logs = append(h.logs, fmt.Sprintf(format, args...))
	})
	server := routes.Server()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go func() { _ = server.Serve(listener) }()
	h.conn, err = grpc.NewClient(listener.Addr().String(),
		grpc.WithTransportCredentials(insecure.NewCredentials()))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		_ = h.conn.Close()
		server.Stop()
		routes.Close()
	})
	return h
}

type reply struct {
	messages [][]byte
	header   metadata.MD
	trailer  metadata.MD
	err      error
}

func (h *harness) call(ctx context.Context, method, body, token string) reply {
	h.t.Helper()
	ctx = metadata.AppendToOutgoingContext(ctx, router.TokenHeader, token, "x-request", "abc")
	stream, err := h.conn.NewStream(ctx, &grpc.StreamDesc{ServerStreams: true, ClientStreams: true},
		"/test.Fake/"+method, grpc.ForceCodec(router.Codec{}))
	if err != nil {
		return reply{err: err}
	}
	if err := stream.SendMsg(&router.Frame{Data: []byte(body)}); err != nil && !errors.Is(err, io.EOF) {
		return reply{err: err}
	}
	_ = stream.CloseSend()
	var result reply
	for {
		var frame router.Frame
		if err := stream.RecvMsg(&frame); err != nil {
			if !errors.Is(err, io.EOF) {
				result.err = err
			}
			break
		}
		result.messages = append(result.messages, frame.Data)
	}
	result.header, _ = stream.Header()
	result.trailer = stream.Trailer()
	return result
}

func first(md metadata.MD, key string) string {
	if values := md.Get(key); len(values) > 0 {
		return values[0]
	}
	return ""
}

func TestProxiesBytesHeadersAndTrailers(t *testing.T) {
	h := start(t, "serve")
	got := h.call(context.Background(), "Echo", "\x00\x01 payload", appToken)
	if got.err != nil || len(got.messages) != 1 || string(got.messages[0]) != "\x00\x01 payload" {
		t.Fatalf("echo: %q %v", got.messages, got.err)
	}
	if first(got.header, "x-seen") != "abc" || first(got.trailer, "x-pid") == "" {
		t.Fatalf("metadata not forwarded: %v %v", got.header, got.trailer)
	}
	stream := h.call(context.Background(), "Count", "", appToken)
	if stream.err != nil || len(stream.messages) != 3 {
		t.Fatalf("stream: %v %v", stream.messages, stream.err)
	}
}

func TestPassesTheServicesErrorThrough(t *testing.T) {
	got := start(t, "serve").call(context.Background(), "Fail", "", appToken)
	if status.Code(got.err) != codes.InvalidArgument ||
		status.Convert(got.err).Message() != "that file is broken" ||
		first(got.trailer, router.ErrorHeader) != "ARTIFACT_CORRUPT" {
		t.Fatalf("error changed: %v %v", got.err, got.trailer)
	}
}

func TestRejectsBadTokenAndUnknownService(t *testing.T) {
	h := start(t, "serve")
	got := h.call(context.Background(), "Echo", "", "wrong")
	if status.Code(got.err) != codes.Unauthenticated {
		t.Fatalf("token: %v", got.err)
	}
	ctx := metadata.AppendToOutgoingContext(context.Background(), router.TokenHeader, appToken)
	err := h.conn.Invoke(ctx, "/test.Other/Echo", &router.Frame{}, &router.Frame{},
		grpc.ForceCodec(router.Codec{}))
	if status.Code(err) != codes.Unimplemented {
		t.Fatalf("unknown service: %v", err)
	}
}

func TestForwardsCancellation(t *testing.T) {
	h := start(t, "serve")
	h.call(context.Background(), "Echo", "", appToken) // started, so timing is fair
	marker := filepath.Join(t.TempDir(), "cancelled")
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	got := h.call(ctx, "Wait", marker, appToken)
	if status.Code(got.err) != codes.DeadlineExceeded {
		t.Fatalf("want deadline exceeded, got %v", got.err)
	}
	for range 100 {
		if _, err := os.Stat(marker); err == nil {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("the service never saw the cancellation")
}

func TestACrashFailsTheCallAndTheNextOneRestarts(t *testing.T) {
	h := start(t, "serve")
	before := first(h.call(context.Background(), "Echo", "", appToken).trailer, "x-pid")
	got := h.call(context.Background(), "Crash", "", appToken)
	if status.Code(got.err) != codes.Unavailable ||
		first(got.trailer, router.ErrorHeader) != "WORKER_DISCONNECTED" {
		t.Fatalf("crash: %v %v", got.err, got.trailer)
	}
	after := h.call(context.Background(), "Echo", "again", appToken)
	if after.err != nil || first(after.trailer, "x-pid") == before {
		t.Fatalf("not restarted: %v (was %s)", after.err, before)
	}
}

func TestRepeatedCrashesStopTheRestarts(t *testing.T) {
	h := start(t, "serve")
	for range 3 {
		h.call(context.Background(), "Crash", "", appToken)
	}
	got := h.call(context.Background(), "Echo", "", appToken)
	if status.Code(got.err) != codes.Unavailable ||
		!strings.Contains(status.Convert(got.err).Message(), "crashed 3 times") {
		t.Fatalf("want failed service, got %v", got.err)
	}
}

func TestAServiceThatCannotStartIsReported(t *testing.T) {
	for mode, want := range map[string]string{"exit": "exited before", "silent": "not ready within"} {
		h := start(t, mode, func(s *config.Service, _ *supervisor.Policy) {
			s.StartTimeout = 500 * time.Millisecond
		})
		got := h.call(context.Background(), "Echo", "", appToken)
		if status.Code(got.err) != codes.Unavailable ||
			!strings.Contains(status.Convert(got.err).Message(), want) ||
			first(got.trailer, router.ErrorHeader) != "WORKER_DISCONNECTED" {
			t.Fatalf("%s: %v", mode, got.err)
		}
	}
}

func TestConcurrentFirstCallsShareOneProcess(t *testing.T) {
	h := start(t, "serve")
	pids := make(chan string, 8)
	for range 8 {
		go func() {
			pids <- first(h.call(context.Background(), "Echo", "", appToken).trailer, "x-pid")
		}()
	}
	seen := map[string]bool{}
	for range 8 {
		seen[<-pids] = true
	}
	if len(seen) != 1 || seen[""] {
		t.Fatalf("want one process, got %v", seen)
	}
}

// A request whose field 2 names the model, as the inference service's do.
func forModel(name string) string {
	message := protowire.AppendTag(nil, 1, protowire.BytesType)
	message = protowire.AppendString(message, "request-id")
	message = protowire.AppendTag(message, 2, protowire.BytesType)
	return string(protowire.AppendString(message, name))
}

func perKey(t *testing.T, idle string) *harness {
	return startWith(t, "serve", "instances = \"per_key\"\nkey_field = 2\nmax_instances = 2\n"+
		"idle_timeout = \""+idle+"\"\n")
}

func pidFor(h *harness, name string) string {
	return first(h.call(context.Background(), "Echo", forModel(name), appToken).trailer, "x-pid")
}

func TestEachModelGetsItsOwnProcess(t *testing.T) {
	h := perKey(t, "10m")
	a, b := pidFor(h, "/m/a.onnx"), pidFor(h, "/m/b.onnx")
	if a == "" || b == "" || a == b {
		t.Fatalf("want two processes, got %q and %q", a, b)
	}
	if again := pidFor(h, "/m/a.onnx"); again != a {
		t.Fatalf("a second call for a.onnx started a new process: %s then %s", a, again)
	}
}

func TestACrashFailsOnlyThatModelsCall(t *testing.T) {
	h := perKey(t, "10m")
	b := pidFor(h, "/m/b.onnx")
	pidFor(h, "/m/a.onnx")
	got := h.call(context.Background(), "Crash", forModel("/m/a.onnx"), appToken)
	if status.Code(got.err) != codes.Unavailable ||
		first(got.trailer, router.ErrorHeader) != "WORKER_DISCONNECTED" ||
		!strings.Contains(status.Convert(got.err).Message(), "fake[a.onnx]") {
		t.Fatalf("crash: %v %v", got.err, got.trailer)
	}
	if pidFor(h, "/m/b.onnx") != b {
		t.Fatal("the other model's process was disturbed")
	}
	if pidFor(h, "/m/a.onnx") == "" {
		t.Fatal("the crashed model did not restart on the next call")
	}
}

func TestANewModelEvictsTheLeastRecentlyUsedOne(t *testing.T) {
	h := perKey(t, "10m")
	a := pidFor(h, "/m/a.onnx")
	b := pidFor(h, "/m/b.onnx")
	pidFor(h, "/m/c.onnx") // at the limit of 2: a goes
	if pidFor(h, "/m/b.onnx") != b {
		t.Fatal("b should have been kept")
	}
	if pidFor(h, "/m/a.onnx") == a {
		t.Fatal("a should have been stopped and started again")
	}
}

func TestBusyModelsAreNeverEvicted(t *testing.T) {
	h := perKey(t, "10m")
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	for _, name := range []string{"/m/a.onnx", "/m/b.onnx"} {
		stream, err := h.conn.NewStream(
			metadata.AppendToOutgoingContext(ctx, router.TokenHeader, appToken),
			&grpc.StreamDesc{ServerStreams: true, ClientStreams: true},
			"/test.Fake/Hold", grpc.ForceCodec(router.Codec{}))
		if err != nil {
			t.Fatal(err)
		}
		_ = stream.SendMsg(&router.Frame{Data: []byte(forModel(name))})
		_ = stream.CloseSend()
		var held router.Frame
		if err := stream.RecvMsg(&held); err != nil { // the call is now being served
			t.Fatal(err)
		}
	}
	got := h.call(context.Background(), "Echo", forModel("/m/c.onnx"), appToken)
	if status.Code(got.err) != codes.ResourceExhausted {
		t.Fatalf("want RESOURCE_EXHAUSTED while both are busy, got %v", got.err)
	}
}

func TestIdleModelsAreStopped(t *testing.T) {
	h := perKey(t, "300ms")
	before := pidFor(h, "/m/a.onnx")
	time.Sleep(1200 * time.Millisecond)
	if after := pidFor(h, "/m/a.onnx"); after == before {
		t.Fatal("the idle process was not stopped")
	}
}

func TestAPerKeyCallWithoutARequestIsRejected(t *testing.T) {
	h := perKey(t, "10m")
	ctx := metadata.AppendToOutgoingContext(context.Background(), router.TokenHeader, appToken)
	stream, err := h.conn.NewStream(ctx, &grpc.StreamDesc{ServerStreams: true, ClientStreams: true},
		"/test.Fake/Echo", grpc.ForceCodec(router.Codec{}))
	if err != nil {
		t.Fatal(err)
	}
	_ = stream.CloseSend()
	var frame router.Frame
	if status.Code(stream.RecvMsg(&frame)) != codes.InvalidArgument {
		t.Fatal("want INVALID_ARGUMENT")
	}
}

func TestAServiceThatDiesSaysWhy(t *testing.T) {
	h := start(t, "complain", func(s *config.Service, _ *supervisor.Policy) {
		s.StartTimeout = 5 * time.Second
	})
	got := h.call(context.Background(), "Echo", "", appToken)
	message := status.Convert(got.err).Message()
	if status.Code(got.err) != codes.Unavailable ||
		!strings.Contains(message, "exited before it was ready: runtime is not set up") {
		t.Fatalf("the reason was lost: %v", got.err)
	}
}

// A project's calls run on that project's own interpreter: here a link to the
// test binary stands in for the project's Python.
func projectWith(t *testing.T, name string) string {
	t.Helper()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	root := filepath.Join(t.TempDir(), name)
	python := router.ProjectPython(root)
	if err := os.MkdirAll(filepath.Dir(python), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(self, python); err != nil {
		t.Skip("cannot link an interpreter here: " + err.Error())
	}
	return root
}

const projectLines = singletonLines +
	"project_command = [\"{python}\", \"-fake-service\", \"serve\"]\n"

func callFor(h *harness, project string, extra ...string) reply {
	ctx := metadata.AppendToOutgoingContext(context.Background(),
		append([]string{router.ProjectHeader, project}, extra...)...)
	return h.call(ctx, "Echo", "x", appToken)
}

func TestACallForAProjectRunsOnThatProjectsPython(t *testing.T) {
	h := startWith(t, "serve", projectLines)
	one, two := projectWith(t, "one"), projectWith(t, "two")
	a, b := callFor(h, one), callFor(h, two)
	if a.err != nil || b.err != nil {
		t.Fatalf("calls failed: %v, %v", a.err, b.err)
	}
	pa, pb := first(a.trailer, "x-pid"), first(b.trailer, "x-pid")
	if pa == "" || pa == pb {
		t.Fatalf("each project needs its own process, got %q and %q", pa, pb)
	}
	if again := first(callFor(h, one).trailer, "x-pid"); again != pa {
		t.Fatalf("the same project started a second process: %s then %s", pa, again)
	}
	app := first(h.call(context.Background(), "Echo", "x", appToken).trailer, "x-pid")
	if app == "" || app == pa || app == pb {
		t.Fatalf("a call with no project should use the app-wide process, got %q", app)
	}
	asked := first(callFor(h, one, router.ScopeHeader, "app").trailer, "x-pid")
	if asked != app {
		t.Fatalf("scope app should use the app-wide process: %q vs %q", asked, app)
	}
}

func TestAProjectWithoutAPythonSaysSo(t *testing.T) {
	h := startWith(t, "serve", projectLines)
	got := callFor(h, filepath.Join(t.TempDir(), "empty"))
	if status.Code(got.err) != codes.FailedPrecondition ||
		first(got.trailer, router.ErrorHeader) != "PROJECT_ENV_MISSING" ||
		!strings.Contains(status.Convert(got.err).Message(), "Python packages") {
		t.Fatalf("got %v / %v", got.err, got.trailer)
	}
}

func TestAServiceOnlyForProjectsNeedsOne(t *testing.T) {
	omitAppCommand = true
	t.Cleanup(func() { omitAppCommand = false })
	h := startWith(t, "serve", projectLines)
	got := h.call(context.Background(), "Echo", "x", appToken)
	if status.Code(got.err) != codes.FailedPrecondition ||
		first(got.trailer, router.ErrorHeader) != "PROJECT_REQUIRED" {
		t.Fatalf("got %v / %v", got.err, got.trailer)
	}
	if ok := callFor(h, projectWith(t, "p")); ok.err != nil {
		t.Fatal(ok.err)
	}
}
