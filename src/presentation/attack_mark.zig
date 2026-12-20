//! The mark on the animal a played animal's attack will hit (Matt,
//! 2026-12-20: "there should be some indication of which animal your
//! attack will hit"). It asks `strike.marked`, the aim the blow itself
//! uses, so the marked animal is the one struck. Drawing changes nothing.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const strike = @import("../game/dinosaurs/strike.zig");
const control = @import("../game/dinosaurs/animal_control.zig");
const played = @import("../game/player/played_animal.zig");
const head = @import("../game/wildlife/wild_water.zig").head;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const sp = park.spatial;

const color = 0xff6a3a;

pub fn draw(mesh: *geo.Mesh, s: *const Sim) !void {
    const t = played.target(s) orelse return;
    if (t == .egg or played.flying(s) or s.population == null) return;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const stock = t == .stock;
    const row = if (stock) control.stockRow(s, t.stock) orelse return else t.dinosaur.index;
    const manual = if (stock) b.stock.social[row].manual else b.plans[row].wild.manual;
    const hit = strike.marked(b, row, stock, manual, played.input(s).yaw) orelse return;
    const a = s.time.alpha();
    const i = hit.row();
    var x: f64 = undefined;
    var y: f64 = undefined;
    var z: f64 = undefined;
    var top: f64 = 1.3;
    if (hit.kind() == sp.DINO) {
        const d = k.dinoRow(i);
        x = d.px + (d.x - d.px) * a;
        y = d.py + (d.y - d.py) * a;
        z = d.pz + (d.z - d.pz) * a;
        top = head(&b.plans[i], d);
    } else {
        const o = k.stockRow(i);
        x = o.px + (o.x - o.px) * a;
        y = o.py + (o.y - o.py) * a;
        z = o.pz + (o.z - o.pz) * a;
    }
    const radius: f32 = @floatCast(@max(0.6, strike.targetRadius(b, hit) * 0.75));
    const m = &park.world.get().map;
    const stroke = 0.05 + radius * 0.03;
    // A ring on the ground round its feet.
    const steps = 32;
    var last: geo.Vec = undefined;
    for (0..steps + 1) |n| {
        const angle = @as(f64, @floatFromInt(n)) * std.math.tau / steps;
        const px = x + @cos(angle) * radius;
        const pz = z + @sin(angle) * radius;
        const ground = if (m.n > 0) @max(m.groundY(px, pz), m.water_level) else y;
        const at: geo.Vec = .{ @floatCast(px), @as(f32, @floatCast(@max(ground, y - 0.5))) + 0.12, @floatCast(pz) };
        if (n != 0) try mesh.tube(last, at, stroke, stroke, 5, color);
        last = at;
    }
    // A point above its head, aimed down at it.
    const tip: geo.Vec = .{ @floatCast(x), @as(f32, @floatCast(y + top)) + 0.5 + radius * 0.2, @floatCast(z) };
    const size = 0.35 + radius * 0.12;
    try mesh.tube(geo.add(tip, .{ 0, size * 1.6, 0 }), tip, size, 0.02, 6, color);
}
