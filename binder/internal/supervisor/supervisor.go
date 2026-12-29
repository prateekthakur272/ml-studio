// Package supervisor starts service processes on demand and watches them.
//
// A service starts on its first call. If it dies, the calls on it fail and the
// next call starts it again, after a short backoff; repeated crashes mark it
// failed until the binder is restarted.
package supervisor

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
)

// TokenEnv carries the per-process token to a service.
const TokenEnv = "MLSTUDIO_TOKEN"

// MaxMessageBytes matches the limit of the services (32 MiB).
const MaxMessageBytes = 32 << 20

// Variables a service inherits; everything else is withheld.
var inherited = []string{
	"PATH", "HOME", "TMPDIR", "TEMP", "TMP", "SystemRoot", "USERPROFILE", "LANG",
	"ML_STUDIO_PYTHON",
}

// Policy limits restarts.
type Policy struct {
	// Backoff before the first, second, third... restart after a crash.
	Backoff []time.Duration
	// MaxCrashes within Window marks the service failed.
	MaxCrashes int
	Window     time.Duration
	// StopTimeout is how long a service may take to exit before it is killed.
	StopTimeout time.Duration
}

// DefaultPolicy is the one in docs/architecture/binder.md.
var DefaultPolicy = Policy{
	Backoff:     []time.Duration{0, time.Second, 5 * time.Second},
	MaxCrashes:  3,
	Window:      time.Minute,
	StopTimeout: 5 * time.Second,
}

// Instance is one running service process.
type Instance struct {
	// Name is the service (and for per-key services, the key) it runs.
	Name  string
	Conn  *grpc.ClientConn
	Token string
	// Done is closed when the process has exited.
	Done chan struct{}

	cmd      *exec.Cmd
	stdin    io.WriteCloser
	socket   string
	stopping bool
}

// PID is the service's process id.
func (i *Instance) PID() int { return i.cmd.Process.Pid }

// Supervisor runs the process of one service.
type Supervisor struct {
	spec   *config.Service
	dir    string
	policy Policy
	logf   func(string, ...any)

	mu      sync.Mutex
	current *Instance
	// starting is non-nil while a start is in progress; closed when it ends.
	starting chan struct{}
	crashes  []time.Time
	closed   bool
}

// New returns a supervisor; nothing is started until Get.
func New(spec *config.Service, dir string, policy Policy, logf func(string, ...any)) *Supervisor {
	return &Supervisor{spec: spec, dir: dir, policy: policy, logf: logf}
}

// Get returns the running instance, starting one if needed. Concurrent callers
// share a single start.
func (s *Supervisor) Get(ctx context.Context) (*Instance, error) {
	for {
		s.mu.Lock()
		if s.closed {
			s.mu.Unlock()
			return nil, errors.New("the binder is shutting down")
		}
		if s.current != nil && !exited(s.current) {
			instance := s.current
			s.mu.Unlock()
			return instance, nil
		}
		if wait := s.starting; wait != nil {
			s.mu.Unlock()
			select {
			case <-wait:
				continue
			case <-ctx.Done():
				return nil, ctx.Err()
			}
		}
		delay, err := s.restartDelay(time.Now())
		if err != nil {
			s.mu.Unlock()
			return nil, err
		}
		done := make(chan struct{})
		s.starting = done
		s.mu.Unlock()

		instance, err := s.startAfter(ctx, delay)

		s.mu.Lock()
		s.starting = nil
		if err == nil && s.closed {
			s.mu.Unlock()
			s.stop(instance)
			close(done)
			return nil, errors.New("the binder is shutting down")
		}
		if err == nil {
			s.current = instance
		} else if ctx.Err() == nil {
			s.crashes = append(s.crashes, time.Now())
		}
		s.mu.Unlock()
		close(done)
		return instance, err
	}
}

