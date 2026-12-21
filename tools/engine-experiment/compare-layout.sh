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
"""
# After December 17 the game began keeping the latest refused commands for its
# console. That state is unsaved game presentation, so it stays game-owned.
if (driver.parents[2] / "game/src/game/simulation/events.zig").is_file() and \
        "pub fn refuse(" in (driver.parents[2] / "game/src/game/simulation/events.zig").read_text():
    stream = stream.replace("= .{},\n\n", """= .{},
    refusals: [8]Refusal = @splat(.{}),
    refusal_next: u8 = 0,

""", 1)
    stream += """    pub const Refusal = struct { id: u64 = 0, action: []const u8 = "", sub: []const u8 = "" };
    pub fn refuse(self: *Stream, note: Refusal) void {
        self.refusals[self.refusal_next % self.refusals.len] = note;
        self.refusal_next +%= 1;
    }
    pub fn refusal(self: *const Stream, id: u64) ?Refusal {
        if (id == 0) return null;
        for (self.refusals) |r| if (r.id == id) return r;
        return null;
    }
"""
# Events later gained presentation-only fields such as history_only. The
# game writes a fixed field list, so the wire format stays game-owned too.
if "history_only" in (driver.parents[2] / "game/src/game/simulation/events.zig").read_text():
    generic = "    pub fn write(self: *Stream, out: *Writer) Writer.Error!void { try self.pending.write(out); }\n"
    assert stream.count(generic) == 1
    stream = stream.replace(generic, """    pub fn write(self: *Stream, out: *Writer) Writer.Error!void {
        if (self.pending.dropped != 0) {
            try std.json.Stringify.value(.{ .kind = "overflow", .dropped = self.pending.dropped }, .{}, out);
            try out.writeAll("\\\\n");
            self.pending.dropped = 0;
        }
        while (self.pending.pop()) |e| {
            try std.json.Stringify.value(.{ .tick = e.tick, .kind = e.kind, .id = e.id, .subject = e.subject, .value = e.value, .detail = e.detail }, .{}, out);
            try out.writeAll("\\\\n");
        }
    }
""")
stream += "};"
code = code.replace(old, stream.replace("\n", "\\n"))
# The game later added a threshold below which sparse tables run on the
# calling thread. That wake policy is the game's. Chunks still come from
# Geonomos, so both paths visit the same 256-row chunks in the same order.
jobs = driver.with_name("park_jobs.zig")
if "pub fn eachActive(" not in jobs.read_text():
    jobs.write_text(jobs.read_text() + """
pub fn eachActive(ctx: anytype, slots: usize, active: usize, minimum: usize, comptime body: fn (@TypeOf(ctx), usize, usize, usize) void) void {
    std.debug.assert(active <= slots);
    if (active < minimum) return inOrder(ctx, slots, body);
    each(ctx, slots, body);
}

pub fn inOrder(ctx: anytype, n: usize, comptime body: fn (@TypeOf(ctx), usize, usize, usize) void) void {
    var chunk: usize = 0;
    var from: usize = 0;
    while (from < n) : (chunk += 1) {
        const to = @min(n, from + CHUNK);
        body(ctx, chunk, from, to);
        from = to;
    }
}
""")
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
