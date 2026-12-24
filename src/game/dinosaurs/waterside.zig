//! Room at the water's edge in a reserve (Matt, 2026-12-23: "Large
//! populations shouldn't be able to sustain themselves on tiny ponds"). Only
//! so many big bodies fit around a small pond. One that finds no room there
//! waits its turn in view of the water, or goes to a lake not much farther.
//! A much stronger animal sends a stranger from its place. Goats and pigs
//! wait, give way and take up room like the dinosaurs. One that would die
//! before its turn comes squeezes in anyway (`risk.care`).
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const damage = @import("dino_damage.zig");
const risk = @import("risk.zig");
const drinking = @import("drinking.zig");
const memory = @import("memory.zig");
const Herd = @import("hunting.zig").Herd;
const Patient = @import("../wildlife/contagion.zig").Patient;
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;

/// Between two flanks at the edge, in meters.
const gap = 0.5;
/// How much stronger one must be to take a stranger's place.
const stronger = 1.3;
/// It waits only this near the bank it would have, in meters. From farther
/// off it walks up first.
const near_m = 14.0;
/// Meters farther to another bank that a wait of up to 45 s is worth.
pub const wait_m = 60.0;
/// The widest two drinkers can stand apart and still be in each other's way.
const widest = 12.0;

/// Half the width of a grown goat or pig, in meters.
const stock_flank = 0.3;

/// Those that drink near a place and keep an animal from it.
pub const Drinkers = struct {
    buf: [64]an.Danger = undefined,
    n: usize = 0,

    pub fn slice(self: *const Drinkers) []const an.Danger {
        return self.buf[0..self.n];
    }
};

const Place = struct { x: f64, z: f64 };

fn place(b: *const Batch, who: Patient) Place {
    return switch (who) {
        .dinosaur => |i| .{ .x = b.kernel.dinoRow(i).x, .z = b.kernel.dinoRow(i).z },
        .stock => |i| .{ .x = b.kernel.stockRow(i).x, .z = b.kernel.stockRow(i).z },
    };
}

fn size(b: *const Batch, who: Patient) f64 {
    return switch (who) {
        .dinosaur => |i| damage.bodyMass(b, i) * (0.5 + 0.5 * b.kernel.dinoRow(i).health),
        .stock => |i| drinking.stockMass(b.kernel.stockRow(i)) * (0.5 + 0.5 * b.kernel.stockRow(i).health),
    };
}

fn flank(b: *const Batch, who: Patient) f64 {
    return switch (who) {
        .dinosaur => |i| b.plans[i].growth.flank(b.kernel.dinoRow(i)),
        .stock => |i| stock_flank * b.kernel.sizeOf(b.kernel.stockRow(i)),
    };
}

fn care(b: *const Batch, who: Patient) f64 {
    return switch (who) {
        .dinosaur => |i| risk.care(b, i),
        .stock => |i| an.care(b.kernel.stockRow(i).thirst, 0),
    };
}

fn mates(b: *const Batch, one: Patient, other: Patient) bool {
    return switch (one) {
        .dinosaur => |i| other == .dinosaur and b.plans[i].wild.species == b.plans[other.dinosaur].wild.species and
            b.plans[i].wild.band == b.plans[other.dinosaur].wild.band,
        .stock => |i| other == .stock and std.meta.eql(memory.livestock(b.kernel.stockRow(i)), memory.livestock(b.kernel.stockRow(other.stock))),
    };
}

fn played(b: *const Batch, who: Patient) bool {
    return switch (who) {
        .dinosaur => |i| @as(u32, @intFromFloat(b.kernel.dinoRow(i).dflags)) & an.DF.DF_CONTROLLED != 0,
        .stock => |i| b.kernel.stockRow(i).has(an.SF.SF_CONTROLLED),
    };
}

/// Whether drinker `other` gives its place up to `who`. Herds take turns, and
/// one in dire need holds on.
fn yields(b: *const Batch, other: Patient, who: Patient) bool {
    return !mates(b, other, who) and !played(b, other) and care(b, other) > 0 and size(b, who) > stronger * size(b, other);
}

/// The animal of this entry, if it drinks now and is not `who`.
fn drinker(b: *const Batch, e: *const sp.Entry, who: Patient) ?Patient {
    if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) return null;
    const other: Patient = switch (e.kind()) {
        sp.DINO => if (ai.state(b.kernel.dinoRow(e.row())) == .drink) .{ .dinosaur = e.row() } else return null,
        sp.GOAT, sp.PIG => if (b.kernel.stockRow(e.row()).state == an.ST.ST_DRINK) .{ .stock = e.row() } else return null,
        else => return null,
    };
    return if (std.meta.eql(other, who)) null else other;
}

/// The places near `who` it can't have now.
pub fn held(b: *const Batch, who: Patient) Drinkers {
    var all: Drinkers = .{};
    if (!b.kernel.env.reserve or care(b, who) == 0) return all;
    const at = place(b, who);
    const room = flank(b, who) + gap;
    var near = b.kernel.index.near(at.x, at.z, 30);
    while (near.next()) |e| {
        const other = drinker(b, &e, who) orelse continue;
        if (yields(b, other, who)) continue;
        const f = place(b, other);
        all.buf[all.n] = .{ .x = f.x, .z = f.z, .reach = room + flank(b, other), .cost = 0 };
        all.n += 1;
        if (all.n == all.buf.len) break;
    }
    return all;
}

