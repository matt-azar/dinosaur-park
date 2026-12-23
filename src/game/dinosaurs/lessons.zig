//! What each hunter has learned about its prey (Matt, 2026-12-23: "Do all
//! 6"). A blow teaches it to leave that kind alone for a while, and so does
//! seeing a packmate take one or running after prey in vain. A kill gives it
//! heart again. The young start with half of what their mother knows.
//!
//! A lesson is worth 0 to 1, fades by half in two reserve days and is gone
//! below `faint`. Hunger wins in the end: a starving hunter heeds none of it
//! (`care`). The list is sorted by hunter and prey, and saved (`dinos.zig`).
//! Places are remembered by the band, in `memory.zig`.
const std = @import("std");
const park = @import("park");
const eco = @import("ecology.zig");
const Batch = @import("dinos.zig").DinoBatch;
const records = @import("../survival/reserve_records.zig");
const an = park.animals;
const sp = park.spatial;
const alloc = park.storage.host.allocator;
const hz = @import("../../integration/clock.zig").HZ;

pub const Lesson = struct {
    /// The hunter's permanent number.
    hunter: u32,
    /// A dinosaur's place in the catalog, or `goat` and `pig`.
    prey: u16,
    /// How wary it was at `tick`.
    wary: f64,
    tick: u64,

    pub fn now(l: *const Lesson, tick: u64) f64 {
        const age = @as(f64, @floatFromInt(tick -| l.tick)) / hz;
        return l.wary * std.math.pow(f64, 0.5, age / half_s);
    }

    fn order(l: Lesson, o: Lesson) std.math.Order {
        const by = std.math.order(l.hunter, o.hunter);
        return if (by == .eq) std.math.order(l.prey, o.prey) else by;
    }

    fn valid(l: *const Lesson) bool {
        return l.hunter != 0 and l.prey <= pig and l.wary > 0 and l.wary <= 1 and l.tick <= std.math.maxInt(i64);
    }
};

pub const goat = records.goat;
pub const pig = records.pig;

/// Seconds in which a lesson fades by half, two days of a reserve.
const half_s = 1440.0;
/// Below this it is forgotten.
const faint = 0.05;
/// A blow that takes this share of its health teaches it all there is.
const lasting = 0.4;
/// The share of a lesson that a packmate on the same hunt takes from it.
const seen = 0.5;
/// Prey that got away after a full chase.
const outrun = 0.12;
/// What is left of a lesson after a kill of that kind.
const heartened = 0.5;
/// Packmates notice what happens to one of them within this distance.
const witness_m = 60.0;
/// From here on it leaves a dinosaur alone.
const refusal = 0.35;
/// It heeds a lesson in full up to the first hunger, not at all from the second.
const calm = 0.6;
const starving = 0.95;

fn numberOf(d: *const an.Dino) u32 {
    return @intFromFloat(@max(0, d.number));
}

/// All that a hunter has learned.
pub fn of(b: *const Batch, hunter: u32) []Lesson {
    const all = b.ecology.lessons.items;
    const from, const to = std.sort.equalRange(Lesson, all, hunter, struct {
        fn f(n: u32, l: Lesson) std.math.Order {
            return std.math.order(n, l.hunter);
        }
    }.f);
    return all[from..to];
}

/// How wary this hunter is of a kind now, however hungry it is.
pub fn wariness(b: *const Batch, d: *const an.Dino, prey: u16) f64 {
    if (b.ecology.lessons.items.len == 0) return 0;
    for (of(b, numberOf(d))) |*l| if (l.prey == prey) return l.now(park.world.get().tick);
    return 0;
}

fn teach(b: *Batch, hunter: u32, prey: u16, weight: f64) void {
    if (hunter == 0 or weight <= 0) return;
    const tick = park.world.get().tick;
    for (of(b, hunter)) |*l| if (l.prey == prey) {
        const was = l.now(tick);
        l.wary = was + (1 - was) * @min(1, weight);
        l.tick = tick;
        return;
    };
    const new = Lesson{ .hunter = hunter, .prey = prey, .wary = @min(1, weight), .tick = tick };
    const all = &b.ecology.lessons;
    const at = std.sort.upperBound(Lesson, all.items, new, Lesson.order);
    all.insert(alloc, at, new) catch @panic("out of memory");
}

