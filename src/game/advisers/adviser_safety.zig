//! Manager._safety and _closing. Recommendations only describe live
//! conditions. Acceptance constructs a single normal, priced command.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const edit = @import("../../world/edit.zig");
const ops = @import("../staff/operation_fence.zig");
const fence = @import("../../world/edit_fence.zig");
const exhibit = @import("../visitors/visitor_fence.zig");
const economy = @import("../economy/economy.zig");
const Allocator = std.mem.Allocator;
const hash = std.hash.Wyhash;

/// Hash the parts in a quote. A new breach, a blocked site or a new
/// divider must never increase the bill behind a still-visible button.
const Repairs = struct {
    damaged: u32 = 0,
    destroyed: u32 = 0,
    blocked: u32 = 0,
    cost: u64 = 0,
    target: advice.Target = .{},
    key: u32 = 0,
    rows: std.ArrayList(edit.Action) = .empty,

    fn collect(s: *const Sim, scratch: ?Allocator) !Repairs {
        var fresh: ops.Cache = .{};
        defer fresh.deinit(s.allocator);
        const stored = &s.ops.fences;
        const cache = if (stored.graph == s.input.graph_version) stored else blk: {
            try fresh.refresh(s);
            break :blk &fresh;
        };
        const site = fence.Site.read(s.input.map);
        const planes = ops.Planes.read(s.input.map);
        const rates = &s.catalog.?.data().settings;
        var sum = Repairs{};
        var digest = hash.init(0);
        for ([_][]const u32{ cache.gaps.items, cache.damaged.items }, 0..) |ids, phase| {
            for (ids) |id| {
                const edge = fence.Edge.decode(id);
                const i = edge.index(planes.n) + if (edge.axis == .x) @as(usize, 0) else planes.len;
                const high = planes.kinds[i] != 0;
                if (phase == 0) {
                    if (!site.repairable(edge)) {
                        sum.blocked += 1;
                        continue;
                    }
                    sum.destroyed += 1;
                    sum.cost += @as(u64, rates.cost_fence) + if (high) @import("../economy/economy_land.zig").upgradeCost(rates.cost_fence) else 0;
                } else {
                    sum.damaged += 1;
                    sum.cost += rates.repair_cost;
                }
                if (sum.target.kind == .none) sum.target = .{ .kind = .cell, .id = @intCast(ops.cell(id, planes.n).?) };
                digest.update(std.mem.asBytes(&std.mem.nativeToLittle(u32, id)));
                digest.update(&.{ @intCast(phase), @intFromBool(high) });
                if (scratch) |a| {
                    if (sum.rows.items.len == edit.max_actions) return error.InvalidEditCount;
                    // The ordinary brush patches either standing kind.
                    // Rebuild a breach using the original material.
                    try sum.rows.append(a, .{ .tool = if (high and phase == 0) .high_fence else .fence, .axis = edge.axis, .x = @intCast(edge.x), .z = @intCast(edge.z) });
                }
            }
        }
        sum.key = @truncate(digest.final());
        return sum;
    }
};

pub fn repairPlan(s: *const Sim, card: *const advice.Card, a: Allocator) ![]const edit.Action {
    const plan = try Repairs.collect(s, a);
    if (plan.key != card.key or plan.cost != card.cost or plan.rows.items.len == 0) return error.AdviceExpired;
    return plan.rows.items;
}

