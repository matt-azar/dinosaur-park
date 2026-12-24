//! What a herd or pack remembers of places: where a hunter or the player's
//! weapons struck, where it drank in peace and where it killed. Dinosaurs,
//! goats and pigs, in parks
//! and reserves (Matt, 2026-12-23). In a dry season it also knows the ground
//! it left and where it is walking to (`trek.zig`), and always the water it
//! has found and the ground it has been over (`explore.zig`).
//!
//! A band shares one memory, so the young know what their herd knows. Bands
//! that part each keep it, and one that joins another brings its own. An
//! animal that walks off alone still belongs to its band. In a park, where
//! dinosaurs have no bands, a species shares one: what lies in another
//! exhibit is out of its reach anyway.
//!
//! A memory fades by half in a set time and is gone below `faint`. The list
//! is sorted by species and band, and saved (`dinos.zig`). What an animal
//! makes of it, weighed against its needs, is in `risk.zig`.
const std = @import("std");
const park = @import("park");
const eco = @import("ecology.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const alloc = park.storage.host.allocator;
const hz = @import("../../integration/clock.zig").HZ;

pub const Kind = enum(u8) {
    attack,
    water,
    prey,
    /// The ground a herd left when it dried out or was grazed bare.
    home,
    /// Where the band is walking to. `tick` is when it set out on this leg.
    bound,
    /// A bank of water it has seen or smelled (`explore.zig`).
    sighted,
    /// Ground it has been over, with water or without.
    scouted,
};
const kinds = std.enums.values(Kind).len;

pub const Place = struct {
    species: u16,
    band: u32,
    kind: Kind,
    x: f64,
    z: f64,
    /// 0 to 1, at `tick`.
    strength: f64,
    tick: u64,

    /// How strong the memory is now.
    pub fn now(p: *const Place, tick: u64) f64 {
        const age = @as(f64, @floatFromInt(tick -| p.tick)) / hz;
        return p.strength * std.math.pow(f64, 0.5, age / half_s(p.kind));
    }

    /// Whether it can drink there.
    pub fn wet(p: *const Place) bool {
        return p.kind == .water or p.kind == .sighted;
    }

    fn valid(p: *const Place, limit: f64) bool {
        return (p.band != 0 or p.species < goat) and p.species <= pig and p.strength > 0 and p.strength <= 1 and
            p.x >= 0 and p.x < limit and p.z >= 0 and p.z < limit and p.tick <= std.math.maxInt(i64);
    }
};

/// Whose memory it is.
pub const Who = struct {
    species: u16,
    band: u32,

    fn order(w: Who, p: *const Place) std.math.Order {
        const by = std.math.order(w.species, p.species);
        return if (by == .eq) std.math.order(w.band, p.band) else by;
    }

    fn after(w: Who, p: Place) std.math.Order {
        return w.order(&p);
    }
};

/// Goats and pigs, beside the dinosaurs' places in the catalog.
pub const goat = @import("../survival/reserve_records.zig").goat;
pub const pig = @import("../survival/reserve_records.zig").pig;

/// Seconds in which a memory fades by half. A reserve's day and night is
/// 720 s. A kill is remembered for about three days, a scare for one.
fn half_s(kind: Kind) f64 {
    return switch (kind) {
        .attack, .bound => 720,
        .prey => 1440,
        .water => 2880,
        // It outlasts a dry season of 12 days.
        .home, .sighted => 8640,
        .scouted => 1440,
    };
}
/// Below this it is forgotten.
pub const faint = 0.1;
/// Two events this near each other happened at one place, in meters.
const same_m = 25.0;
/// The bites of one attack, or the drinks of one herd, count once.
const event_s = 30;
/// How many places of each kind a band keeps, the strongest.
fn most(kind: Kind) usize {
    return switch (kind) {
        .attack => 8,
        .water, .prey => 4,
        .home, .bound => 1,
        .sighted => 10,
        .scouted => 16,
    };
}
/// The most places a band knows it can drink at.
pub const waters = most(.water) + most(.sighted);
pub const grounds = most(.scouted);

const most_all = total: {
    var n: usize = 0;
    for (std.enums.values(Kind)) |kind| n += most(kind);
    break :total n;
};

/// How far off a bandmate notices one of them being killed, in meters.
const witness_m = 60.0;

/// How near a bullet passes to be noticed, in meters.
const crack_m = 8.0;

pub const bitten = 0.4;
pub const killed = 0.8;
/// It ran from a hunter that never touched it.
pub const chased = 0.2;
pub const drank = 0.5;
pub const caught = 0.6;

pub fn dinosaur(b: *const Batch, i: usize) ?Who {
    return hunter(b, &b.plans[i]);
}

pub fn hunter(b: *const Batch, plan: *const @import("dinos.zig").Plan) ?Who {
    const w = &plan.wild;
    if (!b.kernel.env.reserve) return .{ .species = w.species, .band = 0 };
    return if (w.band == 0) null else .{ .species = w.species, .band = w.band };
}

pub fn livestock(a: *const an.Stock) ?Who {
    if (!(a.band >= 1)) return null;
    return .{ .species = if (a.kind == sp.GOAT) goat else pig, .band = @intFromFloat(a.band) };
}

/// All that a band remembers.
pub fn of(b: *const Batch, who: ?Who) []Place {
    const w = who orelse return &.{};
    const all = b.ecology.places.items;
    const from, const to = std.sort.equalRange(Place, all, w, Who.after);
    return all[from..to];
}

pub fn note(b: *Batch, whose: ?Who, kind: Kind, x: f64, z: f64, weight: f64) void {
    _ = visit(b, whose, kind, x, z, weight);
}

/// The one place of its kind that a band keeps, if it is not forgotten.
pub fn single(b: *const Batch, whose: ?Who, kind: Kind) ?*Place {
    std.debug.assert(most(kind) == 1);
    for (of(b, whose)) |*p| if (p.kind == kind) return p;
    return null;
}

pub fn set(b: *Batch, who: Who, kind: Kind, x: f64, z: f64) void {
    forget(b, who, kind);
    _ = keep(b, .{ .species = who.species, .band = who.band, .kind = kind, .x = x, .z = z, .strength = 1, .tick = park.world.get().tick });
}

pub fn forget(b: *Batch, who: Who, kind: Kind) void {
    drop(b, single(b, who, kind) orelse return);
}

/// Adds an event to a band's memory. Returns false if it is part of one it
/// has just noted there.
fn visit(b: *Batch, whose: ?Who, kind: Kind, x: f64, z: f64, weight: f64) bool {
    const who = whose orelse return false;
    return keep(b, .{ .species = who.species, .band = who.band, .kind = kind, .x = x, .z = z, .strength = weight, .tick = park.world.get().tick });
}

fn keep(b: *Batch, new: Place) bool {
    const who = Who{ .species = new.species, .band = new.band };
    const tick = park.world.get().tick;
    var near: ?*Place = null;
    var gap: f64 = same_m;
    for (of(b, who)) |*p| {
        if (p.kind != new.kind) continue;
        const d = an.hyp(p.x - new.x, p.z - new.z);
        if (d >= gap) continue;
        gap = d;
        near = p;
    }
    const strength = new.now(tick);
    if (near) |p| {
        const was = p.now(tick);
        const fresh = tick -| p.tick >= event_s * hz;
        // It moves toward the latest event, where the danger or the good
        // water was last.
        if (fresh or strength > was) {
            p.x = std.math.lerp(p.x, new.x, 0.5);
            p.z = std.math.lerp(p.z, new.z, 0.5);
            p.strength = if (fresh) was + (1 - was) * strength else strength;
            p.tick = tick;
        }
        return fresh;
    }
    var place = new;
    place.strength = strength;
    place.tick = tick;
    add(b, place);
    return true;
}

/// Adds a place, over the weakest of its kind if the band has no room.
fn add(b: *Batch, place: Place) void {
    const who = Who{ .species = place.species, .band = place.band };
    const tick = park.world.get().tick;
    var count: usize = 0;
    var weakest: ?*Place = null;
    for (of(b, who)) |*p| {
        if (p.kind != place.kind) continue;
        count += 1;
        if (weakest == null or p.now(tick) < weakest.?.now(tick)) weakest = p;
    }
    if (count >= most(place.kind)) {
        if (weakest.?.now(tick) < place.now(tick)) weakest.?.* = place;
        return;
    }
    const all = &b.ecology.places;
    const at = std.sort.upperBound(Place, all.items, who, Who.after);
    all.insert(alloc, at, place) catch @panic("out of memory");
}

/// Notes what lies at a place now. Seen again it is only fresher, and it
/// stays where it was first noted, or a walk along a shore would drag it.
pub fn sight(b: *Batch, who: Who, kind: Kind, x: f64, z: f64, apart: f64) void {
    const tick = park.world.get().tick;
    var near: ?*Place = null;
    var gap = apart;
    for (of(b, who)) |*p| {
        const d = an.hyp(p.x - x, p.z - z);
        if (p.kind != kind or d >= gap) continue;
        gap = d;
        near = p;
    }
    if (near) |p| {
        p.strength = 1;
        p.tick = tick;
    } else add(b, .{ .species = who.species, .band = who.band, .kind = kind, .x = x, .z = z, .strength = 1, .tick = tick });
}

/// Forgets one place.
pub fn drop(b: *Batch, place: *const Place) void {
    const all = &b.ecology.places;
    for (of(b, .{ .species = place.species, .band = place.band })) |*p| {
        if (!std.meta.eql(p.*, place.*)) continue;
        _ = all.orderedRemove(@divExact(@intFromPtr(p) - @intFromPtr(all.items.ptr), @sizeOf(Place)));
        return;
    }
}

/// A drink nobody disturbed. The place is good water, and an old scare there
/// counts for less: a herd comes back in the end.
pub fn drankAt(b: *Batch, who: ?Who, x: f64, z: f64) void {
    if (!visit(b, who, .water, x, z, drank)) return;
    const tick = park.world.get().tick;
    for (of(b, who)) |*p| {
        if (p.kind != .attack or an.hyp(p.x - x, p.z - z) >= same_m or tick -| p.tick < event_s * hz) continue;
        // The time stays, or a bite right after the drink would pass for
        // part of the old attack.
        p.strength *= 0.7;
    }
}

/// A carnivore's bite or the player's weapon has hit dinosaur `i`. Its herd
/// learns of a death only if one of them was near enough to notice. Reads the
/// rows, because a player's blow falls between ticks, when the index can be old.
pub fn attackedDino(b: *Batch, i: usize, dead: bool) void {
    const d = b.kernel.dinoRow(i);
    const who = dinosaur(b, i);
    if (dead) {
        const seen = for (b.kernel.d_live, 0..) |live, j| {
            if (live == 0 or j == i) continue;
            const f = b.kernel.dinoRow(j);
            if (f.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
            if (std.meta.eql(dinosaur(b, j), who) and an.hyp(f.x - d.x, f.z - d.z) < witness_m) break true;
        } else false;
        if (!seen) return;
    }
    note(b, who, .attack, d.x, d.z, if (dead) killed else bitten);
}

/// The same for a goat or pig. The kernel counts its herd in sight.
pub fn attackedStock(b: *Batch, a: *const an.Stock, dead: bool) void {
    if (dead and a.herd <= 1) return;
    note(b, livestock(a), .attack, a.x, a.z, if (dead) killed else bitten);
}

/// A bullet that flew from `from` to `to` cracked past these animals. They
/// remember the place as they do one where a hunter only chased them.
pub fn shotAt(b: *Batch, from: [3]f64, to: [3]f64) void {
    const k = b.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or !grazed(from, to, d.x, d.y, d.z)) continue;
        note(b, dinosaur(b, i), .attack, d.x, d.z, chased);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(an.SF.SF_DEAD | an.SF.SF_GONE) or !grazed(from, to, a.x, a.y, a.z)) continue;
        note(b, livestock(a), .attack, a.x, a.z, chased);
    }
}

