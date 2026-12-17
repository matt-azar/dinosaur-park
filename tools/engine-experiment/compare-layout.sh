#!/usr/bin/env bash
# Run the pinned Geonomos compatibility suite on two disposable archives.
# Adapt the old file locations in its driver. Never patch either checkout.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
geo=${1:?Usage: compare-layout.sh GEONOMOS_CHECKOUT GAME_COMMIT}
game=$(git -C "$root" rev-parse --verify "${2:?Specify a game commit}^{commit}")
candidate=7fd71a989d9c5758fee665644a66f7946366cf73
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/game" "$work/geo"
paths=(engine)
if git -C "$root" cat-file -e "$game:src/main.zig" 2>/dev/null; then
    paths=(src data build.zig build.zig.zon)
elif git -C "$root" cat-file -e "$game:native/src/standalone.zig" 2>/dev/null; then
    paths+=(native/src)
fi
git -C "$root" archive "$game" -- "${paths[@]}" | tar -x -C "$work/game"
git -C "$geo" archive "$candidate" src tools | tar -x -C "$work/geo"
printf 'Dinosaur Park %s Geonomos %s Zig %s\n' "$game" "$candidate" "$(zig version)"
python3 - "$work/geo/tools/standalone.py" <<'PY'
from pathlib import Path
import sys

driver = Path(sys.argv[1])
code = driver.read_text()
# Only the archived host has a fourth RNG consumer in native/src/main.zig.
if not (driver.parents[2] / "game/native/src/main.zig").exists():
    code = code.replace('("standalone", "world", "animals", "main")', '("standalone", "world", "animals")')
if (driver.parents[2] / "game/engine/src/kernels/standalone.zig").is_file():
    code = code.replace('for folder in ("engine", "native/src"):', 'for folder in ("engine",):')
    code = code.replace("native/src", "engine/src/kernels")
for old, new in {
    "command_queue": "core/simulation",
    "events": "game/simulation",
    "clock": "integration",
    "resources": "integration",
    "pack": "integration",
    "park_gates": "world",
}.items():
    code = code.replace(f'engine / "{old}.zig"', f'engine / "src/{new}/{old}.zig"')
code = code.replace('engine / f"{name}.zig"', '(engine if name == "main" else engine / "src/integration") / f"{name}.zig"')
# The current game records persistent notifications alongside disposable
# observations. Keep that state and wire format entirely in Dinosaur Park.
old = 'pub const Stream = @import("geonomos").events.Stream(Event, capacity);'
assert code.count(old) == 1
stream = """pub const Stream = struct {
    log: @import("park_log.zig").Log = .{},
    pending: @import("geonomos").events.Stream(Event, capacity) = .{},

    pub fn emit(self: *Stream, event: Event) void {
        self.log.record(event);
        self.pending.emit(event);
    }
    pub fn pop(self: *Stream) ?Event { return self.pending.pop(); }
    pub fn write(self: *Stream, out: *Writer) Writer.Error!void { try self.pending.write(out); }
    pub fn clear(self: *Stream) void { self.pending = .{}; }
};"""
code = code.replace(old, stream.replace("\n", "\\n"))
# The focused test needs the package root to reach imports outside world/.
code = code.replace('-Mroot={root}/engine/park_gates.zig', '-Mroot={root}/engine/check_gate.zig')
code = code.replace('"engine/park_gates.zig"', '"engine/src/world/park_gates.zig"')
code = code.replace('        gate_source =', '''        (root / "engine/check_gate.zig").write_text('test { _ = @import("src/world/park_gates.zig"); }')
        gate_source =''')
if (driver.parents[2] / "game/src/main.zig").is_file():
    code = code.replace('for folder in ("engine", "native/src"):', 'for folder in ("src", "data"):')
    code = code.replace('engine = root / "engine"', 'engine = root / "src"')
    code = code.replace('engine / "src/', 'engine / "').replace('engine / f"src/', 'engine / f"')
    code = code.replace("native/src", "src/kernels")
    code = code.replace("engine/data/", "data/").replace("engine/examples/", "data/examples/")
    code = code.replace("engine/src/world/", "src/world/").replace("engine/check_gate.zig", "src/check_gate.zig")
    code = code.replace('@import("src/world/', '@import("world/')
    code = code.replace('f"-Mroot={root}/engine/main.zig", "-OReleaseSafe"',
                        '"--dep", "content", f"-Mroot={root}/src/main.zig", "-OReleaseSafe", f"-Mcontent={root}/data/root.zig", "-OReleaseSafe"')
    code = code.replace('f"-Mroot={root}/src/check_gate.zig",',
                        '"--dep", "content", f"-Mroot={root}/src/check_gate.zig", f"-Mcontent={root}/data/root.zig",')
    assert "engine/main.zig" not in code
    stress = driver.with_name("stress_park.py")
    stress.write_text(stress.read_text().replace("engine/data/", "data/").replace("engine/examples/", "data/examples/"))
driver.write_text(code)
PY
python3 -B "$work/geo/tools/standalone.py" "$work/game"