/// The hunters after the same animal as `d`, near enough to see it.
const Crew = struct {
    b: *Batch,
    d: *const an.Dino,
    near: sp.Near,

    fn of(b: *Batch, d: *const an.Dino) Crew {
        return .{ .b = b, .d = d, .near = b.kernel.index.near(d.x, d.z, witness_m) };
    }

    fn next(c: *Crew) ?*an.Dino {
        if (c.d.state != an.DS.DS_HUNT) return null;
        while (c.near.next()) |e| {
            if (e.kind() != sp.DINO or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
            const o = c.b.kernel.dinoRow(e.row());
            if (o == c.d or o.has(sp.DEAD) or o.state != an.DS.DS_HUNT or o.target != c.d.target or o.skip != c.d.skip or
                an.hyp(o.x - c.d.x, o.z - c.d.z) > witness_m) continue;
            return o;
        }
        return null;
    }
};

/// Hunter `i` has lost `share` of its health to an animal of this kind.
pub fn hurt(b: *Batch, i: usize, prey: u16, share: f64) void {
    const d = b.kernel.dinoRow(i);
    if (!d.has(sp.CARNIVORE) or !(share > 0)) return;
    const weight = @min(1, share / lasting);
    teach(b, numberOf(d), prey, weight);
    var crew = Crew.of(b, d);
    while (crew.next()) |o| teach(b, numberOf(o), prey, weight * seen);
}

/// It ran until its patience was up and caught nothing.
pub fn failed(b: *Batch, d: *const an.Dino, prey: u16) void {
    teach(b, numberOf(d), prey, outrun);
}

/// It killed one, and so did all who hunted it together.
pub fn won(b: *Batch, d: *const an.Dino, prey: u16) void {
    if (b.ecology.lessons.items.len == 0) return;
    hearten(b, d, prey);
    var crew = Crew.of(b, d);
    while (crew.next()) |o| hearten(b, o, prey);
}

fn hearten(b: *Batch, d: *const an.Dino, prey: u16) void {
    for (of(b, numberOf(d))) |*l| if (l.prey == prey) {
        l.wary *= heartened;
    };
}

/// A hatchling starts with half of what its mother knows.
pub fn inherit(b: *Batch, young: u32, mother: u32) void {
    if (young == 0 or young == mother) return;
    const tick = park.world.get().tick;
    // `teach` can move the list, so copy her few lessons.
    var known: [pig + 1]Lesson = undefined;
    const source = of(b, mother);
    const count = @min(source.len, known.len);
    @memcpy(known[0..count], source[0..count]);
    for (known[0..count]) |*l| {
        if (l.now(tick) * seen >= faint) teach(b, young, l.prey, l.now(tick) * seen);
    }
}

/// How much a lesson counts, 1 for a hunter in no hurry to 0 for one starving.
fn care(d: *const an.Dino) f64 {
    return std.math.clamp((starving - d.hunger) / (starving - calm), 0, 1);
}

/// How much this hunter minds this kind of prey now, 0 to 1. Young prey and
/// prey that is nearly dead can do it less harm.
pub fn minds(b: *const Batch, d: *const an.Dino, prey: u16, growth: f64, health: f64) f64 {
    const wary = wariness(b, d, prey);
    if (wary == 0) return 0;
    return wary * care(d) * std.math.lerp(0.5, 1, growth) * @min(1, 0.4 + health);
}

/// It leaves this dinosaur alone.
pub fn shuns(b: *const Batch, d: *const an.Dino, prey: usize) bool {
    const f = b.kernel.dinoRow(prey);
    return minds(b, d, b.plans[prey].wild.species, f.growth, f.health) >= refusal;
}

/// Once a minute: forgets what has faded, and hunters that are gone.
pub fn tidy(b: *Batch) !void {
    const tick = park.world.get().tick;
    const all = &b.ecology.lessons;
    if (all.items.len == 0 or tick % (60 * hz) != 0) return;
    const alive = try alloc.alloc(bool, all.items.len);
    defer alloc.free(alive);
    @memset(alive, false);
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.kernel.dinoRow(i).has(sp.DEAD)) continue;
        const own = of(b, numberOf(b.kernel.dinoRow(i)));
        if (own.len == 0) continue;
        const from = (@intFromPtr(own.ptr) - @intFromPtr(all.items.ptr)) / @sizeOf(Lesson);
        @memset(alive[from..][0..own.len], true);
    }
    var n: usize = 0;
    for (all.items, alive) |l, lives| {
        if (!lives or l.tick > tick or l.now(tick) < faint) continue;
        all.items[n] = l;
        n += 1;
    }
    all.shrinkRetainingCapacity(n);
}

/// Bytes of one saved lesson.
const width = 4 + 2 + 2 * 8;

pub fn write(b: *const Batch, out: *std.Io.Writer) !void {
    const all = b.ecology.lessons.items;
    try out.writeInt(u32, @intCast(all.len), .little);
    for (all) |l| try eco.encode(out, l);
}

pub fn read(b: *Batch, in: *std.Io.Reader) !void {
    const count = try in.takeInt(u32, .little);
    if (count == 0 or count > in.bufferedLen() / width) return error.InvalidLesson;
    const all = &b.ecology.lessons;
    try all.ensureTotalCapacity(alloc, count);
    for (0..count) |_| {
        var l: Lesson = undefined;
        try eco.decode(in, &l);
        if (!l.valid()) return error.InvalidLesson;
        if (all.getLastOrNull()) |last| if (last.order(l) != .lt) return error.InvalidLesson;
        all.appendAssumeCapacity(l);
    }
}

test {
    _ = @import("lessons_test.zig");
}