/// Whether a line passed within `crack_m` of a point.
fn grazed(from: [3]f64, to: [3]f64, x: f64, y: f64, z: f64) bool {
    const V = @Vector(3, f64);
    const a: V = from;
    const way = @as(V, to) - a;
    const off = V{ x, y, z } - a;
    const length = @reduce(.Add, way * way);
    const part = if (length > 0) std.math.clamp(@reduce(.Add, off * way) / length, 0, 1) else 0;
    const gap = off - way * @as(V, @splat(part));
    return @reduce(.Add, gap * gap) < crack_m * crack_m;
}

/// Whether a band had members before the one that has just come over.
fn settled(b: *const Batch, who: Who) bool {
    var count: usize = 0;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.kernel.dinoRow(i).has(sp.DEAD)) continue;
        const w = dinosaur(b, i) orelse continue;
        count += @intFromBool(w.species == who.species and w.band == who.band);
    }
    for (b.kernel.s_live, 0..) |live, i| {
        if (live == 0 or b.kernel.stockRow(i).has(an.SF.SF_DEAD)) continue;
        const w = livestock(b.kernel.stockRow(i)) orelse continue;
        count += @intFromBool(w.species == who.species and w.band == who.band);
    }
    return count > 1;
}

/// Members of `from` now belong to `to`, and bring what they know.
pub fn share(b: *Batch, from: ?Who, to: ?Who) void {
    const old = from orelse return;
    const new = to orelse return;
    if (std.meta.eql(old, new)) return;
    // `keep` can move the list, so copy the few there are.
    var known: [most_all]Place = undefined;
    const source = of(b, old);
    const count = source.len;
    @memcpy(known[0..count], source);
    for (known[0..count]) |p| {
        // Its new band is not on the way there, and has a home of its own
        // unless it has just parted from the old one.
        if (p.kind == .bound or (p.kind == .home and settled(b, new))) continue;
        var copy = p;
        copy.species = new.species;
        copy.band = new.band;
        // Known to both, the clearer memory stands. It is no new event, or
        // it would grow with every member that comes over.
        const both = for (of(b, new)) |*q| {
            if (q.kind == p.kind and an.hyp(q.x - p.x, q.z - p.z) < same_m) break q;
        } else null;
        const tick = park.world.get().tick;
        if (both) |q| {
            if (p.now(tick) > q.now(tick)) q.* = copy;
        } else _ = keep(b, copy);
    }
}

