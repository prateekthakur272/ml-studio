// The ML Studio binder: the only address a client knows. It starts the
// runtime's services from their manifest and passes calls through.
package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
	"github.com/prateekthakur272/ml-studio/binder/internal/router"
	"github.com/prateekthakur272/ml-studio/binder/internal/supervisor"
)

// protocolVersion is what clients check in the ready line.
const protocolVersion = 2

const (
	tokenEnv    = "MLSTUDIO_TOKEN"
	servicesEnv = "ML_STUDIO_SERVICES"
)

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(args []string) int {
	logger := slog.New(slog.NewJSONHandler(os.Stderr, nil)).With("component", "binder")
	logf := func(format string, values ...any) { logger.Info(fmt.Sprintf(format, values...)) }

	flags := flag.NewFlagSet("mlstudio-binder", flag.ContinueOnError)
	services := flags.String("services", "", "path to the runtime's services.toml")
	socket := flags.String("socket", "", "Unix domain socket to listen on")
	tcp := flags.Bool("tcp", false, "listen on loopback TCP, random port")
	if err := flags.Parse(args); err != nil {
		return 2
	}
	if (*socket == "") == !*tcp {
		logger.Error("exactly one of --socket and --tcp is required")
		return 2
	}

	token := os.Getenv(tokenEnv)
	_ = os.Unsetenv(tokenEnv)
	if len(token) < 32 {
		logger.Error(tokenEnv + " is missing or too short")
		return 2
	}

	path, err := manifestPath(*services)
	if err != nil {
		logger.Error(err.Error())
		return 3
	}
	manifest, err := config.Load(path)
	if err != nil {
		logger.Error(err.Error())
		return 3
	}

	network, address := "tcp", "127.0.0.1:0"
	if *socket != "" {
		network, address = "unix", *socket
	}
	listener, err := net.Listen(network, address)
	if err != nil {
		logger.Error("cannot listen: " + err.Error())
		return 1
	}

	routes := router.New(token, manifest, supervisor.DefaultPolicy, logf)
	server := routes.Server()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)
	go func() {
		// EOF on stdin means the client closed the pipe or died.
		_, _ = io.Copy(io.Discard, os.Stdin)
		stop <- os.Interrupt
	}()

	port := 0
	if address, ok := listener.Addr().(*net.TCPAddr); ok {
		port = address.Port
	}
	ready, _ := json.Marshal(map[string]any{
		"event": "ready", "protocol_version": protocolVersion, "port": port,
	})
	fmt.Println(string(ready))
	logf("listening; services from %s", path)

	failed := make(chan error, 1)
	go func() { failed <- server.Serve(listener) }()
	select {
	case <-stop:
	case err := <-failed:
		logger.Error("server failed: " + err.Error())
		routes.Close()
		return 1
	}

	// Give calls a moment to finish, then cut them off.
	finished := make(chan struct{})
	go func() { server.GracefulStop(); close(finished) }()
	select {
	case <-finished:
	case <-time.After(time.Second):
		server.Stop()
	}
	routes.Close()
	logf("stopped")
	return 0
}

// manifestPath finds the manifest: the flag, then ML_STUDIO_SERVICES, then the
// runtime folder beside the binder, at the places a package or a developer
// build puts it. Parent folders are never searched further than that.
func manifestPath(flagged string) (string, error) {
	if flagged != "" {
		return flagged, nil
	}
	if fromEnv := os.Getenv(servicesEnv); fromEnv != "" {
		return fromEnv, nil
	}
	executable, err := os.Executable()
	if err != nil {
		return "", err
	}
	dir := filepath.Dir(executable)
	for _, candidate := range []string{
		filepath.Join(dir, "runtime"),                    // side by side
		filepath.Join(dir, "..", "Resources", "runtime"), // macOS bundle
		filepath.Join(dir, "..", "..", "runtime"),        // developer build in binder/build
	} {
		path := filepath.Join(candidate, "services.toml")
		if _, err := os.Stat(path); err == nil {
			return path, nil
		}
	}
	return "", errors.New("no runtime found: set " + servicesEnv + " to its services.toml")
}
