//! Walking staff follow the same connected path graph as shift commuters.
//! A round can be interrupted by a new scrap or an urgent call. Only the
//! worker who reaches the job can report a result.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const entities = @import("../simulation/entities.zig");
const walk = @import("staff_walk.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Actor = records.Actor;
const Job = records.Assignment;
const Duty = records.Duty;
const Entity = entities.Entity;
const grounds = @import("staff_grounds.zig");
const security = @import("staff_security.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn inRange(a: i32, b: i32, radius: i64) bool {
    const n = park.world.get().map.n;
    const dx = @mod(a, n) - @mod(b, n);
    const dz = @divTrunc(a, n) - @divTrunc(b, n);
    return dx * dx + dz * dz <= radius * radius;
}

// Only the prefix matching this map is cleared, 2 KiB on a 128-cell
// island. Scan coworkers once per decision, never once per candidate.
const Taken = struct {
    words: [1024 * 1024 / 64]u64 = undefined,

    fn collect(self: *Taken, s: *const Simulation, task: records.Task) void {
        const m = &park.world.get().map;
        @memset(self.words[0 .. (m.flags.len + 63) / 64], 0);
        for (s.ops.actors.items) |*a| {
            const job = a.duty.job;
            if (job.task != task or job.cell < 0) continue;
            const i: usize = @intCast(job.cell);
            self.words[i / 64] |= @as(u64, 1) << @intCast(i % 64);
        }
    }
    fn has(self: *const Taken, cell: i32) bool {
        const i: usize = @intCast(cell);
        return self.words[i / 64] & (@as(u64, 1) << @intCast(i % 64)) != 0;
    }
};

fn sweep(s: *Simulation, from: i32) ?Job {
    var taken = Taken{};
    taken.collect(s, .sweep);
    var best: ?Job = null;
    var score = -std.math.inf(f64);
    const n = park.world.get().map.n;
    for (s.visits.litter.items) |item| {
        if (item.amount < 14 or taken.has(item.cell) or s.visits.graph.distance(item.cell) == null) continue;
        // A substantial spill wins over a nearby scrap. Ignore jobs on
        // disconnected paths and break ties in the previous arrival order.
        const dx: f64 = @floatFromInt(@mod(item.cell, n) - @mod(from, n));
        const dz: f64 = @floatFromInt(@divTrunc(item.cell, n) - @divTrunc(from, n));
        const priority = @as(f64, @floatFromInt(item.amount)) * 0.01 - @sqrt(dx * dx + dz * dz) * 0.015;
        if (priority <= score) continue;
        score = priority;
        best = .{ .task = .sweep, .cell = item.cell };
    }
    return best;
}

fn sameCase(o: *const records.Order, job: Job) bool {
    return o.urgent() and o.work.cell == job.cell and o.work.lot == job.lot and std.meta.eql(o.work.subject, job.subject);
}

fn assist(s: *Simulation, d: *const Duty) ?Job {
    var taken = Taken{};
    taken.collect(s, .assist);
    var best: ?Job = null;
    var deadline: u64 = std.math.maxInt(u64);
    for (s.ops.orders.items) |*o| {
        const at = o.work.cell;
        if (!o.urgent() or o.helped or o.deadline <= s.time.tick or o.deadline >= deadline or at < 0 or !inRange(d.base, at, 70)) continue;
        if (o.work.task == .security and (o.worker != null or
            !@import("staff_security.zig").covers(s.buildings.get(d.post.lot).?, s.buildings.get(o.work.lot).?, 70))) continue;
        if (taken.has(at) or s.visits.graph.distance(at) == null) continue;
        if (o.work.subject) |h| if (!(s.population.?.registry.get(h) orelse continue).visible) continue;
        deadline = o.deadline;
        // The order belongs to the responding vehicle. A guard stays
        // alongside the case without taking its dispatch slot.
        best = .{ .task = .assist, .cell = at, .lot = o.work.lot, .subject = o.work.subject };
    }
    return best;
}

fn rounds(s: *Simulation, d: *const Duty) ?Job {
    const parties = s.visits.parties.items;
    if (parties.len == 0) return null;
    const survey = d.post.role == .surveyor;
    var taken = Taken{};
    if (survey) taken.collect(s, .survey);
    const m = &park.world.get().map;
    var random = park.world.get().random(d.key(), 0x726f756e64);
    const first: usize = @intCast(random.below(parties.len));
    var score: f64 = std.math.inf(f64);
    var best: ?Job = null;
    // A bounded sample of party leaders is valid even before this
    // tick's guest spatial index exists, including immediately on load.
    for (0..@min(parties.len, @as(usize, if (survey) 32 else 5))) |i| {
        const p = &parties[(first + i) % parties.len];
        const leader = p.leader();
        const guest = s.population.?.registry.get(leader) orelse continue;
        if (!guest.visible or guest.vehicle != null or p.exiting() or p.phase == .assisted) continue;
        const at = walk.cell(m, guest);
        const distance = s.visits.graph.distance(at) orelse continue;
        if (d.post.role == .guard and !inRange(at, d.base, 70)) continue;
        if (!survey) {
            if (distance > 0) return .{ .cell = at };
            continue;
        }
        if (!inRange(at, d.base, 60) or taken.has(at)) continue;
        const weight = (@as(f64, @floatFromInt(distance)) + 1) * random.range(0.6, 1.4);
        if (weight >= score) continue;
        score = weight;
        best = .{ .task = .survey, .subject = leader, .cell = at };
    }
    return best;
}

fn reset(a: *Actor, e: *Entity, until: u64) void {
    walk.halt(e);
    e.target = null;
    a.stop();
    a.duty.job = .{};
    a.duty.phase = .idle;
    a.duty.until = until;
}

fn activeCase(s: *Simulation, job: Job) bool {
    if (job.subject) |h| {
        const guest = s.population.?.registry.get(h) orelse return false;
        if (!guest.visible or guest.vehicle != null) return false;
    }
    for (s.ops.orders.items) |*o| {
        if (sameCase(o, job)) return true;
    }
    return false;
}

fn report(s: *Simulation, d: *Duty) void {
    d.finished +|= 1;
    s.events.emit(.{ .kind = .work_done, .tick = s.time.tick, .subject = d.person, .value = if (d.job.lot != 0) d.job.lot else @as(i64, d.job.cell), .detail = @tagName(d.job.task) });
}

fn interview(s: *Simulation, d: *Duty) bool {
    const subject = d.job.subject orelse return false;
    const guest = s.population.?.registry.get(subject) orelse return false;
    if (!guest.visible or guest.vehicle != null) return false;
    // Look up the original respondent only once, after asking the
    // question. A replacement in the same slot cannot supply the answer.
    for (s.visits.parties.items) |*p| {
        if (!p.leader().eql(subject)) continue;
        s.ops.stats.surveys += 1;
        s.ops.stats.survey_score += p.members[0].rating;
        return true;
    }
    return false;
}

/// Clear 0.6 per second under the broom and half as much on adjacent
/// paths. Move survivors together to preserve dispatch order on reload.
fn brush(s: *Simulation, d: *Duty) bool {
    const n = park.world.get().map.n;
    const list = &s.visits.litter;
    var used: usize = 0;
    var working = false;
    var swept = false;
    for (list.items) |item| {
        var rest = item;
        const distance = item.distance(n, d.job.cell);
        if (distance <= 1) {
            rest.amount -|= if (distance == 0) @as(u16, 4) else 2;
            if (rest.amount == 0 or (rest.amount < 14 and (distance == 1 or s.time.tick >= d.until))) {
                s.ops.stats.swept += 1;
                swept = true;
                continue;
            }
            if (distance == 0) working = true;
        }
        list.items[used] = rest;
        used += 1;
    }
    list.shrinkRetainingCapacity(used);
    if (swept and !working) report(s, d);
    return working and s.time.tick < d.until;
}

fn finish(s: *Simulation, a: *Actor, e: *Entity) !void {
    const d = &a.duty;
    const now = s.time.tick;
    switch (d.job.task) {
        .sweep => {},
        .tend, .mow => if (try grounds.finish(s, d)) report(s, d),
        .survey => if (interview(s, d)) report(s, d),
        else => {},
    }
    const pause: u32 = switch (d.job.task) {
        .survey => 2 * HZ,
        else => 1,
    };
    reset(a, e, now + pause);
}

fn arrived(s: *Simulation, a: *Actor, e: *Entity) !void {
    const d = &a.duty;
    const now = s.time.tick;
    walk.halt(e);
    if (d.phase == .returning) return reset(a, e, now + HZ);
    switch (d.job.task) {
        .sweep => d.until = now + 3 * HZ,
        .tend => d.until = now + 7 * HZ,
        .mow => d.until = now + 5 * HZ,
        .survey => {
            const candidate = d.job.subject orelse return reset(a, e, now + HZ);
            const guest = s.population.?.registry.get(candidate) orelse return reset(a, e, now + HZ);
            if (!guest.visible or guest.vehicle != null) return reset(a, e, now + HZ);
            const dx = e.x - guest.x;
            const dz = e.z - guest.z;
            if (dx * dx + dz * dz >= 16) {
                // The visitor may have walked on while the interviewer
                // was approaching. Follow only on the staff path network.
                const m = &park.world.get().map;
                const cell = walk.cell(m, guest);
                if (cell < 0 or !inRange(d.base, cell, 60) or !try a.path.plan(s.allocator, &s.visits.graph, walk.cell(m, e), cell)) return reset(a, e, now + HZ);
                d.job.cell = cell;
                return;
            }
            d.until = now + 6 * HZ;
        },
        .shield => {
            if (!security.close(s, d, d.job, 4)) return reset(a, e, now + 1);
            d.until = now + HZ;
            s.ops.stats.guards += 1;
            report(s, d);
        },
        .assist => {
            d.until = now + 8 * HZ;
            s.ops.stats.guards += 1;
            report(s, d);
        },
        .patrol => {
            s.ops.stats.patrols += 1;
            return reset(a, e, now + HZ);
        },
        else => return error.InvalidStaffTask,
    }
    d.phase = .working;
    a.path.finish();
}

fn choose(s: *Simulation, a: *Actor, e: *Entity) !void {
    const d = &a.duty;
    const now = s.time.tick;
    const m = &park.world.get().map;
    const graph = &s.visits.graph;
    const at = walk.cell(m, e);
    if (d.post.role == .gardener) {
        d.until = now + 2 * HZ;
        d.job = try grounds.choose(s, a, at) orelse return;
        d.phase = .outbound;
        return;
    }
    const idle = d.phase == .idle;
    d.until = now + (if (d.post.role == .cleaner) @as(u32, (3 * HZ + 1) / 2) else HZ);
    if (!idle and d.post.role != .guard and s.visits.litter.items.len == 0 and s.ops.orders.items.len == 0) return;
    graph.search(at, .staff);
    if (graph.distance(d.base) == null) {
        if (d.blocked_since == 0) {
            d.blocked_since = now;
            s.ops.stats.blocked += 1;
            s.events.emit(.{ .kind = .trip_blocked, .tick = now, .subject = d.person, .value = d.post.lot, .detail = "path" });
        }
        return;
    }
    d.blocked_since = 0;
    var next: ?Job = switch (d.post.role) {
        .cleaner => if (s.visits.litter.items.len != 0) sweep(s, at) else null,
        .guard => security.ward(s, d) orelse if (s.ops.orders.items.len != 0) assist(s, d) else null,
        else => null,
    };
    if (next == null and d.job.task == .shield) return reset(a, e, now);
    if (next == null and !idle) return;
    if (next == null) next = rounds(s, d);
    if (next == null and at == d.base) return;
    const job = next orelse Job{ .cell = d.base };
    if (job.task == .shield and security.close(s, d, job, 4)) {
        const already = d.phase == .working and d.job.task == .shield and d.job.subject.?.eql(job.subject.?);
        d.job = job;
        e.target = job.subject;
        if (!already) try arrived(s, a, e);
        return;
    }
    try a.path.set(s.allocator, graph.path(job.cell) orelse return error.InvalidStaffPath);
    d.job = job;
    d.phase = if (next == null) .returning else .outbound;
    e.target = job.subject;
}

pub fn tick(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const now = s.time.tick;
    const e = s.population.?.registry.get(d.person) orelse return error.MissingEmployee;
    const adviser = @import("staff_adviser.zig");
    if (adviser.role(d.post.role) != null) return adviser.tick(s, a, e);
    if (d.version != s.input.graph_version) {
        if (!a.path.done()) s.ops.stats.reroutes += 1;
        d.version = s.input.graph_version;
        reset(a, e, now);
    }
    if (d.base < 0 or !e.visible) return;
    if (d.job.task == .assist) {
        if (!activeCase(s, d.job)) reset(a, e, now) else if (d.phase == .working) return;
    }
    // Visitors can run as the patrol approaches. Follow the current
    // threat and re-evaluate which guest most needs help once a second.
    if (d.job.task == .shield and now >= d.until) try choose(s, a, e);
    if (d.phase == .working) {
        if (d.job.task == .sweep) {
            if (!brush(s, d)) try finish(s, a, e);
        } else if (now >= d.until) try finish(s, a, e);
        return;
    }
    if (now >= d.until and (d.phase == .idle or d.job.task == .patrol)) try choose(s, a, e);
    if (d.phase == .idle) return;
    const speed: f64 = if (d.job.task == .assist or d.job.task == .shield) 3.4 else if (d.post.role == .cleaner) 1.7 else 1.6;
    const x = e.x;
    const z = e.z;
    const done = a.path.advance(&park.world.get().map, e, if (s.owner.boosted(d.person, now)) speed * @import("staff_effort.zig").bonus else speed);
    d.distance += @sqrt((e.x - x) * (e.x - x) + (e.z - z) * (e.z - z));
    if (done) try arrived(s, a, e);
}

const t = std.testing;
const Fixture = struct {
    bytes: []u8,
    s: Simulation,
    fn init() !Fixture {
        errdefer park.world.shutdown();
        var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        const input = try @import("../../saves/format.zig").Capture.parse(island.bytes);
        var s = try Simulation.init(input, t.allocator);
        errdefer s.deinit();
        try @import("../simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
        while (s.time.tick < 1200) try s.step();
        try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
        return .{ .bytes = island.bytes, .s = s };
    }

    fn worker(self: *Fixture, role: entities.Role, slot: u8) !*Actor {
        const s = &self.s;
        for (s.ops.actors.items) |*a| {
            const d = &a.duty;
            if (d.post.role != role or d.post.slot != slot) continue;
            const e = s.population.?.registry.get(d.person).?;
            try t.expect(d.base >= 0);
            reset(a, e, s.time.tick);
            walk.place(e, walk.center(&park.world.get().map, d.base));
            return a;
        }
        return error.MissingEmployee;
    }

    fn deinit(self: *Fixture) void {
        self.s.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }
};

test "staff duty assigns separate scraps to two cleaners at one post and no extra fee" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const a = try f.worker(.cleaner, 0);
    const b = try f.worker(.cleaner, 1);
    const cash = s.economy.?.cash;
    const prior = s.ops.stats.swept;
    const at = a.duty.base;
    const next = at + 128;
    try s.visits.litter.append(s.allocator, .{ .cell = at, .tick = s.time.tick });
    try s.visits.litter.append(s.allocator, .{ .cell = next, .tick = s.time.tick });
    try tick(s, a);
    try tick(s, b);
    try t.expectEqual(.sweep, a.duty.job.task);
    try t.expectEqual(.sweep, b.duty.job.task);
    try t.expectEqual(at, a.duty.job.cell);
    try t.expectEqual(next, b.duty.job.cell);
    for (0..7 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, a);
        try tick(s, b);
    }
    try t.expectEqual(prior + 2, s.ops.stats.swept);
    try t.expectEqual(0, s.visits.litter.items.len);
    try t.expectEqual(cash, s.economy.?.cash);
}

