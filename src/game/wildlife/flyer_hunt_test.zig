//! Quetzalcoatlus dive on small prey, kill it with the grab and take their meals somewhere safe (Matt, 2026-12-24).
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const SF = an.SF;
const ai = @import("../dinosaurs/behavior.zig");
const load = @import("flyer_load.zig");
const hunter = @import("flyer_hunt.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const flight = @import("wild_flight.zig");
const birth = @import("stock_birth.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const run = @import("../dinosaurs/behavior_test.zig").run;
const side = 128;

const Field = struct {
    p: Scene,
    bird: usize,

    /// A hungry grown flyer on open ground, in a reserve.
    fn init(x: u16, z: u16) !Field {
        var f: Field = .{ .p = try Scene.init(true), .bird = undefined };
        errdefer f.p.deinit();
        f.bird = try f.add("quetzalcoatlus", x, z, 1);
        const b = f.herd();
        b.kernel.env.wind = .{};
        b.kernel.env.dark = false;
        b.kernel.dinoRow(f.bird).hunger = 0.8;
        return f;
    }
    fn deinit(f: *Field) void {
        f.p.deinit();
    }
    fn herd(f: *Field) *Batch {
        return &f.p.s.population.?.herd;
    }
    fn add(f: *Field, name: []const u8, x: u16, z: u16, growth: f64) !usize {
        const i = (try f.p.founder(name, x, z, true)).index;
        f.herd().kernel.dinoRow(i).growth = growth;
        f.herd().plans[i].growth.build = 1;
        return i;
    }
    fn stock(f: *Field, kind: f64, x: u16, z: u16, growth: f64) !usize {
        const b = f.herd();
        const n = try birth.grown(b, @intFromFloat(kind), x, z);
        const row = @import("../dinosaurs/animal_control.zig").stockRow(&f.p.s, n).?;
        b.kernel.stockRow(row).growth = growth;
        return row;
    }
    fn nest(f: *Field, x: u32, z: u32) !void {
        const b = f.herd();
        try b.ecology.nests.append(park.storage.host.allocator, .{
            .id = 1,
            .cell = z * side + x,
            .species = b.plans[f.bird].wild.species,
            .count = 2,
            .days = 3,
            .band = 1,
            .mother = 0,
            .sire = @intFromFloat(b.kernel.dinoRow(f.bird).number),
            .genes = .{ .{}, .{} },
        });
        b.ecology.next_nest = 2;
    }
    /// Sends the flyer after this animal now.
    fn send(f: *Field, stock_row: bool, row: usize) !void {
        const b = f.herd();
        try f.p.census();
        b.kernel.buildIndex();
        var turn = ai.Turn{ .batch = b };
        const region = b.kernel.dino_region.items[f.bird];
        var r = ai.Routine.init(&turn, f.bird, region, 1);
        try expect(flight.swoop(&r, hunting.lookup(b, row, stock_row, region).?));
    }
    fn reload(f: *Field) !void {
        const b = f.herd();
        var saved = std.Io.Writer.Allocating.init(t.allocator);
        defer saved.deinit();
        try b.writeState(&saved.writer);
        b.deinit();
        b.* = try Batch.restore(saved.written());
        @import("wildlife.zig").prepare(&f.p.s);
        var again = std.Io.Writer.Allocating.init(t.allocator);
        defer again.deinit();
        try b.writeState(&again.writer);
        try t.expectEqualSlices(u8, saved.written(), again.written());
    }
};

fn over(b: *Batch, stock: bool, row: usize) f64 {
    const at = load.at(b, stock, row);
    return at.y - load.surface(&park.world.get().map, at.x, at.z);
}

/// Steps until the test holds, at most so many seconds.
fn until(b: *Batch, seconds: usize, context: anytype, comptime done: fn (@TypeOf(context), *Batch) bool) !void {
    for (0..seconds * 15) |_| {
        if (done(context, b)) return;
        _ = try run(b, 1);
    }
    return error.TimedOut;
}
const Pair = struct { bird: usize, row: usize, stock: bool };
fn holds(c: Pair, b: *Batch) bool {
    const l = load.of(b, c.bird) orelse return false;
    return l.row == c.row and l.stock == c.stock;
}
fn grounded(c: Pair, b: *Batch) bool {
    return !b.plans[c.bird].wild.airborne;
}
fn dead(c: Pair, b: *Batch) bool {
    return !load.living(b, c.stock, c.row);
}
fn eating(c: Pair, b: *Batch) bool {
    return ai.state(b.kernel.dinoRow(c.bird)) == .eat;
}

test "flyer hunt: in a reserve the grab kills a goat, a hog or a kid at once, and it is eaten at the nest" {
    for ([_]struct { kind: f64, growth: f64 }{
        .{ .kind = sp.GOAT, .growth = 1 },
        .{ .kind = sp.PIG, .growth = 1 },
        .{ .kind = sp.GOAT, .growth = 0 },
    }) |trial| {
        var f = try Field.init(40, 60);
        defer f.deinit();
        const prey = try f.stock(trial.kind, 80, 60, trial.growth);
        const c = Pair{ .bird = f.bird, .row = prey, .stock = true };
        const b = f.herd();
        try f.nest(90, 90);
        try f.send(true, prey);
        try equal(.stoop, b.plans[f.bird].wild.air.stray);
        try f.reload();
        try until(b, 30, c, holds);
        try expect(dead(c, b) and b.plans[f.bird].wild.kills == 1);
        try expect(b.stock.extra[prey].meat_kg > 0);
        // Never through the ground, and in its beak all the way.
        for (0..90 * 15) |n| {
            if (!holds(c, b)) break;
            if (n == 40) try f.reload();
            _ = try run(b, 1);
            try expect(over(b, true, prey) >= 0);
            if (holds(c, b)) {
                const beak = hunter.bill(b, f.bird);
                const at = load.at(b, true, prey);
                if (over(b, true, prey) > 8) try expect(an.hyp(at.x - beak[0], at.z - beak[2]) < 0.1);
            }
        }
        try expect(grounded(c, b) and b.ecology.loads.items.len == 0);
        try until(b, 40, c, eating);
        const home = park.world.get().map.cellCenter(90, 90);
        const at = load.at(b, true, prey);
        try expect(an.hyp(at.x - home.x, at.z - home.z) < 25);
    }
}

test "flyer hunt: a catch still alive in an older save dies, in the beak, falling or held down" {
    for ([_]load.Phase{ .carried, .falling, .pinned }) |phase| {
        var f = try Field.init(40, 60);
        defer f.deinit();
        const goat = try f.stock(sp.GOAT, 44, 60, 1);
        const b = f.herd();
        const row = b.kernel.stockRow(goat);
        if (phase != .pinned) row.y += 20;
        try b.ecology.loads.append(park.storage.host.allocator, .{
            .stock = true,
            .phase = phase,
            .row = @intCast(goat),
            .number = @intFromFloat(row.number),
            .flyer = @intCast(f.bird),
            .flyer_number = @intFromFloat(b.kernel.dinoRow(f.bird).number),
        });
        try f.reload();
        _ = try run(b, 1);
        try expect(!load.living(b, true, goat));
        _ = try run(b, 60);
        try expect(over(b, true, goat) < 0.05 and b.ecology.loads.items.len == 0);
    }
}

test "flyer hunt: it takes a stray hatchling, and leaves one too heavy for it alone" {
    for ([_]struct { name: []const u8, growth: f64, takes: bool }{
        .{ .name = "thescelosaurus", .growth = 0, .takes = true },
        .{ .name = "thescelosaurus", .growth = 0.4, .takes = true },
        .{ .name = "thescelosaurus", .growth = 1, .takes = false },
        .{ .name = "triceratops", .growth = 0, .takes = false },
    }) |trial| {
        var f = try Field.init(40, 60);
        defer f.deinit();
        const prey = try f.add(trial.name, 80, 60, trial.growth);
        const c = Pair{ .bird = f.bird, .row = prey, .stock = false };
        const b = f.herd();
        try f.send(false, prey);
        try equal(trial.takes, b.plans[f.bird].wild.air.stray == .stoop);
        if (!trial.takes) continue;
        try until(b, 30, c, holds);
        try expect(dead(c, b) and b.plans[f.bird].wild.kills == 1 and b.plans[prey].meat_kg > 0);
        try f.reload();
    }
}

test "flyer hunt: a dead goat goes to the nest before it is eaten" {
    var f = try Field.init(40, 60);
    defer f.deinit();
    const goat = try f.stock(sp.GOAT, 46, 60, 1);
    const b = f.herd();
    try f.nest(90, 90);
    try f.p.census();
    hunting.perish(b, goat, b.kernel.stockRow(goat), false);
    const c = Pair{ .bird = f.bird, .row = goat, .stock = true };
    try until(b, 40, c, holds);
    try until(b, 90, c, grounded);
    try until(b, 40, c, eating);
    const m = &park.world.get().map;
    const home = m.cellCenter(90, 90);
    const at = load.at(b, true, goat);
    try expect(an.hyp(at.x - home.x, at.z - home.z) < 25);
    try expect(b.kernel.stockRow(goat).has(SF.SF_DEAD) and b.stock.extra[goat].meat_kg > 0);
}

test "flyer hunt: shot limp in the air it lets go" {
    var f = try Field.init(40, 60);
    defer f.deinit();
    const goat = try f.stock(sp.GOAT, 80, 60, 1);
    const b = f.herd();
    const c = Pair{ .bird = f.bird, .row = goat, .stock = true };
    try f.send(true, goat);
    try until(b, 30, c, holds);
    flight.comeDown(b.kernel.dinoRow(f.bird), &b.plans[f.bird], true);
    _ = try run(b, 1);
    try expect(load.of(b, f.bird) == null);
    try until(b, 20, c, grounded);
    try expect(dead(c, b) and !load.aloft(b, true, goat));
}

test "flyer hunt: with no nest a carcass goes up to the crag, and on flat ground it is eaten where it lies" {
    for ([_]bool{ true, false }) |mountain| {
        var f = try Field.init(40, 40);
        defer f.deinit();
        if (mountain) try @import("../dinosaurs/safe_prey_test.zig").hill(80, 40, 16, 40);
        const goat = try f.stock(sp.GOAT, 46, 40, 1);
        const b = f.herd();
        try f.p.census();
        hunting.perish(b, goat, b.kernel.stockRow(goat), false);
        const c = Pair{ .bird = f.bird, .row = goat, .stock = true };
        if (!mountain) {
            try until(b, 40, c, eating);
            continue;
        }
        try until(b, 40, c, holds);
        try until(b, 90, c, grounded);
        try until(b, 40, c, eating);
        try expect(load.at(b, true, goat).y > 15);
    }
}

test "flyer hunt: a kill on its way home in an older save is still carried, and lands with the flyer" {
    var f = try Field.init(40, 60);
    defer f.deinit();
    const goat = try f.stock(sp.GOAT, 44, 60, 1);
    const b = f.herd();
    try f.p.census();
    hunting.perish(b, goat, b.kernel.stockRow(goat), false);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, f.bird, b.kernel.dino_region.items[f.bird], 1);
    ai.pause(r.plan, r.d, .patrol, 0);
    flight.route(&r, 60 * side + 90);
    try expect(r.plan.wild.airborne);
    _ = try run(b, 45);
    // As 0.5.0 kept it.
    b.plans[f.bird].wild.air.carry = @intFromFloat(b.kernel.stockRow(goat).number);
    b.stock.social[goat].carrier = @intCast(f.bird);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try b.writeState(&saved.writer);
    b.deinit();
    b.* = try Batch.restore(saved.written());
    @import("wildlife.zig").prepare(&f.p.s);
    const c = Pair{ .bird = f.bird, .row = goat, .stock = true };
    try expect(holds(c, b) and b.plans[f.bird].wild.air.carry == 0 and b.stock.social[goat].carrier == -1);
    try until(b, 60, c, grounded);
    _ = try run(b, 1);
    const d = b.kernel.dinoRow(f.bird);
    const at = load.at(b, true, goat);
    try expect(over(b, true, goat) < 0.05 and an.hyp(d.x - at.x, d.z - at.z) < 8 and !load.aloft(b, true, goat));
}

test "flyer hunt: a hatchling in a flyer's beak has not escaped, and no ranger goes for a goat in one" {
    var f = try Field.init(40, 60);
    defer f.deinit();
    const calf = try f.add("thescelosaurus", 60, 60, 0);
    const goat = try f.stock(sp.GOAT, 70, 60, 1);
    try f.p.census();
    const wild = @import("wildlife.zig");
    f.p.s.progress.mode = .park;
    wild.prepare(&f.p.s);
    const b = f.herd();
    const h = f.p.s.population.?.registry.handle(.dinosaur, calf).?;
    const rescue = @import("stock_rescue.zig");
    // As if a path from the gate led here.
    const m = &park.world.get().map;
    for (m.infos.buf[0..m.infos.len]) |*info| info.public = true;
    try expect(wild.escaped(&f.p.s, h) and wild.ground(&f.p.s, h));
    try expect(try load.take(b, f.bird, false, calf));
    try load.step(b, 1.0 / 15.0);
    try expect(!wild.escaped(&f.p.s, h) and !wild.ground(&f.p.s, h));
    b.ecology.loads.clearRetainingCapacity();
    try expect(try load.take(b, f.bird, true, goat));
    try load.step(b, 1.0 / 15.0);
    try t.expectError(error.NotWildStock, rescue.request(&f.p.s, @intFromFloat(b.kernel.stockRow(goat).number)));
}