/// The bank an animal makes for, or -1. With `wait` it is close to the one it
/// wants and stands until there is room.
pub const Choice = struct { bank: i64, wait: bool = false };

/// What an animal does about a taken bank.
pub const Manners = enum {
    /// It drinks only where there is room within reach.
    pass,
    /// It also goes somewhat farther for a free bank.
    seek,
    /// It makes for its turn there if a free bank is much farther.
    wait,
};

/// Chooses a bank by `ask` among those that `drinkers` leave free.
pub fn choose(k: *an.Animals, ask_for: an.Animals.BankAsk, drinkers: *const Drinkers, how: Manners) Choice {
    var ask = ask_for;
    ask.held = drinkers.slice();
    var open = k.bank(ask);
    if (how == .pass or drinkers.n == 0) return .{ .bank = open };
    ask.held = &.{};
    const best = k.bank(ask);
    if (best < 0 or best == open) return .{ .bank = open };
    if (open < 0) {
        // A free bank somewhat farther than it would go for a drink is still
        // better than a wait.
        ask.held = drinkers.slice();
        ask.reach += wait_m;
        open = k.bank(ask);
    }
    if (how == .seek or open >= 0 and far(&ask, open) < far(&ask, best) + wait_m) return .{ .bank = open };
    return .{ .bank = best, .wait = far(&ask, best) <= near_m };
}

/// A dinosaur waits only if it has nothing on that this would hold up.
pub fn manners(r: *const ai.Routine) Manners {
    return switch (ai.state(r.d)) {
        .idle, .wander, .patrol, .watch, .investigate, .follow, .to_water => .wait,
        else => .seek,
    };
}

fn far(ask: *const an.Animals.BankAsk, bank: i64) f64 {
    const g = an.Ground.now();
    const at = g.m.cellCenter(@rem(bank, g.n()), @divTrunc(bank, g.n()));
    return an.hyp(at.x - ask.x, at.z - ask.z);
}

pub fn stand(r: *ai.Routine, x: f64, z: f64) void {
    @import("herd.zig").watchFor(r, x, z, r.rng.range(4, 8));
}

/// The same for a goat or pig.
pub fn standBy(b: *Batch, i: usize, x: f64, z: f64) void {
    const a = b.kernel.stockRow(i);
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(a.number), park.world.get().tick, 0x7761697473);
    b.kernel.giveUp(i, a);
    a.state = an.ST.ST_WATCH;
    a.put(an.SF.SF_HEAD_DOWN, false);
    a.threat_x = x;
    a.threat_z = z;
    a.put(an.SF.SF_THREAT, true);
    b.stock.social[i].rest = rng.range(4, 8);
}

/// Who drinks where an animal wants to stand.
const Crowd = struct {
    /// One that does not give way.
    firm: ?Place = null,
    weaker: [8]Patient = undefined,
    n: usize = 0,

    fn of(b: *const Batch, who: Patient) Crowd {
        var all: Crowd = .{};
        const at = place(b, who);
        const room = flank(b, who) + gap;
        var near = b.kernel.index.near(at.x, at.z, widest);
        while (near.next()) |e| {
            const other = drinker(b, &e, who) orelse continue;
            const f = place(b, other);
            if (an.hyp(f.x - at.x, f.z - at.z) >= room + flank(b, other)) continue;
            if (!yields(b, other, who)) {
                if (all.firm == null) all.firm = f;
            } else if (all.n < all.weaker.len) {
                all.weaker[all.n] = other;
                all.n += 1;
            }
        }
        return all;
    }

    fn sendOff(self: *const Crowd, turn: *ai.Turn, from: Place) !void {
        const b = turn.batch;
        for (self.weaker[0..self.n]) |other| switch (other) {
            .dinosaur => |j| {
                ai.pause(&b.plans[j], b.kernel.dinoRow(j), .watch, 5);
                var r = ai.Routine.init(turn, j, b.kernel.dino_region.items[j], park.world.get().tick);
                try @import("rivalry.zig").withdraw(&r, from.x, from.z);
            },
            .stock => |j| {
                const a = b.kernel.stockRow(j);
                standBy(b, j, from.x, from.z);
                var herd: Herd = .{ .batch = b, .searches = turn.searches };
                _ = try @import("../wildlife/stock_day.zig").giveWay(&herd, j, a, from.x, from.z);
                turn.searches = herd.searches;
            },
        };
    }
};

/// It has come to the edge to drink. Sends off whoever yields to it. False
/// if it has to wait for others first.
pub fn arrive(r: *ai.Routine) !bool {
    const b = r.turn.batch;
    if (!b.kernel.env.reserve) return true;
    const who: Patient = .{ .dinosaur = r.id };
    const crowd = Crowd.of(b, who);
    if (crowd.firm) |f| if (care(b, who) > 0) {
        stand(r, f.x, f.z);
        return false;
    };
    try crowd.sendOff(r.turn, place(b, who));
    return true;
}

/// Whether a goat or pig by the water has room to drink. If not it waits at
/// its next look for water, or drinks farther along (`stock_day.water`).
pub fn arriveStock(herd: *Herd, i: usize) !bool {
    const b = herd.batch;
    if (!b.kernel.env.reserve) return true;
    const who: Patient = .{ .stock = i };
    const crowd = Crowd.of(b, who);
    if (crowd.firm != null and care(b, who) > 0) return false;
    var turn: ai.Turn = .{ .batch = b, .searches = herd.searches };
    try crowd.sendOff(&turn, place(b, who));
    herd.searches = turn.searches;
    return true;
}
