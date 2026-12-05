package stool

import (
	_ "embed"
	"strings"
)

//go:embed r/stool3/gnomod.toml
var manifest string

// RealmPath is the deployable module named in the embedded manifest.
func RealmPath() string {
	for _, line := range strings.Split(manifest, "\n") {
		if name, ok := strings.CutPrefix(line, `module = "`); ok && strings.HasSuffix(name, `"`) {
			return strings.TrimSuffix(name, `"`)
		}
	}
	panic("missing module in r/stool3/gnomod.toml")
}