test "staff duty takes a real survey, tends a garden and assists a case without taking the dispatch" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const surveyor = try f.worker(.surveyor, 0);
    const guard = try f.worker(.guard, 0);
    const gardener = try f.worker(.gardener, 0);
    s.time.tick += @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    s.visits.stats.credit = 100;
    try @import("../visitors/visitor_people.zig").arrivals(s);
    try t.expect(s.visits.parties.items.len >= 2);
    for (s.visits.parties.items) |*p| p.members[0].rating = 0.73;
    const patient = s.visits.parties.items[0].leader();
    const id = try @import("operations.zig").request(s, .{ .task = .medical, .subject = patient });
    const before = s.ops.stats;
    try tick(s, surveyor);
    try tick(s, guard);
    try tick(s, gardener);
    try t.expectEqual(.survey, surveyor.duty.job.task);
    try t.expect(!surveyor.duty.job.subject.?.eql(patient));
    try t.expectEqual(.assist, guard.duty.job.task);
    try t.expectEqual(.tend, gardener.duty.job.task);
    try t.expect(s.buildings.get(gardener.duty.job.lot).?.definition(s.catalog.?.data()).tend);
    for (0..60 * HZ) |_| {
        if (s.ops.stats.tended > before.tended and s.ops.stats.guards > before.guards and s.ops.stats.surveys > before.surveys) break;
        s.time.tick += 1;
        try tick(s, surveyor);
        try tick(s, guard);
        try tick(s, gardener);
    }
    try t.expectEqual(before.tended + 1, s.ops.stats.tended);
    try t.expectEqual(before.guards + 1, s.ops.stats.guards);
    try t.expectEqual(.working, guard.duty.phase);
    try t.expectEqual(0, guard.duty.job.order);
    try t.expect(s.ops.request(id).?.worker == null);
    const surveyed = s.ops.stats.surveys - before.surveys;
    try t.expect(surveyed > 0);
    try t.expectApproxEqAbs(0.73 * @as(f64, @floatFromInt(surveyed)), s.ops.stats.survey_score - before.survey_score, 1e-9);
    s.ops.orders.clearRetainingCapacity();
    s.time.tick += 1;
    try tick(s, guard);
    try t.expect(guard.duty.job.task != .assist);
}

