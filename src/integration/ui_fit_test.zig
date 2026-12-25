//! Whether every interface text fits its room (Matt, 2026-12-24: "Fix text
//! that is cutoff in the UI"). Draws the views of the 0.3.1 comparison
//! (`ui_diff_test.zig`), an inspector for every kind of building and animal,
//! and the player states of the key comparison (`inputdiff_states.zig`) at
//! several window and interface sizes, and lists each text the canvas had to
//! cut or that runs past the edge of its panel.
const std = @import("std");
const t = std.testing;
const views = @import("ui_diff_test.zig");
const states = @import("inputdiff_states.zig");
const record = @import("../ui/record.zig");
const Scene = @import("../view.zig").Scene;
const Text = []const u8;

const Size = struct { width: u32, height: u32, scale: f32 };
const sizes = [_]Size{
    .{ .width = 1600, .height = 900, .scale = 1 },
    .{ .width = 1280, .height = 720, .scale = 1 },
    .{ .width = 1600, .height = 900, .scale = 1.3 },
};

var found: std.StringArrayHashMapUnmanaged(void) = .empty;
var where: Text = "";

fn add(kind: Text, s: Text, room: f32, size: f32) void {
    const line = std.fmt.allocPrint(t.allocator, "{s}: {s} \"{s}\" in {d:.0} at {d:.1}", .{ where, kind, s, room, size }) catch return;
    const key = std.fmt.allocPrint(t.allocator, "{s}{s}", .{ kind, s }) catch return;
    if (found.contains(key)) {
        t.allocator.free(key);
        t.allocator.free(line);
        return;
    }
    std.debug.print("FIT {s}\n", .{line});
    t.allocator.free(line);
    found.put(t.allocator, key, {}) catch t.allocator.free(key);
}

fn cut(s: Text, room: f32, size: f32) void {
    add("cut", s, room, size);
}

var plates: std.ArrayList(record.Element) = .empty;

/// A text belongs to the innermost panel or box drawn before it that holds
/// its start. It must end inside it.
fn element(_: *anyopaque, e: record.Element) void {
    switch (e.kind) {
        .plate, .box => plates.append(t.allocator, e) catch {},
        .text => {
            var i = plates.items.len;
            while (i > 0) {
                i -= 1;
                const p = plates.items[i];
                if (e.x < p.x or e.x > p.x + p.w or e.y + 1 < p.y or e.y > p.y + p.h) continue;
                // A count in a small badge or slot is centered over it.
                if (p.h < 16 or p.w < 34) continue;
                if (e.x + e.w > p.x + p.w + 1) add("spills", e.text, p.x + p.w - e.x, e.size);
                break;
            }
        },
        else => {},
    }
}

fn check(scene: *Scene, name: Text, comptime draw: fn (*Scene, Text) anyerror!void) !void {
    where = name;
    for (sizes) |size| {
        scene.width = size.width;
        scene.height = size.height;
        scene.ui.settings.scale = size.scale;
        try draw(scene, name);
        plates.clearRetainingCapacity();
        var none: u8 = 0;
        var sink = record.Sink{ .context = &none, .add = element };
        record.sink = &sink;
        record.cut = cut;
        defer record.sink = null;
        defer record.cut = null;
        try draw(scene, name);
    }
}

fn plain(scene: *Scene, _: Text) !void {
    try views.drawInterface(scene);
}

fn clear() void {
    for (found.keys()) |k| t.allocator.free(k);
    found.deinit(t.allocator);
    found = .empty;
    plates.deinit(t.allocator);
    plates = .empty;
}