fn contracts(s: *const Sim, l: *advice.List) void {
    const data = s.catalog.?.data();
    const crews = economy.projected(s);
    const unstaffed = crews.capacity.get(.maintenance) == 0;
    if (unstaffed) {
        const q = Repairs.collect(s, null) catch return;
        if (q.damaged + q.destroyed > 0 and q.cost <= std.math.maxInt(u32))
            l.add(.fence_repair, q.key, if (q.destroyed > 0) 3 else 2, q.target, .fence_repair, @intCast(q.cost), "We have no Maintenance Workshop. Patch {d} damaged fence sections at ${d} each and rebuild {d} gaps in their original material for ${d} in all.{s}", .{ q.damaged, data.settings.repair_cost, q.destroyed, q.cost, if (q.blocked > 0) @as([]const u8, " Blocked sites are excluded.") else "" });
    }
    var first: u32 = 0;
    var count: u32 = 0;
    var claimed = false;
    const fee = data.settings.contractor_cost;
    for (s.buildings.rows.items) |e| {
        if (!e.broken) continue;
        if (s.ops.repairing(e.id)) {
            claimed = true;
            continue;
        }
        if (first == 0) first = e.id;
        count += 1;
    }
    if (count == 0) return;
    if (unstaffed and count > 1 and !claimed and @as(u64, fee) * count <= std.math.maxInt(u32)) {
        l.add(.contracts, count, 2, .{ .kind = .building, .id = first }, .{ .repair = 0 }, fee * count, "No workshop is available. Contractors can reopen all {d} broken buildings now for ${d}.", .{ count, fee * count });
    } else {
        for (s.buildings.rows.items) |e| {
            if (!e.broken or s.ops.repairing(e.id)) continue;
            l.add(.repairs, e.id, 2, .{ .kind = .building, .id = e.id }, .{ .repair = e.id }, fee, "The {s} is broken. A contractor can reopen it now for ${d}.", .{ e.definition(data).name, fee });
        }
    }
}

const Resident = struct { species: u16, serial: u32, region: i32 };

/// Choose one animal per weak enclosure, as the same shared fence
/// cannot be upgraded twice. A high-security herbivore can also call
/// for a temporary closure, even when no carnivores have escaped.
pub fn survey(s: *const Sim, l: *advice.List) bool {
    const data = s.catalog.?.data();
    const pop = &s.population.?;
    const herd = &pop.herd;
    const m = &park.world.get().map;
    m.settle();
    var danger: ?Resident = null;
    var safe = true;
    var weak: std.ArrayList(Resident) = .empty;
    defer weak.deinit(s.allocator);
    const unlocked = s.research == null or s.research.?.required(data, "high_fence") == null;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        const sp = park.spatial;
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.number > std.math.maxInt(u32)) continue;
        const h = pop.registry.handle(.dinosaur, i) orelse continue;
        const idx = @import("../visitors/visitor_arrivals.zig").speciesIndex(data, herd.plans[i].growth) orelse continue;
        const def = &data.species[idx];
        const who = Resident{ .species = idx, .serial = @intFromFloat(d.number), .region = @import("../visitors/exhibits.zig").regionOf(herd, i) };
        if (@import("../wildlife/wildlife.zig").escaped(s, h)) {
            if (d.state == park.animals.DS.DS_SLEEP) continue;
            safe = false;
            if ((d.has(sp.CARNIVORE) or def.security != 0) and (danger == null or data.species[danger.?.species].wow < def.wow)) danger = who;
            continue;
        }
        if (!unlocked or def.security == 0 or who.region < 0 or !(m.regionInfo(who.region) orelse continue).weak) continue;
        for (weak.items) |*current| {
            if (current.region != who.region) continue;
            if (data.species[current.species].attack < def.attack) current.* = who;
            break;
        } else weak.append(s.allocator, who) catch continue;
    }
    if (s.buildings.open) if (danger) |who| {
        const day = @import("adviser_market.zig").mix(s).visitors;
        if (day > 0) l.add(.close, 0, 3, .{ .kind = .animal, .id = who.serial }, .close, 0, "{s} #{d} is loose with {d} day guests in the park. Close the gate to stop admissions and send day guests home. Leaving early can hurt their reviews.", .{ data.species[who.species].name, who.serial, day });
    };
    contracts(s, l);
    for (weak.items) |who| {
        const q = (exhibit.exhibitOffer(s, who.region) catch continue) orelse continue;
        if (q.cost > std.math.maxInt(u32)) continue;
        const def = &data.species[who.species];
        const key = [_]u64{ std.mem.nativeToLittle(u64, who.serial), std.mem.nativeToLittle(u64, q.stamp), std.mem.nativeToLittle(u64, q.cost) };
        const n = q.cost / @max(1, @import("../economy/economy_land.zig").upgradeCost(data.settings.cost_fence));
        l.add(.fence, @truncate(hash.hash(0, std.mem.asBytes(&key))), if (def.diet == .carnivore) 3 else 2, .{ .kind = .animal, .id = who.serial }, .{ .upgrade = q }, @intCast(q.cost), "A {s} can break ordinary fence. Upgrade this exhibit's {d} ordinary sections to high-security for ${d}.", .{ def.name, n, q.cost });
    }
    return safe;
}

