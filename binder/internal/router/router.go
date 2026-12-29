// Package router forwards every call to the service that implements it.
//
// Messages pass through as bytes: the binder knows method names, never what a
// request means.
package router

import (
	"context"
	"crypto/subtle"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
	"github.com/prateekthakur272/ml-studio/binder/internal/supervisor"
)

// Headers shared with clients and services.
const (
	TokenHeader = "x-mlstudio-token"
	ErrorHeader = "x-mlstudio-error-code"
	// ProjectHeader names the project folder a call is for: its service runs
	// on that project's own Python.
	ProjectHeader = "x-mlstudio-project"
	// ScopeHeader set to "app" sends the call to the app-wide process even
	// when it names a project (making a project's environment cannot use it).
	ScopeHeader = "x-mlstudio-scope"
)

// Frame is a message the binder does not decode.
type Frame struct{ Data []byte }

// Codec passes frames through unchanged. It names itself "proto" so that peers
// see ordinary protobuf calls.
type Codec struct{}

// Marshal returns the frame's bytes.
func (Codec) Marshal(v any) ([]byte, error) {
	frame, ok := v.(*Frame)
	if !ok {
		return nil, fmt.Errorf("binder codec cannot send %T", v)
	}
	return frame.Data, nil
}

// Unmarshal keeps a copy of the bytes.
func (Codec) Unmarshal(data []byte, v any) error {
	frame, ok := v.(*Frame)
	if !ok {
		return fmt.Errorf("binder codec cannot receive %T", v)
	}
	frame.Data = append([]byte(nil), data...)
	return nil
}

// Name is the content subtype.
func (Codec) Name() string { return "proto" }

// Router authenticates callers and proxies their calls.
type Router struct {
	token       string
	manifest    *config.Manifest
	supervisors map[*config.Service]*supervisor.Supervisor
	pools       map[*config.Service]*pool
	// projectPools hold one process per project (and key) for services that
	// run on a project's Python.
	projectPools map[*config.Service]*pool
}

// New returns a router with one supervisor per service in the manifest.
func New(token string, manifest *config.Manifest, policy supervisor.Policy,
	logf func(string, ...any)) *Router {
	router := &Router{
		token:       token,
		manifest:    manifest,
		supervisors: map[*config.Service]*supervisor.Supervisor{},
		pools:       map[*config.Service]*pool{},

		projectPools: map[*config.Service]*pool{},
	}
	for _, service := range manifest.Services {
		if len(service.ProjectCommand) > 0 {
			router.projectPools[service] = newPool(service, manifest.Dir, policy, logf)
		}
		if len(service.Command) == 0 {
			continue
		}
		if service.PerKey {
			router.pools[service] = newPool(service, manifest.Dir, policy, logf)
		} else {
			router.supervisors[service] = supervisor.New(service, manifest.Dir, policy, logf)
		}
	}
	return router
}

// Server returns a gRPC server that serves every method through the router.
func (r *Router) Server() *grpc.Server {
	return grpc.NewServer(
		grpc.ForceServerCodec(Codec{}),
		grpc.UnknownServiceHandler(r.handle),
		grpc.MaxRecvMsgSize(supervisor.MaxMessageBytes),
		grpc.MaxSendMsgSize(supervisor.MaxMessageBytes),
	)
}

// Close stops every service.
func (r *Router) Close() {
	var wg sync.WaitGroup
	stop := func(close func()) {
		wg.Add(1)
		go func() { defer wg.Done(); close() }()
	}
	for _, s := range r.supervisors {
		stop(s.Close)
	}
	for _, p := range r.pools {
		stop(p.close)
	}
	for _, p := range r.projectPools {
		stop(p.close)
	}
	wg.Wait()
}

func (r *Router) handle(_ any, caller grpc.ServerStream) error {
	ctx := caller.Context()
	incoming, _ := metadata.FromIncomingContext(ctx)
	sent := incoming.Get(TokenHeader)
	if len(sent) != 1 || subtle.ConstantTimeCompare([]byte(sent[0]), []byte(r.token)) != 1 {
		return status.Error(codes.Unauthenticated, "invalid token")
	}

	method, ok := grpc.MethodFromServerStream(caller)
	if !ok {
		return status.Error(codes.Internal, "no method name")
	}
	iface, _, _ := strings.Cut(strings.TrimPrefix(method, "/"), "/")
	service := r.manifest.ServiceFor(iface)
	if service == nil {
		return status.Errorf(codes.Unimplemented, "no service implements %s", iface)
	}

	// A call that names a project runs on that project's Python, unless it
	// asks for the app-wide process or the service has none for projects.
	project := ""
	if values := incoming.Get(ProjectHeader); len(values) == 1 && values[0] != "" &&
		!slices.Contains(incoming.Get(ScopeHeader), "app") {
		project = values[0]
	}
	onProject := project != "" && len(service.ProjectCommand) > 0
	if !onProject && len(service.Command) == 0 {
		caller.SetTrailer(metadata.Pairs(ErrorHeader, "PROJECT_REQUIRED"))
		return status.Errorf(codes.FailedPrecondition,
			"The %s service needs a project: open one first.", service.Name)
	}
	var launch *config.Service
	if onProject {
		var err error
		if launch, err = r.projectSpec(service, project); err != nil {
			caller.SetTrailer(metadata.Pairs(ErrorHeader, "PROJECT_ENV_MISSING"))
			return status.Error(codes.FailedPrecondition, err.Error())
		}
	}

	var first *Frame
	var owner *supervisor.Supervisor
	if !onProject {
		owner = r.supervisors[service]
	}
	if service.PerKey || onProject {
		key, label := "", ""
		if service.PerKey {
			// The first message names the model, and so which process serves it.
			first = &Frame{}
			if err := caller.RecvMsg(first); err != nil {
				return status.Error(codes.InvalidArgument, "the call sent no request")
			}
			var err error
			if key, err = keyOf(first.Data, service.KeyField); err != nil {
				return err
			}
		}
		pool := r.pools[service]
		if onProject {
			pool = r.projectPools[service]
			label = filepath.Base(project)
			if key != "" {
				label += "/" + filepath.Base(key)
			}
			key = project + "\x00" + key
		}
		var release func()
		var err error
		if owner, release, err = pool.acquire(key, launch, label); err != nil {
			return err
		}
		defer release()
	}
	instance, err := owner.Get(ctx)
	if err != nil {
		if ctx.Err() != nil {
			return status.FromContextError(ctx.Err()).Err()
		}
		return unavailable(caller, err.Error())
	}
	return proxy(caller, instance, method, incoming, first)
}

