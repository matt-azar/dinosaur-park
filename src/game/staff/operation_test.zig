const std = @import("std");
const t = std.testing;
const park = @import("park");
const ops = @import("operations.zig");
const economy = @import("../economy/economy.zig");
const sim = @import("../simulation/simulation.zig");
const Scenario = @import("../simulation/command.zig");
const Catalog = @import("../../integration/catalog.zig").Catalog;
const Capture = @import("../../saves/format.zig").Capture;

pub const Park = struct {
    input: []u8,
    s: sim.Simulation,

    pub fn init() !Park {
        errdefer park.world.shutdown();
        var data = try Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        var s = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator);
        errdefer s.deinit();
        try Scenario.load(&s, @import("content").file("examples/operations.json"));
        while (s.time.tick < 1100) try s.step();
        try ops.validate(&s);
        return .{ .input = island.bytes, .s = s };
    }
    pub fn deinit(self: *Park) void {
        self.s.deinit();
        t.allocator.free(self.input);
        park.world.shutdown();
    }
};

// Simulations borrow the native world. Load it again as the real host
// does, so a second run cannot read the first run's later grass cuts.
pub fn resumePark(s: *sim.Simulation, saved: []const u8) !void {
    const input = try Capture.parse(saved);
    s.deinit();
    park.world.reset();
    try sim.loadMap(input, t.allocator);
    s.* = try sim.Simulation.init(input, t.allocator);
}

test "operations staff reductions affect one post, wage and bed and preserve other people" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const kept = s.ops.at(18, 0).?.duty.person;
    const removed = s.ops.at(18, 1).?.duty.person;
    const before = economy.projected(s);
    try t.expectEqual(18, before.employees);
    try t.expectEqual(12, before.lodged);
    try t.expectEqual(6, before.hotel);
    try t.expectError(error.UseStaffingControl, s.submit(.{ .remove = removed }));
    try t.expectError(error.PermanentPosition, s.submit(.{ .staff = .{ .role = .hq, .count = 0 } }));
    try t.expectError(error.PositionLimit, s.submit(.{ .staff = .{ .role = .cleaning, .count = 3 } }));
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 1 } });
    try t.expect(s.ops.at(18, 0).?.duty.person.eql(kept));
    try t.expect(s.ops.at(18, 1) == null and !s.population.?.registry.contains(removed));
    const after = economy.projected(s);
    try t.expectEqual(17, after.employees);
    try t.expectEqual(5, after.hotel);
    try t.expectEqual(@import("../economy/economy_payroll.zig").Role.cleaning.wage(s.catalog.?.data()), before.salaries - after.salaries);
    try ops.validate(s);
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 2 } });
    const new = s.ops.at(18, 1).?.duty.person;
    try t.expect(!new.eql(removed));
    try t.expectEqual(before.salaries, economy.projected(s).salaries);
    try ops.validate(s);
}

test "operations maintenance reserves the building and charges finished work even in the red" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try t.expectError(error.InvalidDispatch, s.submit(.{ .dispatch = .{ .task = .security, .lot = 6 } }));
    try t.expectError(error.InvalidDispatch, s.submit(.{ .dispatch = .{ .task = .repair, .lot = 1 } }));
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    try t.expect(s.ops.repairing(6));
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 6 }));
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try s.step();
    try t.expect(s.ops.orders.items[0].worker != null);
    try t.expectError(error.PositionInUse, s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } }));
    while (s.time.tick < 2200 and !s.ops.orders.items[0].helped) try s.step();
    try t.expect(s.ops.orders.items[0].helped);
    const till = s.economy.?.cash;
    s.economy.?.cash = 99;
    // Guest income can arrive during the job. Keep the park at $99 so
    // the charge is the only thing that takes it below zero.
    while (s.ops.orders.items.len != 0 and s.time.tick < 2450) {
        s.economy.?.cash = 99;
        try s.step();
    }
    try t.expectEqual(-1, s.economy.?.cash);
    s.economy.?.cash += till - 99;
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expectEqual(100, s.ops.stats.work_cost);
    try t.expectEqual(0, s.ops.stats.expired);
    try t.expect(!s.ops.repairing(6));
    try ops.validate(s);
}

test "operations an unanswered incident expires once even with no employees on security" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .security, .count = 0 } });
    try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });
    try t.expectError(error.AlreadyDispatched, s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } }));
    const deadline = s.ops.orders.items[0].deadline;
    while (s.time.tick < deadline - 1) try s.step();
    try t.expectEqual(0, s.ops.stats.compensation);
    const till = s.economy.?.cash;
    try s.step();
    try t.expectEqual(till - 1000, s.economy.?.cash);
    try s.step();
    try t.expectEqual(0, s.ops.orders.items.len);
    try t.expectEqual(1, s.ops.stats.expired);
    try t.expectEqual(1000, s.economy.?.lifetime.get(.compensation));
    try ops.validate(s);
}

test "operations validate both sides of a rescue, then treat on site after losing clinic access" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    // A vehicle transfer needs a road outside the clinic.
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 83, .z = 16, .depth = 4 }} });
    try s.submit(.{ .relocate = .{ .id = 19, .x = 84, .z = 18, .rotation = 3 } });
    const leader = try firstCouple(s);
    const other = s.visits.parties.items[0].members[1].handle;
    try s.submit(.{ .dispatch = .{ .task = .medical, .subject = leader } });
    try t.expectError(error.AssignedResident, s.submit(.{ .remove = leader }));
    try t.expectError(error.PassengerInTransit, s.submit(.{ .remove = other }));
    try t.expectError(error.PatientUnavailable, s.submit(.{ .dispatch = .{ .task = .medical, .subject = other } }));
    while (s.time.tick < 2600 and s.ops.at(19, 0).?.duty.seats == 0) try s.step();
    const medic = &s.ops.at(19, 0).?.duty;
    try t.expectEqual(2, medic.seats);
    try ops.validate(s);
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 19 }));
    const follower = s.population.?.registry.get(other).?;
    follower.vehicle = null;
    try t.expectError(error.InvalidBoarding, ops.validate(s));
    follower.vehicle = medic.person;
    medic.seats = 1;
    try t.expectError(error.InvalidBoarding, ops.validate(s));
    medic.seats = 2;
    const work = &s.ops.orders.items[0].work;
    work.subject = medic.person;
    try t.expectError(error.InvalidDispatch, ops.validate(s));
    work.subject = leader;
    s.ops.stats.work_cost = 50;
    try t.expectError(error.InvalidWorkTotals, ops.validate(s));
    s.ops.stats.work_cost = 0;
    try ops.validate(s);
    medic.base = -1;
    medic.version = 0;
    try s.step();
    try t.expectEqual(0, s.ops.stats.expired);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.onsite);
    try t.expectEqual(0, medic.seats);
    for (s.visits.parties.items[0].people()) |member| {
        const e = s.population.?.registry.get(member.handle).?;
        try t.expect(e.vehicle == null and e.visible);
    }
    try ops.validate(s);
}

test "operations demolishing an empty depot preserves the other bus and its riders" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .build = .{ .type = "bus_depot", .x = 84, .z = 60, .rotation = 3 } });
    while (s.time.tick < 1250) try s.step();
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 1 } });
    try t.expectEqual(3, s.ops.vacancies.get(.bus_depot));
    const live = s.ops.at(31, 0).?.duty.person;
    while (s.time.tick < 4000 and s.ops.find(live).?.duty.seats == 0) try s.step();
    const seats = s.ops.find(live).?.duty.seats;
    try t.expect(seats > 0);
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = 31 }));
    try s.submit(.{ .demolish = 45 });
    try t.expectEqual(1, s.ops.vacancies.get(.bus_depot));
    try t.expectEqual(seats, s.ops.find(live).?.duty.seats);
    try ops.validate(s);
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    const cap = try Capture.parse(bytes);
    var back = try @import("operation_records.zig").Office.restore(t.allocator, cap.operations, &s.population.?.registry, &s.buildings, s.time.tick, s.input.graph_version);
    defer back.deinit(t.allocator);
    try t.expectEqual(seats, back.find(live).?.duty.seats);
}

test "wear and closure survive a restart and contractors charge for the complete job" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const data = s.catalog.?.data();
    const food = &s.buildings.rows.items[s.buildings.index(6).?];
    try t.expect(food.canBreak(data));
    try t.expect(!s.buildings.get(1).?.canBreak(data));
    try t.expectEqual(0.24, food.breakdownRate());
    food.served(98);
    food.served(4);
    try t.expectEqual(100, food.wear);
    try t.expectApproxEqAbs(0.84, food.breakdownRate(), 1e-10);
    food.broken = true;
    s.buildings.rows.items[s.buildings.index(7).?].broken = true;
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual(100, s.buildings.get(6).?.wear);
    const cash = s.economy.?.cash;
    s.economy.?.cash = 1199;
    try t.expectError(error.InsufficientFunds, s.submit(.{ .contract = 0 }));
    try t.expect(s.buildings.get(6).?.broken and s.buildings.get(7).?.broken);
    try t.expectEqual(1199, s.economy.?.cash);
    s.economy.?.cash = cash;
    try s.submit(.{ .contract = 0 });
    try t.expectEqual(cash - 1200, s.economy.?.cash);
    try t.expect(!s.buildings.get(6).?.broken and !s.buildings.get(7).?.broken);
    try t.expectEqual(0, s.buildings.get(6).?.wear);
    try t.expectError(error.NoBrokenBuildings, s.submit(.{ .contract = 6 }));
    try ops.validate(s);
}

test "a workshop closes a breach before a shop repair, across a save, and bills each job once" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const fence = @import("operation_fence.zig");
    var rng = park.rng.at(33, 1, s.time.tick, 0x616765);
    try @import("../../world/edit.zig").strike(s, &rng, 3000);
    s.buildings.rows.items[s.buildings.index(6).?].broken = true;
    try s.ops.fences.refresh(s);
    try t.expectEqual(1, s.ops.fences.gaps.items.len);
    const edge = s.ops.fences.gaps.items[0];
    // Ranger calls can accompany a breach. The workshop still gives
    // the missing fence priority over an ordinary venue repair. Hold the
    // truck until the breach is reported, so both jobs are waiting.
    while (s.time.tick < 1700) {
        for (s.ops.orders.items) |o| {
            if (o.work.task == .mend) break;
        } else {
            const truck = s.ops.at(30, 0).?;
            if (truck.duty.phase == .idle) truck.duty.until = s.time.tick + 2;
            try s.step();
            continue;
        }
        break;
    }
    try t.expect(s.time.tick < 1700);
    try t.expect(!s.ops.repairing(6));

    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expect(fence.needed(s, edge));
    while (!s.ops.repairing(6) and s.time.tick < 2400) try s.step();
    try t.expectError(error.AlreadyDispatched, s.submit(.{ .contract = 6 }));
    while ((s.ops.mended == 0 or s.ops.stats.repaired == 0) and s.time.tick < 2900) try s.step();
    try t.expect(!fence.needed(s, edge));
    try t.expect(!s.buildings.get(6).?.broken);
    try t.expectEqual(1, s.ops.mended);
    try t.expectEqual(1, s.ops.billed.fixes);
    const ranger_cost = @as(u64, s.ops.services.rangers.billed) * s.catalog.?.data().settings.tranq_cost;
    try t.expectEqual(130 + ranger_cost, s.ops.stats.work_cost);
    try ops.validate(s);
}

test "a workshop resumes a waiting breach before new work and chains adjacent repairs" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const edit = @import("../../world/edit.zig");
    const Edge = @import("../../world/edit_fence.zig").Edge;
    const fences = @import("operation_fence.zig");
    const hz = @import("../../integration/clock.zig").HZ;
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 1 } });
    // Use a freestanding fence to isolate the workshop from ranger calls.
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 68, .z = 66, .length = 2 }} });
    const waiting = Edge{ .axis = .x, .x = 68, .z = 66 };
    const fresh = Edge{ .axis = .x, .x = 69, .z = 66 };
    try edit.damageFence(s, waiting, 3000);
    const id = try ops.request(s, .{ .task = .mend, .lot = @intCast(waiting.id()) });
    // As after a traffic interruption, the truck is unavailable during
    // the initial dispatch. Fresh work appears before it can leave.
    const truck = s.ops.at(30, 0).?;
    truck.duty.until = s.time.tick + 2;
    try s.step();
    try t.expect(s.ops.request(id).?.worker == null);
    try edit.damageFence(s, fresh, 3000);
    while (s.time.tick < 1500 and s.ops.at(30, 0).?.duty.job.order == 0) try s.step();
    try t.expectEqual(id, s.ops.at(30, 0).?.duty.job.order);
    while (s.time.tick < 2400 and s.ops.mended == 0) try s.step();
    try t.expectEqual(1, s.ops.mended);
    try t.expect(!fences.needed(s, @intCast(waiting.id())));
    // Returning to the workshop and back takes much longer than two seconds.
    const by = s.time.tick + 2 * hz;
    while (s.time.tick < by and s.ops.at(30, 0).?.duty.job.order == 0) try s.step();
    const next = s.ops.at(30, 0).?.duty.job;
    try t.expectEqual(.mend, next.task);
    try t.expectEqual(@as(u32, @intCast(fresh.id())), next.lot);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < 2900 and s.ops.mended < 2) try s.step();
    try t.expectEqual(2, s.ops.mended);
    try t.expect(!fences.needed(s, next.lot));
    try t.expectEqual(0, s.ops.stats.expired);
    try t.expectEqual(2 * @as(u64, s.catalog.?.data().settings.repair_cost), s.ops.stats.work_cost);
    try ops.validate(s);
}

