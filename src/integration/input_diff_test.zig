//! Keys against Godot 0.3.1. Each case puts the player in a state, presses one
//! key through the viewer's own input path and records what changed: the
//! view, first or third person, the open window, the tool, the speed, the map,
//! the interface, the stats, the stance, money spent and the message shown.
//! tools/inputdiff/godot.py recorded the same cases from 0.3.1 into
//! tests/fixtures/inputdiff/godot-0.3.1.tsv. Every difference fails unless
//! accepted.tsv names it (an approved change in docs/engine-changes.md) or
//! known.tsv lists it as a bug still to fix. A known line that no longer
//! differs fails too, so the list only shrinks. See tools/inputdiff/README.md.
const std = @import("std");
const t = std.testing;
const sdl = @import("sdl");
const stage = @import("inputdiff_states.zig");
const Text = []const u8;

const reference = @embedFile("inputdiff_godot");
const accepted = @embedFile("inputdiff_accepted");
const known = @embedFile("inputdiff_known");

const Key = struct { name: Text, code: u32 };
/// The same keys, by the same names, as KEYS in tools/inputdiff/record.gd.
const keys = [_]Key{
    .{ .name = "Escape", .code = sdl.SDLK_ESCAPE },       .{ .name = "Tab", .code = sdl.SDLK_TAB },
    .{ .name = "Space", .code = sdl.SDLK_SPACE },         .{ .name = "Enter", .code = sdl.SDLK_RETURN },
    .{ .name = "Backspace", .code = sdl.SDLK_BACKSPACE }, .{ .name = "1", .code = sdl.SDLK_1 },
    .{ .name = "2", .code = sdl.SDLK_2 },                 .{ .name = "3", .code = sdl.SDLK_3 },
    .{ .name = "4", .code = sdl.SDLK_4 },                 .{ .name = "5", .code = sdl.SDLK_5 },
    .{ .name = "0", .code = sdl.SDLK_0 },                 .{ .name = "F1", .code = sdl.SDLK_F1 },
    .{ .name = "F2", .code = sdl.SDLK_F2 },               .{ .name = "F3", .code = sdl.SDLK_F3 },
    .{ .name = "F4", .code = sdl.SDLK_F4 },               .{ .name = "F5", .code = sdl.SDLK_F5 },
    .{ .name = "F6", .code = sdl.SDLK_F6 },               .{ .name = "F7", .code = sdl.SDLK_F7 },
    .{ .name = "F8", .code = sdl.SDLK_F8 },               .{ .name = "M", .code = sdl.SDLK_M },
    .{ .name = "N", .code = sdl.SDLK_N },                 .{ .name = "V", .code = sdl.SDLK_V },
    .{ .name = "Home", .code = sdl.SDLK_HOME },           .{ .name = "Q", .code = sdl.SDLK_Q },
    .{ .name = "E", .code = sdl.SDLK_E },                 .{ .name = "R", .code = sdl.SDLK_R },
    .{ .name = "F", .code = sdl.SDLK_F },                 .{ .name = "G", .code = sdl.SDLK_G },
    .{ .name = "H", .code = sdl.SDLK_H },                 .{ .name = "I", .code = sdl.SDLK_I },
    .{ .name = "P", .code = sdl.SDLK_P },                 .{ .name = "K", .code = sdl.SDLK_K },
    .{ .name = "T", .code = sdl.SDLK_T },                 .{ .name = "U", .code = sdl.SDLK_U },
    .{ .name = "J", .code = sdl.SDLK_J },                 .{ .name = "L", .code = sdl.SDLK_L },
    .{ .name = "O", .code = sdl.SDLK_O },                 .{ .name = "X", .code = sdl.SDLK_X },
    .{ .name = "Delete", .code = sdl.SDLK_DELETE },       .{ .name = "B", .code = sdl.SDLK_B },
    .{ .name = "C", .code = sdl.SDLK_C },                 .{ .name = "Z", .code = sdl.SDLK_Z },
    .{ .name = "Y", .code = sdl.SDLK_Y },                 .{ .name = "PageUp", .code = sdl.SDLK_PAGEUP },
    .{ .name = "PageDown", .code = sdl.SDLK_PAGEDOWN },   .{ .name = "Equal", .code = sdl.SDLK_EQUALS },
    .{ .name = "Minus", .code = sdl.SDLK_MINUS },         .{ .name = "W", .code = sdl.SDLK_W },
    .{ .name = "A", .code = sdl.SDLK_A },                 .{ .name = "S", .code = sdl.SDLK_S },
    .{ .name = "D", .code = sdl.SDLK_D },                 .{ .name = "Up", .code = sdl.SDLK_UP },
    .{ .name = "Down", .code = sdl.SDLK_DOWN },           .{ .name = "Left", .code = sdl.SDLK_LEFT },
    .{ .name = "Right", .code = sdl.SDLK_RIGHT },         .{ .name = "Ctrl", .code = sdl.SDLK_LCTRL },
    .{ .name = "CapsLock", .code = sdl.SDLK_CAPSLOCK },   .{ .name = "Shift", .code = sdl.SDLK_LSHIFT },
    .{ .name = "Alt", .code = sdl.SDLK_LALT },
};