test "staff duty waits at a cut path and replans the sweep after a repair" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const m = &park.world.get().map;
    const cleaner = try f.worker(.cleaner, 0);
    const lot = cleaner.duty.post.lot;
    const person = cleaner.duty.person;
    try s.visits.litter.append(s.allocator, .{ .cell = 28 * 128 + 64, .tick = s.time.tick });
    for (0..7 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, cleaner);
    }
    try t.expectEqual(.outbound, cleaner.duty.phase);
    const here = s.population.?.registry.get(person).?.*;
    try t.expect(cleaner.duty.distance > 10);
    try s.submit(.{ .edit = &.{
        .{ .tool = .remove_path, .x = 77, .z = 22 },
        .{ .tool = .remove_path, .x = 77, .z = 25 },
    } });
    try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    const stopped = s.ops.at(lot, 0).?;
    for (0..HZ * 2) |_| {
        s.time.tick += 1;
        try tick(s, stopped);
    }
    const now = s.population.?.registry.get(person).?;
    try t.expect(stopped.duty.blocked_since != 0);
    try t.expectEqual(here.x, now.x);
    try t.expectEqual(here.z, now.z);
    try t.expectEqual(1, s.visits.litter.items.len);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 77, .z = 25 }} });
    try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    const resumed = s.ops.at(lot, 0).?;
    for (0..30 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, resumed);
    }
    try t.expectEqual(0, resumed.duty.blocked_since);
    try t.expectEqual(0, s.visits.litter.items.len);
}