test "manually patching a dispatched fence cancels the order without another charge or alert" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const edit = @import("../../world/edit.zig");
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    try edit.damageFence(s, edge, 40);
    const id = try ops.request(s, .{ .task = .mend, .lot = @intCast(edge.id()) });
    while (s.time.tick < 1500 and s.ops.request(id).?.worker == null) try s.step();
    try t.expect(s.ops.request(id).?.worker != null);
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 62, .z = 52 }} });
    try s.step();
    try t.expect(s.ops.request(id) == null);
    try t.expectEqual(1, s.ops.stats.canceled);
    try t.expectEqual(0, s.ops.stats.expired);
    try t.expectEqual(0, s.ops.mended);
    try t.expectEqual(1, s.ops.billed.patches);
    try t.expectEqual(s.catalog.?.data().settings.repair_cost, s.ops.stats.work_cost);
    while (s.events.pop()) |event| try t.expect(event.kind != .expired or event.value != id);
    try ops.validate(s);
}

test "a resident on a breach delays the same repair without billing for a failed attempt" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const edit = @import("../../world/edit.zig");
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 68, .z = 66 };
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 68, .z = 66 }} });
    try edit.damageFence(s, edge, 3000);
    const id = try ops.request(s, .{ .task = .mend, .lot = @intCast(edge.id()) });
    while (s.time.tick < 2400 and !s.ops.request(id).?.helped) try s.step();
    const o = s.ops.request(id).?;
    try t.expect(o.helped);
    const truck = s.ops.find(o.worker.?).?;
    const cleaner = s.population.?.registry.get(s.ops.at(18, 0).?.duty.person).?;
    const before = cleaner.*;
    @import("staff_walk.zig").place(cleaner, park.world.get().map.cellCenter(68, 66));
    cleaner.visible = true;
    truck.duty.until = s.time.tick;
    try @import("dispatch.zig").tick(s, truck);
    cleaner.* = before;
    try t.expect(s.ops.request(id) != null);
    try t.expectEqual(0, s.ops.mended);
    try t.expectEqual(0, s.ops.stats.work_cost);
    while (s.time.tick < 3600 and s.ops.request(id) != null) try s.step();
    try t.expect(s.ops.request(id) == null);
    try t.expectEqual(1, s.ops.mended);
    try t.expectEqual(0, s.ops.stats.expired);
    try t.expectEqual(s.catalog.?.data().settings.repair_cost, s.ops.stats.work_cost);
    try ops.validate(s);
}

test "security prevents theft on a staffed round and books each uncovered loss once" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const security = @import("staff_security.zig");
    const services = @import("../visitors/services.zig");
    const shop = s.buildings.get(10).?;
    const museum = s.buildings.get(16).?;
    const guard = s.ops.at(26, 0).?;
    const e = s.population.?.registry.get(guard.duty.person).?;
    try t.expect(ops.guardNear(s, e.x, e.z, 1));
    try t.expect(!ops.guardNear(s, e.x + 300, e.z, 12));
    try t.expectEqual(2, services.cleaners(s));
    try t.expectEqual(2, services.surveyors(s));
    try t.expectError(error.InvalidDispatch, ops.request(s, .{ .task = .security, .lot = 6 }));
    const cash = s.economy.?.cash;
    try security.theft(s, shop);
    try security.theft(s, museum);
    try t.expectEqual(cash, s.economy.?.cash);
    try t.expectEqual(2, s.ops.services.totals.prevented);
    try t.expectEqual(2, s.ops.services.results.items[0].kept);
    try s.submit(.{ .staff = .{ .role = .security, .count = 0 } });
    try security.theft(s, shop);
    try security.theft(s, museum);
    try t.expectEqual(cash - 6000, s.economy.?.cash);
    try t.expectEqual(6000, s.economy.?.lifetime.get(.theft));
    try t.expectEqual(2, s.ops.services.totals.thefts);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual(6000, s.ops.services.totals.losses);
    try t.expectEqual(2, s.ops.services.results.items[0].kept);
    s.ops.services.totals.losses -= 1;
    try t.expectError(error.InvalidWorkTotals, ops.validate(s));
}

test "a foot patrol settles an incident over eight seconds without the cart" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .security, .count = 2 } });
    try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });
    const security = @import("staff_security.zig");
    while (s.time.tick < 1750) {
        try s.step();
        if (security.responder(s, 12)) |a| if (a.duty.phase == .working) break;
    }
    const reached = s.time.tick;
    try t.expectEqual(.working, security.responder(s, 12).?.duty.phase);
    try t.expectEqual(reached + 8 * @import("../../integration/clock.zig").HZ, security.responder(s, 12).?.duty.until);
    while (s.time.tick < reached + 8 * @import("../../integration/clock.zig").HZ - 1) try s.step();
    try t.expectEqual(0, s.ops.stats.resolved);
    try s.step();
    try t.expectEqual(1, s.ops.stats.resolved);
    try t.expectEqual(0, s.ops.stats.compensation);
    try ops.validate(s);
}

test "landscapers share a shed, cut separate blocks and keep the growing clock through a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const services = @import("../visitors/services.zig");
    const graph = s.input.graph_version;
    while (s.time.tick < 1450 and s.ops.services.totals.mowed == 0) try s.step();
    try t.expect(s.ops.services.totals.mowed != 0);
    const a = s.ops.at(27, 0).?.duty.job;
    const b = s.ops.at(27, 1).?.duty.job;
    if (a.task == .mow and b.task == .mow) try t.expect(services.blockOf(a.cell) != services.blockOf(b.cell));
    const m = &park.world.get().map;
    const cut = for (m.upkeep.cuts.values, 0..) |value, i| {
        if (value > 0) break i;
    } else return error.CutWasNotApplied;
    const n: usize = @intCast(m.n);
    const blocks: usize = @intCast(m.upkeep.blocks);
    const cell: i32 = @intCast((cut % blocks + cut / blocks * n) * 4);
    const length = services.grassLength(s, cell);
    try t.expect(length < 0.02);
    try t.expectEqual(graph, s.input.graph_version);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual(length, services.grassLength(s, cell));
    try t.expect(!services.dirtyGarden(s, cell));
    const day = economy.dayTicks(s.catalog.?.data());
    s.time.tick += day;
    try t.expect(services.dirtyGarden(s, cell));
    s.time.tick += day;
    try t.expectEqual(1, services.grassLength(s, cell));
}

test "rangers wait for a gate, cure before sterilizing, and resume the procedure after a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const wildlife = @import("../wildlife/wildlife.zig");
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    const sick = park.animals.DF.DF_SICK;
    d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) | sick);
    s.population.?.herd.plans[h.index].wild.spay_wanted = true;
    const fee = wildlife.spayCost(s, h);
    const rates = &s.catalog.?.data().settings;
    const total = fee + rates.treat_cost;
    try s.submit(.{ .edit = &.{.{ .tool = .ungate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    for (0..30) |_| try s.step();
    try t.expect(!@import("dispatch_ranger.zig").reserved(s, h));
    try s.submit(.{ .edit = &.{.{ .tool = .gate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    // Dispatch polls once a second and a crew must wait for a clear
    // garage apron. Keep the gate assertion independent of passing traffic.
    const ranger = @import("dispatch_ranger.zig");
    const deadline = s.time.tick + 4 * @import("../../integration/clock.zig").HZ;
    while (s.time.tick < deadline and !ranger.reserved(s, h)) try s.step();
    try t.expect(ranger.reserved(s, h));
    try t.expectError(error.AlreadyDispatched, ops.request(s, .{ .task = .spay, .subject = h }));
    while (s.time.tick < 2400 and s.gates.active.items.len == 0) try s.step();
    try t.expect(s.gates.active.items.len != 0);
    try t.expectEqual(0, s.ops.stats.care);
    while (s.time.tick < 2600 and s.ops.stats.care == 0) try s.step();
    try t.expectEqual(1, s.ops.stats.care);
    try t.expectEqual(0, s.ops.services.totals.sterilized);
    const patient = s.population.?.herd.kernel.dinoRow(h.index);
    try t.expect(@as(u32, @intFromFloat(patient.dflags)) & sick == 0);
    while (s.time.tick < 3600) {
        if (s.ops.orders.items.len != 0 and s.ops.orders.items[0].work.task == .spay and s.ops.orders.items[0].helped) break;
        try s.step();
    }
    try t.expect(s.time.tick < 3600);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < 3950 and s.ops.services.totals.sterilized == 0) try s.step();
    try t.expectEqual(1, s.ops.services.totals.sterilized);
    try t.expectEqual(fee, s.ops.services.totals.spay_cost);
    try t.expectEqual(total, s.ops.stats.work_cost);
    try t.expect(s.population.?.herd.plans[h.index].wild.sterile);
    const expected = total + s.catalog.?.data().settings.tranq_cost;
    try s.submit(.{ .dispatch = .{ .task = .settle, .subject = h } });
    const end = s.time.tick + 2400;
    while (s.time.tick < end and s.ops.services.rangers.settled == 0) try s.step();
    try t.expectEqual(1, s.ops.services.rangers.settled);
    try t.expectEqual(0, s.ops.services.totals.recovered);
    try t.expectEqual(park.animals.DS.DS_SLEEP, s.population.?.herd.kernel.dinoRow(h.index).state);
    try t.expectEqual(expected, s.ops.stats.work_cost);
    try t.expectError(error.AlreadyAsleep, s.submit(.{ .dispatch = .{ .task = .settle, .subject = h } }));
    const sleeping = try s.checkpoint(t.allocator);
    defer t.allocator.free(sleeping);
    try resumePark(s, sleeping);
    try t.expectEqual(1, s.ops.services.rangers.billed);
    try ops.validate(s);
}

test "a minor case walks to the clinic with witnesses and resumes without occupying the buggy" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const people = @import("../visitors/visitor_people.zig");
    const travel = @import("../vehicles/vehicle_travel.zig");
    const walk = @import("staff_walk.zig");
    while (s.time.tick < 1200) try s.step();
    s.visits.stats.credit = 100;
    try people.arrivals(s);
    try t.expect(s.visits.parties.items.len > 0);
    const p = &s.visits.parties.items[0];
    const patient = p.leader();
    const witness = p.members[1].handle;
    const clinic = s.ops.at(19, 0).?;
    const m = &park.world.get().map;
    const spot = walk.center(m, clinic.duty.base);
    travel.place(s, p, spot, null);
    for (p.people()) |member| walk.place(s.population.?.registry.get(member.handle).?, spot);
    try t.expect(try ops.emergency(s, patient, .fall));
    try t.expect(!try ops.emergency(s, witness, .heart));
    try s.step();
    try t.expectEqual(19, s.ops.cases.rows.items[0].visit.clinic);
    try t.expect(s.ops.orders.items[0].worker == null);
    try t.expectEqual(.idle, s.ops.at(19, 0).?.duty.phase);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    for (0..16 * @import("../../integration/clock.zig").HZ) |_| try s.step();
    try t.expectEqual(1, s.ops.services.totals.walked);
    try t.expectEqual(0, s.ops.cases.rows.items.len);
    try t.expect(s.visits.feedback.note(witness.index).saw(.treated));
    try ops.validate(s);
}

pub fn firstCouple(s: *sim.Simulation) !@import("../simulation/entities.zig").Handle {
    while (s.time.tick < 1200) try s.step();
    s.visits.stats.credit = 100;
    try @import("../visitors/visitor_people.zig").arrivals(s);
    const p = &s.visits.parties.items[0];
    try t.expect(p.size == 2);
    return p.leader();
}

pub fn helipad(s: *sim.Simulation) !u32 {
    const id = s.buildings.next_id;
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1550 and s.ops.at(id, 0) == null) try s.step();
    try t.expect(s.ops.at(id, 0) != null);
    try t.expectEqual(.helicopter, s.ops.at(id, 0).?.duty.post.role);
    return id;
}

test "a helicopter carries a critical case to the mainland and resumes in the air" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try helipad(s);
    try s.submit(.{ .demolish = 19 });
    const h = try firstCouple(s);
    try t.expect(try ops.emergency(s, h, .heart));
    while (s.time.tick < 2500) {
        const a = s.ops.at(id, 0).?;
        if (a.duty.seats != 0 and a.flight.stage == .cruising) break;
        try s.step();
    }
    const a = s.ops.at(id, 0).?;
    try t.expectEqual(.coast, a.flight.landing);
    try t.expectEqual(2, a.duty.seats);
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = id }));
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    // When the patient is safe the empty return flight can be taken
    // over too, without reopening the call or starting a new engine.
    const craft = a.duty.person;
    while (s.time.tick < 3100 and s.ops.find(craft).?.duty.job.order != 0) try s.step();
    try t.expectEqual(.returning, s.ops.find(craft).?.duty.phase);
    try s.submit(.{ .owner = .{ .take = craft } });
    try t.expectEqual(.fly, s.owner.mode);
    try t.expectEqual(0, s.ops.find(craft).?.duty.job.order);
    try ops.validate(s);
    try resumePark(s, saved);
    const until = s.time.tick + 1000;
    while (s.time.tick < until) try s.step();
    const digest = try s.digest(t.allocator);
    try resumePark(s, saved);
    while (s.time.tick < until) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));
    try t.expectEqual(1, s.ops.services.totals.flown);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(.idle, s.ops.at(id, 0).?.duty.phase);
    try t.expectEqual(0, s.ops.at(id, 0).?.duty.seats);
    try ops.validate(s);
}