const t = std.testing;
fn offer(s: *const Sim, issue: advice.Issue) !advice.Card {
    const list = advice.list(s, .dave);
    for (list.items()) |card| if (card.issue == issue) return card;
    return error.MissingOffer;
}

fn accept(s: *Sim, card: advice.Card) !void {
    const before = s.economy.?.cash;
    try s.submit(.{ .adviser = .{ .accept = card.id() } });
    try t.expectEqual(before - card.cost, s.economy.?.cash);
    try t.expectError(error.AdviceExpired, s.submit(.{ .adviser = .{ .accept = card.id() } }));
}

test "Dave contracts, closure and promotions use live prices and ordinary commands" {
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
    defer t.allocator.free(island.bytes);
    var state = try Sim.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer state.deinit();
    const s = &state;
    try @import("../simulation/command.zig").load(s, @import("content").file("examples/open.json"));
    while (s.time.tick < 4000 and s.visits.count() == 0) try s.step();
    try t.expect(s.buildings.open and s.visits.count() > 0);
    const data = s.catalog.?.data();
    const rates = &data.settings;
    try t.expectEqual(0, economy.projected(s).capacity.get(.maintenance));

    const mk = &s.visits.market;
    mk.reputation = 33;
    const campaign = try offer(s, .campaign);
    try t.expectEqual(.families, campaign.action.campaign);
    try t.expectEqual(1500, campaign.cost);
    try accept(s, campaign);
    try t.expectEqual(7, mk.daysLeft(.families, s.time.tick, economy.dayTicks(data)));
    try s.submit(.{ .incubate = .{ .species = "deinonychus" } });
    try accept(s, try offer(s, .launch));
    try t.expectEqual(s.economy.?.day + 3, mk.launch.?.day);
    const ed = try @import("../dinosaurs/hatch.zig").speciesIndex(data, "edmontosaurus");
    mk.watching[ed] = 500;
    try accept(s, try offer(s, .mascot));
    try t.expectEqual(ed, mk.mascot.?);

    // Seed one large animal and damage on a shared playing field.
    _ = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, data, .{ .species = "tyrannosaurus", .x = 64, .z = 45 });
    const quote = try offer(s, .fence);
    try t.expectEqual(104 * @as(u32, 2) * rates.cost_fence, quote.cost);
    try accept(s, quote);
    const patch = fence.Edge{ .x = 70, .z = 52, .axis = .x };
    const gap = fence.Edge{ .x = 71, .z = 52, .axis = .x };
    const blocked = fence.Edge{ .x = 55, .z = 28, .axis = .z };
    {
        var draft = try edit.Draft.init(s);
        defer draft.deinit();
        patch.hp(&draft.grid).* = 100;
        try draft.breach(s);
    }
    const first = try offer(s, .fence_repair);
    try t.expectEqual(rates.repair_cost, first.cost);
    {
        var draft = try edit.Draft.init(s);
        defer draft.deinit();
        gap.hp(&draft.grid).* = ops.destroyed;
        blocked.hp(&draft.grid).* = ops.destroyed; // A guest path now crosses this edge.
        try draft.breach(s);
    }
    // The changed quote must not charge the higher total on an old click.
    try t.expectError(error.AdviceExpired, s.submit(.{ .adviser = .{ .accept = first.id() } }));
    const repairs = try offer(s, .fence_repair);
    try t.expectEqual(rates.repair_cost + 3 * rates.cost_fence, repairs.cost);
    try accept(s, try offer(s, .close));
    try t.expect(!s.buildings.open);
    try t.expectError(error.MissingOffer, offer(s, .open));
    const cash = s.economy.?.cash;
    s.economy.?.cash = repairs.cost - 1;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .adviser = .{ .accept = repairs.id() } }));
    try t.expect(ops.needed(s, @intCast(gap.id())) and ops.needed(s, @intCast(patch.id())));
    s.economy.?.cash = cash;
    const work = s.ops.stats.work_cost;
    try accept(s, repairs);
    try t.expectEqual(work + rates.repair_cost, s.ops.stats.work_cost);
    try t.expect(!ops.needed(s, @intCast(gap.id())) and !ops.needed(s, @intCast(patch.id())));
    try t.expect(ops.needed(s, @intCast(blocked.id())));
    try accept(s, try offer(s, .open));
    try t.expect(s.buildings.open);
}
