//! Short-lived tracks are sampled in game time after movement, just as in
//! scripts/world/tracks.gd. No RNG, persistent data or HUD frame dependency.
const std = @import("std");
const park = @import("park");
const hz = @import("../../integration/clock.zig").HZ;
const Sim = @import("../simulation/simulation.zig").Simulation;
const Batch = @import("dinos.zig").DinoBatch;
const alloc = park.storage.host.allocator;

const sample_ticks = (3 * hz + 9) / 10;
pub const lifetime = 360 * hz;
pub const limit = 900;
pub const shown = 60;
const nearby = 75;

pub const Shape = enum { toes, round, blood };
pub const Mark = struct {
    tick: u64,
    number: u32,
    x: f32,
    z: f32,
    yaw: f32,
    size: f32,
    species: u16,
    shape: Shape,

    pub fn strength(m: *const Mark, now: u64) f32 {
        const age: f32 = @floatFromInt(now -| m.tick);
        const fresh = 1 - @min(1, age / lifetime);
        return if (m.shape == .blood) 0.35 + 0.55 * fresh else 0.3 + 0.5 * fresh;
    }
    fn ageName(m: *const Mark, now: u64) []const u8 {
        const age = now -| m.tick;
        return if (age < 45 * hz) "fresh" else if (age < 180 * hz) "recent" else "old";
    }
};

const Foot = struct {
    number: u32 = 0,
    x: f32 = 0,
    z: f32 = 0,
    right: bool = true,
    wounded: u64 = 0,
    wound_x: f32 = 0,
    wound_z: f32 = 0,
    first_drop: bool = false,
};

pub const State = struct {
    feet: std.ArrayList(Foot) = .empty,
    marks: [limit]Mark = undefined,
    first: usize = 0,
    len: usize = 0,
    sampling: bool = false,

    pub fn deinit(st: *State) void {
        st.feet.deinit(alloc);
        alloc.destroy(st);
    }
    pub fn at(st: *const State, i: usize) *const Mark {
        return &st.marks[(st.first + i) % limit];
    }
    fn pop(st: *State) void {
        st.first = (st.first + 1) % limit;
        st.len -= 1;
    }
    fn add(st: *State, m: Mark) void {
        const map = &park.world.get().map;
        const c = map.cellOf(m.x, m.z);
        if (!map.inBounds(c.x, c.z) or map.groundY(m.x, m.z) <= map.waterY(m.x, m.z) + 0.02) return;
        if (st.len == limit) st.pop();
        st.marks[(st.first + st.len) % limit] = m;
        st.len += 1;
    }
    fn nextDrop(st: *const State, m: *const Mark, i: usize) ?[]const u8 {
        for (i + 1..st.len) |j| {
            const other = st.at(j);
            if (other.shape == .blood and other.number == m.number) return compass(std.math.atan2(other.x - m.x, other.z - m.z));
        }
        return null;
    }
    fn read(st: *const State, x: f64, z: f64, now: u64, species: []const @import("../../integration/catalog.zig").Species, buf: []u8) ?[]const u8 {
        var best: f64 = 1.8 * 1.8;
        var choice: ?usize = null;
        for (0..st.len) |i| {
            const m = st.at(i);
            const dx = x - m.x;
            const dz = z - m.z;
            const weight: f64 = if (m.shape == .blood) 0.4 else 1;
            const r = (dx * dx + dz * dz) * weight;
            if (r >= best) continue;
            best = r;
            choice = i;
        }
        const i = choice orelse return null;
        const m = st.at(i);
        const age = m.ageName(now);
        if (m.shape == .blood) {
            if (st.nextDrop(m, i)) |dir| return std.fmt.bufPrint(buf, "Blood, {s}. The trail leads {s}.", .{ age, dir }) catch null;
            return std.fmt.bufPrint(buf, "Blood, {s}.", .{age}) catch null;
        }
        if (m.species >= species.len) return null;
        return std.fmt.bufPrint(buf, "{s} tracks, {s}, heading {s}", .{ species[m.species].name, age, compass(m.yaw) }) catch null;
    }
};