test "a rescue guard holds the animal through a save and finishes when the breach closes" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const wildlife = @import("../wildlife/wildlife.zig");
    const edit = @import("../../world/edit.zig");
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try t.expect(wildlife.sedate(s, h));
    try edit.damageFence(s, edge, 3000);
    try t.expect(wildlife.escaped(s, h));
    const id = try ops.request(s, .{ .task = .rescue, .subject = h });
    while (s.time.tick < 2300 and !s.ops.request(id).?.helped) try s.step();
    const prior = s.ops.request(id).?;
    try t.expect(prior.helped);
    const worker = prior.worker.?;
    const deadline = s.time.tick + 2;
    prior.deadline = deadline;
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < deadline + 45) try s.step();
    const active = s.ops.request(id) orelse return error.GuardAbandonedPatient;
    try t.expect(active.worker.?.eql(worker) and active.deadline > s.time.tick);
    try t.expectEqual(@as(u64, 0), s.ops.stats.expired);
    const rescued = s.ops.services.totals.rescued;
    const transfers = s.ops.services.totals.recovered;
    const billed = s.ops.services.rangers.billed;
    try t.expect(try @import("operation_fence.zig").mend(s, @intCast(edge.id())));
    try t.expect(!wildlife.escaped(s, h));
    try s.step();
    try t.expect(s.ops.request(id) == null);
    try t.expect(s.ops.services.totals.rescued > rescued);
    try t.expectEqual(transfers, s.ops.services.totals.recovered);
    try t.expectEqual(billed, s.ops.services.rangers.billed);
    try t.expectEqual(0, s.ops.stats.expired);
    try ops.validate(s);
}

test "a rescue crew clears a sleeper from the breach before waiting for repairs" {
    for ([_]bool{ false, true }) |by_air| {
        var f = try Park.init();
        defer f.deinit();
        const s = &f.s;
        if (by_air) {
            _ = try helipad(s);
            try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
        }
        const wildlife = @import("../wildlife/wildlife.zig");
        const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
        const h = s.population.?.registry.handle(.dinosaur, 0).?;
        try @import("../../world/edit.zig").damageFence(s, edge, 3000);
        try t.expect(wildlife.sedate(s, h) and wildlife.load(s, h));
        const tile = 51 * 128 + 62;
        try t.expect(wildlife.unload(s, h, tile));
        try t.expectEqual(tile, @import("staff_walk.zig").cell(&park.world.get().map, s.population.?.registry.get(h).?));
        try t.expect(wildlife.escaped(s, h) and !wildlife.canReturnHome(s, h));
        const id = try ops.request(s, .{ .task = .rescue, .subject = h });
        while (s.time.tick < 3500 and (s.ops.request(id) != null or s.ops.mended == 0)) try s.step();
        try t.expectEqual(1, s.ops.mended);
        try t.expect(!wildlife.escaped(s, h));
        // The same breach may have exposed other dinosaurs too.
        var completed: u32 = 0;
        while (s.events.pop()) |event| {
            if (event.kind == .work_done and event.value == id) completed += 1;
        }
        try t.expectEqual(1, completed);
        try t.expectEqual(0, s.ops.stats.expired);
        try ops.validate(s);
    }
}

test "an unanswered rescue still expires without a crew" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    const wildlife = @import("../wildlife/wildlife.zig");
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try t.expect(wildlife.sedate(s, h) and wildlife.load(s, h));
    try t.expect(wildlife.unload(s, h, 12 * 128 + 48));
    const id = try ops.request(s, .{ .task = .rescue, .subject = h });
    s.ops.request(id).?.deadline = s.time.tick + 2;
    for (0..4) |_| try s.step();
    try t.expect(s.ops.request(id) == null);
    try t.expectEqual(1, s.ops.stats.expired);
    try t.expectEqual(0, s.ops.services.totals.rescued);
    try ops.validate(s);
}

test "only an empty parked safari jeep leaves the station clear for fence repairs" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const garage = @import("../vehicles/vehicle_garage.zig");
    const a = s.ops.at(s.ops.stations.items[0].lot, 0).?;
    const h = a.duty.person;
    const e = s.population.?.registry.get(h).?;
    try t.expect(garage.parkedAtPost(s, h, e));
    a.duty.seats = 1;
    try t.expect(!garage.parkedAtPost(s, h, e));
    a.duty.seats = 0;
    e.x += 2;
    try t.expect(!garage.parkedAtPost(s, h, e));
    e.x -= 2;
    e.vx = 1;
    try t.expect(!garage.parkedAtPost(s, h, e));
}

test "a rescue crew losing its destination after pickup keeps the same call" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const pad = try helipad(s);
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    const wildlife = @import("../wildlife/wildlife.zig");
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try t.expect(wildlife.sedate(s, h) and wildlife.load(s, h));
    try t.expect(wildlife.unload(s, h, 12 * 128 + 48));
    const id = try ops.request(s, .{ .task = .rescue, .subject = h });
    while (s.time.tick < 2500 and s.ops.at(pad, 0).?.duty.phase != .delivering) try s.step();
    const pilot = s.ops.at(pad, 0).?;
    try t.expectEqual(.delivering, pilot.duty.phase);
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    try @import("../../world/edit.zig").damageFence(s, edge, 3000);
    try t.expect(!wildlife.canReturnHome(s, h));
    try @import("dispatch.zig").rejoin(s, pilot);
    try t.expectEqual(.working, pilot.duty.phase);
    try t.expect(wildlife.escaped(s, h));
    try t.expectEqual(id, pilot.duty.job.order);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expect(try @import("operation_fence.zig").mend(s, @intCast(edge.id())));
    while (s.time.tick < 3500 and s.ops.request(id) != null) try s.step();
    try t.expect(s.ops.request(id) == null);
    try t.expect(!wildlife.escaped(s, h));
    try t.expectEqual(1, s.ops.services.totals.recovered);
    try t.expectEqual(0, s.ops.stats.expired);
    try ops.validate(s);
}

test "air rescue returns a sleeping escapee through a save without a ground vehicle" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try helipad(s);
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    const wildlife = @import("../wildlife/wildlife.zig");
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try t.expect(wildlife.sedate(s, h));
    try t.expect(wildlife.load(s, h));
    try t.expect(wildlife.unload(s, h, 12 * 128 + 48));
    try t.expect(wildlife.escaped(s, h));
    try t.expect(wildlife.canReturnHome(s, h));
    while (s.time.tick < 2500 and s.ops.at(id, 0).?.duty.phase != .delivering) try s.step();
    try t.expectEqual(.delivering, s.ops.at(id, 0).?.duty.phase);
    try t.expect(s.population.?.herd.kernel.dinoRow(h.index).has(park.spatial.CARRIED));
    s.ops.request(s.ops.at(id, 0).?.duty.job.order).?.deadline = s.time.tick + 1;
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    // Take the controls with a loaded sling, then ask the pilot to
    // complete the same delivery. The response deadline is already met.
    const craft = s.ops.at(id, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = craft } });
    try s.step();
    try t.expectEqual(.delivering, s.ops.find(craft).?.duty.phase);
    try t.expect(s.population.?.herd.kernel.dinoRow(h.index).has(park.spatial.CARRIED));
    try ops.validate(s);
    try s.submit(.{ .owner = .pilot });
    while (s.time.tick < 3350 and s.owner.mode == .ride) try s.step();
    try t.expectEqual(.fly, s.owner.mode);
    try t.expectEqual(1, s.ops.services.totals.recovered);
    try ops.validate(s);
    try resumePark(s, saved);
    while (s.time.tick < 3350 and s.ops.at(id, 0).?.duty.phase != .idle) try s.step();
    try t.expectEqual(1, s.ops.services.totals.recovered);
    try t.expect(!s.population.?.herd.kernel.dinoRow(h.index).has(park.spatial.CARRIED));
    try t.expect(!wildlife.escaped(s, h));
    try t.expect(@import("../buildings/construction.zig").exhibited(s, h.index));
    try ops.validate(s);
}

test "cutting a road with the stops intact interrupts an occupied bus and repair restores service" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const people = @import("../visitors/visitor_people.zig");
    const h = try firstCouple(s);
    const p = &s.visits.parties.items[0];
    s.visits.graph.search(people.cell(s, p), .guest);
    const goal = s.network.stop(33).?.walk;
    try t.expect(try @import("../vehicles/bus_service.zig").takeGuest(s, p, .{ .cell = goal }, false));
    while (s.time.tick < 3400 and s.population.?.registry.get(h).?.vehicle == null) try s.step();
    const carrier = s.population.?.registry.get(h).?.vehicle orelse return error.MissedBus;
    try t.expectError(error.PatientUnavailable, ops.request(s, .{ .task = .medical, .subject = h }));
    const trips = s.ops.stats.boardings;
    const reroutes = s.ops.stats.reroutes;
    try s.submit(.{ .edit = &.{.{ .tool = .remove_road, .x = 80, .z = 44, .width = 4, .depth = 4 }} });
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expect(s.ops.find(carrier).?.duty.seats >= 2);
    try s.step();
    try t.expect(s.buildings.get(32) != null and s.buildings.get(33) != null);
    try t.expect(s.network.transfer(32, 33) == null);
    try t.expectEqual(0, s.ops.find(carrier).?.duty.seats);
    try t.expect(s.ops.stats.reroutes > reroutes);
    const guest = s.population.?.registry.get(h).?;
    try t.expect(guest.vehicle == null and guest.visible);
    try ops.validate(s);
    try s.submit(.{ .edit = &.{.{ .tool = .road, .x = 80, .z = 44, .width = 4, .depth = 4 }} });
    try s.step();
    try t.expect(s.network.transfer(32, 33) != null);
    const until = s.time.tick + 3500;
    while (s.time.tick < until and s.ops.stats.boardings == trips) try s.step();
    try t.expect(s.ops.stats.boardings > trips);
    try ops.validate(s);
}

test "a fatality while fleeing compensates once, promotes the surviving partner and reloads" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try firstCouple(s);
    const p = &s.visits.parties.items[0];
    const survivor = p.members[1].handle;
    p.phase = .leaving;
    const before = s.economy.?.cash;
    try t.expect(try ops.fatality(s, h));
    try t.expect(!try ops.fatality(s, h));
    try t.expectEqual(before - s.catalog.?.data().settings.death_compensation, s.economy.?.cash);
    try t.expectEqual(1, s.ops.services.totals.lost);
    try t.expect(p.leader().eql(survivor));
    try t.expect(s.population.?.registry.get(survivor).?.leader == null);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual(1, s.visits.stats.departures);
    try ops.validate(s);
}

