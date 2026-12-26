package config_test

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/prateekthakur272/ml-studio/binder/internal/config"
)

const valid = `manifest_version = 1
[services.a]
command = ["bin/a", "--x"]
interfaces = ["p.A"]
instances = "singleton"
`

func load(t *testing.T, text string) (*config.Manifest, error) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "services.toml")
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	return config.Load(path)
}

func TestLoadsAndResolvesTheCommandBesideTheManifest(t *testing.T) {
	manifest, err := load(t, valid)
	if err != nil {
		t.Fatal(err)
	}
	service := manifest.ServiceFor("p.A")
	if service == nil || service.Command[0] != filepath.Join(manifest.Dir, "bin", "a") {
		t.Fatalf("unexpected: %+v", service)
	}
	if service.StartTimeout != config.DefaultStartTimeout || manifest.ServiceFor("p.B") != nil {
		t.Fatalf("unexpected defaults: %+v", service)
	}
}

func TestRejectsBadManifests(t *testing.T) {
	cases := map[string]string{
		"unknown setting":   valid + "typo = 1\n",
		"version":           strings.Replace(valid, "version = 1", "version = 9", 1),
		"no services":       "manifest_version = 1\n",
		"command":           strings.Replace(valid, `command = ["bin/a", "--x"]`, "", 1),
		"interfaces":        strings.Replace(valid, `interfaces = ["p.A"]`, "", 1),
		"singleton":         strings.Replace(valid, `"singleton"`, `"many"`, 1),
		"key_field":         strings.Replace(valid, `"singleton"`, `"per_key"`, 1),
		"need instances":    valid + "key_field = 2\n",
		"idle_timeout":      strings.Replace(valid, `"singleton"`, `"per_key"`, 1) + "key_field = 2\nidle_timeout = \"x\"\n",
		"already belongs":   valid + "[services.b]\ncommand=[\"b\"]\ninterfaces=[\"p.A\"]\ninstances=\"singleton\"\n",
		"positive duration": valid + "start_timeout = \"soon\"\n",
	}
	for want, text := range cases {
		if _, err := load(t, text); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("%s: got %v", want, err)
		}
	}
}

func TestPerKeyServicesGetTheirLimits(t *testing.T) {
	text := strings.Replace(valid, `"singleton"`, `"per_key"`, 1) + "key_field = 2\n"
	manifest, err := load(t, text)
	if err != nil {
		t.Fatal(err)
	}
	service := manifest.ServiceFor("p.A")
	if !service.PerKey || service.KeyField != 2 ||
		service.MaxInstances != config.DefaultMaxInstances ||
		service.IdleTimeout != config.DefaultIdleTimeout {
		t.Fatalf("unexpected: %+v", service)
	}
}