fn compass(yaw: f32) []const u8 {
    const directions = [_][]const u8{ "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" };
    const n: u32 = @intFromFloat(@round(@mod(-yaw, std.math.tau) * (8.0 / std.math.tau)));
    return directions[n % 8];
}

pub fn read(s: *const Sim, buf: []u8) ?[]const u8 {
    if (!s.owner.exposed() or s.population == null or s.catalog == null) return null;
    const st = s.population.?.herd.ecology.tracks orelse return null;
    return st.read(s.owner.x, s.owner.z, s.time.tick, s.catalog.?.data().species, buf);
}

/// Natural combat can leave a trail in a reserve. This records only the
/// visual effect. Health, reactions and deaths belong to dino_damage.
pub fn wound(b: *Batch, i: usize) void {
    if (!b.kernel.env.reserve) return;
    const st = b.ecology.tracks orelse return;
    if (!st.sampling or i >= st.feet.items.len) return;
    const foot = &st.feet.items[i];
    const d = b.kernel.dinoRow(i);
    if (foot.number == 0 or @as(f64, @floatFromInt(foot.number)) != d.number) return;
    const now = park.world.get().tick;
    if (foot.wounded <= now) foot.first_drop = true;
    foot.wounded = now + 90 * hz;
}

pub fn advance(s: *Sim) !void {
    if (s.time.tick % sample_ticks != 0) return;
    const b = &s.population.?.herd;
    const p = &s.owner;
    const now = s.time.tick;
    if (b.ecology.tracks == null) {
        if (!p.exposed()) return;
        const st = try alloc.create(State);
        st.* = .{};
        b.ecology.tracks = st;
    }
    const st = b.ecology.tracks.?;
    while (st.len > 0 and now -| st.at(0).tick > lifetime) st.pop();
    if (!p.exposed()) {
        if (st.sampling) st.feet.clearRetainingCapacity();
        st.sampling = false;
        return;
    }
    st.sampling = true;
    const old = st.feet.items.len;
    try st.feet.resize(alloc, b.kernel.d_live.len);
    if (st.feet.items.len > old) @memset(st.feet.items[old..], .{});
    const sp = park.spatial;
    for (b.kernel.d_live, st.feet.items, 0..) |live, *foot, i| {
        if (live == 0) {
            foot.* = .{};
            continue;
        }
        const d = b.kernel.dinoRow(i);
        const w = &b.plans[i].wild;
        const dx = d.x - p.x;
        const dz = d.z - p.z;
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or w.airborne or dx * dx + dz * dz > nearby * nearby) {
            foot.* = .{};
            continue;
        }
        const number: u32 = @intFromFloat(d.number);
        const x: f32 = @floatCast(d.x);
        const z: f32 = @floatCast(d.z);
        if (foot.number != number) {
            foot.* = .{ .number = number, .x = x, .z = z };
            continue;
        }
        const yaw: f32 = @floatCast(d.heading);
        if (foot.wounded > now and (foot.first_drop or park.animals.hyp(x - foot.wound_x, z - foot.wound_z) >= 1.6)) {
            st.add(.{ .tick = now, .number = number, .species = w.species, .x = x, .z = z, .yaw = yaw, .size = 0.5, .shape = .blood });
            foot.wound_x = x;
            foot.wound_z = z;
            foot.first_drop = false;
        }
        if (park.animals.hyp(x - foot.x, z - foot.z) < @max(0.9, d.girth * 1.3)) continue;
        const size: f32 = @floatCast(std.math.clamp(d.girth * 0.4, 0.22, 1.5));
        const side = (if (foot.right) @as(f32, 0.7) else -0.7) * size;
        const round = !d.has(sp.CARNIVORE) and @import("dino_damage.zig").bodyMass(b, i) > 3000;
        st.add(.{
            .tick = now,
            .number = number,
            .species = w.species,
            .x = x + @cos(yaw) * side,
            .z = z - @sin(yaw) * side,
            .yaw = yaw,
            .size = size,
            .shape = if (round) .round else .toes,
        });
        foot.x = x;
        foot.z = z;
        foot.right = !foot.right;
    }
}