test "an off-duty visit earns the posted price once across a save during the stay" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const entry = s.buildings.get(6).?;
    const key = entry.definition(s.catalog.?.data()).id;
    try s.submit(.{ .price = .{ .key = key, .value = 47 } });
    const till = s.economy.?.cash;
    const prior = s.visits.stats.spent;
    const paid = s.ops.services.outing_sales;
    const a = s.ops.at(18, 0).?;
    const roster = @import("staff_roster.zig");
    const door = roster.door(s, entry.id);
    const h = try s.population.?.registry.create(.staff, .{ .role = .commuter, .number = roster.number(a.duty.post, a.duty.shift ^ 1) });
    const walk = @import("staff_walk.zig");
    walk.place(s.population.?.registry.get(h).?, walk.center(&park.world.get().map, door));
    a.duty.change = .{ .person = h, .coming = false, .started = s.time.tick, .target = door };
    a.outing = .{ .venue = entry.id, .goal = door };
    s.ops.stats.commuters += 1;
    s.ops.services.outings += 1;
    try s.step();
    const staying = s.ops.at(18, 0).?.outing;
    try t.expect(staying.until > s.time.tick);
    try t.expectEqual(till + 47, s.economy.?.cash);
    try t.expectEqual(prior + 47, s.visits.stats.spent);
    try t.expectEqual(paid + 47, s.ops.services.outing_sales);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < staying.until) try s.step();
    try t.expect(!s.ops.at(18, 0).?.outing.active());
    try t.expectEqual(paid + 47, s.ops.services.outing_sales);
    try ops.validate(s);
}

test "a garage crew backs out, completes its job and docks nose first through two restarts" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const garage = @import("../vehicles/vehicle_garage.zig");
    const records = @import("operation_records.zig");
    for ([_]u32{ 29, 30 }) |lot| {
        for (0..2) |i| {
            const d = &s.ops.at(lot, @intCast(i)).?.duty;
            const e = s.population.?.registry.get(d.person).?;
            const bay = garage.forPost(s, d.post).?;
            try t.expect(e.visible and bay.parked(e));
            try t.expectApproxEqAbs(bay.heading, d.motor.yaw, 1e-6);
            try t.expect(garage.parkedAtPost(s, d.person, e));
        }
    }
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1800 and s.ops.orders.items[0].worker == null) try s.step();
    const h: records.Handle = s.ops.orders.items[0].worker.?;
    const bay = garage.forPost(s, s.ops.find(h).?.duty.post).?;
    while (s.time.tick < 1800 and s.ops.find(h).?.garage.through < 2) try s.step();
    const truck = s.population.?.registry.get(h).?;
    try t.expectEqual(.reversing, s.ops.find(h).?.garage.stage);
    try t.expect(truck.x < bay.spot.x and truck.vx < 0);
    try t.expectApproxEqAbs(bay.spot.z, truck.z, 1e-6);
    try t.expectApproxEqAbs(bay.heading, s.ops.find(h).?.duty.motor.yaw, 1e-6);
    try t.expect(!garage.parkedAtPost(s, h, truck));
    const reverse = try s.checkpoint(t.allocator);
    defer t.allocator.free(reverse);
    try resumePark(s, reverse);
    // The crew parks on the verge across the road and walks farther.
    while (s.time.tick < 3100 and s.ops.find(h).?.garage.stage != .docking) try s.step();
    try t.expectEqual(.docking, s.ops.find(h).?.garage.stage);
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expect(s.ops.find(h).?.garage.alignment == null);
    for (0..10) |_| try s.step();
    const docking = try s.checkpoint(t.allocator);
    defer t.allocator.free(docking);
    const until = s.time.tick + 350;
    while (s.time.tick < until) try s.step();
    const digest = try s.digest(t.allocator);
    try resumePark(s, docking);
    while (s.time.tick < until) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));
    try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
    const parked = s.population.?.registry.get(h).?;
    try t.expect(garage.parkedAtPost(s, h, parked));
    try t.expectApproxEqAbs(bay.heading, s.ops.find(h).?.duty.motor.yaw, 1e-6);
    try ops.validate(s);
}

test "owner driver backs out of both crew garages and can brake or turn once clear" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    // Keep the road past the apron clear at different clock speeds.
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const ride = @import("../player/owner_ride.zig");
    const garage = @import("../vehicles/vehicle_garage.zig");
    const initial = try s.checkpoint(t.allocator);
    defer t.allocator.free(initial);
    for ([_]u32{ 29, 30 }) |lot| {
        try resumePark(s, initial);
        const d = s.ops.at(lot, 0).?.duty;
        const h = d.person;
        const bay = garage.forPost(s, d.post).?;
        try s.submit(.{ .owner = .{ .take = h } });
        try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 20 } } });
        for (0..20) |_| try s.step();
        const body = s.population.?.registry.get(h).?;
        try t.expectApproxEqAbs(bay.heading, s.owner.driver_yaw, 1e-5);
        try t.expectApproxEqAbs(bay.spot.x, body.x, 0.02);
        try t.expectApproxEqAbs(bay.spot.z, body.z, 0.02);
        try s.submit(.{ .owner = .{ .move = .{ .forward = -1, .ticks = 50 } } });
        for (0..35) |_| try s.step();
        try t.expect(s.owner.velocity < -3 and s.owner.travelled > 6.5);
        try t.expectApproxEqAbs(bay.heading, s.owner.driver_yaw, 1e-5);
        const previous = ride.pose(s, body, 0);
        const halfway = ride.pose(s, body, 0.5);
        try t.expectApproxEqAbs(0.5 * (body.x + previous.base[0]), halfway.base[0], 1e-6);
        try t.expectApproxEqAbs(0.5 * (body.z + previous.base[2]), halfway.base[2], 1e-6);
        const before = s.owner.velocity;
        try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .side = -1, .ticks = 20 } } });
        for (0..4) |_| try s.step();
        try t.expect(s.owner.velocity > before and s.owner.velocity < 0);
        try t.expect(park.map.wrapPi(s.owner.driver_yaw - bay.heading) < -0.01);
        const saved = try s.checkpoint(t.allocator);
        defer t.allocator.free(saved);
        for (0..10) |_| try s.step();
        const digest = try s.digest(t.allocator);
        try resumePark(s, saved);
        for (0..10) |_| try s.step();
        try t.expectEqualDeep(digest, try s.digest(t.allocator));
    }
}

test "owner driver controls stay in real seconds at every park speed and while paused" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    // Keep the road past the apron clear at different clock speeds.
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const h = s.ops.at(29, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    const initial = try s.checkpoint(t.allocator);
    defer t.allocator.free(initial);
    const tick = s.time.tick;
    var distance: f64 = 0;
    for ([_]u8{ 1, 2, 4, 0 }) |speed| {
        try resumePark(s, initial);
        try s.time.setSpeed(speed);
        var paused: @import("../player/owner_ride.zig").PausedDrive = .{};
        const steer = @import("../player/owner.zig").steer;
        try steer(s, .{ .forward = -1, .ticks = 900, .yaw = s.owner.yaw });
        try paused.update(s, 100_000_000, false);
        try t.expectEqual(@as(f64, 0), s.owner.travelled);
        const fps: u32 = if (speed == 4) 30 else if (speed == 2) 144 else 60;
        for (0..fps * 2) |frame| {
            const elapsed = sim.frameDuration(frame, fps);
            try paused.update(s, elapsed, true);
            try s.playerFrame(elapsed);
        }
        if (speed == 1) distance = s.owner.travelled;
        try t.expect(distance > 4);
        try t.expectApproxEqAbs(distance, s.owner.travelled, 1e-9);
        try t.expectEqual(tick + 30 * speed, s.time.tick);
        if (speed == 0) {
            try steer(s, .{ .ticks = 8, .yaw = s.owner.yaw });
            try paused.update(s, 50_000_000, false);
            try paused.update(s, 50_000_000, true);
            try t.expectApproxEqAbs(distance, s.owner.travelled, 1e-9);
            const saved = try s.checkpoint(t.allocator);
            defer t.allocator.free(saved);
            try resumePark(s, saved);
            try t.expect(s.time.paused);
            try t.expectApproxEqAbs(distance, s.owner.travelled, 1e-9);
        }
    }
}

test "owner driver asks for a gate while reversing and stops at its leaves until clear" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const h = s.ops.at(29, 0).?.duty.person;
    const m = &park.world.get().map;
    const body = s.population.?.registry.get(h).?;
    const fence = 79 * m.cellSize();
    const z = 44 * m.cellSize();
    const x = fence + 6;
    @import("staff_walk.zig").place(body, .{ .x = x, .z = z, .y = m.roadY(x, z) });
    s.ops.find(h).?.duty.motor.yaw = std.math.pi / 2.0;
    try s.submit(.{ .owner = .{ .take = h } });
    s.owner.velocity = -8;
    try s.submit(.{ .owner = .{ .move = .{ .forward = -1, .ticks = 75 } } });
    for (0..15) |_| try s.step();
    const amount = s.gates.amount(79, 43, true);
    try t.expect(amount > 0 and amount < 0.92);
    try t.expect(body.x > fence + 2.1 and body.x < fence + 2.6);
    try t.expect(@abs(s.owner.velocity) < 0.5);
    for (0..40) |_| try s.step();
    try t.expect(s.gates.amount(79, 43, true) >= 0.92);
    try t.expect(body.x < fence - 2.1);
}

test "owner driver sees people at either flank but can pull away from the cab door" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 0 } });
    const h = s.ops.at(30, 0).?.duty.person;
    const reg = &s.population.?.registry;
    const body = reg.get(h).?;
    const walk = @import("staff_walk.zig");
    const person = reg.get(reg.handle(.staff, 0).?).?;
    const m = &park.world.get().map;
    walk.place(body, .{ .x = 164, .z = 120, .y = m.roadY(164, 120) });
    s.ops.find(h).?.duty.motor.yaw = 0;
    try s.submit(.{ .owner = .{ .take = h } });
    s.time.pause();
    person.visible = true;
    person.vehicle = null;
    var paused: @import("../player/owner_ride.zig").PausedDrive = .{};
    for ([_]f64{ 1, -1 }) |sign| {
        const start = body.z;
        walk.place(person, .{ .x = body.x + (body.half_width + 0.25) * sign, .z = start + 6 * sign, .y = body.y });
        try @import("../player/owner.zig").steer(s, .{ .forward = sign, .ticks = 900 });
        for (0..25) |_| try paused.update(s, 100_000_000, true);
        try t.expect((body.z - start) * sign > 1);
        try t.expect((person.z - body.z) * sign > 2.9);
        try t.expect(@abs(s.owner.velocity) < 0.2);
        person.z = body.z + sign;
        for (0..5) |_| try paused.update(s, 100_000_000, true);
        try t.expect(s.owner.velocity * sign > 1);
    }
}

test "owner manual control keeps the post, freezes its automatic assignment and resumes after handback" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const manual = @import("../vehicles/vehicle_manual.zig");
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try s.step();
    const h = s.ops.orders.items[0].worker.?;
    try manual.take(s, h);
    s.owner.mode = .drive;
    s.owner.vehicle = h;
    const body = s.population.?.registry.get(h).?;
    const x = body.x;
    const z = body.z;
    var buf: [128]u8 = undefined;
    _ = manual.prompt(s, h, &buf);
    try t.expect(!manual.canTake(s, h));
    try t.expectError(error.NoWorkHere, manual.work(s, h));
    try ops.before(s);
    try t.expectEqual(x, body.x);
    try t.expectEqual(z, body.z);
    try t.expect(s.ops.orders.items[0].worker.?.eql(h));
    try ops.validate(s);
    try manual.handBack(s, h);
    s.owner = .{};
    while (s.time.tick < 2600 and s.ops.orders.items.len != 0) try s.step();
    try t.expectEqual(1, s.ops.stats.repaired);
    try ops.validate(s);
}

test "owner manual airlift carries a critical case beyond the coast through a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const manual = @import("../vehicles/vehicle_manual.zig");
    const id = try helipad(s);
    try s.submit(.{ .demolish = 19 });
    const h = s.ops.at(id, 0).?.duty.person;
    const guest = try firstCouple(s);
    const patient = s.population.?.registry.read(guest).?;
    try manual.take(s, h);
    s.owner = .{ .mode = .fly, .lot = id, .vehicle = h };
    const e = s.population.?.registry.get(h).?;
    e.x = patient.x;
    e.z = patient.z;
    e.y = park.world.get().map.groundY(e.x, e.z);
    try t.expect(try ops.emergency(s, guest, .heart));
    try manual.work(s, h);
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    e.x = -75;
    e.z = -80;
    e.y = 30;
    s.owner.x = e.x;
    s.owner.y = e.y;
    s.owner.z = e.z;
    manual.follow(s, h);
    try s.step();
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try manual.work(s, h);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.flown);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try manual.handBack(s, h);
    s.owner = .{};
    try ops.validate(s);
}

