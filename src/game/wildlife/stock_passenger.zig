//! A goat or pig on a ranger jeep is absent from the animal kernel.
//! Hold its identity and condition on the driver until the jeep reaches
//! the exhibit. Losing the route releases the animal beside the vehicle.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Actor = @import("../staff/operation_records.zig").Actor;
const controls = @import("../dinosaurs/animal_control.zig");
const rescue = @import("stock_rescue.zig");
const Body = @import("stock_body.zig").Body;
const an = park.animals;
const SF = an.SF;

pub const Passenger = struct {
    number: u32 = 0,
    kind: u8 = 0,
    male: bool = false,
    born: bool = false,
    source: u32 = 0,
    wins: u32 = 0,
    age: f64 = 0,
    life: f64 = 0,
    growth: f64 = 0,
    health: f64 = 0,
    hunger: f64 = 0,
    thirst: f64 = 0,
    mud: f64 = 0,
    side: f64 = 0,
    breed_days: f64 = 0,

    pub fn valid(p: *const Passenger, s: *const Sim, actor: *const Actor) bool {
        const d = &actor.duty;
        const carrying = d.phase == .delivering and d.job.task == .collect;
        if (!carrying) return std.meta.eql(p.*, Passenger{}) and std.meta.eql(actor.passenger_body, Body{});
        if (!actor.passenger_body.valid()) return false;
        if (d.post.role != .ranger or d.job.subject != null or p.number == 0 or d.job.lot != p.number) return false;
        if (p.number > s.population.?.herd.stock.counter or controls.stockRow(s, p.number) != null) return false;
        if (p.kind != park.spatial.GOAT and p.kind != park.spatial.PIG) return false;
        if (p.age < 0 or p.age > 1e9 or p.life <= 0 or p.life > 1e9 or @abs(p.side) != 1 or p.breed_days < 0 or p.breed_days > @import("stock_birth.zig").litter_days + 0.001) return false;
        for ([_]f64{ p.growth, p.health, p.hunger, p.thirst, p.mud }) |v| if (v < 0 or v > 1) return false;
        return true;
    }
};

pub fn aboard(s: *const Sim, number: u32) ?*const Actor {
    if (number == 0) return null;
    for (s.ops.actors.items) |*a| if (a.passenger.number == number) return a;
    return null;
}

pub fn board(s: *Sim, a: *Actor) !void {
    const number = a.duty.job.lot;
    const herd = &s.population.?.herd;
    const i = controls.stockRow(s, number) orelse return error.InvalidDispatch;
    const animal = herd.kernel.stockRow(i);
    if (a.passenger.number != 0 or rescue.wild(animal) == null or rescue.snatched(s, i)) return error.InvalidDispatch;
    const bio = &herd.stock.social[i];
    const body = herd.stock.bodies[i];
    const passenger = Passenger{
        .number = number,
        .kind = @intFromFloat(animal.kind),
        .male = animal.has(SF.SF_MALE),
        .born = bio.born,
        .source = bio.source_lot,
        .wins = bio.wins,
        .age = animal.age,
        .life = animal.life,
        .growth = animal.growth,
        .health = animal.health,
        .hunger = animal.hunger,
        .thirst = animal.thirst,
        .mud = animal.mud,
        .side = animal.side,
        .breed_days = bio.breed_days,
    };
    try herd.stock.remove(i);
    herd.kernel.buildIndex();
    a.passenger = passenger;
    a.passenger_body = body;
}

fn nearJeep(s: *const Sim, a: *const Actor) ?i32 {
    const e = s.population.?.registry.read(a.duty.person) orelse return null;
    const m = &park.world.get().map;
    const c = m.cellOf(e.x, e.z);
    var radius: i64 = 0;
    while (radius < m.n) : (radius += 1) {
        var z = c.z - radius;
        while (z <= c.z + radius) : (z += 1) {
            var x = c.x - radius;
            const step = if (z == c.z - radius or z == c.z + radius) @as(i64, 1) else 2 * radius;
            while (x <= c.x + radius) : (x += step) {
                if (m.inBounds(x, z) and m.isWalkable(x, z) and !m.isWater(x, z) and m.regionOf(x, z) >= 0)
                    return @intCast(m.index(x, z));
            }
        }
    }
    return null;
}

pub fn release(s: *Sim, a: *Actor, destination: ?i32) !void {
    const p = &a.passenger;
    if (p.number == 0) return error.InvalidDispatch;
    const m = &park.world.get().map;
    const cell = destination orelse nearJeep(s, a) orelse return error.NoSafeLanding;
    const x = @rem(cell, m.n);
    const z = @divTrunc(cell, m.n);
    const at = m.cellCenter(x, z);
    var animal = an.defaultStock();
    animal.kind = @floatFromInt(p.kind);
    animal.number = @floatFromInt(p.number);
    animal.age = p.age;
    animal.life = p.life;
    animal.growth = p.growth;
    animal.health = p.health;
    animal.hunger = p.hunger;
    animal.thirst = p.thirst;
    animal.mud = p.mud;
    animal.side = p.side;
    animal.put(SF.SF_MALE, p.male);
    animal.put(SF.SF_ANCHOR, true);
    animal.region = @floatFromInt(m.regionOf(x, z));
    animal.x = at.x;
    animal.y = at.y;
    animal.z = at.z;
    animal.px = at.x;
    animal.py = at.y;
    animal.pz = at.z;
    animal.anchor_x = at.x;
    animal.anchor_z = at.z;
    animal.heading = a.duty.motor.yaw;
    animal.pheading = animal.heading;
    const herd = &s.population.?.herd;
    const i = try herd.stock.add(animal, .{});
    herd.stock.social[i] = .{ .born = p.born, .source_lot = p.source, .wins = p.wins, .breed_days = p.breed_days };
    herd.stock.bodies[i] = a.passenger_body;
    herd.kernel.buildIndex();
    p.* = .{};
    a.passenger_body = .{};
}