test "interface text fits: every view, building and animal" {
    defer clear();
    var world = try views.World.init();
    defer world.deinit();
    for (views.views) |name| {
        try world.restore();
        var scene = views.newScene(&world);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
        defer scene.lobby.deinit(t.allocator);
        defer @import("../ui/management/filing.zig").close(&scene);
        var profile: views.TempProfile = .{};
        try profile.attach(&scene);
        defer profile.detach(&scene);
        try views.frames(&scene, 2);
        try t.expect(try views.enter(&scene, name));
        scene.world.time.paused = true;
        scene.ui.mouse = .{ -50, -50 };
        try views.frames(&scene, 3);
        if (scene.lobby.picker.worker) |thread| {
            thread.join();
            scene.lobby.picker.worker = null;
        }
        try check(&scene, name, views.drawView);
        if (std.mem.eql(u8, name, "title.new")) {
            scene.lobby.picker.mode = null;
            try check(&scene, "title.new, park or reserve", views.drawView);
        }
        if (scene.lobby.picker.worker) |thread| {
            thread.join();
            scene.lobby.picker.worker = null;
        }
    }
    try world.restore();
    var scene = views.newScene(&world);
    defer scene.mesh.deinit();
    defer scene.ui.map.deinit();
    defer scene.lobby.deinit(t.allocator);
    try views.frames(&scene, 2);
    scene.world.time.paused = true;
    const w = scene.world;
    const data = w.catalog.?.data();
    for (w.buildings.rows.items) |row| {
        scene.ui.inspected = row.id;
        scene.ui.panel = .inspection;
        scene.ui.scroll = 0;
        try check(&scene, data.buildings[row.kind].id, plain);
    }
    scene.ui.panel = .none;
    scene.ui.inspected = null;
    const herd = &w.population.?.herd;
    const reg = &w.population.?.registry;
    for (0..reg.slots(.dinosaur)) |i| {
        if (reg.handle(.dinosaur, i) == null) continue;
        try views.act(&scene, .{ .animal = i });
        try check(&scene, data.species[herd.plans[i].wild.species].id, plain);
    }
    for (data.species, 0..) |sp, i| {
        try views.act(&scene, .{ .dev = .{ .facts = @intCast(i) } });
        try t.expect(scene.ui.panel == .dinosaurs and scene.ui.dev.facts);
        for ([_]@FieldType(@TypeOf(scene.ui.settings), "height_unit"){ .feet, .meters }) |unit| {
            scene.ui.settings.height_unit = unit;
            try check(&scene, sp.id, plain);
        }
    }
    try views.act(&scene, .{ .dev = .cancel });
    try t.expect(scene.ui.panel == .dinosaurs and !scene.ui.dev.facts);
    try views.act(&scene, .close);
    for (herd.kernel.s_live, 0..) |live, i| {
        if (live == 0) continue;
        scene.ui.range.tracking = @intFromFloat(herd.kernel.stockRow(i).number);
        try check(&scene, "livestock", plain);
    }
    try t.expectEqual(0, found.count());
}

fn play(comptime run: states.Run, list: []const Text) !void {
    defer clear();
    var world = try states.World.init(t.allocator, run);
    defer world.deinit();
    for (list) |name| {
        try world.restore();
        var scene = states.newScene(&world, t.io, t.allocator);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
        try states.frames(&scene, 2);
        if (!try states.enter(&scene, &world, name)) continue;
        try check(&scene, name, plain);
    }
    try t.expectEqual(0, found.count());
}

test "interface text fits: walking, driving and flying in a park" {
    try play(.park, &states.park_states);
}
test "interface text fits: a reserve" {
    try play(.reserve, &states.reserve_states);
}
test "interface text fits: a camp" {
    try play(.survival, &states.survival_states);
}
test "interface text fits: missions" {
    try play(.summit, &states.summit_states);
    try play(.rex, &states.rex_states);
}

/// Sit at the office computer. Its windows are the park's, on its screen.
fn sitDown(scene: *Scene) !void {
    const s = scene.world;
    scene.orbit.target = .{ 128, 0, 128 };
    _ = try scene.activate(.walk);
    _ = try scene.activate(.walk);
    const hq = for (s.buildings.rows.items) |row| {
        if (std.mem.eql(u8, s.catalog.?.data().buildings[row.kind].id, "park_hq")) break row.id;
    } else return error.NoOffice;
    try @import("../game/buildings/rooms.zig").enter(s, hq);
    scene.ui.at_desk = true;
    scene.overlay = true;
}

test "interface text fits: the management windows in the park and at the desk" {
    defer clear();
    var world = try views.World.init();
    defer world.deinit();
    for ([_]bool{ false, true }) |desk| {
        try world.restore();
        var scene = views.newScene(&world);
        defer scene.mesh.deinit();
        defer scene.ui.map.deinit();
        defer scene.lobby.deinit(t.allocator);
        try views.frames(&scene, 2);
        scene.world.time.paused = true;
        if (desk) try sitDown(&scene);
        const s = scene.world;
        const place: Text = if (desk) "desk" else "park";
        for ([_]@import("../ui/hud/hud.zig").Action{ .report, .feedback, .advice, .marketing, .goals }) |action| {
            scene.ui.panel = .none;
            _ = try scene.activate(action);
            try scrolled(&scene, place);
        }
        scene.ui.panel = if (desk) .office else .none;
        _ = try scene.activate(.{ .key = 'f' });
        for (std.enums.values(@import("../ui/management/finance.zig").Action)) |pair| {
            _ = try scene.activate(.{ .account = pair });
            try scrolled(&scene, place);
        }
        _ = try scene.activate(.close);
        _ = try scene.activate(.{ .key = 'j' });
        for (std.enums.values(@import("../presentation/staff.zig").Page)) |page| {
            _ = try scene.activate(.{ .staff = .{ .page = page } });
            try scrolled(&scene, @tagName(page));
        }
        _ = try scene.activate(.close);
        _ = try scene.activate(.{ .key = 'g' });
        try t.expect(scene.inspector != null);
        const party = &s.visits.parties.items[0];
        for ([_]@TypeOf(scene.ui.guests.page){ .list, .guest, .thoughts }) |page| {
            _ = try scene.activate(.{ .guests = .{ .select = .{ .party = party.id, .person = party.members[0].handle } } });
            scene.ui.guests.page = page;
            try scrolled(&scene, @tagName(page));
        }
        _ = try scene.activate(.close);
        if (!desk) continue;
        for (s.buildings.rows.items) |row| {
            scene.ui.inspected = row.id;
            scene.ui.panel = .inspection;
            try scrolled(&scene, s.catalog.?.data().buildings[row.kind].id);
        }
    }
    try t.expectEqual(0, found.count());
}