test "owner manual care, sterilization, transport and repairs use automatic prices once" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const manual = @import("../vehicles/vehicle_manual.zig");
    const wild = @import("../wildlife/wildlife.zig");
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const row = s.population.?.herd.kernel.dinoRow(h.index);
    row.dflags = @floatFromInt(@as(u32, @intFromFloat(row.dflags)) | park.animals.DF.DF_SICK);
    s.population.?.herd.plans[h.index].wild.spay_wanted = true;
    const fee = wild.spayCost(s, h);
    const rates = &s.catalog.?.data().settings;
    const initial = s.ops.stats.work_cost;
    const ranger = for (s.ops.actors.items) |*a| {
        if (a.duty.post.role == .ranger) break a.duty;
    } else return error.NoRangers;
    try manual.take(s, ranger.person);
    s.owner = .{ .mode = .drive, .lot = ranger.post.lot, .vehicle = ranger.person };
    const e = s.population.?.registry.get(ranger.person).?;
    e.x = row.x;
    e.y = row.y;
    e.z = row.z;
    try manual.work(s, ranger.person);
    try t.expectEqual(1, s.ops.stats.care);
    try manual.work(s, ranger.person);
    try t.expectEqual(1, s.ops.services.totals.sterilized);
    try manual.work(s, ranger.person);
    try t.expectEqual(1, s.ops.services.rangers.settled);
    try manual.work(s, ranger.person);
    try t.expect(row.has(park.spatial.CARRIED));
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    const expected = initial + fee + rates.treat_cost + rates.tranq_cost + rates.fix_cost;
    try resumePark(s, saved);
    try manual.work(s, ranger.person);
    try t.expect(!s.population.?.herd.kernel.dinoRow(h.index).has(park.spatial.CARRIED));
    try manual.handBack(s, ranger.person);
    s.owner = .{};
    const mechanic = for (s.ops.actors.items) |*a| {
        if (a.duty.post.role == .maintenance) break a.duty;
    } else return error.NoMechanics;
    try manual.take(s, mechanic.person);
    s.owner = .{ .mode = .drive, .lot = mechanic.post.lot, .vehicle = mechanic.person };
    const shop = &s.buildings.rows.items[s.buildings.index(6).?];
    shop.broken = true;
    const center = @import("dispatch_air.zig").pad(s, shop.id);
    @import("staff_walk.zig").place(s.population.?.registry.get(mechanic.person).?, center);
    try manual.work(s, mechanic.person);
    try t.expect(!shop.broken);
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expectEqual(expected, s.ops.stats.work_cost);
    try ops.validate(s);
}

test "owner manual safari loads the live queue and rejoins the track on a handback immediately after reload" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try firstCouple(s);
    const station = s.ops.stations.items[0];
    const h = s.ops.at(station.lot, 0).?.duty.person;
    try s.submit(.{ .owner = .{ .take = h } });
    const p = &s.visits.parties.items[0];
    try @import("../visitors/visitor_decisions.zig").prepare(s);
    p.goal = .{ .service = .tour, .lot = station.lot, .cell = s.visits.loads.items[s.buildings.index(station.lot).?].door };
    try @import("../visitors/visitor_service.zig").arrived(s, p);
    try s.submit(.{ .owner = .drive });
    try t.expectEqual(2, s.ops.find(h).?.duty.seats);
    try ops.validate(s);
    const initial = try s.checkpoint(t.allocator);
    defer t.allocator.free(initial);
    try s.submit(.{ .owner = .drive });
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try ops.validate(s);
    try resumePark(s, initial);
    const before = try s.digest(t.allocator);
    try @import("staff_roster.zig").ensureRoutes(s);
    try t.expect(s.ops.station(station.lot) != null);
    try t.expect(s.network.stop(33) != null);
    try t.expectEqualDeep(before, try s.digest(t.allocator));
    try resumePark(s, initial);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.foot, s.owner.mode);
    while (s.time.tick < 3150 and s.ops.find(h).?.duty.seats != 0) try s.step();
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try t.expectEqual(1, s.ops.stats.tours);
    try ops.validate(s);
}

test "owner encouragement accelerates a responding crew until the end of the day through a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const owner = @import("../player/owner.zig");
    const effort = @import("staff_effort.zig");
    const clock = @import("../../integration/clock.zig");
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try s.step();
    const h = s.ops.orders.items[0].worker.?;
    while (s.time.tick < 2700 and s.ops.find(h).?.duty.phase != .working) try s.step();
    const duty = &s.ops.find(h).?.duty;
    try t.expectEqual(.working, duty.phase);
    const start = s.time.tick;
    try t.expectEqual(start + 6 * clock.HZ, duty.until);
    const e = s.ops.find(h).?.crew;
    try t.expectEqual(.working, e.stage);
    try t.expect(!@import("../vehicles/vehicle_manual.zig").canTake(s, h));
    s.owner = .{ .mode = .foot, .x = e.x, .y = e.y, .z = e.z };
    const target = @import("../player/interaction.zig").target(s).?;
    try t.expectEqual(.worker, target.kind);
    var line: [100]u8 = undefined;
    const who = @import("../simulation/people_names.zig").staff(s, h).?;
    var expected: [112]u8 = undefined;
    try t.expectEqualStrings(try std.fmt.bufPrint(&expected, "U   Talk to {s} {s}", .{ who.first, who.last }), target.promptKeys(&line, "U", "Y"));
    var event = @import("../simulation/events.zig").Event{ .tick = start, .kind = .owner };
    try owner.apply(s, .use, 1, &event);
    try t.expect(event.subject.?.eql(h));
    try t.expectEqualStrings("crew_fresh", event.detail);
    try owner.apply(s, .use, 2, &event);
    try t.expectEqualStrings("crew_talk", event.detail);
    const expires = effort.dayEnd(s);
    try t.expect(expires > start + 120 * clock.HZ);
    try t.expectEqual((expires - s.time.tick + clock.HZ - 1) / clock.HZ, effort.remaining(s, h));
    try t.expectApproxEqAbs(1.3 * clock.TICK, effort.tick(s, h), 1e-10);
    try owner.apply(s, .map, 3, &event);
    for (0..30) |_| try s.step();
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual((expires - s.time.tick + clock.HZ - 1) / clock.HZ, effort.remaining(s, h));
    while (s.ops.stats.repaired == 0 and s.time.tick < start + 100) try s.step();
    const elapsed = s.time.tick - start;
    try t.expect(elapsed >= 69 and elapsed <= 70);
    try t.expect(s.owner.boosted(h, expires - 1));
    try t.expect(!s.owner.boosted(h, expires));
    try ops.validate(s);
}

fn atEntrance(s: *sim.Simulation, lot: u32, cell: i32) !void {
    const m = &park.world.get().map;
    const here = @import("staff_walk.zig").center(m, cell);
    const e = s.buildings.get(lot).?;
    const width, const depth = e.size(s.catalog.?.data());
    const x = m.cellSize() * (@as(f64, @floatFromInt(e.site.x)) + 0.5 * @as(f64, @floatFromInt(width)));
    const z = m.cellSize() * (@as(f64, @floatFromInt(e.site.z)) + 0.5 * @as(f64, @floatFromInt(depth)));
    try s.submit(.{ .owner = .{ .place = .{ .x = here.x, .z = here.z, .yaw = std.math.atan2(x - here.x, z - here.z) } } });
}

test "owner passenger cannot board or step out at a traffic halt" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const a = for (s.ops.actors.items) |*actor| {
        if (actor.duty.post.role == .bus) break actor;
    } else return error.NoBus;
    const h = a.duty.person;
    const e = s.population.?.registry.get(h).?;
    e.visible = true;
    e.vx = 0;
    e.vz = 0;
    a.duty.phase = .driving;
    try t.expectError(error.WaitForStop, s.submit(.{ .owner = .{ .board = h } }));
    a.duty.phase = .calling;
    a.duty.stop = 33;
    try s.submit(.{ .owner = .{ .board = h } });
    a.duty.phase = .driving;
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.ride, s.owner.mode);
    a.duty.phase = .calling;
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.foot, s.owner.mode);
}

test "owner passenger waits at a real stop, looks around, saves, rides and gets off at a platform" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const interaction = @import("../player/interaction.zig");
    const stop = s.network.stop(33).?;
    try atEntrance(s, stop.id, stop.walk);
    try t.expectEqual(.stop, (interaction.target(s) orelse return error.MissedStop).kind);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(stop.id, s.owner.lot);
    const yaw = s.owner.yaw;
    try s.submit(.{ .owner = .{ .move = .{ .yaw = 0.1, .pitch = 0.2 } } });
    try s.step();
    const hint = interaction.target(s).?;
    try t.expectEqual(.waiting, hint.kind);
    var line: [96]u8 = undefined;
    try t.expectEqualStrings("Waiting for a bus    •    Move or press R to cancel", hint.promptKeys(&line, "R", "E"));
    try t.expectError(error.BuildingInUse, s.submit(.{ .demolish = stop.id }));
    try t.expectError(error.BuildingInUse, s.submit(.{ .relocate = .{ .id = stop.id, .x = 79, .z = 71, .rotation = 1 } }));
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(0, s.owner.lot);
    try s.submit(.{ .owner = .{ .move = .{ .yaw = yaw } } });
    try s.submit(.{ .owner = .use });
    try t.expectEqual(stop.id, s.owner.lot);
    try s.submit(.{ .owner = .{ .move = .{ .side = -1 } } });
    try t.expectEqual(0, s.owner.lot);
    try resumePark(s, saved);
    try t.expectEqual(stop.id, s.owner.lot);
    while (s.time.tick < 3500 and s.owner.mode != .ride) try s.step();
    try t.expectEqual(.ride, s.owner.mode);
    const h = s.owner.vehicle.?;
    try t.expectEqual(stop.id, s.ops.find(h).?.duty.stop);
    // Leaving Walk mode mid-ride releases only the owner's spare seat.
    while (s.time.tick < 4500 and @abs(s.owner.velocity) <= 1) try s.step();
    try t.expect(@abs(s.owner.velocity) > 1);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.ride, s.owner.mode);
    const moving = try s.checkpoint(t.allocator);
    defer t.allocator.free(moving);
    const before = s.ops.find(h).?.duty;
    try s.submit(.{ .owner = .map });
    try t.expectEqual(.map, s.owner.mode);
    try t.expect(s.owner.vehicle == null and s.owner.lot == 0);
    try t.expectEqualDeep(before, s.ops.find(h).?.duty);
    const overhead = try s.checkpoint(t.allocator);
    defer t.allocator.free(overhead);
    try resumePark(s, overhead);
    try t.expectEqual(.map, s.owner.mode);
    try s.step();
    try t.expect(s.ops.find(h).?.duty.motor.speed > 0);
    try resumePark(s, moving);
    while (s.time.tick < 5200) {
        const current = &s.ops.find(h).?.duty;
        if (current.phase == .calling and current.stop != stop.id) break;
        try s.step();
    }
    const d = &s.ops.find(h).?.duty;
    try t.expectEqual(.calling, d.phase);
    try t.expect(d.stop != stop.id);
    const destination = s.network.stop(d.stop).?;
    const aboard = try s.checkpoint(t.allocator);
    defer t.allocator.free(aboard);
    try resumePark(s, aboard);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.foot, s.owner.mode);
    const here = @import("staff_walk.zig").center(&park.world.get().map, destination.walk);
    try t.expectApproxEqAbs(here.x, s.owner.x, 0.01);
    try t.expectApproxEqAbs(here.z, s.owner.z, 0.01);
    try ops.validate(s);
}

test "owner passenger starts a solo safari through the office, reloads and returns to the path" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const station = s.ops.stations.items[0];
    const h = s.ops.at(station.lot, 0).?.duty.person;
    const door = @import("../buildings/construction.zig").door(s.buildings.get(station.lot).?, s.catalog.?.data(), s.time.tick);
    try t.expect(door >= 0);
    try atEntrance(s, station.lot, door);
    const interaction = @import("../player/interaction.zig");
    try t.expectEqual(.station, (interaction.target(s) orelse return error.MissedStation).kind);
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.ride, s.owner.mode);
    const start = s.time.tick;
    while (s.time.tick < start + 4 * @import("../../integration/clock.zig").HZ - 1) try s.step();
    try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
    try s.step();
    try t.expectEqual(.touring, s.ops.find(h).?.duty.phase);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    // The guide has started the tour but is still pulling away at a crawl.
    try s.submit(.{ .owner = .use });
    try t.expectEqual(.ride, s.owner.mode);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < 3200 and s.owner.mode == .ride) try s.step();
    try t.expectEqual(.foot, s.owner.mode);
    try t.expectEqual(1, s.ops.stats.tours);
    try t.expectEqual(0, s.ops.stats.safari_guests);
    const here = @import("staff_walk.zig").center(&park.world.get().map, door);
    try t.expectApproxEqAbs(here.x, s.owner.x, 0.01);
    try t.expectApproxEqAbs(here.z, s.owner.z, 0.01);
    try ops.validate(s);
}