const Row = struct { state: Text, key: Text, change: Text, msg: Text };

fn parse(alloc: std.mem.Allocator, text: Text) !std.ArrayList(Row) {
    var rows: std.ArrayList(Row) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        if (raw.len == 0 or raw[0] == '#') continue;
        var cols = std.mem.splitScalar(u8, raw, '\t');
        const row = Row{ .state = cols.next() orelse continue, .key = cols.next() orelse continue, .change = cols.next() orelse "", .msg = cols.next() orelse "" };
        try rows.append(alloc, row);
    }
    return rows;
}

/// A state name matches `pattern` exactly or, when the pattern ends in `*`, by prefix.
fn matches(pattern: Text, value: Text) bool {
    if (pattern.len != 0 and pattern[pattern.len - 1] == '*') return std.mem.startsWith(u8, value, pattern[0 .. pattern.len - 1]);
    return std.mem.eql(u8, pattern, value);
}

fn listed(list: []const Row, state: Text, key: Text) ?usize {
    for (list, 0..) |r, i| if (matches(r.state, state) and matches(r.key, key)) return i;
    return null;
}

/// Same fields changed to the same values. A message is compared by whether
/// there is one: the wording is reported, not failed.
fn same(a: Row, b: Row) bool {
    var x = std.mem.tokenizeScalar(u8, a.change, ' ');
    var n: usize = 0;
    while (x.next()) |tok| : (n += 1) if (std.mem.indexOf(u8, b.change, tok) == null) return false;
    var y = std.mem.tokenizeScalar(u8, b.change, ' ');
    var m: usize = 0;
    while (y.next()) |_| m += 1;
    return n == m and (a.msg.len == 0) == (b.msg.len == 0);
}

/// The states are shared out over this many tests, so several processes can
/// run them at once (tests/unit.py). Every case starts from a restored world,
/// so no case depends on the ones before it. The mission states cost several
/// times the others and come last, so the states are dealt out in turn.
const parts = 8;
test "input diff 1 of 8: every key in every player state does what it did in 0.3.1" {
    try compare(0);
}
test "input diff 2 of 8" {
    try compare(1);
}
test "input diff 3 of 8" {
    try compare(2);
}
test "input diff 4 of 8" {
    try compare(3);
}
test "input diff 5 of 8" {
    try compare(4);
}
test "input diff 6 of 8" {
    try compare(5);
}
test "input diff 7 of 8" {
    try compare(6);
}
test "input diff 8 of 8" {
    try compare(7);
}

/// The part that checks `state`. The first also takes lines of known.tsv that
/// name no state, so a stale line always fails somewhere.
fn partOf(state: Text) usize {
    for (stage.states, 0..) |s, i| if (std.mem.eql(u8, s, state)) return i % parts;
    return 0;
}

