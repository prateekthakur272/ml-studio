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

func start(t *testing.T, mode string, adjust ...func(*config.Service, *supervisor.Policy)) *harness {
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
	text := fmt.Sprintf("manifest_version = 1\n[services.fake]\ninstances = \"singleton\"\n"+
		"command = [%q, \"-fake-service\", %q]\ninterfaces = [\"test.Fake\"]\nstart_timeout = %q\n",
		self, mode, spec.StartTimeout.String())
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