test "security escorts track distinct guests near a loose brachiosaur or the giant and stand down" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const first = try firstCouple(s);
    const second = s.visits.parties.items[0].members[1].handle;
    const walk = @import("staff_walk.zig");
    const security = @import("staff_security.zig");
    const duty = @import("staff_duties.zig");
    const dispatch = @import("dispatch.zig");
    const HZ = @import("../../integration/clock.zig").HZ;
    const m = &park.world.get().map;
    const pop = &s.population.?;
    const herd = &pop.herd;
    const reg = &pop.registry;
    const post = for (s.ops.actors.items) |a| {
        if (a.duty.post.role == .guard) break a.duty.post.lot;
    } else return error.NoGuard;
    const one = s.ops.at(post, 0).?;
    const two = s.ops.at(post, 1).?;
    const cart = s.ops.at(post, 2).?;
    for ([_]*@import("operation_records.zig").Actor{ one, two, cart }) |a| {
        a.stop();
        a.duty.job = .{};
        a.duty.phase = .idle;
        a.duty.until = 0;
        @import("staff_roster.zig").parkAt(s, &a.duty, reg.get(a.duty.person).?);
    }
    const leader = reg.get(first).?;
    const partner = reg.get(second).?;
    const at = walk.center(m, @intCast(m.index(60, 18)));
    const next = walk.center(m, @intCast(m.index(56, 18)));
    leader.visible = true;
    partner.visible = true;
    walk.place(leader, at);
    walk.place(partner, next);
    s.visits.graph.search(one.duty.base, .staff);
    try t.expect(security.ward(s, &one.duty) == null);
    const d = herd.kernel.dinoRow(0);
    d.x = at.x;
    d.z = at.z;
    try t.expect(@import("../wildlife/wildlife.zig").escaped(s, reg.handle(.dinosaur, 0).?));
    // This ordinary loose herbivore does not call out a patrol.
    try t.expect(security.ward(s, &one.duty) == null);
    for (herd.ecology.species, 0..) |def, i| {
        if (std.mem.eql(u8, def.id, "brachiosaurus")) herd.plans[0].wild.species = @intCast(i);
    }
    try t.expect(security.ward(s, &one.duty).?.subject.?.eql(first));
    d.state = park.animals.DS.DS_SLEEP;
    try t.expect(security.ward(s, &one.duty) == null);
    s.story.moby = .{ .mode = .rage, .x = at.x, .z = at.z };
    try duty.tick(s, one);
    try duty.tick(s, two);
    try t.expect(one.duty.job.subject.?.eql(first));
    try t.expect(two.duty.job.subject.?.eql(second));
    try dispatch.update(s);
    try t.expect(cart.duty.job.subject.?.eql(first));
    // The cart can coordinate with a walker, the two walkers split up.
    partner.visible = false;
    walk.place(leader, next);
    s.time.tick += 3 * HZ;
    try duty.tick(s, one);
    try dispatch.tick(s, cart);
    try t.expectEqual(walk.cell(m, leader), one.duty.job.cell);
    try t.expectEqual(walk.cell(m, leader), cart.duty.job.cell);
    s.story.moby.mode = .away;
    s.time.tick += 3 * HZ;
    try duty.tick(s, one);
    try dispatch.tick(s, cart);
    try t.expect(one.duty.job.task != .shield and cart.duty.job.task != .shield);
}

pub fn commute(s: *sim.Simulation, h: @import("../simulation/entities.zig").Handle) ?@import("operation_records.zig").Trip {
    for (s.ops.rides.items) |trip| {
        if (trip.commuter != null and trip.commuter.?.eql(h)) return trip;
    }
    return null;
}

pub fn queueRelief(s: *sim.Simulation, group: @import("operation_records.zig").Trip) !@import("../simulation/entities.zig").Handle {
    const roster = @import("staff_roster.zig");
    const walk = @import("staff_walk.zig");
    const goal = s.network.stop(group.final).?.walk;
    const at = s.network.stop(group.board).?.walk;
    const d = &s.ops.at(18, 0).?.duty;
    const reg = &s.population.?.registry;
    const staff = try reg.create(.staff, .{ .role = .commuter, .number = roster.number(d.post, d.shift ^ 1) });
    walk.place(reg.get(staff).?, walk.center(&park.world.get().map, at));
    d.change = .{ .person = staff, .target = goal, .coming = true, .started = s.time.tick, .next_attempt = s.time.tick + 1 };
    s.ops.stats.commuters += 1;
    try s.ops.rides.append(s.allocator, .{ .commuter = staff, .board = group.board, .alight = group.alight, .final = group.final, .line = group.line, .phase = .waiting, .from = s.time.tick, .version = s.input.graph_version });
    return staff;
}

test "a commuter crosses a shuttle doorway through a save with guests and can hand the bus to the owner" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const doors = @import("../vehicles/bus_doors.zig");
    const h = try firstCouple(s);
    const p = &s.visits.parties.items[0];
    s.visits.graph.search(@import("../visitors/visitor_people.zig").cell(s, p), .guest);
    const goal = s.network.stop(33).?.walk;
    try t.expect(try @import("../vehicles/bus_service.zig").takeGuest(s, p, .{ .cell = goal }, false));
    while (s.time.tick < 2200 and s.ops.rides.items[0].phase == .walking) try s.step();
    const group = s.ops.rides.items[0];
    try t.expectEqual(.waiting, group.phase);
    const staff = try queueRelief(s, group);
    const reg = &s.population.?.registry;
    const stop = s.time.tick + 120 * @import("../../integration/clock.zig").HZ;
    while (s.time.tick < stop and commute(s, staff).?.phase != .boarding) try s.step();
    const leg = commute(s, staff).?;
    try t.expectEqual(.boarding, leg.phase);
    const bus = leg.carrier.?;
    const driver = &s.ops.find(bus).?.duty;
    const occupied = driver.seats;
    try t.expect(occupied >= 3);
    try t.expectEqual(.boarding, s.ops.inTransit(group.party).?.phase);
    const manifest = &s.ops.find(bus).?.cabin;
    const seat = for (manifest.places, 0..) |rider, i| {
        if (rider != null and rider.?.eql(h)) break i;
    } else return error.MissingPassenger;
    const first = manifest.crossing[seat].?;
    try t.expect(!first.exiting and first.start >= s.time.tick + doors.swing);
    try t.expect(!manifest.contains(staff));
    try t.expect(reg.get(h).?.vehicle.?.eql(bus));
    try t.expect(reg.get(staff).?.visible and reg.get(staff).?.vehicle == null);
    const x = reg.get(staff).?.x;
    const z = reg.get(staff).?.z;
    try t.expectEqual(0, doors.openness(s, driver));
    for (0..5) |_| try s.step();
    try t.expect(doors.openness(s, driver) > 0 and doors.openness(s, driver) < 1);
    try t.expect(std.math.hypot(reg.get(staff).?.x - x, reg.get(staff).?.z - z) > 0.4);
    try ops.validate(s);
    manifest.crossing[seat].?.exiting = true;
    try t.expectError(error.InvalidBoarding, ops.validate(s));
    manifest.crossing[seat] = first;
    const crossing = try s.checkpoint(t.allocator);
    defer t.allocator.free(crossing);
    const boarded = s.ops.stats.boardings;
    try resumePark(s, crossing);
    try s.submit(.{ .owner = .{ .take = bus } });
    try t.expectEqual(.aboard, commute(s, staff).?.phase);
    try t.expectEqual(.aboard, s.ops.inTransit(group.party).?.phase);
    try t.expectEqual(boarded + 1, s.ops.stats.boardings);
    try t.expect(s.ops.find(bus).?.cabin.crossing[seat] == null);
    try t.expectEqual(occupied, s.ops.find(bus).?.duty.seats);
    try ops.validate(s);
    try resumePark(s, crossing);
    while (s.time.tick < first.start + 4) try s.step();
    const restored = &s.ops.find(bus).?.cabin;
    try t.expectEqualDeep(first, restored.crossing[seat].?);
    try t.expect(first.at(seat, s.time.tick, 1).moving);
    try t.expect(!s.population.?.registry.get(h).?.visible);
    while (s.time.tick < stop + 1200 and commute(s, staff).?.phase == .boarding) try s.step();
    try t.expectEqual(.aboard, commute(s, staff).?.phase);
    const body = s.population.?.registry.get(staff).?;
    try t.expect(body.vehicle.?.eql(bus) and !body.visible);
    while (s.time.tick < stop + 1600 and commute(s, staff).?.phase == .aboard) try s.step();
    try t.expectEqual(.alighting, commute(s, staff).?.phase);
    const exit_at = commute(s, staff).?.from;
    try t.expect(exit_at >= s.time.tick + doors.swing);
    while (s.time.tick < exit_at + 2) try s.step();
    const out = &s.ops.find(bus).?.exiting;
    try t.expect(out.places[seat].?.eql(h) and out.crossing[seat].?.exiting);
    try t.expect(!out.contains(staff));
    const leaving = s.population.?.registry.get(staff).?;
    try t.expect(leaving.visible and leaving.vehicle == null);
    try ops.validate(s);
    const exiting = try s.checkpoint(t.allocator);
    defer t.allocator.free(exiting);
    const end = s.time.tick + 12 * @import("../../integration/clock.zig").HZ;
    while (s.time.tick < end) try s.step();
    try t.expect(commute(s, staff) == null);
    const digest = try s.digest(t.allocator);
    try resumePark(s, exiting);
    while (s.time.tick < end) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));
    try ops.validate(s);
}

pub fn waitingGroup(s: *sim.Simulation, i: usize, from: u32, to: u32) !u32 {
    const p = &s.visits.parties.items[i];
    const route = s.network.transfer(from, to).?;
    const platform = s.network.stop(from).?.walk;
    @import("../vehicles/vehicle_travel.zig").place(s, p, @import("staff_walk.zig").center(&park.world.get().map, platform), null);
    p.goal = .{ .cell = s.network.stop(to).?.walk };
    p.phase = .transit;
    p.queued = s.time.tick;
    p.due = s.time.tick + 120 * @import("../../integration/clock.zig").HZ;
    @import("../visitors/visitor_people.zig").mode(s, p, park.guests.S_WAIT_BUS, 120, false);
    try s.ops.rides.append(s.allocator, .{ .party = p.id, .board = from, .alight = route.alight, .final = to, .line = route.line, .phase = .waiting, .from = s.time.tick, .version = s.input.graph_version });
    return p.id;
}

