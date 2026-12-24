//! Scene-independent census and records for Nature Reserve.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const SF = an.SF;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const wildlife = @import("../wildlife/wildlife.zig");
const ceiling = @import("content").rules.ceiling;
const Text = []const u8;
const Writer = std.Io.Writer;

const records = @import("reserve_records.zig");
pub const goat = records.goat;
pub const pig = records.pig;
pub const kinds = records.kinds;
pub const Flow = records.Flow;
pub const Row = records.Row;
pub const Cause = records.Cause;
pub fn dayTicks(s: *const Simulation) u64 {
    return @import("../economy/economy.zig").dayTicks(s.catalog.?.data()) + 240 * @import("../../integration/clock.zig").HZ;
}
pub fn day(s: *const Simulation) u64 {
    return 1 + s.time.tick / dayTicks(s);
}
/// Seconds of a day and its night, given the daylight.
pub fn cycle_s(sunlight: f64) f64 {
    return sunlight + 240;
}
pub fn daytimeTick(tick: u64, sunlight: u64) u64 {
    const cycle = sunlight + 240 * @import("../../integration/clock.zig").HZ;
    return (tick / cycle) * sunlight + @min(tick % cycle, sunlight - 1);
}
pub fn clockMinutes(s: *const Simulation) u16 {
    const daylight = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    const dark = 240 * @import("../../integration/clock.zig").HZ;
    const t = s.time.tick % (daylight + dark);
    const minutes = if (t < daylight) 360 + t * 960 / daylight else (1320 + (t - daylight) * 480 / dark) % 1440;
    return @intCast(minutes);
}
pub fn season(s: *const Simulation) @import("../../world/weather.zig").State {
    return @import("../../world/weather.zig").reserveAt(s, s.time.tick);
}
pub fn advance(s: *Simulation) !void {
    const cycle = dayTicks(s);
    if (s.time.tick == 0 or s.time.tick % cycle != 0) return;
    const ledger = &s.population.?.herd.ecology.records;
    const completed = s.time.tick / cycle;
    if (ledger.history.items.len != 0 and ledger.history.items[ledger.history.items.len - 1].day == completed) return;
    const c = census(s);
    try ledger.finish(completed, &c);
}

pub const Species = struct {
    males: u16 = 0,
    females: u16 = 0,
    eggs: u16 = 0,
    herds: u16 = 0,
    pub fn living(self: Species) u16 {
        return self.males + self.females;
    }
};

pub const Census = struct {
    animals: [kinds]Species = @splat(.{}),
    herbivores: u16 = 0,
    carnivores: u16 = 0,
    livestock: u16 = 0,
    eggs: u16 = 0,
    fresh: bool = false,

    pub fn used(c: *const Census) usize {
        return @as(usize, c.herbivores) + c.carnivores + c.livestock + c.eggs;
    }
    pub fn room(c: *const Census) usize {
        return ceiling -| c.used();
    }
};

// A reserve has at most 1,500 residents. Avoid per-frame heap allocation
// for transient herd keys. Stock bands are local to their land region.
const Seen = struct {
    const count = 4096;
    const Key = struct { species: u16, region: i32, band: i32 };
    keys: [count]?Key = @splat(null),
    fn mark(self: *Seen, kind: usize, region: i32, band: i32) bool {
        const entry = Key{ .species = @intCast(kind), .region = region, .band = band };
        const mix: u32 = @as(u32, @bitCast(band)) *% 2654435761 +% @as(u32, @bitCast(region)) *% 2246822519 +% @as(u32, entry.species) *% 63;
        var i: usize = mix % count;
        for (0..count) |_| {
            if (self.keys[i]) |other| {
                if (std.meta.eql(entry, other)) return false;
            } else {
                self.keys[i] = entry;
                return true;
            }
            i = (i + 1) % count;
        }
        return false;
    }
};

