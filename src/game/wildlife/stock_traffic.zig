//! The stock walker sees current vehicle motion and the same person on
//! foot as the dinosaurs. Rebuild the short-lived lane list after the
//! staff and owner move. Keep no registry pointers across a checkpoint.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ST = an.ST;
const SF = an.SF;
const RF = an.RF;
const Herd = @import("../dinosaurs/hunting.zig").Herd;
const Registry = @import("../simulation/entities.zig").Registry;

pub fn snapshot(k: *an.Animals, registry: ?*const Registry) void {
    const traffic = &k.vehicles;
    traffic.clear();
    if (k.stock.used == 0) return;
    const actors = registry orelse return;
    for (0..actors.slots(.vehicle)) |i| {
        const h = actors.handle(.vehicle, i) orelse continue;
        const e = actors.read(h) orelse continue;
        if (e.visible and e.role != .helicopter) traffic.add(e.x, e.z, e.vx, e.vz, e.half_width);
    }
    traffic.build();
}

/// A curious goat that came up to someone keeps facing them. Every tick,
/// because `avoid` runs only at its decisions, twice a second.
pub fn watch(b: *@import("../dinosaurs/dinos.zig").DinoBatch, dt: f64) void {
    const k = b.kernel;
    const owner = &b.ecology.traveler;
    if (!owner.active) return;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.state != ST.ST_CURIOUS or a.has(SF.SF_GOAL | SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) or b.stock.social[i].rest <= 0) continue;
        k.turnStock(i, std.math.atan2(owner.x - a.x, owner.z - a.z), false, 0, dt);
    }
}

pub fn avoid(self: *Herd, i: usize, a: *an.Stock, flags: u32, elapsed: f64, tick: u64) !bool {
    const b = self.batch;
    const k = b.kernel;
    const owner = &b.ecology.traveler;
    const data = &b.stock.social[i];
    const person = flags & RF.RF_PEOPLE != 0 and owner.active and owner.stock == null;
    if (a.state == ST.ST_CURIOUS) {
        if (person and !owner.moving) {
            if (a.has(SF.SF_GOAL)) return true;
            if (data.rest > 0) {
                data.rest = @max(0, data.rest - elapsed);
                a.put(SF.SF_HEAD_DOWN, false);
                return true;
            }
        }
        k.giveUp(i, a);
        a.state = ST.ST_GRAZE;
        data.rest = 0;
    } else if (a.state == ST.ST_SHY or a.state == ST.ST_TRAFFIC) {
        if (a.has(SF.SF_GOAL)) return true;
        a.state = ST.ST_GRAZE;
    }
    if (person and k.env.reserve) {
        if (owner.noticesAt(a.x, a.y + 0.8, a.z, k.tune.Stock_WILD_WARY)) {
            a.threat_x = owner.x;
            a.threat_z = owner.z;
            a.scare_t = 4;
            a.hops = 0;
            a.put(SF.SF_THREAT, true);
            a.put(SF.SF_HEAD_DOWN, false);
            k.giveUp(i, a);
            a.state = ST.ST_FLEE;
            return true;
        }
    } else if (person) {
        const dx = a.x - owner.x;
        const dz = a.z - owner.z;
        const gap = an.hyp(dx, dz);
        if (a.kind == sp.GOAT and @mod(a.number, 3) == 0 and a.state != ST.ST_REST and !owner.moving and data.pastime_cool == 0 and
            gap > 3.5 and gap < k.tune.Stock_CURIOUS_LOOK and
            try self.go(i, a, owner.x + dx * 2.5 / gap, owner.z + dz * 2.5 / gap, false, ST.ST_CURIOUS))
        {
            var rng = park.rng.at(park.world.get().seed, @intFromFloat(a.number), tick, 0x63757269);
            data.rest = rng.range(6, 10);
            data.pastime_cool = rng.range(80, 140);
            return true;
        }
        const shy: f64 = 7 + @as(f64, if (a.kind == sp.PIG) 2 else 0) + @as(f64, if (owner.moving) 3 else 0);
        if (gap < shy) {
            const distance = shy - gap + 4;
            const x = a.x + distance * (if (gap > 0.05) dx / gap else @sin(a.heading));
            const z = a.z + distance * (if (gap > 0.05) dz / gap else @cos(a.heading));
            if (try self.go(i, a, x, z, gap < 4 and owner.moving, ST.ST_SHY)) return true;
        }
    }
    if (flags & RF.RF_VEHICLE != 0) {
        const lane = k.vehicles.aside(a.x, a.z, k.tune.Stock_TRAFFIC) orelse return false;
        return try self.go(i, a, lane.x, lane.z, lane.distance < 9, ST.ST_TRAFFIC) or
            try self.go(i, a, a.x + lane.vx * 6, a.z + lane.vz * 6, true, ST.ST_TRAFFIC);
    }
    return false;
}
