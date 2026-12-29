package router

import (
	"fmt"
	"path/filepath"
	"sync"
	"time"

	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/encoding/protowire"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
	"github.com/prateekthakur272/ml-studio/binder/internal/supervisor"
)

// pool runs one process per key (a model path) for a per_key service. It keeps
// at most MaxInstances of them: a new key evicts the least recently used idle
// one, and a process with no call for IdleTimeout is stopped.
type pool struct {
	spec   *config.Service
	dir    string
	policy supervisor.Policy
	logf   func(string, ...any)
	now    func() time.Time

	mu      sync.Mutex
	entries map[string]*entry
	closed  bool
	done    chan struct{}
	stopped sync.WaitGroup
}

type entry struct {
	supervisor *supervisor.Supervisor
	// active counts calls using it, including ones still waiting for it to start.
	active int
	last   time.Time
}

func newPool(spec *config.Service, dir string, policy supervisor.Policy,
	logf func(string, ...any)) *pool {
	p := &pool{
		spec: spec, dir: dir, policy: policy, logf: logf, now: time.Now,
		entries: map[string]*entry{}, done: make(chan struct{}),
	}
	interval := min(max(spec.IdleTimeout/4, 10*time.Millisecond), 30*time.Second)
	p.stopped.Add(1)
	go func() {
		defer p.stopped.Done()
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		for {
			select {
			case <-ticker.C:
				p.reap()
			case <-p.done:
				return
			}
		}
	}()
	return p
}

// acquire returns the supervisor for a key and a function to call when the
// call that uses it ends.
//
// spec, when not nil, is how this key's process is launched (a project's own
// interpreter); label names it in logs and errors.
func (p *pool) acquire(key string, spec *config.Service, label string) (*supervisor.Supervisor, func(), error) {
	p.mu.Lock()
	if p.closed {
		p.mu.Unlock()
		return nil, nil, status.Error(codes.Unavailable, "the binder is shutting down")
	}
	found := p.entries[key]
	var evicted *supervisor.Supervisor
	if found == nil {
		if len(p.entries) >= p.spec.MaxInstances {
			evicted = p.evictLocked()
			if evicted == nil {
				p.mu.Unlock()
				return nil, nil, status.Errorf(codes.ResourceExhausted,
					"%d %s processes are busy; wait for one to finish or stop one.",
					len(p.entries), p.spec.Name)
			}
		}
		named := *p.spec
		if spec != nil {
			named = *spec
		}
		if label == "" {
			label = filepath.Base(key)
		}
		named.Name = fmt.Sprintf("%s[%s]", p.spec.Name, label)
		found = &entry{supervisor: supervisor.New(&named, p.dir, p.policy, p.logf)}
		p.entries[key] = found
	}
	found.active++
	p.mu.Unlock()

	if evicted != nil {
		go evicted.Close() // frees its memory while the new one starts
	}
	release := func() {
		p.mu.Lock()
		found.active--
		found.last = p.now()
		p.mu.Unlock()
	}
	return found.supervisor, release, nil
}

// evictLocked removes the least recently used idle entry.
func (p *pool) evictLocked() *supervisor.Supervisor {
	oldest, name := (*entry)(nil), ""
	for key, candidate := range p.entries {
		if candidate.active == 0 && (oldest == nil || candidate.last.Before(oldest.last)) {
			oldest, name = candidate, key
		}
	}
	if oldest == nil {
		return nil
	}
	delete(p.entries, name)
	p.logf("service %q: stopping the least recently used process for %s", p.spec.Name, name)
	return oldest.supervisor
}

// reap stops processes that have been idle too long.
func (p *pool) reap() {
	var stale []*supervisor.Supervisor
	p.mu.Lock()
	for key, candidate := range p.entries {
		if candidate.active == 0 && p.now().Sub(candidate.last) >= p.spec.IdleTimeout {
			delete(p.entries, key)
			stale = append(stale, candidate.supervisor)
		}
	}
	p.mu.Unlock()
	for _, s := range stale {
		p.logf("service %q: stopping an idle process", p.spec.Name)
		go s.Close()
	}
}

// count is the number of processes kept (tests).
func (p *pool) count() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.entries)
}

// close stops every process.
func (p *pool) close() {
	p.mu.Lock()
	if p.closed {
		p.mu.Unlock()
		return
	}
	p.closed = true
	all := make([]*supervisor.Supervisor, 0, len(p.entries))
	for _, e := range p.entries {
		all = append(all, e.supervisor)
	}
	p.entries = map[string]*entry{}
	p.mu.Unlock()
	close(p.done)
	p.stopped.Wait()
	var wg sync.WaitGroup
	for _, s := range all {
		wg.Add(1)
		go func() { defer wg.Done(); s.Close() }()
	}
	wg.Wait()
}

// keyOf reads one string field from a protobuf message without decoding the
// rest. A missing field is the empty key.
func keyOf(message []byte, field int) (string, error) {
	for len(message) > 0 {
		number, kind, n := protowire.ConsumeTag(message)
		if n < 0 {
			return "", status.Error(codes.InvalidArgument, "the request is not a protobuf message")
		}
		message = message[n:]
		if int(number) == field && kind == protowire.BytesType {
			value, n := protowire.ConsumeBytes(message)
			if n < 0 {
				return "", status.Error(codes.InvalidArgument, "the request is not a protobuf message")
			}
			return string(value), nil
		}
		n = protowire.ConsumeFieldValue(number, kind, message)
		if n < 0 {
			return "", status.Error(codes.InvalidArgument, "the request is not a protobuf message")
		}
		message = message[n:]
	}
	return "", nil
}
