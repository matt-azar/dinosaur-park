//! Helicopter controls and effect cues live with the park. Camera and
//! audio consume the same hit and strike data as the game simulation.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const HZ = @import("../../integration/clock.zig").HZ;

const aim = @import("moby_aim.zig");
const hit_rate = 220.0;
const tick_damage = @as(f64, hit_rate) / HZ;
const Wound = struct { person: Handle, lost: f64 };

pub const Gun = struct {
    armed: bool = false,
    firing: bool = false,
    pilot: ?Handle = null,
    entered: u64 = 0,
    held: u16 = 0,
    boom: f64 = 4.6 * 3.6,
    hits: u32 = 0,
    downs: u32 = 0,
    thuds: u32 = 0,
    stock_kills: u32 = 0,
    shot_today: u32 = 0,
    rebate: u64 = 0,
    staff_deaths: u32 = 0,
    // Keep only the few partly injured people. A reused slot never
    // inherits an injury and does not need a larger permanent record.
    wounds: [64]?Wound = @splat(null),
    heavy: bool = false,
    roars: u32 = 0,
    next_roar: u64 = 0,
    flinch: u64 = 0,
    next_thud: u64 = 0,
    next_scare: u64 = 0,
    marked: u64 = 0,
    strike: [3]f64 = @splat(0),
    last: aim.Kind = .ground,
    heavy_mark: bool = false,
    cue: enum { none, incoming, harmed, slowing, beaten, down, gone, retreat, escaped, wrecked } = .none,
    cue_until: u64 = 0,

    pub fn changed(g: *const Gun) bool {
        return g.armed or g.hits != 0 or g.roars != 0 or g.cue != .none;
    }
    pub fn validate(g: *const Gun, now: u64) !void {
        if (g.armed != (g.pilot != null) or (g.firing and !g.armed) or g.entered > now or g.held > 900 or g.boom < 0 or g.boom > 40 or g.downs > g.hits or g.thuds > g.hits) return error.InvalidGun;
        if (g.pilot) |h| if (h.kind != .vehicle or h.generation == 0) return error.InvalidGun;
        if (g.shot_today > g.stock_kills or g.stock_kills > g.downs or g.staff_deaths > g.downs or g.rebate > @as(u64, g.stock_kills) * 100) return error.InvalidGun;
        for (g.wounds, 0..) |maybe, i| {
            const hurt = maybe orelse continue;
            if (hurt.lost <= 0 or hurt.lost >= 60 or (hurt.person.kind != .guest and hurt.person.kind != .staff) or hurt.person.generation == 0) return error.InvalidGun;
            for (g.wounds[0..i]) |old| if (old != null and old.?.person.eql(hurt.person)) return error.InvalidGun;
        }
        for (g.strike) |v| if (@abs(v) > 16384) return error.InvalidGun;
        for ([_]u64{ g.next_roar, g.flinch, g.next_thud, g.next_scare, g.marked, g.cue_until }) |t| if (t > now +| 60 * HZ) return error.InvalidGun;
    }
};

pub fn pilot(s: *const Sim) ?*const @import("../simulation/entities.zig").Entity {
    const p = &s.owner;
    if (p.mode != .fly or p.dead) return null;
    const h = p.vehicle orelse return null;
    const e = s.population.?.registry.read(h) orelse return null;
    return if (e.role == .helicopter) e else null;
}

pub fn ready(s: *const Sim) bool {
    return pilot(s) != null and s.owner.rotor_wait == 0;
}

pub fn safe(g: *Gun) void {
    g.armed = false;
    g.firing = false;
    g.pilot = null;
    g.held = 0;
    g.entered = 0;
    if (!g.changed()) g.* = .{};
}

pub fn toggle(s: *Sim) !void {
    if (pilot(s) == null) return error.FlyHelicopter;
    const gun = &s.story.gun;
    if (gun.armed) return safe(gun);
    gun.pilot = s.owner.vehicle;
    gun.armed = true;
    gun.entered = s.owner.entered;
    gun.held = 0;
}

pub fn trigger(s: *Sim, ticks: u16) !void {
    const gun = &s.story.gun;
    if (!gun.armed or pilot(s) == null) return error.GunSafe;
    if (ticks > 900) return error.InvalidTrigger;
    gun.held = ticks;
    if (ticks == 0) gun.firing = false;
}

/// The viewer samples the button every frame, just as it samples the
/// movement keys. Stop firing when the owner lets go of the controls or
/// opens a panel. A bounded hold also works in deterministic CLI replays.
pub fn controls(s: *Sim, held: bool, boom: f64) void {
    const gun = &s.story.gun;
    if (!gun.armed) return;
    if (pilot(s) == null or !gun.pilot.?.eql(s.owner.vehicle.?) or gun.entered != s.owner.entered) return safe(gun);
    gun.boom = std.math.clamp(boom, 0, 40);
    gun.held = if (held) 8 else 0;
    if (!held) gun.firing = false;
}