fn compare(comptime part: usize) !void {
    const alloc = t.allocator;
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const godot = try parse(arena, reference);
    const ok = try parse(arena, accepted);
    const pending = try parse(arena, known);
    var used = try arena.alloc(bool, pending.items.len);
    @memset(used, false);

    var ours: std.ArrayList(Row) = .empty;
    var buf: [512]u8 = undefined;
    var run: ?stage.Run = null;
    var world: stage.World = undefined;
    defer if (run != null) world.deinit();
    for (stage.states) |state| {
        if (partOf(state) != part) continue;
        // One world a run: the park, the reserve, the camp, each mission.
        if (run != stage.runOf(state)) {
            if (run != null) world.deinit();
            run = null;
            world = try stage.World.init(alloc, stage.runOf(state));
            run = stage.runOf(state);
        }
        var setup = true;
        for (keys) |k| {
            try world.restore();
            var scene = stage.newScene(&world, t.io, alloc);
            defer scene.mesh.deinit();
            defer scene.ui.map.deinit();
            try stage.frames(&scene, 2);
            const ready = try stage.enter(&scene, &world, state);
            try stage.frames(&scene, 2);
            const before = stage.snap(&scene);
            if (setup) {
                setup = false;
                try ours.append(arena, .{ .state = state, .key = "SETUP", .change = if (ready) try arena.dupe(u8, try stage.line(&buf, before, null, 0)) else "FAILED", .msg = "" });
            }
            if (!ready) break;
            scene.ui.notice_len = 0;
            scene.ui.news = .{};
            scene.ui.walk_tips = 0;
            const cash = if (scene.world.economy) |*e| e.cash else 0;
            if (!try scene.keyboard(k.code)) {
                try ours.append(arena, .{ .state = state, .key = k.name, .change = "quit", .msg = "" });
                continue;
            }
            try stage.frames(&scene, 12);
            const after = stage.snap(&scene);
            const now = if (scene.world.economy) |*e| e.cash else 0;
            const spent: i64 = @max(0, cash - now);
            const msg = try stage.said(arena, &scene);
            try ours.append(arena, .{
                .state = state,
                .key = k.name,
                .change = try arena.dupe(u8, try stage.line(&buf, after, before, spent)),
                .msg = try std.mem.replaceOwned(u8, arena, msg, "\t", " "),
            });
        }
    }

    // The table of this part, for anyone reading a failure.
    const table_path = std.fmt.comptimePrint(".zig-cache/inputdiff/zig-{d}.tsv", .{part + 1});
    var table: std.Io.Writer.Allocating = .init(arena);
    for (ours.items) |r| try table.writer.print("{s}\t{s}\t{s}\t{s}\n", .{ r.state, r.key, r.change, r.msg });
    std.Io.Dir.cwd().createDirPath(t.io, ".zig-cache/inputdiff") catch {};
    std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = table_path, .data = table.written() }) catch {};

    var report: std.Io.Writer.Allocating = .init(arena);
    var failures: usize = 0;
    var wording: usize = 0;
    for (godot.items) |g| {
        // A case 0.3.1 itself could not set up, or one that changed between
        // two recordings (someone happened to walk past), says nothing here.
        if (std.mem.eql(u8, g.change, "FAILED") or std.mem.eql(u8, g.change, "UNSTABLE")) continue;
        var found: ?Row = null;
        for (ours.items) |z| if (std.mem.eql(u8, z.state, g.state) and std.mem.eql(u8, z.key, g.key)) {
            found = z;
            break;
        };
        const z = found orelse continue;
        const differs = if (std.mem.eql(u8, g.key, "SETUP")) !std.mem.eql(u8, g.change, z.change) else !same(g, z);
        if (!differs) {
            if (g.msg.len != 0 and !std.mem.eql(u8, g.msg, z.msg)) wording += 1;
            if (listed(pending.items, g.state, g.key)) |i| if (!used[i] and std.mem.indexOfScalar(u8, pending.items[i].state, '*') == null) {
                try report.writer.print("FIXED (remove from known.tsv)\t{s}\t{s}\n", .{ g.state, g.key });
                failures += 1;
                used[i] = true;
            };
            continue;
        }
        // Known bugs first, so a narrow known line inside a broad accepted
        // pattern is still reported when it is fixed.
        if (listed(pending.items, g.state, g.key)) |i| {
            used[i] = true;
            continue;
        }
        if (listed(ok.items, g.state, g.key) != null) continue;
        failures += 1;
        try report.writer.print("DIFF\t{s}\t{s}\t0.3.1: {s} \"{s}\"\tnow: {s} \"{s}\"\n", .{ g.state, g.key, g.change, g.msg, z.change, z.msg });
    }
    for (pending.items, used) |p, u| if (!u and partOf(p.state) == part and std.mem.indexOfScalar(u8, p.state, '*') == null and std.mem.indexOfScalar(u8, p.key, '*') == null) {
        try report.writer.print("STALE (no longer recorded)\t{s}\t{s}\n", .{ p.state, p.key });
        failures += 1;
    };
    std.debug.print("INPUTDIFF part {d} of {d}: {d} cases, {d} unexplained differences, {d} wording differences ({s})\n", .{ part + 1, parts, ours.items.len, failures, wording, table_path });
    if (failures != 0) {
        std.debug.print("{s}", .{report.written()});
        return error.InputDiff;
    }
}
