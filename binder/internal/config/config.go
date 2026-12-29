// Package config reads the service manifest a runtime ships (docs/architecture/binder.md).
//
// The manifest decides what gets executed, so it is validated strictly and
// anything unknown is an error rather than ignored.
package config

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"time"

	"github.com/BurntSushi/toml"
)

// Version is the manifest format this binder understands.
const Version = 1

// DefaultStartTimeout is how long a service may take to print its ready line.
const DefaultStartTimeout = 30 * time.Second

// Defaults for services with one process per key.
const (
	DefaultMaxInstances = 3
	DefaultIdleTimeout  = 10 * time.Minute
)

// Service is one process the binder can start.
type Service struct {
	Name string
	// Command is the executable and its arguments for the app-wide process
	// (the one that serves calls that name no project). The executable is
	// absolute once loaded. Empty for a service that only runs on a project.
	Command []string
	// ProjectCommand runs the service on a project's own Python: a template in
	// which {python} is the project's interpreter and {runtime} the runtime
	// folder. Empty for a service that never runs on a project.
	ProjectCommand []string
	// Env is added to the process's environment (set by the binder, never by
	// the manifest).
	Env []string
	// Interfaces are the gRPC services this process implements.
	Interfaces   []string
	StartTimeout time.Duration
	// PerKey means one process per distinct value of a request field (a model
	// path), rather than a single process. KeyField is that field's number in
	// every request of the service's interfaces.
	PerKey   bool
	KeyField int
	// MaxInstances is how many key processes may run at once; the least
	// recently used idle one is stopped to make room.
	MaxInstances int
	// IdleTimeout stops a key process that has had no call for this long.
	IdleTimeout time.Duration
}

// Manifest lists the services and which of them implements each interface.
type Manifest struct {
	// Dir is the manifest's folder; services run in it.
	Dir      string
	Services []*Service
	byIface  map[string]*Service
}

// ServiceFor returns the service implementing a gRPC service name, or nil.
func (m *Manifest) ServiceFor(iface string) *Service { return m.byIface[iface] }

type file struct {
	ManifestVersion int `toml:"manifest_version"`
	Services        map[string]struct {
		Command        []string `toml:"command"`
		ProjectCommand []string `toml:"project_command"`
		Interfaces     []string `toml:"interfaces"`
		Instances      string   `toml:"instances"`
		StartTimeout   string   `toml:"start_timeout"`
		KeyField       int      `toml:"key_field"`
		MaxInstances   int      `toml:"max_instances"`
		IdleTimeout    string   `toml:"idle_timeout"`
	} `toml:"services"`
}

// Load reads and validates the manifest at path.
func Load(path string) (*Manifest, error) {
	absolute, err := filepath.Abs(path)
	if err != nil {
		return nil, err
	}
	var raw file
	meta, err := toml.DecodeFile(absolute, &raw)
	if err != nil {
		return nil, fmt.Errorf("manifest %s: %w", absolute, err)
	}
	if unknown := meta.Undecoded(); len(unknown) > 0 {
		return nil, fmt.Errorf("manifest %s: unknown setting %q", absolute, unknown[0])
	}
	if raw.ManifestVersion != Version {
		return nil, fmt.Errorf("manifest %s: version %d is not supported (expected %d)",
			absolute, raw.ManifestVersion, Version)
	}
	if len(raw.Services) == 0 {
		return nil, errors.New("manifest lists no services")
	}

	manifest := &Manifest{Dir: filepath.Dir(absolute), byIface: map[string]*Service{}}
	names := make([]string, 0, len(raw.Services))
	for name := range raw.Services {
		names = append(names, name)
	}
	slices.Sort(names)
	for _, name := range names {
		entry := raw.Services[name]
		fail := func(format string, args ...any) error {
			return fmt.Errorf("service %q: "+format, append([]any{name}, args...)...)
		}
		if len(entry.Command) == 0 && len(entry.ProjectCommand) == 0 {
			return nil, fail("command or project_command is required")
		}
		if len(entry.Command) > 0 && entry.Command[0] == "" {
			return nil, fail("command must not be empty")
		}
		if len(entry.ProjectCommand) > 0 && !slices.Contains(entry.ProjectCommand, "{python}") &&
			entry.ProjectCommand[0] != "{python}" {
			return nil, fail("project_command must run {python}")
		}
		if len(entry.Interfaces) == 0 {
			return nil, fail("interfaces is required")
		}
		perKey := false
		switch entry.Instances {
		case "singleton":
			// For a service that runs on projects these count projects.
			if entry.KeyField != 0 {
				return nil, fail("key_field needs instances = \"per_key\"")
			}
			if len(entry.ProjectCommand) == 0 && (entry.MaxInstances != 0 || entry.IdleTimeout != "") {
				return nil, fail("max_instances and idle_timeout need instances = \"per_key\"")
			}
		case "per_key":
			perKey = true
			if entry.KeyField < 1 {
				return nil, fail("key_field must be a protobuf field number of 1 or more")
			}
			if entry.MaxInstances < 0 {
				return nil, fail("max_instances must not be negative")
			}
		default:
			return nil, fail("instances must be \"singleton\" or \"per_key\", not %q", entry.Instances)
		}
		timeout := DefaultStartTimeout
		if entry.StartTimeout != "" {
			timeout, err = time.ParseDuration(entry.StartTimeout)
			if err != nil || timeout <= 0 {
				return nil, fail("start_timeout %q is not a positive duration", entry.StartTimeout)
			}
		}
		idle := DefaultIdleTimeout
		if entry.IdleTimeout != "" {
			idle, err = time.ParseDuration(entry.IdleTimeout)
			if err != nil || idle <= 0 {
				return nil, fail("idle_timeout %q is not a positive duration", entry.IdleTimeout)
			}
		}
		maxInstances := entry.MaxInstances
		if maxInstances == 0 {
			maxInstances = DefaultMaxInstances
		}
		command := slices.Clone(entry.Command)
		if len(command) > 0 {
			command[0] = executable(manifest.Dir, command[0])
		}
		service := &Service{
			Name: name, Command: command, ProjectCommand: slices.Clone(entry.ProjectCommand), Interfaces: entry.Interfaces, StartTimeout: timeout,
			PerKey: perKey, KeyField: entry.KeyField, MaxInstances: maxInstances, IdleTimeout: idle,
		}
		for _, iface := range entry.Interfaces {
			if other := manifest.byIface[iface]; other != nil {
				return nil, fail("interface %s already belongs to %q", iface, other.Name)
			}
			manifest.byIface[iface] = service
		}
		manifest.Services = append(manifest.Services, service)
	}
	return manifest, nil
}

// executable resolves a command relative to the manifest's folder. On Windows a
// name without an extension refers to the `.cmd` beside it.
func executable(dir, command string) string {
	if !filepath.IsAbs(command) && strings.ContainsAny(command, "/\\") {
		command = filepath.Join(dir, command)
	}
	if runtime.GOOS == "windows" && filepath.Ext(command) == "" {
		if _, err := os.Stat(command + ".cmd"); err == nil {
			return command + ".cmd"
		}
	}
	return command
}