// restartDelay is called with the lock held.
func (s *Supervisor) restartDelay(now time.Time) (time.Duration, error) {
	recent := s.crashes[:0]
	for _, at := range s.crashes {
		if now.Sub(at) < s.policy.Window {
			recent = append(recent, at)
		}
	}
	s.crashes = recent
	if len(recent) >= s.policy.MaxCrashes {
		return 0, fmt.Errorf("service %q crashed %d times within %s and was not restarted",
			s.spec.Name, len(recent), s.policy.Window)
	}
	if len(recent) == 0 || len(s.policy.Backoff) == 0 {
		return 0, nil
	}
	return s.policy.Backoff[min(len(recent), len(s.policy.Backoff))-1], nil
}

func (s *Supervisor) startAfter(ctx context.Context, delay time.Duration) (*Instance, error) {
	select {
	case <-time.After(delay):
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	instance, err := s.start()
	if err != nil {
		return nil, fmt.Errorf("service %q could not be started: %w", s.spec.Name, err)
	}
	return instance, nil
}

// start spawns the process and waits for its ready line. It does not take the
// caller's context: a start that others are waiting for should finish.
func (s *Supervisor) start() (*Instance, error) {
	token, err := newToken()
	if err != nil {
		return nil, err
	}
	instance := &Instance{Name: s.spec.Name, Token: token, Done: make(chan struct{})}
	args := append([]string(nil), s.spec.Command[1:]...)
	if runtime.GOOS == "windows" {
		args = append(args, "--tcp")
	} else {
		// Created private to this user; kept short for the socket path limit.
		directory, err := os.MkdirTemp("", "mlb")
		if err != nil {
			return nil, err
		}
		instance.socket = filepath.Join(directory, "s.sock")
		args = append(args, "--socket", instance.socket)
	}
	cleanup := func() {
		if instance.socket != "" {
			_ = os.RemoveAll(filepath.Dir(instance.socket))
		}
	}

	cmd := exec.Command(s.spec.Command[0], args...)
	cmd.Dir = s.dir
	for _, name := range inherited {
		if value, ok := os.LookupEnv(name); ok {
			cmd.Env = append(cmd.Env, name+"="+value)
		}
	}
	cmd.Env = append(cmd.Env, s.spec.Env...)
	cmd.Env = append(cmd.Env, TokenEnv+"="+token)
	// What it says goes to our log, and the last of it is kept: when a service
	// dies before it is ready, that is the reason worth showing.
	said := &tail{}
	cmd.Stderr = io.MultiWriter(os.Stderr, said)
	// Do not wait on output pipes a grandchild might still hold.
	cmd.WaitDelay = time.Second
	stdin, err := cmd.StdinPipe()
	if err != nil {
		cleanup()
		return nil, err
	}
	stdout, output := io.Pipe()
	cmd.Stdout = output
	if err := cmd.Start(); err != nil {
		cleanup()
		return nil, err
	}
	instance.cmd, instance.stdin = cmd, stdin

	ready := make(chan int, 1)
	go readReady(stdout, ready, s.logf)
	go func() {
		err := cmd.Wait()
		_ = output.Close()
		cleanup()
		s.exitedInstance(instance, err)
	}()

	var port int
	select {
	case port = <-ready:
	case <-instance.Done:
		if reason := said.last(); reason != "" {
			return nil, fmt.Errorf("it exited before it was ready: %s", reason)
		}
		return nil, errors.New("it exited before it was ready")
	case <-time.After(s.spec.StartTimeout):
		s.stop(instance)
		return nil, fmt.Errorf("it was not ready within %s", s.spec.StartTimeout)
	}

	target := fmt.Sprintf("127.0.0.1:%d", port)
	if instance.socket != "" {
		target = "unix:" + instance.socket
	}
	conn, err := grpc.NewClient(target,
		grpc.WithTransportCredentials(insecure.NewCredentials()),
		grpc.WithAuthority("localhost"),
		grpc.WithDefaultCallOptions(
			grpc.MaxCallRecvMsgSize(MaxMessageBytes),
			grpc.MaxCallSendMsgSize(MaxMessageBytes),
		),
	)
	if err != nil {
		s.stop(instance)
		return nil, err
	}
	instance.Conn = conn
	s.logf("service %q started (process %d)", s.spec.Name, instance.PID())
	return instance, nil
}

// readReady waits for the handshake line; other output is logged.
func readReady(stdout io.Reader, ready chan<- int, logf func(string, ...any)) {
	lines := bufio.NewScanner(stdout)
	found := false
	for lines.Scan() {
		var message struct {
			Event string `json:"event"`
			Port  int    `json:"port"`
		}
		if !found && json.Unmarshal(lines.Bytes(), &message) == nil && message.Event == "ready" {
			found = true
			ready <- message.Port
			continue
		}
		logf("service output: %s", lines.Text())
	}
	// Keep draining so the process can never block on a full pipe.
	_, _ = io.Copy(io.Discard, stdout)
}

func (s *Supervisor) exitedInstance(instance *Instance, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.current == instance {
		s.current = nil
		if !instance.stopping && !s.closed {
			s.crashes = append(s.crashes, time.Now())
			s.logf("service %q stopped unexpectedly: %v", s.spec.Name, err)
		}
	}
	if instance.Conn != nil {
		// Give calls on it a moment to see Done before the connection goes.
		conn := instance.Conn
		time.AfterFunc(time.Second, func() { _ = conn.Close() })
	}
	close(instance.Done)
}

// Close stops the service and refuses further starts.
func (s *Supervisor) Close() {
	s.mu.Lock()
	s.closed = true
	instance, starting := s.current, s.starting
	if instance != nil {
		instance.stopping = true
	}
	s.mu.Unlock()
	if starting != nil {
		<-starting
		s.mu.Lock()
		instance = s.current
		s.mu.Unlock()
	}
	if instance != nil {
		s.stop(instance)
	}
}

// stop closes stdin, waits, then kills.
func (s *Supervisor) stop(instance *Instance) {
	s.mu.Lock()
	instance.stopping = true
	s.mu.Unlock()
	_ = instance.stdin.Close()
	select {
	case <-instance.Done:
	case <-time.After(s.policy.StopTimeout):
		_ = instance.cmd.Process.Kill()
		<-instance.Done
	}
}

func exited(instance *Instance) bool {
	select {
	case <-instance.Done:
		return true
	default:
		return false
	}
}

func newToken() (string, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", err
	}
	return base64.URLEncoding.EncodeToString(raw), nil
}