fn personHit(s: *Sim, h: Handle) !bool {
    const gun = &s.story.gun;
    const reg = &s.population.?.registry;
    var oldest: usize = 0;
    var place: ?usize = null;
    for (gun.wounds, 0..) |slot, i| {
        if (slot != null and slot.?.person.eql(h)) {
            const amount = slot.?.lost + tick_damage;
            if (amount < 60) {
                gun.wounds[i].?.lost = amount;
                return false;
            }
            if (h.kind == .guest) {
                if (!try @import("../staff/dispatch_medical.zig").fatalityAs(s, h, "helicopter")) return false;
            } else {
                if (!try @import("../staff/staff_roster.zig").loss(s, h)) return false;
                gun.staff_deaths +|= 1;
            }
            gun.wounds[i] = null;
            return true;
        }
        if (slot == null or !reg.contains(slot.?.person)) {
            if (place == null) place = i;
        } else if (gun.wounds[oldest] != null and slot.?.lost < gun.wounds[oldest].?.lost) oldest = i;
    }
    gun.wounds[place orelse oldest] = .{ .person = h, .lost = tick_damage };
    return false;
}

fn dinosaur(s: *Sim, i: usize) !bool {
    const damage = @import("../dinosaurs/dino_damage.zig");
    const dispatch = @import("../staff/dispatch.zig");
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    const carried = @import("park").spatial.CARRIED;
    const fraction = tick_damage / damage.health(b, i);
    if (d.has(carried) and fraction >= d.health) {
        // Rescue releases its passenger while still alive. Otherwise
        // the dispatch would keep a carcass attached across the save.
        for (s.ops.orders.items) |order| {
            if (order.work.task != .rescue) continue;
            const subject = order.work.subject orelse continue;
            if (subject.index != i) continue;
            dispatch.conclude(s, order.id, false) catch |err| switch (err) {
                error.NoSafeLanding => return false,
                else => return err,
            };
            break;
        }
        if (d.has(carried)) return false;
    }
    const dead = damage.mounted(b, i, tick_damage);
    if (!d.has(carried)) @import("../dinosaurs/memory.zig").attackedDino(b, i, dead);
    if (dead) {
        try dispatch.lostTargets(s);
        @import("../buildings/construction.zig").refreshStock(s);
        return true;
    }
    @import("../wildlife/wild_impact.zig").mounted(s, i, fraction, .{ s.owner.x, s.owner.y, s.owner.z });
    return false;
}

fn strike(s: *Sim, h: aim.Hit) !bool {
    const g = &s.story.gun;
    const b = &s.population.?.herd;
    switch (h.kind) {
        .ground => return false,
        .giant => return @import("moby.zig").hit(s, tick_damage),
        .guest, .staff => return personHit(s, h.person.?),
        .dinosaur => return dinosaur(s, h.row),
        .stock => {
            const a = b.kernel.stockRow(h.row);
            const species = b.stock.kinds[@intFromFloat(a.kind)];
            @import("../wildlife/stock_body.zig").hurt(b, h.row, tick_damage / (species.hp * (0.4 + 0.6 * a.growth)));
            @import("../dinosaurs/memory.zig").attackedStock(b, a, a.health <= 0);
            if (a.health <= 0) {
                @import("../dinosaurs/hunting.zig").perish(b, h.row, a, false);
                b.kernel.scareNear(a.x, a.y, a.z, 30, 6);
                g.stock_kills +|= 1;
                g.shot_today +|= 1;
                return true;
            }
        },
    }
    return false;
}

pub fn advance(s: *Sim) !void {
    const g = &s.story.gun;
    if (!g.armed) return;
    const e = pilot(s) orelse return safe(g);
    if (!g.pilot.?.eql(s.owner.vehicle.?) or g.entered != s.owner.entered) return safe(g);
    const now = s.time.tick;
    g.firing = g.held != 0 and ready(s);
    g.held -|= 1;
    if (!g.firing) return;
    const ray = aim.sight(s, e, g.boom).muzzle;
    const found = aim.trace(s, ray);
    g.strike = ray.at(found.distance);
    g.last = found.kind;
    if (found.kind != .ground) {
        const down = try strike(s, found);
        g.hits +|= 1;
        if (down) g.downs +|= 1;
        if (down or now >= g.marked or !g.heavy_mark) {
            g.marked = now + @as(u64, if (down) 5 else 3);
            g.heavy_mark = down;
        }
        if (down or now >= g.next_thud) {
            g.next_thud = now + @as(u64, @intFromFloat(@ceil(0.11 * HZ)));
            g.thuds +|= 1;
            g.heavy = down;
        }
    }
    if (now >= g.next_scare) {
        g.next_scare = now + @as(u64, @intFromFloat(@ceil(0.4 * HZ)));
        @import("../dinosaurs/herd.zig").gunfire(s, g.strike, 45, 45);
    }
}

