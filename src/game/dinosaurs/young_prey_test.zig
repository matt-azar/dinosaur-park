//! Every carnivore hunts the young of big and armored herbivores, and takes
//! the youngest prey first (Matt, 2026-12-23), on a flat known field.
const std = @import("std");
const t = std.testing;
const equal = t.expectEqual;
const park = @import("park");
const damage = @import("dino_damage.zig");
const sp = park.spatial;
const birth = @import("../wildlife/stock_birth.zig");
const select = @import("hunting_select.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;

const hunters = [_][]const u8{ "deinonychus", "quetzalcoatlus", "allosaurus", "spinosaurus", "deinosuchus", "tyrannosaurus" };
const tough = [_][]const u8{ "ankylosaurus", "triceratops", "stegosaurus", "brachiosaurus" };

fn field(p: *Scene) *Batch {
    const b = &p.s.population.?.herd;
    b.kernel.env.wind = .{};
    b.kernel.env.dark = false;
    return b;
}

fn place(p: *Scene, name: []const u8, x: u16, z: u16, growth: f64) !usize {
    const i = (try p.founder(name, x, z, true)).index;
    const b = &p.s.population.?.herd;
    b.kernel.dinoRow(i).growth = growth;
    b.plans[i].growth.build = 1;
    return i;
}

fn meal(b: *Batch, i: usize, hunger: f64) ?usize {
    const d = b.kernel.dinoRow(i);
    d.hunger = hunger;
    d.thirst = 0;
    b.kernel.buildIndex();
    const prey = select.pick(b, d, &b.plans[i], b.kernel.dino_region.items[i]) orelse return null;
    return if (prey.kind == .quarry) prey.row else null;
}

test "young prey: every carnivore alone takes a stray hatchling of each big or armored herbivore, and Deinonychus none grown" {
    for (hunters) |hunter| for (tough) |kind| {
        errdefer std.debug.print("{s} and {s}\n", .{ hunter, kind });
        var p = try Scene.init(true);
        defer p.deinit();
        const b = field(&p);
        const h = try place(&p, hunter, 40, 40, 1);
        const prey = try place(&p, kind, 40, 46, 0);
        try p.census();
        const raptor = std.mem.eql(u8, hunter, "deinonychus");
        // A baby Brachiosaurus weighs three tonnes, so one raptor waits
        // until it is starving. A pack does not.
        const giant = raptor and std.mem.eql(u8, kind, "brachiosaurus");
        try equal(prey, meal(b, h, if (giant) 0.9 else 0.8));
        b.kernel.dinoRow(prey).growth = 1;
        if (raptor) try equal(null, meal(b, h, 0.9));
    };
}

test "young prey: a hatchling is worth a longer walk than a half-grown animal, and that one than a grown one, in parks too" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "tyrannosaurus", 40, 40, 1);
    const grown = try place(&p, "edmontosaurus", 40, 45, 1);
    const half = try place(&p, "edmontosaurus", 40, 34, 0.5);
    const baby = try place(&p, "edmontosaurus", 48, 40, 0);
    try p.census();
    for ([_]bool{ true, false }) |reserve| {
        b.kernel.env.reserve = reserve;
        b.kernel.dinoRow(baby).growth = 0;
        try equal(baby, meal(b, h, 0.8));
        b.kernel.dinoRow(baby).growth = 1;
        try equal(half, meal(b, h, 0.8));
        b.kernel.dinoRow(half).growth = 1;
        try equal(grown, meal(b, h, 0.8));
        b.kernel.dinoRow(half).growth = 0.5;
    }
}

test "young prey: a hatchling has a sixth of a grown one's health" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const i = try place(&p, "triceratops", 40, 40, 1);
    const whole = damage.health(b, i);
    b.kernel.dinoRow(i).growth = 0;
    try t.expectApproxEqAbs(0.16 * whole, damage.health(b, i), 1e-6);
}

test "young prey: scent and an ambush lead to a hatchling before a nearer grown animal" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "tyrannosaurus", 40, 40, 1);
    const grown = try place(&p, "edmontosaurus", 40, 43, 1);
    const baby = try place(&p, "edmontosaurus", 45, 40, 0);
    try p.census();
    const d = b.kernel.dinoRow(h);
    d.hunger = 0.8;
    d.thirst = 0;
    b.kernel.buildIndex();
    const region = b.kernel.dino_region.items[h];
    const m = &park.world.get().map;
    for ([_]f64{ 0, 1 }, [_]usize{ baby, grown }) |growth, prey| {
        b.kernel.dinoRow(baby).growth = growth;
        const q = b.kernel.dinoRow(prey);
        const at = m.cellOf(q.x, q.z);
        try equal(@as(i32, @intCast(m.index(at.x, at.z))), select.scent(b, h, region).?);
        try equal(prey, select.ambush(b, d, &b.plans[h], region).?.row);
    }
}

test "young prey: a kid goes before a nearer grown goat" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "tyrannosaurus", 40, 40, 1);
    _ = try birth.grown(b, sp.GOAT, 40, 44);
    _ = try birth.grown(b, sp.GOAT, 47, 40);
    try p.census();
    const d = b.kernel.dinoRow(h);
    d.hunger = 0.8;
    d.thirst = 0;
    b.kernel.stockRow(1).growth = 0;
    b.kernel.buildIndex();
    const region = b.kernel.dino_region.items[h];
    try equal(1, select.pick(b, d, &b.plans[h], region).?.row);
    b.kernel.stockRow(1).growth = 1;
    try equal(0, select.pick(b, d, &b.plans[h], region).?.row);
}

test "young prey: a young carnivore in an exhibit gets no preference" {
    var q = try Scene.init(true);
    defer q.deinit();
    const c = field(&q);
    const rex = try place(&q, "tyrannosaurus", 40, 40, 1);
    _ = try place(&q, "allosaurus", 48, 40, 0);
    const prey = try place(&q, "edmontosaurus", 40, 45, 1);
    try q.census();
    c.kernel.env.reserve = false;
    try equal(prey, meal(c, rex, 0.8));
}