test "cleaners prioritize a heavier spill and sweep a cross for three seconds" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const a = try f.worker(.cleaner, 0);
    const here = a.duty.base;
    const next = here + 128;
    const t0 = s.time.tick;
    const prior = s.ops.stats.swept;
    try s.visits.litter.append(s.allocator, .{ .cell = here, .tick = t0, .amount = 60 });
    try s.visits.litter.append(s.allocator, .{ .cell = next, .tick = t0, .amount = 300 });
    try tick(s, a);
    try t.expectEqual(next, a.duty.job.cell);
    for (0..10 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, a);
        if (a.duty.phase == .working) break;
    } else return error.CleanerDidNotArrive;
    for (0..HZ) |_| {
        s.time.tick += 1;
        try tick(s, a);
    }
    try t.expectEqual(30, s.visits.litter.items[0].amount);
    try t.expectEqual(240, s.visits.litter.items[1].amount);
    for (0..2 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, a);
    }
    try t.expectEqual(prior + 1, s.ops.stats.swept);
    try t.expectEqual(1, s.visits.litter.items.len);
    try t.expectEqual(120, s.visits.litter.items[0].amount);
    for (0..6 * HZ) |_| {
        s.time.tick += 1;
        try tick(s, a);
    }
    try t.expectEqual(prior + 2, s.ops.stats.swept);
    try t.expectEqual(0, s.visits.litter.items.len);
}