/// Once a minute: forgets what has faded, and bands that are gone.
pub fn tidy(b: *Batch) !void {
    const tick = park.world.get().tick;
    const all = &b.ecology.places;
    if (all.items.len == 0 or tick % (60 * hz) != 0) return;
    const alive = try alloc.alloc(bool, all.items.len);
    defer alloc.free(alive);
    @memset(alive, false);
    const k = b.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live != 0 and !k.dinoRow(i).has(sp.DEAD)) mark(all.items, alive, dinosaur(b, i));
    }
    for (k.s_live, 0..) |live, i| {
        if (live != 0 and !k.stockRow(i).has(an.SF.SF_DEAD)) mark(all.items, alive, livestock(k.stockRow(i)));
    }
    var n: usize = 0;
    for (all.items, alive) |p, lives| {
        if (!lives or p.tick > tick or p.now(tick) < faint) continue;
        all.items[n] = p;
        n += 1;
    }
    all.shrinkRetainingCapacity(n);
}

fn mark(all: []const Place, alive: []bool, who: ?Who) void {
    const from, const to = std.sort.equalRange(Place, all, who orelse return, Who.after);
    @memset(alive[from..to], true);
}

/// Bytes of one saved place.
const width = 2 + 4 + 1 + 4 * 8;

pub fn write(b: *const Batch, out: *std.Io.Writer) !void {
    const all = b.ecology.places.items;
    try out.writeInt(u32, @intCast(all.len), .little);
    for (all) |p| try eco.encode(out, p);
}

pub fn read(b: *Batch, in: *std.Io.Reader) !void {
    const count = try in.takeInt(u32, .little);
    if (count == 0 or count > in.bufferedLen() / width) return error.InvalidPlace;
    const all = &b.ecology.places;
    try all.ensureTotalCapacity(alloc, count);
    const m = &park.world.get().map;
    const limit = @as(f64, @floatFromInt(m.n)) * m.cellSize();
    var counts: [kinds]usize = @splat(0);
    for (0..count) |_| {
        var p: Place = undefined;
        try eco.decode(in, &p);
        if (!p.valid(limit)) return error.InvalidPlace;
        if (all.getLastOrNull()) |last| switch ((Who{ .species = p.species, .band = p.band }).order(&last)) {
            .lt => return error.InvalidPlace,
            .gt => counts = @splat(0),
            .eq => {},
        };
        counts[@backingInt(p.kind)] += 1;
        if (counts[@backingInt(p.kind)] > most(p.kind)) return error.InvalidPlace;
        all.appendAssumeCapacity(p);
    }
}

test {
    _ = @import("memory_test.zig");
}