// tail remembers the last few lines a process wrote.
type tail struct {
	mu      sync.Mutex
	lines   []string
	partial string
}

const (
	tailLines   = 6
	tailMaxLine = 300
)

func (t *tail) Write(data []byte) (int, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	text := t.partial + string(data)
	for {
		end := strings.IndexByte(text, '\n')
		if end < 0 {
			break
		}
		if line := strings.TrimSpace(text[:end]); line != "" {
			t.lines = append(t.lines, line)
			if len(t.lines) > tailLines {
				t.lines = t.lines[1:]
			}
		}
		text = text[end+1:]
	}
	if len(text) > 4*tailMaxLine {
		text = text[len(text)-4*tailMaxLine:]
	}
	t.partial = text
	return len(data), nil
}

// last is the line that most likely says why it stopped: the latest that is
// not a log record of ours, else the latest log record's message.
func (t *tail) last() string {
	t.mu.Lock()
	defer t.mu.Unlock()
	lines := append([]string(nil), t.lines...)
	if rest := strings.TrimSpace(t.partial); rest != "" {
		lines = append(lines, rest)
	}
	for i := len(lines) - 1; i >= 0; i-- {
		line := lines[i]
		var record struct {
			Message  string `json:"message"`
			Severity string `json:"severity"`
		}
		if strings.HasPrefix(line, "{") && json.Unmarshal([]byte(line), &record) == nil {
			if record.Message != "" && (record.Severity == "error" || record.Severity == "warning") {
				return clip(record.Message)
			}
			continue // an ordinary record says nothing about a failure
		}
		return clip(line)
	}
	return ""
}

func clip(text string) string {
	if len(text) > tailMaxLine {
		return text[:tailMaxLine] + "…"
	}
	return text
}