test "manual bus set-down walks guests and staff out beside a path and through handback" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const walk = @import("staff_walk.zig");
    const doors = @import("../vehicles/bus_doors.zig");
    const manual = @import("../vehicles/vehicle_manual.zig");
    const m = &park.world.get().map;
    const guest = try firstCouple(s);
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 1 } });
    const h = s.ops.at(31, 0).?.duty.person;
    const party = try waitingGroup(s, 0, 32, 33);
    const staff = try queueRelief(s, s.ops.inTransit(party).?.*);
    const at = s.network.stop(32).?;
    var departure = walk.center(m, at.road);
    departure.x += 1;
    walk.place(s.population.?.registry.get(h).?, departure);
    const a = s.ops.find(h).?;
    a.duty.motor.yaw = 0;
    a.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    for (0..180) |_| try s.step();
    try t.expectEqual(.aboard, s.ops.inTransit(party).?.phase);
    try t.expectEqual(.aboard, commute(s, staff).?.phase);
    const paid = s.ops.stats.boardings;
    const requests = manual.requests(s, h);
    try t.expectEqual(33, requests.stop);
    try t.expectEqual(3, requests.aboard);
    try t.expectEqual(3, requests.people);
    try t.expectEqual(1, requests.staff);
    try t.expectEqualStrings("N", requests.direction);
    const loaded = try s.checkpoint(t.allocator);
    defer t.allocator.free(loaded);

    // Nobody asked for this stop. Opening the doors here is still
    // allowed. Accelerating away closes the exchange exactly once.
    try s.submit(.{ .owner = .drive });
    try t.expectEqual(at.walk, a.duty.job.cell);
    try t.expect(doors.holding(s, &a.duty));
    try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 8 } } });
    for (0..8) |_| try s.step();
    try t.expectEqual(-1, a.duty.job.cell);
    try t.expect(!a.occupied());
    try t.expectEqual(paid, s.ops.stats.boardings);
    try ops.validate(s);

    try resumePark(s, loaded);
    try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 66 } } });
    for (0..66) |_| try s.step();
    try t.expectError(error.NoWorkHere, s.submit(.{ .owner = .drive }));
    try s.submit(.{ .owner = .{ .move = .{ .forward = -1, .ticks = 30 } } });
    for (0..44) |_| try s.step();
    const bus = s.ops.find(h).?;
    try t.expect(@import("../vehicles/bus_driver.zig").exchange(s, bus) == null);
    try t.expect(manual.stopped(s));
    const curb = doors.nearby(s.population.?.registry.read(h).?);
    try t.expect(curb >= 0);
    const missed = s.ops.stats.missed;
    try s.submit(.{ .owner = .drive });
    try t.expectEqual(curb, bus.duty.job.cell);
    try t.expectEqual(.alighting, commute(s, staff).?.phase);
    try t.expectEqual(.alighting, s.ops.inTransit(party).?.phase);
    try t.expect(bus.exiting.contains(guest) and bus.cabin.contains(staff));
    var prompt: [128]u8 = undefined;
    try t.expectEqualStrings("Doors open   3 getting off, 0 getting on", manual.prompt(s, h, &prompt));
    try t.expectEqual(0, manual.requests(s, h).aboard);
    try t.expectEqual(missed, s.ops.stats.missed);
    try t.expectError(error.NoWorkHere, s.submit(.{ .owner = .drive }));
    const opening = try s.checkpoint(t.allocator);
    defer t.allocator.free(opening);
    const start = s.time.tick;
    for (0..doors.swing + 1) |_| try s.step();
    try t.expectEqual(1, doors.openness(s, &bus.duty));
    try t.expect(s.population.?.registry.get(staff).?.visible);
    try t.expect(!s.population.?.registry.get(guest).?.visible);
    try ops.validate(s);
    const walking = try s.checkpoint(t.allocator);
    defer t.allocator.free(walking);
    const end = start + 180;
    while (s.time.tick < end) try s.step();
    try t.expect(!bus.occupied() and bus.duty.job.cell == -1);
    try t.expect(s.ops.inTransit(party) == null and commute(s, staff) == null);
    try t.expectEqual(paid, s.ops.stats.boardings);
    try t.expectEqual(missed + 2, s.ops.stats.missed);
    const digest = try s.digest(t.allocator);
    try resumePark(s, walking);
    while (s.time.tick < end) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));

    // A handback directly after loading must set both down on this
    // path, not at the previous stop or the depot.
    try resumePark(s, walking);
    try s.submit(.{ .owner = .use });
    const returned = s.ops.find(h).?;
    try t.expectEqual(-1, returned.duty.job.cell);
    try t.expectEqual(.driving, returned.duty.phase);
    try t.expectEqual(33, returned.duty.next_stop);
    try t.expect(!returned.occupied());
    try t.expectEqual(curb, @import("../visitors/visitor_people.zig").cell(s, s.visits.party(party).?));
    try t.expectEqual(curb, walk.cell(m, s.population.?.registry.read(staff).?));
    try t.expectEqual(.walking, s.visits.party(party).?.phase);
    try t.expectEqual(s.network.stop(33).?.walk, s.visits.party(party).?.goal.cell);
    for (0..60) |_| try s.step();
    try t.expect(@import("../visitors/visitor_people.zig").cell(s, s.visits.party(party).?) != curb);
    try t.expect(walk.cell(m, s.population.?.registry.read(staff).?) != curb);
    try t.expect(s.ops.inTransit(party) == null and commute(s, staff) == null);
    try t.expectEqual(paid, s.ops.stats.boardings);
    try ops.validate(s);

    // Cutting the route doesn't cancel this walk. Removing the chosen
    // tile retargets it locally even if the edit was saved before a tick.
    try resumePark(s, walking);
    try s.submit(.{ .edit = &.{
        .{ .tool = .remove_road, .x = 80, .z = 44, .width = 4, .depth = 4 },
        .{ .tool = .remove_path, .x = @intCast(@mod(curb, m.n)), .z = @intCast(@divTrunc(curb, m.n)) },
    } });
    const edited = try s.checkpoint(t.allocator);
    defer t.allocator.free(edited);
    try resumePark(s, edited);
    try s.step();
    try t.expect(s.network.transfer(32, 33) == null);
    const rerouted = s.ops.find(h).?;
    const replacement = rerouted.duty.job.cell;
    try t.expect(replacement != curb and replacement >= 0);
    try t.expect(doors.holding(s, &rerouted.duty));
    try s.submit(.{ .owner = .use });
    try t.expectEqual(-1, rerouted.duty.job.cell);
    try t.expectEqual(.idle, rerouted.duty.phase);
    try t.expectEqual(replacement, @import("../visitors/visitor_people.zig").cell(s, s.visits.party(party).?));
    try ops.validate(s);

    // Before the staff member steps onto the path it can still be
    // removed altogether. Fall back to a safe entrance in that case.
    try resumePark(s, opening);
    try s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 79, .z = 28, .width = 5, .depth = 10 }} });
    try s.step();
    const canceled = s.ops.find(h).?;
    try t.expectEqual(-1, canceled.duty.job.cell);
    try t.expect(!canceled.occupied());
    try t.expectEqual(missed + 2, s.ops.stats.missed);
    try t.expect(s.population.?.registry.read(guest).?.vehicle == null);
    try ops.validate(s);
}

test "owner shuttle books the opposite party during a live exit and restarts early through a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const first_person = try firstCouple(s);
    try s.submit(.{ .staff = .{ .role = .bus_depot, .count = 1 } });
    const h = s.ops.at(31, 0).?.duty.person;
    const start = try waitingGroup(s, 0, 32, 33);
    const back = try waitingGroup(s, 1, 33, 32);
    const second_person = s.visits.party(back).?.leader();
    const walk = @import("staff_walk.zig");
    const bus = s.population.?.registry.get(h).?;
    // Centre the 2.8 m bus in the 4 m lane. The first road cell alone
    // puts its left flank across the kerb and into the buildings.
    var departure = walk.center(&park.world.get().map, s.network.stop(32).?.road);
    departure.x += 1;
    walk.place(bus, departure);
    const a = s.ops.find(h).?;
    a.duty.motor.yaw = 0;
    a.duty.motor.oriented = true;
    try s.submit(.{ .owner = .{ .take = h } });
    for (0..16) |_| try s.step();
    try t.expectEqual(.boarding, s.ops.inTransit(start).?.phase);
    try t.expect(a.cabin.contains(first_person));
    // The two stops share a straight stretch of road. Accelerate away
    // before the party is seated, brake and stop at the far platform.
    try s.submit(.{ .owner = .{ .move = .{ .forward = 1, .ticks = 132 } } });
    for (0..132) |_| try s.step();
    try t.expectEqual(.aboard, s.ops.inTransit(start).?.phase);
    try t.expectEqual(2, s.ops.stats.boardings);
    try s.submit(.{ .owner = .{ .move = .{ .forward = -1, .ticks = 35 } } });
    for (0..48) |_| try s.step();
    const d = &s.ops.find(h).?.duty;
    try t.expectEqual(33, d.stop);
    try t.expectEqual(.alighting, s.ops.inTransit(start).?.phase);
    try t.expectEqual(.boarding, s.ops.inTransit(back).?.phase);
    try t.expect(s.ops.find(h).?.exiting.contains(first_person));
    var prompt: [128]u8 = undefined;
    const notice = @import("../vehicles/vehicle_manual.zig").prompt(s, h, &prompt);
    try t.expect(std.mem.startsWith(u8, notice, "Doors open   2 getting off, "));
    try t.expect(std.mem.endsWith(u8, notice, " getting on"));
    try t.expect(!s.ops.find(h).?.cabin.contains(first_person));
    try t.expect(s.ops.find(h).?.cabin.contains(second_person));
    try t.expectEqual(s.visits.party(back).?.size, d.seats);
    const clear = s.ops.find(h).?.exiting.clearAt(0);
    for (s.ops.find(h).?.cabin.crossing) |entry| if (entry) |w| {
        try t.expect(w.start >= clear);
    };
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    const paid = s.ops.stats.boardings;
    const end = s.time.tick + 280;
    while (s.time.tick < end) try s.step();
    try t.expect(s.ops.inTransit(start) == null);
    try t.expectEqual(.aboard, s.ops.inTransit(back).?.phase);
    try t.expectEqual(0, @import("../vehicles/bus_doors.zig").openness(s, &s.ops.find(h).?.duty));
    const digest = try s.digest(t.allocator);
    try resumePark(s, saved);
    while (s.time.tick < end) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));
    // Taking off in the middle of the exchange must release the first
    // party at this stop and preserve the second with no extra boarding.
    try resumePark(s, saved);
    try s.submit(.{ .owner = .{ .move = .{ .forward = -1, .ticks = 12 } } });
    for (0..12) |_| try s.step();
    try t.expect(s.ops.inTransit(start) == null);
    try t.expectEqual(.aboard, s.ops.inTransit(back).?.phase);
    try t.expect(s.population.?.registry.read(first_person).?.vehicle == null);
    try t.expect(s.population.?.registry.read(second_person).?.vehicle.?.eql(h));
    try t.expectEqual(paid, s.ops.stats.boardings);
    try ops.validate(s);
}

test "adviser rounds visit the report, answer on foot and return to the desk through a save" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const HZ = @import("../../integration/clock.zig").HZ;
    const walk = @import("staff_walk.zig");
    const adviser = @import("staff_adviser.zig");
    const dave = s.ops.at(1, 0).?.duty.person;
    const paula = s.ops.at(28, 0).?.duty.person;
    try t.expectEqual(.manager, s.population.?.registry.read(dave).?.role);
    try t.expectEqual(.paleontologist, s.population.?.registry.read(paula).?.role);
    while (s.time.tick < 3000 and s.ops.find(dave).?.duty.phase != .idle) try s.step();
    const a = s.ops.find(dave).?;
    try t.expectEqual(.idle, a.duty.phase);
    try t.expectEqualStrings("dave_desk", adviser.line(&a.duty));
    try t.expect(s.population.?.registry.read(dave).?.visible and s.population.?.registry.read(paula).?.visible);
    const map = &park.world.get().map;
    try t.expectEqual(a.duty.base, walk.cell(map, s.population.?.registry.read(dave).?));
    // Trigger the next review before the mechanics have claimed this call.
    const lot = &s.buildings.rows.items[s.buildings.index(6).?];
    lot.broken = true;
    a.duty.until = s.time.tick;
    try adviser.tick(s, a, s.population.?.registry.get(dave).?);
    try t.expectEqual(.outbound, a.duty.phase);
    try t.expectEqual(.inspect, a.duty.job.task);
    try t.expectEqualStrings("dave_out", adviser.line(&a.duty));
    const at = a.duty.job.cell;
    const dx = @mod(at, map.n) - lot.site.x;
    const dz = @divTrunc(at, map.n) - lot.site.z;
    try t.expect(dx * dx + dz * dz < 12 * 12);
    const end = s.time.tick + 160 * HZ;
    while (s.time.tick < end and s.ops.find(dave).?.duty.phase == .outbound) try s.step();
    const duty = &s.ops.find(dave).?.duty;
    try t.expectEqual(.working, duty.phase);
    try t.expectEqual(8 * HZ, duty.until - s.time.tick);
    const worker = s.population.?.registry.read(dave).?;
    try t.expectEqual(at, walk.cell(map, worker));
    try s.submit(.{ .owner = .{ .place = .{ .x = worker.x, .z = worker.z } } });
    const target = @import("../player/interaction.zig").target(s) orelse return error.NoAdviser;
    try t.expectEqual(.adviser, target.kind);
    try t.expectEqualStrings("Dave", target.label);
    try s.submit(.{ .owner = .use });
    try t.expect(!s.owner.boosted(dave, s.time.tick));
    const prev = duty.motor.yaw;
    for (0..HZ) |_| try s.step();
    try t.expectApproxEqAbs(0.4, park.map.wrapPi(s.ops.find(dave).?.duty.motor.yaw - prev), 0.0001);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    for (0..7 * HZ) |_| try s.step();
    try t.expectEqualStrings("dave_back", adviser.line(&s.ops.find(dave).?.duty));
    while (s.time.tick < end and s.ops.find(dave).?.duty.phase != .idle) try s.step();
    const home = &s.ops.find(dave).?.duty;
    try t.expectEqual(.idle, home.phase);
    try t.expectEqual(25 * HZ, home.until - s.time.tick);
    try t.expectEqual(home.base, walk.cell(map, s.population.?.registry.read(dave).?));
    try t.expect(s.ops.find(paula).?.duty.distance > 0);
    const arrived = s.time.tick;
    const digest = try s.digest(t.allocator);
    try resumePark(s, saved);
    while (s.time.tick < arrived) try s.step();
    try t.expectEqualDeep(digest, try s.digest(t.allocator));
    try ops.validate(s);
    // Cut only the path in front of the office while Dave is away.
    // The other nearby paths should not serve as an invisible entrance.
    try resumePark(s, saved);
    try s.submit(.{ .edit = &.{.{ .tool = .remove_path, .x = 54, .z = 12, .width = 3 }} });
    try s.step();
    const waiting = &s.ops.find(dave).?.duty;
    try t.expectEqual(-1, waiting.base);
    try t.expect(waiting.blocked_since != 0);
    try t.expectEqual(at, walk.cell(map, s.population.?.registry.read(dave).?));
    try ops.validate(s);
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 54, .z = 12, .width = 3 }} });
    try s.step();
    try t.expectEqual(.returning, s.ops.find(dave).?.duty.phase);
    try t.expectEqual(0, s.ops.find(dave).?.duty.blocked_since);
    try ops.validate(s);
}