/// Check a window from its top to its foot.
fn scrolled(scene: *Scene, name: Text) !void {
    for (0..5) |page| {
        scene.ui.scroll = page * 12;
        try check(scene, name, plain);
        if (scene.ui.max_scroll == null) break;
    }
}

// Every activity an animal's card and its row in the Dinosaurs window can
// name, at the desk computer too, and every state of a nest.
test "interface text fits: whatever an animal or a nest is doing" {
    defer clear();
    var world = try views.World.init();
    defer world.deinit();
    var scene = views.newScene(&world);
    defer scene.mesh.deinit();
    defer scene.ui.map.deinit();
    defer scene.lobby.deinit(t.allocator);
    try views.frames(&scene, 2);
    scene.world.time.paused = true;
    const s = scene.world;
    const b = &s.population.?.herd;
    const reg = &s.population.?.registry;
    const k = b.kernel;
    const Nest = @import("../game/dinosaurs/ecology.zig").Nest;
    // The longest species name, with a number from late in a long game.
    const slot = for (0..reg.slots(.dinosaur)) |i| {
        if (reg.handle(.dinosaur, i) != null and std.mem.eql(u8, s.catalog.?.data().species[b.plans[i].wild.species].id, "thescelosaurus")) break i;
    } else return error.NoAnimal;
    const d = k.dinoRow(slot);
    const handle = reg.handle(.dinosaur, slot).?;
    const plan = &b.plans[slot];
    for ([_]f64{ 0, 0.4, 6.6 }, 0..) |days, i| {
        b.ecology.nests.append(t.allocator, Nest{ .id = @intCast(900 + i), .cell = 200 * 256 + 200, .species = plan.wild.species, .count = 12, .days = days, .band = 0, .mother = @intFromFloat(d.number), .sire = 9999, .genes = @splat(undefined) }) catch unreachable;
    }
    for ([_]bool{ false, true }) |desk| {
        if (desk) {
            try sitDown(&scene);
        }
        scene.ui.panel = .dinosaurs;
        scene.ui.animal.list = true;
        try check(&scene, if (desk) "nests at the desk" else "nests", plain);
        scene.ui.animal.list = false;
        for (std.enums.values(@import("../game/dinosaurs/behavior.zig").State)) |state| {
            d.state = @floatFromInt(@backingInt(state));
            scene.ui.panel = .dinosaurs;
            scene.orbit.follow = null;
            for (0..5) |page| {
                scene.ui.scroll = page * 9;
                try check(&scene, if (desk) "dinosaurs at the desk" else @tagName(state), plain);
            }
            if (desk) continue;
            scene.ui.panel = .none;
            scene.ui.scroll = 0;
            scene.orbit.follow = @intCast(slot);
            scene.orbit.generation = handle.generation;
            try check(&scene, @tagName(state), plain);
        }
    }
    try t.expectEqual(0, found.count());
}

test "interface text fits: whatever guests and staff are doing" {
    defer clear();
    var world = try views.World.init();
    defer world.deinit();
    var scene = views.newScene(&world);
    defer scene.mesh.deinit();
    defer scene.ui.map.deinit();
    defer scene.lobby.deinit(t.allocator);
    try views.frames(&scene, 2);
    scene.world.time.paused = true;
    const s = scene.world;
    try t.expect(try views.enter(&scene, "inspect.guest"));
    const party = for (s.visits.parties.items) |*p| {
        if (p.id == scene.inspector.?.party_id) break p;
    } else return error.NoParty;
    const lots = s.buildings.rows.items;
    for (std.enums.values(@TypeOf(party.phase))) |phase| {
        party.phase = phase;
        for (lots[0..@min(lots.len, 40)]) |lot| {
            party.goal.lot = lot.id;
            for ([_]@TypeOf(scene.ui.guests.page){ .guest, .list }) |page| {
                scene.ui.guests.page = page;
                try check(&scene, @tagName(phase), plain);
            }
        }
    }
    try t.expectEqual(0, found.count());
}

test "interface text fits: the played animal's status words" {
    const font = @import("../ui/font.zig");
    const longest = @import("../presentation/animal_play.zig").View.longest;
    for ([_]Text{ "Picking fruit", "Out of breath", "Holding on", "Too shallow", "Scavenging" }) |word|
        try t.expect(font.measure(word, 12, .body) <= font.measure(longest, 12, .body) + 2);
}