pub fn census(s: *const Simulation) Census {
    var c: Census = .{};
    if (s.population == null) return c;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    m.settle();
    for (0..m.regionCount()) |r| {
        const info = m.regionInfo(@intCast(r)) orelse continue;
        if (info.fresh.len > 0) {
            c.fresh = true;
            break;
        }
    }
    var seen: Seen = .{};
    const k = b.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.GONE)) continue;
        const w = &b.plans[i].wild;
        const row = &c.animals[w.species];
        if (d.has(sp.MALE)) row.males += 1 else row.females += 1;
        if (d.has(sp.CARNIVORE)) c.carnivores += 1 else c.herbivores += 1;
        if (w.band != 0 and seen.mark(w.species, -1, @bitCast(w.band))) row.herds += 1;
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        const kind: usize = if (a.kind == sp.GOAT) goat else pig;
        const row = &c.animals[kind];
        if (a.has(SF.SF_MALE)) row.males += 1 else row.females += 1;
        c.livestock += 1;
        if (seen.mark(kind, @intFromFloat(a.region), @intFromFloat(std.math.clamp(a.band, -1, std.math.maxInt(i32))))) row.herds += 1;
    }
    for (b.ecology.nests.items) |nest| {
        c.animals[nest.species].eggs += nest.count;
        c.eggs += nest.count;
    }
    return c;
}

pub fn name(s: *const Simulation, i: usize) Text {
    return switch (i) {
        goat => "Goats",
        pig => "Feral hogs",
        else => s.catalog.?.data().species[i].name,
    };
}
pub fn key(s: *const Simulation, i: usize) Text {
    return switch (i) {
        goat => "goat",
        pig => "pig",
        else => s.catalog.?.data().species[i].id,
    };
}
pub fn index(species: usize, i: usize) usize {
    return if (i < species) i else goat + (i - species);
}

pub fn inspect(s: *const Simulation, out: *Writer) !void {
    if (!s.isReserve() or s.catalog == null or s.population == null) return error.ReserveRequired;
    const c = census(s);
    const defs = s.catalog.?.data().species;
    try out.print("reserve herbivores {d} carnivores {d} livestock {d} eggs {d} room {d} fresh {} dark {}\n", .{ c.herbivores, c.carnivores, c.livestock, c.eggs, c.room(), c.fresh, wildlife.dark(s) });
    for (0..defs.len + 2) |n| {
        const i = index(defs.len, n);
        const a = c.animals[i];
        try out.print("species {s} males {d} females {d} eggs {d} herds {d}\n", .{ key(s, i), a.males, a.females, a.eggs, a.herds });
    }
    try journal(s, out);
}

pub const Honor = enum { oldest, heaviest, hunter, family };
pub const Notable = struct {
    honor: Honor,
    slot: usize,
    number: u32,
    value: f64,
};
pub const Notables = [4]?Notable;