test "medical dispatch uses clinic coverage even when the buggy is beside the patient" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try firstCouple(s);
    try s.submit(.{ .dispatch = .{ .task = .medical, .subject = h } });

    // Vary only the post coordinates, keeping the original drive and route.
    const clinic = &s.buildings.rows.items[s.buildings.index(19).?];
    const initial = clinic.site;
    clinic.site = .{ .x = 120, .z = 120 };
    s.time.tick += 1;
    try @import("dispatch.zig").update(s);
    try t.expect(s.ops.orders.items[0].worker == null);
    clinic.site = initial;
    try @import("dispatch.zig").update(s);
    try t.expect(s.ops.orders.items[0].worker.?.eql(s.ops.at(19, 0).?.duty.person));
}

test "security dispatch reaches 120 cells from the post even when the cart is closer" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    while (s.time.tick < 1200) try s.step();
    try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });

    // Keep the vehicle and the actual route fixed across the boundary.
    const restaurant = &s.buildings.rows.items[s.buildings.index(12).?];
    const post = &s.buildings.rows.items[s.buildings.index(26).?];
    // Use a real, walkable frontage. A 72 by 96 offset is exactly 120.
    restaurant.site = .{ .x = 45, .z = 15 };
    post.site = .{ .x = 118, .z = 111 };
    s.time.tick += 1;
    try @import("dispatch.zig").update(s);
    try t.expect(s.ops.orders.items[0].worker == null);
    post.site.x -= 1;
    try @import("dispatch.zig").update(s);
    try t.expect(s.ops.orders.items[0].worker.?.eql(s.ops.at(26, 2).?.duty.person));
}

test "a worker keeps the same talk prompt on the walk home" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const reg = &s.population.?.registry;
    const interaction = @import("../player/interaction.zig");
    const names = @import("../simulation/people_names.zig");
    const pos = park.world.get().map.cellCenter(64, 64);
    s.owner = .{ .mode = .foot, .x = pos.x, .z = pos.y };
    const roster = @import("staff_roster.zig");
    const post = s.ops.at(18, 0).?.duty.post;
    const number = roster.number(post, 1);
    const who = names.employee(s.input.seed, number, true);
    var expected: [112]u8 = undefined;
    const prompt = try std.fmt.bufPrint(&expected, "F   Talk to {s} {s}", .{ who.first, who.last });
    for ([_]@import("../simulation/entities.zig").Role{ .cleaner, .commuter }) |role| {
        const h = try reg.create(.staff, .{ .role = role, .number = number, .x = pos.x, .z = pos.y });
        try t.expectEqual(.cleaner, roster.uniformRole(s, reg.read(h).?));
        const target = interaction.target(s).?;
        var line: [112]u8 = undefined;
        try t.expectEqual(.worker, target.kind);
        try t.expectEqualStrings(prompt, target.prompt(&line));
        var event = @import("../simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        try interaction.apply(s, 0, &event);
        try t.expect(event.subject.?.eql(h));
        try t.expect(reg.remove(h));
        try t.expect(names.staff(s, h) == null);
    }
}

test "roadside repair waits for the mechanic at both ends of a saved walk" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const walk = @import("staff_walk.zig");
    const m = &park.world.get().map;
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try s.step();
    const h = s.ops.orders.items[0].worker orelse return error.NoMechanic;
    try t.expectEqual(.driving, s.ops.find(h).?.crew.stage);
    const door = s.ops.orders.items[0].work.cell;
    while (s.time.tick < 1800 and !s.ops.find(h).?.crew.onFoot()) try s.step();
    const start = s.ops.find(h).?.crew;
    try t.expectEqual(.walking, start.stage);
    try t.expect(!start.from_post and start.parking != door);
    const parked = s.population.?.registry.read(h).?.*;
    const tile = m.cellOf(parked.x, parked.z);
    // Off the road, on the verge beside it.
    try t.expect(!m.isRoad(tile.x, tile.z) and !m.isPath(tile.x, tile.z));
    try t.expect(@import("../vehicles/roadside.zig").verge(m, tile, null));
    try t.expectEqual(start.parking, walk.cell(m, &parked));
    for (0..30) |_| try s.step();
    const employee = s.ops.find(h).?.crew;
    try t.expect(@abs(employee.x - start.x) + @abs(employee.z - start.z) > 1);
    try t.expect(!s.ops.orders.items[0].helped);
    try t.expectEqual(0, s.ops.stats.work_cost);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    // The saved footpath must lead to this job.
    const a = s.ops.find(h).?;
    a.duty.job.cell = start.parking;
    try t.expectError(error.InvalidStaffPath, ops.validate(s));
    a.duty.job.cell = door;
    const cursor = a.path.cursor;
    a.path.cursor = @intCast(a.path.cells.items.len);
    try t.expectError(error.InvalidStaffPath, ops.validate(s));
    a.path.cursor = cursor;
    while (s.time.tick < 2250 and !s.ops.orders.items[0].helped) try s.step();
    const working = s.ops.find(h).?.crew;
    try t.expectEqual(.working, working.stage);
    const site = walk.center(m, door);
    try t.expectApproxEqAbs(site.x, working.x, 0.01);
    try t.expectApproxEqAbs(site.z, working.z, 0.01);
    while (s.time.tick < 2450 and s.ops.orders.items.len > 0) try s.step();
    try t.expectEqual(.returning, s.ops.find(h).?.crew.stage);
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expectEqual(100, s.ops.stats.work_cost);
    for (0..30) |_| try s.step();
    const truck = s.population.?.registry.read(h).?;
    try t.expectEqual(parked.x, truck.x);
    try t.expectEqual(parked.z, truck.z);
    const returning = s.ops.find(h).?;
    returning.duty.job.task = .medical;
    try t.expectError(error.InvalidStaffPath, ops.validate(s));
    returning.duty.job = .{};
    const back = try s.checkpoint(t.allocator);
    defer t.allocator.free(back);
    // Home again, whatever the length of the walk from the verge.
    const limit = s.time.tick + 1500;
    while (s.time.tick < limit and s.ops.find(h).?.duty.phase != .idle) try s.step();
    try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
    const until = s.time.tick;
    const digest = try s.digest(t.allocator);
    for ([_][]const u8{ saved, back }) |checkpoint| {
        try resumePark(s, checkpoint);
        while (s.time.tick < until) try s.step();
        try t.expectEqualDeep(digest, try s.digest(t.allocator));
        try ops.validate(s);
    }
}

test "a clinic with only a footpath sends its medic on foot and treats on site" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const leader = try firstCouple(s);
    try s.submit(.{ .dispatch = .{ .task = .medical, .subject = leader } });
    const h = s.ops.at(19, 0).?.duty.person;
    while (s.time.tick < 1600 and !s.ops.find(h).?.crew.onFoot()) try s.step();
    const medic = s.ops.find(h).?.crew;
    try t.expect(medic.from_post and medic.stage == .walking);
    try t.expect(!s.population.?.registry.read(h).?.visible);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    while (s.time.tick < 2700 and s.ops.find(h).?.duty.phase != .idle) {
        try t.expectEqual(0, s.ops.find(h).?.duty.seats);
        try s.step();
    }
    try t.expectEqual(.idle, s.ops.find(h).?.duty.phase);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.onsite);
    try ops.validate(s);
}

test "roadside mechanic changes doors when a new fence blocks the job" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    try s.submit(.{ .dispatch = .{ .task = .repair, .lot = 6 } });
    while (s.time.tick < 1700 and s.ops.orders.items[0].worker == null) try s.step();
    const h = s.ops.orders.items[0].worker orelse return error.NoMechanic;
    while (s.time.tick < 2200 and s.ops.find(h).?.crew.stage != .working) try s.step();
    try t.expectEqual(.working, s.ops.find(h).?.crew.stage);
    const old = s.ops.find(h).?.duty.job.cell;
    try s.submit(.{ .edit = &.{.{ .tool = .fence, .x = 59, .z = 28 }} });
    try s.step();
    const a = s.ops.find(h).?;
    try t.expectEqual(.walking, a.crew.stage);
    try t.expect(a.duty.job.cell != old);
    try t.expectEqual(s.ops.orders.items[0].work.cell, a.duty.job.cell);
    try t.expect(!s.ops.orders.items[0].helped);
    try t.expectEqual(0, s.ops.stats.work_cost);
    try ops.validate(s);
    while (s.time.tick < 2600 and s.ops.stats.repaired == 0) try s.step();
    try t.expectEqual(1, s.ops.stats.repaired);
    try t.expectEqual(100, s.ops.stats.work_cost);
}

test "roadside crew stays in the cab during a traffic halt in a lane or crossing" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const a = s.ops.at(30, 0).?;
    a.duty.phase = .outbound;
    const walk = @import("staff_walk.zig");
    const m = &park.world.get().map;
    const e = s.population.?.registry.get(a.duty.person).?;
    for ([_]i32{ @intCast(m.index(81, 22)), @intCast(m.index(80, 15)) }) |at| {
        walk.place(e, walk.center(m, at));
        try t.expect(!try @import("crew_walk.zig").leave(s, a, at));
        try t.expect(!a.crew.onFoot());
    }
}

test "airborne takeover keeps a family and call through manual flight, reload and pilot handoff" {
    var f = try Park.init();
    defer f.deinit();
    const s = &f.s;
    const id = try helipad(s);
    try s.submit(.{ .demolish = 19 });
    const h = s.ops.at(id, 0).?.duty.person;
    const patient = try firstCouple(s);
    try t.expect(try ops.emergency(s, patient, .heart));
    while (s.time.tick < 2500) {
        const a = s.ops.find(h).?;
        if (a.duty.seats != 0 and a.flight.stage == .cruising and std.math.hypot(s.population.?.registry.read(h).?.vx, s.population.?.registry.read(h).?.vz) > 1) break;
        try s.step();
    }
    const a = s.ops.find(h).?;
    const order = a.duty.job.order;
    const before = s.population.?.registry.read(h).?.*;
    try t.expectEqual(.cruising, a.flight.stage);
    try t.expectEqual(2, a.duty.seats);
    try s.submit(.{ .owner = .{ .take = h } });
    try t.expectEqual(.fly, s.owner.mode);
    try t.expectEqualDeep(before, s.population.?.registry.read(h).?.*);
    try t.expectEqual(order, a.duty.job.order);
    try t.expectEqual(2, a.duty.seats);
    try t.expectError(error.LandFirst, s.submit(.{ .owner = .use }));
    try s.submit(.{ .owner = .{ .move = .{ .lift = 1, .forward = 1, .yaw = s.owner.yaw } } });
    try s.step();
    try t.expect(s.population.?.registry.read(h).?.y > before.y);
    try ops.validate(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    try resumePark(s, saved);
    try t.expectEqual(.fly, s.owner.mode);
    try t.expect(s.population.?.registry.read(patient).?.vehicle.?.eql(h));
    try s.submit(.{ .owner = .pilot });
    try t.expectEqual(.ride, s.owner.mode);
    try t.expectEqual(order, s.ops.find(h).?.duty.job.order);
    while (s.time.tick < 3600 and s.owner.mode == .ride) try s.step();
    try t.expectEqual(.fly, s.owner.mode);
    try t.expectEqual(1, s.ops.stats.treated);
    try t.expectEqual(1, s.ops.services.totals.flown);
    try t.expectEqual(0, s.ops.find(h).?.duty.seats);
    try ops.validate(s);
}