test "research-story helicopter trace respects terrain, range, civilians, nearest stock and the kitchen" {
    const t = std.testing;
    const park = @import("park");
    const shots = @import("../visitors/visitor_books.zig");
    const g = park.guests;
    var p = try @import("../staff/operation_test.zig").Park.init();
    defer p.deinit();
    const s = &p.s;
    const pop = &s.population.?;
    const herd = &pop.herd;
    const data = s.catalog.?.data();
    const group = @import("../visitors/visitor_arrivals.zig").rollSelected(data, &s.economy.?.prices, s.visits.stats.sequence + 1, 1, .{});
    try @import("../visitors/visitor_people.zig").admit(s, &group, s.visits.stats.sequence + 1);
    s.visits.stats.sequence += 1;
    try pop.sync(&s.visitors);
    const party = &s.visits.parties.items[s.visits.parties.items.len - 1];
    const visitor = party.members[1];
    const cleaner = s.ops.at(18, 0).?.duty.person;
    const heli = try pop.registry.create(.vehicle, .{ .role = .helicopter });
    const origin = park.world.get().map.cellCenter(30, 10);
    const craft = pop.registry.get(heli).?;
    craft.x = origin.x;
    craft.y = origin.y + 60;
    craft.z = origin.z;
    s.owner.mode = .fly;
    s.owner.vehicle = heli;
    s.owner.first = true;
    s.owner.yaw = 0;
    s.owner.pitch = 0;
    s.owner.entered = s.time.tick;
    const gun = &s.story.gun;
    try t.expectError(error.GunSafe, trigger(s, 1));
    try toggle(s);
    try t.expectError(error.InvalidTrigger, trigger(s, 901));
    const ray = aim.sight(s, craft, gun.boom).muzzle;
    const worker = pop.registry.get(cleaner).?;
    worker.visible = true;
    const behind = ray.at(181);
    worker.x = behind[0];
    worker.y = behind[1] - 0.9;
    worker.z = behind[2];
    const limit = aim.trace(s, ray);
    try t.expectEqual(.ground, limit.kind);
    try t.expectEqual(180, limit.distance);
    const last = ray.at(179);
    worker.x = last[0];
    worker.y = last[1] - 0.9;
    worker.z = last[2];
    try t.expectEqual(.staff, aim.trace(s, ray).kind);
    const down = aim.Ray{ .origin = ray.origin, .dir = .{ 0, -1, 0 } };
    const covered = down.at(90);
    worker.x = covered[0];
    worker.y = covered[1] - 0.9;
    worker.z = covered[2];
    const floor = aim.trace(s, down);
    try t.expect(floor.kind == .ground and floor.distance < 90);
    const mid = ray.at(32);
    worker.x = mid[0];
    worker.y = mid[1] - 0.9;
    worker.z = mid[2];
    var goat = park.animals.defaultStock();
    goat.number = 7000;
    goat.life = 28;
    const near = ray.at(12);
    goat.x = near[0];
    goat.y = near[1] - 0.4;
    goat.z = near[2];
    const stock = try herd.stock.add(goat, .{});
    const human = ray.at(24);
    const row = visitor.row(&s.visitors);
    row[g.SX] = human[0] - std.math.clamp(row[g.PTX], -0.36, 0.36);
    row[g.SY] = human[1] - 0.9 * row[g.SCALE];
    row[g.SZ] = human[2] - std.math.clamp(row[g.PTZ], -0.36, 0.36);
    const cash = s.economy.?.cash;
    try trigger(s, 13);
    for (0..3) |i| {
        try advance(s);
        try t.expectEqual(.stock, gun.last);
        try t.expectEqual(i == 2, gun.heavy_mark);
    }
    try t.expect(herd.kernel.stockRow(stock).has(park.animals.SF.SF_DEAD));
    try t.expectEqual(1, gun.shot_today);
    try t.expectEqual(100, shots.kitchen(s, 0).rebate);
    try t.expectEqual(cash, s.economy.?.cash);
    row[g.FLAGS] = @floatFromInt(g.int(row[g.FLAGS]) | g.HIDDEN);
    try t.expectEqual(.staff, aim.trace(s, ray).kind);
    row[g.FLAGS] = @floatFromInt(g.int(row[g.FLAGS]) & ~g.HIDDEN);
    try t.expectEqual(.guest, aim.trace(s, ray).kind);
    for ([_]Handle{ visitor.handle, cleaner }, 0..) |person, i| {
        for (0..5) |round| {
            try advance(s);
            try t.expectEqual(if (i == 0) aim.Kind.guest else aim.Kind.staff, gun.last);
            try t.expectEqual(round < 4, pop.registry.contains(person));
        }
        try t.expectEqual(cash - 5000 * @as(i64, @intCast(i + 1)), s.economy.?.cash);
    }
    try t.expectEqual(10000, s.economy.?.today.get(.compensation));
    try t.expectEqual(1, gun.staff_deaths);
    try t.expectEqual(3, party.size);
    try t.expectEqual(3, gun.downs);
    try t.expectEqual(13, gun.hits);
    try t.expectEqual(0, gun.held);
    try t.expect(gun.heavy and gun.marked > s.time.tick);
    try advance(s);
    try t.expect(!gun.firing);
    try gun.validate(s.time.tick);
}