// The registry can reuse a dead parent's slot. Ascend the six generations
// by permanent numbers and count each living descendant once per relative.
const Families = struct {
    const Person = struct { slot: usize, number: u32, count: u16 = 0, visited: u32 = 0 };
    keys: [4096]Person = undefined,
    occupied: [4096]bool = @splat(false),
    fn get(self: *Families, number: u32, slot: ?usize) ?*Person {
        if (number == 0) return null;
        var i: usize = (number *% 2654435761) % self.keys.len;
        for (0..self.keys.len) |_| {
            if (!self.occupied[i]) {
                const row = slot orelse return null;
                self.occupied[i] = true;
                self.keys[i] = .{ .slot = row, .number = number };
                return &self.keys[i];
            }
            if (self.keys[i].number == number) return &self.keys[i];
            i = (i + 1) % self.keys.len;
        }
        return null;
    }
};
pub fn notables(s: *const Simulation) Notables {
    var result: Notables = @splat(null);
    const b = &s.population.?.herd;
    const k = b.kernel;
    var families: Families = .{};
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.GONE)) continue;
        const number: u32 = @intFromFloat(d.number);
        _ = families.get(number, i);
        const w = &b.plans[i].wild;
        const values = [_]f64{ d.age, @import("../dinosaurs/dino_damage.zig").bodyMass(b, i), @floatFromInt(w.kills) };
        for (values, 0..) |value, j| {
            if ((j == 2 and (value == 0 or !d.has(sp.CARNIVORE))) or (result[j] != null and result[j].?.value >= value)) continue;
            result[j] = .{ .honor = @fromBackingInt(@intCast(j)), .slot = i, .number = number, .value = value };
        }
    }
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (d.has(sp.DEAD | sp.GONE)) continue;
        const child: u32 = @intFromFloat(d.number);
        const w = &b.plans[i].wild;
        if (w.mother == 0 and w.sire == 0) continue;
        var line: [126]u32 = undefined;
        line[0] = w.mother;
        line[1] = w.sire;
        var at: usize = 0;
        var len: usize = 2;
        for (0..6) |depth| {
            const end = len;
            while (at < end) : (at += 1) {
                const person = families.get(line[at], null) orelse continue;
                if (person.visited == child or person.number == child) continue;
                person.visited = child;
                person.count += 1;
                const value: f64 = @floatFromInt(person.count);
                if (result[3] == null or result[3].?.value < value) result[3] = .{ .honor = .family, .slot = person.slot, .number = person.number, .value = value };
                if (depth < 5) {
                    const parent = &b.plans[person.slot].wild;
                    line[len] = parent.mother;
                    line[len + 1] = parent.sire;
                    len += 2;
                }
            }
        }
    }
    return result;
}

fn printFlow(s: *const Simulation, out: *Writer, flow: *const Flow) !void {
    try out.print(" born {d} died {d} trees_lost {d}", .{ flow.born, flow.died(), flow.trees });
    for (std.enums.values(Cause), flow.causes) |cause, count| {
        if (count != 0) try out.print(" {s} {d}", .{ @tagName(cause), count });
    }
    const defs = s.catalog.?.data().species;
    for (0..defs.len + 2) |n| {
        const i = index(defs.len, n);
        if (flow.kills[i] != 0) try out.print(" killed_by_{s} {d}", .{ key(s, i), flow.kills[i] });
        if (flow.lost[i] != 0) try out.print(" lost_{s} {d}", .{ key(s, i), flow.lost[i] });
    }
    try out.writeByte('\n');
}

fn journal(s: *const Simulation, out: *Writer) !void {
    const b = &s.population.?.herd;
    const ledger = &b.ecology.records;
    const defs = s.catalog.?.data().species;
    const f = season(s);
    try out.print("season {s} growth {d:.3} fish_caught_kg {d:.3} lakes_below_full_m {d:.2}\n", .{ f.season(), f.rate, b.ecology.caught, park.world.get().map.lake_drop });
    const lakes = @import("../../world/lakes.zig").tally(&park.world.get().map);
    try out.print("lakes {d} foul {d} foulest {d:.2} drunk_down_m {d:.3}\n", .{ lakes.lakes, lakes.foul, lakes.foulest, lakes.drunk });
    try out.print("today day {d}", .{day(s)});
    try printFlow(s, out, &ledger.today);
    for (ledger.history.items) |*row| {
        try out.print("history day {d} herbivores {d} carnivores {d} livestock {d} eggs {d}", .{ row.day, row.herbivores, row.carnivores, row.livestock(), row.eggs });
        for (0..defs.len + 2) |n| {
            const i = index(defs.len, n);
            try out.print(" {s} {d}", .{ key(s, i), row.animals[i] });
        }
        try printFlow(s, out, &row.flow);
    }
    try out.writeAll("food_web");
    const web = ledger.week();
    try printFlow(s, out, &web);
    for (notables(s)) |note| if (note) |honor| {
        const w = &b.plans[honor.slot].wild;
        try out.print("notable {s} {s} #{d} value {d:.2} name {s}\n", .{ @tagName(honor.honor), key(s, w.species), honor.number, honor.value, w.label() });
    };
}
