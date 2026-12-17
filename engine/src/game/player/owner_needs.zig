//! Park walking uses the mild Needs.PARK clock. Reserve survival has its
//! own clock and consequences. Meals for the owner never pay a guest bill.
const std = @import("std");
const Owner = @import("owner.zig").State;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Service = @import("../../../data/building.zig").Service;
const clock = @import("../../integration/clock.zig");
const dt = clock.TICK;
pub const sit_ticks = 8 * clock.HZ;

pub fn tick(p: *Owner) void {
    p.hunger = @min(1, p.hunger + dt / 600);
    p.thirst = @min(1, p.thirst + dt / 500);
    p.bladder = @min(1, p.bladder + dt / 520);
    if (p.mode == .sitting) {
        p.energy = @min(1, p.energy + dt / 12);
    } else if (p.vehicle == null and p.mode != .balloon and p.speed > 0) {
        p.energy = @max(0, p.energy - dt / 700);
    }
}

pub fn refresh(p: *Owner, service: Service) void {
    switch (service) {
        .hunger => p.hunger = 0,
        .thirst => p.thirst = 0,
        .meal => {
            p.hunger = 0;
            p.thirst = 0;
            p.energy = @min(1, p.energy + 0.3);
        },
        .rest => p.energy = @min(1, p.energy + 0.5),
        .bladder => p.bladder = 0,
        else => {},
    }
}

pub fn counter(id: []const u8) bool {
    return std.mem.eql(u8, id, "food_stand") or std.mem.eql(u8, id, "drinks_stand");
}

/// A server works at the counter, at the first indoor post, or at the
/// resort restaurant. Count wear, leaving visits and cash untouched.
pub fn serve(s: *Sim, lot: u32, first: bool, restaurant: bool) void {
    const e = &s.buildings.rows.items[s.buildings.index(lot) orelse return];
    if (e.broken or e.ready > s.time.tick) return;
    const b = e.definition(s.catalog.?.data());
    const service = if (b.kind == .resort and restaurant) Service.meal else if (first) b.serves orelse return else return;
    switch (service) {
        .hunger, .thirst, .meal, .souvenir => {
            refresh(&s.owner, service);
            e.served(1);
        },
        else => {},
    }
}

test "owner tires while moving and recovers at the park's counter and seat rates" {
    const t = std.testing;
    var p = Owner{ .mode = .foot, .energy = 0.4 };
    for (0..clock.HZ) |_| tick(&p);
    try t.expectEqual(@as(f64, 0.4), p.energy);
    try t.expectApproxEqAbs(@as(f64, 0.1 + 1.0 / 600.0), p.hunger, 1e-10);
    try t.expectApproxEqAbs(@as(f64, 0.1 + 1.0 / 500.0), p.thirst, 1e-10);
    p.speed = 2;
    for (0..7 * clock.HZ) |_| tick(&p);
    try t.expectApproxEqAbs(@as(f64, 0.39), p.energy, 1e-10);
    refresh(&p, .meal);
    try t.expect(p.hunger == 0 and p.thirst == 0 and p.bladder > 0);
    try t.expectApproxEqAbs(@as(f64, 0.69), p.energy, 1e-10);
    p.mode = .sitting;
    for (0..clock.HZ) |_| tick(&p);
    try t.expectApproxEqAbs(@as(f64, 0.69 + 1.0 / 12.0), p.energy, 1e-10);
    refresh(&p, .rest);
    refresh(&p, .bladder);
    try t.expect(p.energy == 1 and p.bladder == 0 and p.health == 1);
}