// projectSpec is how a service starts on one project's own Python.
func (r *Router) projectSpec(service *config.Service, project string) (*config.Service, error) {
	if !filepath.IsAbs(project) {
		return nil, fmt.Errorf("the project %q is not an absolute path", project)
	}
	python := ProjectPython(project)
	if _, err := os.Stat(python); err != nil {
		return nil, fmt.Errorf("This project has no Python environment yet. "+
			"Create it in Python packages first (%s).", filepath.Base(project))
	}
	launch := *service
	launch.Command = make([]string, len(service.ProjectCommand))
	replacer := strings.NewReplacer("{python}", python, "{runtime}", r.manifest.Dir)
	for i, part := range service.ProjectCommand {
		launch.Command[i] = replacer.Replace(part)
	}
	launch.Env = append(slices.Clone(service.Env),
		"PYTHONPATH="+r.manifest.Dir,
		"PYTHONNOUSERSITE=1",
		"ML_STUDIO_PROJECT="+project,
	)
	return &launch, nil
}

// ProjectPython is where a project's interpreter is (docs/architecture/packages.md).
func ProjectPython(project string) string {
	venv := filepath.Join(project, ".mlstudio", "python", ".venv")
	if runtime.GOOS == "windows" {
		return filepath.Join(venv, "Scripts", "python.exe")
	}
	return filepath.Join(venv, "bin", "python")
}

func proxy(caller grpc.ServerStream, instance *supervisor.Instance, method string,
	incoming metadata.MD, first *Frame) error {
	// The deadline and cancellation of the caller travel with this context.
	ctx, cancel := context.WithCancel(caller.Context())
	defer cancel()

	outgoing := metadata.MD{}
	for key, values := range incoming {
		// Reserved names are set by gRPC itself; the token is replaced.
		if strings.HasPrefix(key, ":") || strings.HasPrefix(key, "grpc-") ||
			key == "content-type" || key == "user-agent" || key == TokenHeader {
			continue
		}
		outgoing[key] = values
	}
	outgoing.Set(TokenHeader, instance.Token)

	callee, err := instance.Conn.NewStream(metadata.NewOutgoingContext(ctx, outgoing),
		&grpc.StreamDesc{ServerStreams: true, ClientStreams: true}, method,
		grpc.ForceCodec(Codec{}))
	if err != nil {
		return failure(caller, instance, err)
	}

	go func() {
		if first != nil {
			// Already read to choose the process; a failure shows in the status.
			if err := callee.SendMsg(first); err != nil {
				return
			}
		}
		for {
			var frame Frame
			if err := caller.RecvMsg(&frame); err != nil {
				if errors.Is(err, io.EOF) {
					_ = callee.CloseSend()
				} else {
					cancel()
				}
				return
			}
			// A send failure shows up as the call's status below.
			if err := callee.SendMsg(&frame); err != nil {
				return
			}
		}
	}()

	for first := true; ; first = false {
		var frame Frame
		err := callee.RecvMsg(&frame)
		if first {
			if header, headerErr := callee.Header(); headerErr == nil && len(header) > 0 {
				_ = caller.SendHeader(publicMetadata(header))
			}
		}
		if err != nil {
			caller.SetTrailer(publicMetadata(callee.Trailer()))
			if errors.Is(err, io.EOF) {
				return nil
			}
			return failure(caller, instance, err)
		}
		if err := caller.SendMsg(&frame); err != nil {
			return err
		}
	}
}

// publicMetadata drops the names gRPC reserves for itself.
func publicMetadata(source metadata.MD) metadata.MD {
	copied := metadata.MD{}
	for key, values := range source {
		if strings.HasPrefix(key, ":") || strings.HasPrefix(key, "grpc-") || key == "content-type" {
			continue
		}
		copied[key] = values
	}
	return copied
}

// failure passes a service's own error through, and names a lost process.
func failure(caller grpc.ServerStream, instance *supervisor.Instance, err error) error {
	if status.Code(err) == codes.Unavailable || status.Code(err) == codes.Internal {
		// The exit is noticed a moment after the connection breaks.
		select {
		case <-instance.Done:
			return unavailable(caller, "The "+instance.Name+" service stopped unexpectedly.")
		case <-time.After(300 * time.Millisecond):
		}
	}
	return err
}

func unavailable(caller grpc.ServerStream, message string) error {
	caller.SetTrailer(metadata.Pairs(ErrorHeader, "WORKER_DISCONNECTED"))
	return status.Error(codes.Unavailable, message)
}
