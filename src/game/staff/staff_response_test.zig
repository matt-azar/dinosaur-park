//! Staff comparisons use the regular operations island, generated graph,
//! payroll and casebook. Each guest alarm is seeded at its original tick.
const std = @import("std");
const t = std.testing;
const equal = t.expectEqual;
const expect = t.expect;
const park = @import("park");
const fixture = @import("operation_test.zig");
const overflow = @import("overflow.zig");
const outings = @import("../visitors/visitor_outings.zig");
const incidents = @import("../wildlife/wild_incidents.zig");
const notices = @import("../simulation/park_log.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const hz = @import("../../integration/clock.zig").HZ;

fn litter(s: *Sim, count: usize, age: u64) !void {
    s.visits.litter.clearRetainingCapacity();
    for (0..s.visits.graph.refs.len) |i| {
        const cell: i32 = @intCast(i);
        if (!s.visits.graph.accepts(cell, .guest)) continue;
        try s.visits.litter.append(s.allocator, .{ .cell = cell, .tick = s.time.tick - age });
        if (s.visits.litter.items.len == count) return;
    }
    return error.NotEnoughPaths;
}

test "staff response: overflow by path share gives build, hire and expand advice only while the crew cannot cope" {
    const display = @import("../../ui/management/advice.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    while (s.time.tick < 1200) try s.step();
    const cutoff = (s.visits.graph.nodes.len - 1) * 12 / 100;
    const initial = s.visits.stats.admissions;
    s.visits.stats.admissions = s.visits.stats.departures + 220;
    try litter(s, cutoff, 10 * hz);
    try expect(overflow.advice(s) == null);
    try litter(s, cutoff + 1, 10 * hz - 1);
    try expect(overflow.advice(s) == null);
    try litter(s, cutoff + 1, 10 * hz);
    try t.expectEqualStrings("more_huts", overflow.advice(s).?);
    const log = &s.events.log;
    const old = log.total;
    s.events.emit(.{ .tick = s.time.tick, .kind = .litter, .value = 13 });
    try equal(old, log.total);
    overflow.check(s);
    try equal(old + 1, log.total);
    var buf: [200]u8 = undefined;
    const entry = log.find(log.total).?;
    try expect(std.mem.indexOf(u8, try display.entryText(entry, s.catalog.?.data(), &buf), "another Cleaning Hut") != null);
    try equal(.warning, entry.display().level);
    try expect(overflow.relevant(s, "more_huts"));
    s.visits.stats.admissions = initial;
    try expect(!overflow.relevant(s, "more_huts"));
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 1 } });
    s.visits.stats.admissions = s.visits.stats.departures + 140;
    try t.expectEqualStrings("hire_cleaners", overflow.advice(s).?);
    try expect(!overflow.relevant(s, "more_huts"));
    var save = std.Io.Writer.Allocating.init(t.allocator);
    defer save.deinit();
    try log.write(&save.writer);
    try expect(std.mem.indexOf(u8, save.written(), "LIT1") == null);
    log.* = try notices.Log.restore(save.written(), s.time.tick);
    const before = log.total;
    s.time.tick += 10 * hz;
    overflow.check(s);
    try equal(before, log.total);
    s.time.tick += @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    overflow.check(s);
    try equal(before + 1, log.total);
    const hire = log.find(log.total).?;
    try t.expectEqualStrings("hire_cleaners", hire.detail());
    try expect(std.mem.indexOf(u8, try display.entryText(hire, s.catalog.?.data(), &buf), "Hire more cleaners") != null);
    s.visits.stats.admissions = initial;
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 0 } });
    try s.submit(.{ .demolish = 18 });
    try t.expectEqualStrings("build_hut", overflow.advice(s).?);
}

test "staff response: an evicted litter warning survives only as a validated tick" {
    var log = notices.Log{};
    log.record(.{ .kind = .litter, .detail = "build_hut", .tick = 2 });
    var buf = std.Io.Writer.Allocating.init(t.allocator);
    defer buf.deinit();
    try log.write(&buf.writer);
    try expect(std.mem.indexOf(u8, buf.written(), "LIT1") == null);
    const with_notice = try notices.Log.restore(buf.written(), 2);
    try equal(2, with_notice.litter_tick.?);
    for (0..notices.capacity) |i| log.record(.{ .kind = .breakdown, .tick = i + 3 });
    buf.clearRetainingCapacity();
    try log.write(&buf.writer);
    const bytes = buf.written();
    const last = bytes.len - 12;
    try t.expectEqualStrings("LIT1", bytes[last..][0..4]);
    const resumed = try notices.Log.restore(bytes, 300);
    try equal(2, resumed.litter_tick.?);
    try expect((try notices.Log.restore(bytes[0..last], 300)).litter_tick == null);
    bytes[last] = 'X';
    try t.expectError(error.InvalidParkLog, notices.Log.restore(bytes, 300));
    bytes[last] = 'L';
    bytes[last + 4] = 8;
    try t.expectError(error.InvalidParkLog, notices.Log.restore(bytes, 300));
    try t.expectError(error.InvalidParkLog, notices.Log.restore(bytes[0 .. bytes.len - 1], 300));
}

test "staff response: a direct fright rolls once at sighting, collapses three to ten seconds later and survives a save" {
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const h = try fixture.firstCouple(s);
    const seed = park.world.get().seed;
    var cases: usize = 0;
    for (0..10000) |i| {
        const delay = incidents.frightDelay(seed, i, 123) orelse continue;
        try expect(delay >= 3 * hz and delay <= 10 * hz);
        cases += 1;
    }
    try expect(cases > 430 and cases < 570);
    const delay = for (0..200) |i| {
        if (incidents.frightDelay(seed, h.index, s.time.tick - i)) |delay| {
            if (i >= delay - 1) continue;
            break delay;
        }
    } else return error.NoFright;
    const tick = for (0..delay) |i| {
        if (incidents.frightDelay(seed, h.index, s.time.tick - i) == delay) break s.time.tick - i;
    } else return error.NoFright;
    const memory = s.visits.feedback.note(h.index);
    const other = s.visits.parties.items[0].members[1].handle;
    const companion = s.visits.feedback.note(other.index);
    const posts = s.ops.services.patrols.items;
    try expect(posts.len > 0);
    try expect(outings.spread(s, &s.visits.parties.items[0], posts[0].x, posts[0].z, true));
    try expect(!memory.saw(.fright_eligible));
    try expect(memory.saw(.saw_guard));
    memory.alarm = null;
    companion.alarm = null;
    try expect(outings.spread(s, &s.visits.parties.items[0], 0, 0, true));
    try expect(memory.saw(.fright_eligible));
    try expect(!companion.saw(.fright_eligible));
    try equal(memory.alarm.?.tick, companion.alarm.?.tick);
    memory.alarm.?.tick = tick;
    companion.alarm.?.hops = 1;
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    try fixture.resumePark(s, bytes);
    const started = s.ops.cases.rows.items.len;
    try equal(tick + delay, incidents.frightDue(s, h.index).?);
    try expect(s.visits.feedback.note(h.index).saw(.fright_eligible));
    while (s.time.tick < tick + delay - 1) {
        s.time.tick += 1;
        try incidents.alarm(s);
    }
    try equal(started, s.ops.cases.rows.items.len);
    s.time.tick += 1;
    const note = s.visits.feedback.note(h.index);
    note.alarm.?.hops = 1;
    try expect(incidents.frightDue(s, h.index) == null);
    try incidents.alarm(s);
    try equal(started, s.ops.cases.rows.items.len);
    note.alarm.?.hops = 0;
    try incidents.alarm(s);
    try equal(started + 1, s.ops.cases.rows.items.len);
    const case = s.ops.cases.rows.items[started];
    try equal(.panic, case.visit.cause);
    const order = s.ops.request(case.visit.id).?;
    try equal(h, order.work.subject.?);
    try equal(s.time.tick + 150 * hz, order.deadline);
    try incidents.alarm(s);
    try equal(started + 1, s.ops.cases.rows.items.len);
    s.time.tick += 1;
    try expect(incidents.frightDue(s, h.index) == null);
}

test "staff response: every staffing level owns one wage per post, keeps fixed salaries and closes once" {
    const payroll = @import("../economy/economy_payroll.zig");
    const economy = @import("../economy/economy.zig");
    const buildings = @import("../buildings/building_records.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const data = s.catalog.?.data();
    var rows: std.ArrayList(buildings.Entry) = .empty;
    defer rows.deinit(t.allocator);
    try rows.appendSlice(t.allocator, s.buildings.rows.items);
    var serial: u32 = 500;
    for ([_][]const u8{ "fossil_lab", "bus_depot" }) |id| {
        var entry = rows.items[0];
        entry.id = serial;
        entry.kind = try buildings.typeIndex(data, id);
        entry.ready = 0;
        try rows.append(t.allocator, entry);
        serial += 1;
    }
    const whole = payroll.estimate(data, rows.items, s.time.tick, 0, 0);
    try equal(1, whole.capacity.get(.lab));
    try equal(1, whole.capacity.get(.hq));
    try expect(whole.capacity.get(.bus_depot) >= 2 and whole.capacity.get(.bus_depot) % 2 == 0);
    try equal(3, whole.capacity.get(.security));
    try expect(whole.fixed_salaries > 0);
    for (std.enums.values(payroll.Role)) |role| {
        const cap = whole.capacity.get(role);
        try expect(cap != 0);
        for (0..cap + 1) |cut| {
            var vacancies = payroll.Counts.initFill(0);
            vacancies.set(role, @intCast(cut));
            const next = payroll.estimateWith(data, rows.items, s.time.tick, 0, 0, vacancies);
            const removed: u32 = if (role.permanent()) 0 else @intCast(cut);
            try equal(cap - removed, next.filled.get(role));
            try equal(whole.employees - removed, next.employees);
            try equal(whole.fixed_salaries, next.fixed_salaries);
            try equal(@as(u64, removed) * role.wage(data), whole.salaries - next.salaries);
        }
    }
    const bill = economy.projected(s);
    const before = s.economy.?.lifetime.get(.salaries);
    try s.economy.?.close(bill, s.visits.count(), &s.events, s.time.tick);
    try equal(before + bill.salaries, s.economy.?.lifetime.get(.salaries));
    try equal(0, s.economy.?.today.get(.salaries));
}

test "staff response: an aboard relief worker survives a checkpoint with one handoff and no duplicate wage" {
    const economy = @import("../economy/economy.zig");
    const people = @import("../visitors/visitor_people.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    _ = try fixture.firstCouple(s);
    const pair = &s.visits.parties.items[0];
    s.visits.graph.search(people.cell(s, pair), .guest);
    const to = s.network.stop(33).?.walk;
    try expect(try @import("../vehicles/bus_service.zig").takeGuest(s, pair, .{ .cell = to }, false));
    while (s.time.tick < 2200 and s.ops.rides.items[0].phase == .walking) try s.step();
    const trip = s.ops.rides.items[0];
    try equal(.waiting, trip.phase);
    const relief = try fixture.queueRelief(s, trip);
    const stop = s.time.tick + 150 * hz;
    while (s.time.tick < stop and fixture.commute(s, relief).?.phase != .aboard) try s.step();
    const aboard = fixture.commute(s, relief).?;
    try equal(.aboard, aboard.phase);
    const job = &s.ops.at(18, 0).?.duty;
    const post = job.person;
    const old_shift = job.shift;
    const old_number = s.population.?.registry.get(post).?.number;
    const bill = economy.projected(s);
    job.next_shift = s.time.tick + 1;
    const save = try s.checkpoint(t.allocator);
    defer t.allocator.free(save);
    const until = s.time.tick + 160 * hz;
    var hash: [32]u8 = undefined;
    for (0..2) |run| {
        if (run == 1) try fixture.resumePark(s, save);
        try equal(aboard.carrier.?, fixture.commute(s, relief).?.carrier.?);
        var changes: usize = 0;
        while (s.time.tick < until) {
            try s.step();
            while (s.events.pop()) |event| {
                if (event.kind == .handover and event.subject != null and event.subject.?.eql(post)) changes += 1;
            }
            if (fixture.commute(s, relief)) |ride| if (ride.phase == .aboard) {
                try equal(0, changes);
                try equal(old_number, s.population.?.registry.get(post).?.number);
            };
        }
        try equal(1, changes);
        try expect(!s.population.?.registry.contains(relief));
        try expect(s.population.?.registry.get(post).?.number != old_number);
        try equal(old_shift ^ 1, s.ops.find(post).?.duty.shift);
        try equal(bill.salaries, economy.projected(s).salaries);
        const digest = try s.digest(t.allocator);
        if (run == 0) hash = digest else try equal(hash, digest);
    }
}

test "staff response: a rescue that reached the patient holds through a whole day and a new maintenance crew" {
    const ops = @import("operations.zig");
    const economy = @import("../economy/economy.zig");
    const wild = @import("../wildlife/wildlife.zig");
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    // Isolate the day-long order clock from the normal hunger and thirst
    // drain while sedated. A real patient can die waiting for a mechanic.
    const patient = s.population.?.herd.kernel.dinoRow(h.index);
    patient.meal = 4;
    patient.hunger = 0;
    patient.thirst = 0;
    patient.thirst_rate = 0.0005;
    try expect(wild.sedate(s, h));
    try @import("../../world/edit.zig").damageFence(s, edge, 3000);
    const id = try ops.request(s, .{ .task = .rescue, .subject = h });
    const day = economy.dayTicks(s.catalog.?.data());
    const deadline = s.ops.request(id).?.deadline;
    try equal(s.time.tick + day, deadline);
    while (s.time.tick < 2400 and !s.ops.request(id).?.helped) try s.step();
    const crew = s.ops.request(id).?.worker.?;
    const original = s.ops.services.totals.rescued;
    const stop = deadline + 45;
    while (s.time.tick < stop) {
        try s.step();
        while (s.events.pop()) |ev| {
            if (ev.kind == .rescued and ev.subject != null and ev.subject.?.eql(h)) return error.DuplicateDart;
            if (ev.kind == .expired and ev.value == id) return error.UnexpectedExpiry;
        }
    }
    const rescue = s.ops.request(id) orelse return error.RescueExpired;
    try expect(rescue.worker != null and rescue.worker.?.eql(crew));
    try expect(rescue.helped and rescue.deadline > stop);
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 1 } });
    while (s.time.tick < stop + 2600 and s.ops.request(id) != null) try s.step();
    try expect(s.ops.request(id) == null);
    try expect(!wild.escaped(s, h));
    try expect(s.ops.services.totals.rescued > original);
    try expect(s.ops.mended >= 1);
    try ops.validate(s);
}

test "staff response: an unattended patient can die while sedated and a guarded death is never a missed deadline" {
    const ops = @import("operations.zig");
    const wild = @import("../wildlife/wildlife.zig");
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try expect(wild.sedate(s, h));
    try @import("../../world/edit.zig").damageFence(s, edge, 3000);
    const id = try ops.request(s, .{ .task = .rescue, .subject = h });
    while (s.time.tick < 2400 and !s.ops.request(id).?.helped) try s.step();
    const patient = s.population.?.herd.kernel.dinoRow(h.index);
    try expect(s.ops.request(id).?.helped);
    try equal(park.animals.DS.DS_SLEEP, patient.state);
    const canceled = s.ops.stats.canceled;
    const expired = s.ops.stats.expired;
    patient.hunger = 1;
    s.population.?.herd.plans[h.index].flesh = 0; // no fat left to live off
    patient.health = 0.0001;
    for (0..3) |_| try s.step();
    try expect(patient.has(park.spatial.DEAD));
    try expect(s.ops.request(id) == null);
    try equal(expired, s.ops.stats.expired);
    try equal(canceled + 1, s.ops.stats.canceled);
    while (s.events.pop()) |event| {
        if (event.kind == .expired and event.value == id) return error.FatalityReportedAsExpiry;
    }
    try ops.validate(s);
}

test "staff response: adviser immunity, staff loss, transferred post and replacement reconcile once" {
    const roster = @import("staff_roster.zig");
    const economy = @import("../economy/economy.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const before = economy.projected(s);
    const compensated = s.ops.stats.compensation;
    const paid = s.economy.?.lifetime.get(.compensation);
    var advisers: usize = 0;
    for (s.ops.actors.items) |a| switch (a.duty.post.role) {
        .manager, .paleontologist => {
            try expect(!try roster.loss(s, a.duty.person));
            advisers += 1;
        },
        else => {},
    };
    try expect(advisers > 0);
    try equal(compensated, s.ops.stats.compensation);
    const lost = s.ops.at(18, 0).?.duty.person;
    const kept = s.ops.at(18, 1).?.duty.person;
    try expect(try roster.loss(s, lost));
    try expect(!try roster.loss(s, lost));
    const charge = s.catalog.?.data().settings.death_compensation;
    try equal(compensated + charge, s.ops.stats.compensation);
    try equal(paid + charge, s.economy.?.lifetime.get(.compensation));
    try expect(!s.population.?.registry.contains(lost));
    try expect(s.ops.find(lost) == null);
    try equal(kept, s.ops.at(18, 0).?.duty.person);
    try expect(s.ops.at(18, 1) == null);
    try equal(before.employees - 1, economy.projected(s).employees);
    try @import("operations.zig").validate(s);
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    try fixture.resumePark(s, bytes);
    try s.submit(.{ .staff = .{ .role = .cleaning, .count = 2 } });
    const replacement = s.ops.at(18, 1).?.duty.person;
    try expect(!replacement.eql(lost) and !replacement.eql(kept));
    try equal(before.salaries, economy.projected(s).salaries);
    try equal(paid + charge, s.economy.?.lifetime.get(.compensation));
    try @import("operations.zig").validate(s);
}

test "staff response: reports wait for an employed surveyor, refresh four times per worker and retain the last interview" {
    const feedback = @import("../visitors/visitor_feedback.zig");
    const services = @import("../visitors/services.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    try equal(2, services.surveyors(s));
    try s.submit(.{ .staff = .{ .role = .guest_services, .count = 0 } });
    s.visits.feedback.report = null;
    feedback.survey(s);
    try expect(s.visits.feedback.report == null);
    for ([_]u32{ 1, 2 }) |count| {
        try s.submit(.{ .staff = .{ .role = .guest_services, .count = count } });
        feedback.survey(s);
        const report = s.visits.feedback.report.?;
        try equal(count, report.staff);
        try equal(s.time.tick, report.tick);
        try equal(day / (4 * count), report.due - report.tick);
        // Check both ends of the reporting interval without running a new
        // visitor day. An old report is retained after layoffs.
        s.time.tick = report.due - 1;
        feedback.survey(s);
        try equal(report.tick, s.visits.feedback.report.?.tick);
        s.time.tick += 1;
    }
    const previous = s.visits.feedback.report.?;
    try s.submit(.{ .staff = .{ .role = .guest_services, .count = 0 } });
    feedback.survey(s);
    try equal(previous, s.visits.feedback.report.?);
}

const Pickup = struct { id: u32, number: u32 };
fn requestStock(s: *Sim) !Pickup {
    const stock = @import("../wildlife/stock_rescue.zig");
    const ops = @import("operations.zig");
    _ = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, s.catalog.?.data(), .{ .species = "deinonychus", .x = 65, .z = 37 });
    const number = try @import("../wildlife/stock_birth.zig").grown(&s.population.?.herd, park.spatial.GOAT, 82, 43);
    const job = try stock.request(s, number);
    try expect(stock.reachable(s, job));
    const id = try ops.request(s, .{ .task = .collect, .lot = number });
    try t.expectError(error.AlreadyDispatched, stock.request(s, number));
    return .{ .id = id, .number = number };
}

fn collectStock(s: *Sim) !Pickup {
    const pickup = try requestStock(s);
    while (s.time.tick < 3300) {
        try s.step();
        const order = s.ops.request(pickup.id) orelse return error.GoneBeforeLoaded;
        const worker = order.worker orelse continue;
        if (s.ops.find(worker).?.duty.phase == .delivering) return pickup;
    }
    return error.MissedCollection;
}

test "staff response: stock collection carries one wild goat through a checkpoint and releases inside a predator pen" {
    const stock = @import("../wildlife/stock_rescue.zig");
    const control = @import("../dinosaurs/animal_control.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const original = s.ops.services.totals.collected;
    const pickup = try collectStock(s);
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    try fixture.resumePark(s, bytes);
    try expect(s.ops.collecting(pickup.number));
    while (s.time.tick < 5200 and s.ops.request(pickup.id) != null) try s.step();
    try equal(original + 1, s.ops.services.totals.collected);
    const live = control.stockAt(s, pickup.number) orelse return error.LostGoat;
    try expect(stock.wild(live) == null);
    try t.expectError(error.NotWildStock, stock.request(s, pickup.number));
    try @import("operations.zig").validate(s);
}

test "staff response: a ranger treats a wounded goat when asked, in the open or in a pen, for one charge" {
    const ops = @import("operations.zig");
    const control = @import("../dinosaurs/animal_control.zig");
    const birth = @import("../wildlife/stock_birth.zig");
    const rescue = @import("../wildlife/stock_rescue.zig");
    for ([_]bool{ false, true }) |penned| {
        var p = try fixture.Park.init();
        defer p.deinit();
        const s = &p.s;
        const wild: ?Pickup = if (penned) null else try requestStock(s);
        const number = if (wild) |w| w.number else try birth.grown(&s.population.?.herd, park.spatial.GOAT, 65, 37);
        try equal(penned, rescue.wild(control.stockAt(s, number).?) == null);
        const ask = ops.Dispatch{ .task = .care, .lot = number };
        if (wild) |w| {
            try t.expectError(error.AlreadyDispatched, ops.request(s, ask));
            try @import("dispatch.zig").conclude(s, w.id, false);
        }
        try t.expectError(error.NothingToTreat, ops.request(s, ask));
        const row = control.stockRow(s, number).?;
        const b = &s.population.?.herd;
        b.stock.bodies[row] = .{ .wound = .{ .depth = 0.6 }, .lame = 0.8 };
        b.stock.illness[row] = .{ .left = 1 };
        b.kernel.stockRow(row).health = 0.3;
        const paid = s.ops.stats.work_cost;
        try s.submit(.{ .dispatch = ask });
        try expect(s.ops.treating(number));
        try t.expectError(error.AlreadyDispatched, ops.request(s, ask));
        const id = s.ops.orders.items[s.ops.orders.items.len - 1].id;
        while (s.time.tick < 3000 and s.ops.request(id).?.worker == null) try s.step();
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        try fixture.resumePark(s, bytes);
        try expect(s.ops.request(id).?.worker != null);
        // It wanders off once during the visit, and the jeep goes after it.
        var strayed = penned;
        while (s.time.tick < 6000 and s.ops.request(id) != null) {
            const o = s.ops.request(id).?;
            if (o.helped and !strayed) {
                const jeep = s.population.?.registry.get(o.worker.?).?;
                // The owner at the wheel could finish the visit.
                const job = @import("../vehicles/vehicle_jobs.zig").pick(s, s.ops.find(o.worker.?).?);
                try expect(job.action == .complete and job.order.order == id);
                const goat = control.stockAt(s, number).?;
                goat.x = jeep.x + 24;
                goat.z = jeep.z;
                const at = .{ jeep.x, jeep.z };
                const now = s.time.tick;
                while (s.time.tick < now + 75 and s.ops.request(id).?.helped) try s.step();
                const car = s.population.?.registry.get(s.ops.request(id).?.worker.?).?;
                try expect(@abs(car.x - at[0]) + @abs(car.z - at[1]) < 2);
                strayed = true;
            } else try s.step();
        }
        try expect(strayed);
        try equal(1, s.ops.stats.care);
        try equal(paid + s.catalog.?.data().settings.treat_cost, s.ops.stats.work_cost);
        const after = control.stockRow(s, number) orelse return error.LostGoat;
        const herd = &s.population.?.herd;
        const body = herd.stock.bodies[after];
        try expect(body.wound.dressed == 1 and body.wound.depth <= 0.3 and body.lame <= 0.4);
        try expect(herd.stock.illness[after].left == 0 and herd.kernel.stockRow(after).health > 0.3);
        try t.expectError(error.NothingToTreat, ops.request(s, ask));
        try ops.validate(s);
    }
}

test "staff response: losing a predator pen during collection releases living stock and drops the invalid job" {
    const stock = @import("../wildlife/stock_rescue.zig");
    const control = @import("../dinosaurs/animal_control.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const original = s.ops.services.totals.collected;
    const pickup = try collectStock(s);
    const edge = @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
    try @import("../../world/edit.zig").damageFence(s, edge, 3000);
    while (s.time.tick < 5200 and s.ops.request(pickup.id) != null) try s.step();
    try expect(s.ops.request(pickup.id) == null);
    try equal(original, s.ops.services.totals.collected);
    const live = control.stockAt(s, pickup.number) orelse return error.LostGoat;
    try expect(stock.wild(live) != null);
    try expect(!s.ops.collecting(pickup.number));
    try @import("operations.zig").validate(s);
}

test "staff response: unanswered medical calls distinguish an evacuation from a fatal mauling" {
    const ops = @import("operations.zig");
    const medical = @import("dispatch_medical.zig");
    const dispatch = @import("dispatch.zig");
    const causes = [_]medical.Cause{ .fall, .heart, .mauled };
    for (causes) |cause| {
        var p = try fixture.Park.init();
        defer p.deinit();
        const s = &p.s;
        const patient = try fixture.firstCouple(s);
        const party = &s.visits.parties.items[0];
        const witness = party.members[1].handle;
        const fees = s.ops.stats.compensation;
        const original = s.ops.stats.expired;
        const totals = &s.ops.services.totals;
        const lost = totals.lost;
        const evacuated = totals.evacuated;
        try expect(try ops.emergency(s, patient, cause));
        try expect(!try ops.emergency(s, witness, .fall));
        const case = s.ops.cases.rows.items[0];
        try equal(cause, case.visit.cause);
        try expect(case.witnesses.items.len >= 1);
        try equal(.assisted, party.phase);
        const order = s.ops.request(case.visit.id).?;
        const seconds: u64 = if (cause == .fall) 150 else 90;
        try equal(seconds * hz, order.deadline - order.opened);
        // Advance just the response clock so that every route misses this
        // call, regardless of the clinic or patrol position in the fixture.
        s.time.tick = order.deadline + 1;
        try dispatch.update(s);
        try equal(original + 1, s.ops.stats.expired);
        try expect(s.ops.request(case.visit.id) == null);
        try equal(0, s.ops.cases.rows.items.len);
        try expect(s.visits.feedback.note(witness.index).saw(.no_help));
        if (cause == .mauled) {
            try equal(lost + 1, totals.lost);
            try equal(evacuated, totals.evacuated);
            try equal(fees + s.catalog.?.data().settings.death_compensation, s.ops.stats.compensation);
            try expect(!s.population.?.registry.contains(patient));
            try equal(witness, party.leader());
            try expect(s.population.?.registry.get(witness).?.leader == null);
        } else {
            try equal(lost, totals.lost);
            try equal(evacuated + 1, totals.evacuated);
            try equal(fees, s.ops.stats.compensation);
            try equal(patient, party.leader());
            try expect(party.through <= s.time.tick);
        }
        const billed = s.ops.stats.compensation;
        s.time.tick += 1;
        try dispatch.update(s);
        try equal(billed, s.ops.stats.compensation);
        try equal(original + 1, s.ops.stats.expired);
    }
}

test "staff response: ranger requests distinguish an absent station, an empty roster and a crew in the field" {
    const ops = @import("operations.zig");
    const ranger = @import("dispatch_ranger.zig");
    const wild = @import("../wildlife/wildlife.zig");
    const animal = @import("../../presentation/animal.zig");
    const dev = @import("../../ui/management/development.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    var ui = @import("../../ui/hud/hud.zig").Ui{};
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const station = for (s.ops.actors.items) |a| {
        if (a.duty.post.role == .ranger) break a.duty.post.lot;
    } else return error.NoRangers;
    const site = &s.buildings.rows.items[s.buildings.index(station).?];
    const opened = site.ready;
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    const paid = s.ops.stats.work_cost;
    wild.startIllness(s, h);
    try expect(ranger.needsAttention(s, h));
    for ([_]bool{ false, true }) |built| {
        site.ready = if (built) opened else s.time.tick + 1;
        const err = if (built) error.NoRangers else error.RangerStationRequired;
        try t.expectError(err, animal.click(&ui, s, .{ .spay = h }));
        try t.expectError(err, animal.click(&ui, s, .{ .ranger = .{ .subject = h, .task = .care } }));
        try t.expectError(err, animal.click(&ui, s, .{ .ranger = .{ .subject = h, .task = .settle } }));
        try t.expectError(err, s.submit(.{ .wildlife = .{ .spay = h } }));
        try t.expectError(err, ops.request(s, .{ .task = .care, .subject = h }));
        try t.expectError(err, ops.request(s, .{ .task = .settle, .subject = h }));
        try expect(!s.population.?.herd.plans[h.index].wild.spay_wanted);
        try expect(!ranger.reserved(s, h));
        try equal(paid, s.ops.stats.work_cost);
    }
    try t.expectEqualStrings("Hire rangers in the Staff window.", dev.reason(error.NoRangers));
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 1 } });
    const id = try ops.request(s, .{ .task = .care, .subject = h });
    try t.expectError(error.AlreadyDispatched, ops.request(s, .{ .task = .care, .subject = h }));
    while (s.time.tick < 1800 and s.ops.request(id).?.worker == null) try s.step();
    const crew = s.ops.find(s.ops.request(id).?.worker.?).?;
    try expect(crew.duty.phase != .idle);
    try expect(!ranger.needsAttention(s, h));
    try ranger.requireCrew(s);
    try s.submit(.{ .wildlife = .{ .spay = h } });
    try t.expectError(error.AlreadySpayed, s.submit(.{ .wildlife = .{ .spay = h } }));
    const fee = wild.spayCost(s, h);
    while (s.time.tick < 5600 and !s.population.?.herd.plans[h.index].wild.sterile) try s.step();
    try expect(s.population.?.herd.plans[h.index].wild.sterile);
    try equal(paid + s.catalog.?.data().settings.treat_cost + fee, s.ops.stats.work_cost);
    try equal(1, s.ops.services.totals.sterilized);
    try t.expectError(error.AlreadySpayed, s.submit(.{ .wildlife = .{ .spay = h } }));
    try ops.validate(s);
}

test "staff response: swimmer coverage follows the bank and a passenger or hunting flyer waits until available" {
    const ranger = @import("dispatch_ranger.zig");
    const wild = @import("../wildlife/wildlife.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    const m = &park.world.get().map;
    const plan = &s.population.?.herd.plans[h.index];
    const bank: i32 = @intCast(m.index(65, 37));
    const gate: i32 = @intCast(m.index(78, 43));
    const outside: i32 = @intCast(m.index(82, 43));
    try equal(ranger.exhibit(gate).?, ranger.exhibit(bank).?);
    try expect(ranger.exhibit(outside) == null);
    const water = for (0..@intCast(m.n * m.n)) |i| {
        const at: i32 = @intCast(i);
        const x = @rem(at, m.n);
        const z = @divTrunc(at, m.n);
        if (m.isWater(x, z)) break m.cellCenter(x, z);
    } else return error.NoWater;
    d.x = water.x;
    d.z = water.z;
    plan.wild.water.bank = bank;
    wild.startIllness(s, h);
    try equal(bank, ranger.targetCell(s, .{ .task = .care, .subject = h }).?);
    try expect(ranger.careCovered(s, h));
    try expect(!ranger.needsAttention(s, h));
    try expect(ranger.canTreatFrom(s, .{ .dinosaur = h }, gate, false));
    try expect(!ranger.canTreatFrom(s, .{ .dinosaur = h }, outside, true));
    const bits: u32 = @intFromFloat(d.flags);
    d.flags = @floatFromInt(bits | park.spatial.CARRIED);
    try expect(!ranger.careReady(s, .{ .dinosaur = h }) and ranger.careCovered(s, h));
    try expect(!ranger.canTreatFrom(s, .{ .dinosaur = h }, gate, true));
    d.flags = @floatFromInt(bits);
    plan.wild.airborne = true;
    try expect(!ranger.careReady(s, .{ .dinosaur = h }) and ranger.careCovered(s, h));
    plan.wild.airborne = false;
    plan.wild.foray = outside;
    try expect(!ranger.careReady(s, .{ .dinosaur = h }) and ranger.careCovered(s, h));
    try expect(!ranger.canTreatFrom(s, .{ .dinosaur = h }, gate, true));
    plan.wild.foray = -1;
    try expect(ranger.canTreatFrom(s, .{ .dinosaur = h }, gate, false));
    try s.submit(.{ .edit = &.{.{ .tool = .ungate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    try expect(ranger.needsAttention(s, h));
    try s.submit(.{ .edit = &.{.{ .tool = .gate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    try expect(!ranger.needsAttention(s, h));
}

test {
    _ = @import("staff_sequence_test.zig");
    _ = @import("staff_medical_test.zig");
}

test "staff response: an escape interrupts a queued, outbound or loaded catch and the same goat is collected later" {
    const ops = @import("operations.zig");
    const wild = @import("../wildlife/wildlife.zig");
    const control = @import("../dinosaurs/animal_control.zig");
    const passenger = @import("../wildlife/stock_passenger.zig");
    const Stage = enum { queued, outbound, loaded };
    for (std.enums.values(Stage)) |step| {
        var p = try fixture.Park.init();
        defer p.deinit();
        const s = &p.s;
        try s.submit(.{ .staff = .{ .role = .ranger, .count = 1 } });
        const pickup = if (step == .loaded) try collectStock(s) else try requestStock(s);
        if (step == .outbound) {
            while (s.time.tick < 3300) {
                try s.step();
                const order = s.ops.request(pickup.id) orelse return error.LostCatch;
                const crew = s.ops.find(order.worker orelse continue).?;
                if (crew.garage.stage == .none and crew.duty.phase == .outbound) break;
            } else return error.MissingJeep;
        }
        const number = pickup.number;
        try equal(step == .loaded, passenger.aboard(s, number) != null);
        const h = s.population.?.registry.handle(.dinosaur, 0).?;
        try expect(wild.sedate(s, h));
        try expect(wild.load(s, h));
        try expect(wild.unload(s, h, 42 * 128 + 82));
        try expect(wild.escaped(s, h));
        // Let the periodic scan discover the escape when already loaded.
        if (step != .loaded) _ = try ops.request(s, .{ .task = .rescue, .subject = h });
        const before = s.time.tick;
        const missed = s.ops.stats.expired;
        while (s.time.tick < before + (if (step == .queued) @as(u64, 8 * hz) else hz)) {
            try s.step();
            if (step == .queued) try expect(s.ops.request(pickup.id).?.worker == null);
            for (s.ops.orders.items) |o| {
                if (o.work.task == .rescue and o.worker != null) break;
            } else continue;
            break;
        } else return error.EmergencyIgnored;
        try expect(s.ops.request(pickup.id).?.worker == null);
        try expect(control.stockAt(s, number) != null and passenger.aboard(s, number) == null);
        try equal(0, s.ops.services.totals.collected);
        try ops.validate(s);
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        try fixture.resumePark(s, bytes);
        while (s.time.tick < before + 5100 and s.ops.request(pickup.id) != null) try s.step();
        try equal(1, s.ops.services.totals.recovered);
        try equal(1, s.ops.services.totals.collected);
        try equal(missed, s.ops.stats.expired);
        try expect(!s.ops.collecting(number));
        try expect(control.stockAt(s, number) != null and passenger.aboard(s, number) == null);
        try ops.validate(s);
    }
}

test "staff response: a cardiac call diverts the only rescue helicopter until the crew can resume" {
    const ops = @import("operations.zig");
    const wild = @import("../wildlife/wildlife.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const id = try fixture.helipad(s);
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    try s.submit(.{ .demolish = 19 });
    const patient = try fixture.firstCouple(s);
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try expect(wild.sedate(s, h) and wild.load(s, h) and wild.unload(s, h, 12 * 128 + 48));
    const rescue = try ops.request(s, .{ .task = .rescue, .subject = h });
    try s.step();
    try equal(rescue, s.ops.at(id, 0).?.duty.job.order);
    try expect(try ops.emergency(s, patient, .heart));
    try s.step();
    try equal(.medical, s.ops.at(id, 0).?.duty.job.task);
    try expect(s.ops.request(rescue).?.worker == null);
    try ops.validate(s);
    const bytes = try s.checkpoint(t.allocator);
    defer t.allocator.free(bytes);
    try fixture.resumePark(s, bytes);
    while (s.time.tick < 5500 and (s.ops.request(rescue) != null or s.ops.at(id, 0).?.duty.phase != .idle)) try s.step();
    try equal(1, s.ops.stats.treated);
    try equal(1, s.ops.services.totals.flown);
    try equal(1, s.ops.services.totals.recovered);
    try equal(0, s.ops.stats.expired);
    try expect(!wild.escaped(s, h));
    try equal(.idle, s.ops.at(id, 0).?.duty.phase);
    try ops.validate(s);
}

test "staff response: the owner pays once for 90 seconds of sleep and a guard tops up below 20 for free" {
    const ops = @import("operations.zig");
    const ranger = @import("dispatch_ranger.zig");
    const manual = @import("../vehicles/vehicle_manual.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const row = s.population.?.herd.kernel.dinoRow(h.index);
    const plan = &s.population.?.herd.plans[h.index];
    const job = for (s.ops.actors.items) |*a| {
        if (a.duty.post.role == .ranger) break a.duty;
    } else return error.NoRangers;
    try manual.take(s, job.person);
    s.owner = .{ .mode = .drive, .lot = job.post.lot, .vehicle = job.person };
    const e = s.population.?.registry.get(job.person).?;
    e.x = row.x;
    e.y = row.y;
    e.z = row.z;
    const before = s.ops.stats.work_cost;
    const price = s.catalog.?.data().settings.tranq_cost;
    try manual.work(s, job.person);
    try equal(90, plan.timer);
    try equal(before + price, s.ops.stats.work_cost);
    try t.expectError(error.AlreadyAsleep, ops.request(s, .{ .task = .settle, .subject = h }));
    try expect(!try ranger.sleep(s, h, 0, true));
    const start = s.time.tick;
    while (s.time.tick < start + 90 * hz - 1) try s.step();
    try equal(park.animals.DS.DS_SLEEP, row.state);
    while (s.time.tick < start + 90 * hz + 1) try s.step();
    try expect(row.state != park.animals.DS.DS_SLEEP);
    try equal(1, s.ops.services.rangers.billed);
    try expect(try ranger.sleep(s, h, 0, true));
    plan.timer = 20;
    try expect(try ranger.sleep(s, h, 0, false));
    try equal(20, plan.timer);
    plan.timer -= @import("../../integration/clock.zig").TICK;
    try expect(try ranger.sleep(s, h, 0, false));
    try equal(60, plan.timer);
    try equal(2, s.ops.services.rangers.billed);
}

test "staff response: the pilot aims for two seconds, attaches a sling for four and tops up during lift" {
    const ops = @import("operations.zig");
    const wild = @import("../wildlife/wildlife.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const id = try fixture.helipad(s);
    try s.submit(.{ .staff = .{ .role = .ranger, .count = 0 } });
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    try expect(wild.sedate(s, h) and wild.load(s, h) and wild.unload(s, h, 12 * 128 + 48));
    const row = s.population.?.herd.kernel.dinoRow(h.index);
    const plan = &s.population.?.herd.plans[h.index];
    @import("../dinosaurs/behavior.zig").pause(plan, row, .idle, 60);
    const rescue = try ops.request(s, .{ .task = .rescue, .subject = h });
    while (s.time.tick < 2750 and !s.ops.request(rescue).?.helped) try s.step();
    const aim = s.time.tick;
    try equal(aim + 2 * hz, s.ops.at(id, 0).?.duty.until);
    while (s.time.tick < aim + 2 * hz - 1) try s.step();
    try equal(0, s.ops.services.rangers.billed);
    try s.step();
    try equal(1, s.ops.services.rangers.billed);
    try equal(aim + 6 * hz, s.ops.at(id, 0).?.duty.until);
    while (s.time.tick < aim + 6 * hz - 1) try s.step();
    try expect(!row.has(park.spatial.CARRIED));
    plan.timer = 22;
    try s.step();
    try expect(row.has(park.spatial.CARRIED));
    try equal(25, plan.timer);
    try equal(1, s.ops.services.rangers.billed);
    try ops.validate(s);
}

test "staff response: a wild pig waits through both closed routes and goes to the hungrier of two predator pens" {
    const ops = @import("operations.zig");
    const stock = @import("../wildlife/stock_rescue.zig");
    const birth = @import("../wildlife/stock_birth.zig");
    const ranger = @import("dispatch_ranger.zig");
    const control = @import("../dinosaurs/animal_control.zig");
    var p = try fixture.Park.init();
    defer p.deinit();
    const s = &p.s;
    const k = s.population.?.herd.kernel;
    const m = &park.world.get().map;
    const rates = s.catalog.?.data();
    const base = for (s.ops.actors.items) |a| {
        if (a.duty.post.role == .ranger) break a.duty.base;
    } else return error.NoRangers;
    // The animals wander. Fence the pen once none stands on the line.
    for (0..600) |_| {
        s.submit(.{ .edit = &.{
            .{ .tool = .fence, .x = 63, .z = 30, .axis = .z, .length = 22 },
            .{ .tool = .gate, .x = 63, .z = 43, .axis = .z, .length = 2 },
        } }) catch |err| switch (err) {
            error.OccupiedByResident => {
                try s.step();
                continue;
            },
            else => return err,
        };
        break;
    } else return error.OccupiedByResident;
    for ([_]u16{ 65, 57 }) |x| {
        const hunter = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, rates, .{ .species = "deinonychus", .x = x, .z = 37 });
        k.dinoRow(hunter.index).hunger = 0;
    }
    const far = m.regionOf(57, 37);
    const near = m.regionOf(65, 37);
    try expect(near != far and m.isExhibit(near) and m.isExhibit(far));
    // The better supplied pen is closest and its hunter was seen first.
    for (m.regionInfo(near).?.cells[0..4]) |cell| {
        _ = try birth.grown(&s.population.?.herd, park.spatial.GOAT, @intCast(@rem(cell, m.n)), @intCast(@divTrunc(cell, m.n)));
    }
    const pig = try birth.grown(&s.population.?.herd, park.spatial.PIG, 82, 43);
    const job = try stock.request(s, pig);
    try expect(m.region[@intCast(job.destination)] == far and stock.reachable(s, job));
    const auto = stock.catchJob(s, base) orelse return error.MissedAutomaticCatch;
    try equal(pig, auto.number);
    try equal(far, m.region[@intCast(auto.destination)]);
    const id = try ops.request(s, .{ .task = .collect, .lot = pig });
    try expect(stock.catchJob(s, base) == null);
    const missed = s.ops.stats.expired;
    // Isolate the launch cell. The pickup stays wild, so the posted
    // order must wait for access instead of silently losing its target.
    const x = @rem(base, m.n);
    const z = @divTrunc(base, m.n);
    const at: usize = @intCast(base);
    const surface = m.flags[at];
    // A continuous road would turn each of these fences into a gate.
    _ = m.setCell(base, surface & ~(park.map.ROAD | park.map.TRACK), m.bridge[at], m.tree[at], m.deck[at], m.hole[at] != 0);
    for ([_]i32{ 0, 1 }) |offset| {
        _ = m.setEdge(0, (z + offset) * m.n + x, park.map.FENCE_HIGH);
        _ = m.setEdge(1, z * (m.n + 1) + x + offset, park.map.FENCE_HIGH);
    }
    try expect(!ranger.reachable(base, job.pickup));
    for (0..6 * hz) |_| try s.step();
    try expect(s.ops.request(id).?.worker == null and s.ops.collecting(pig));
    for ([_]i32{ 0, 1 }) |offset| {
        _ = m.setEdge(0, (z + offset) * m.n + x, park.map.FENCE_NONE);
        _ = m.setEdge(1, z * (m.n + 1) + x + offset, park.map.FENCE_NONE);
    }
    _ = m.setCell(base, surface, m.bridge[at], m.tree[at], m.deck[at], m.hole[at] != 0);
    // The road is open but the interior gate has now gone.
    try s.submit(.{ .edit = &.{.{ .tool = .ungate, .x = 63, .z = 43, .axis = .z, .length = 2 }} });
    try expect(ranger.reachable(base, job.pickup) and !ranger.reachable(base, job.destination));
    for (0..8 * hz) |_| try s.step();
    try expect(s.ops.request(id).?.worker == null and s.ops.collecting(pig));
    try s.submit(.{ .edit = &.{.{ .tool = .gate, .x = 63, .z = 43, .axis = .z, .length = 2 }} });
    while (s.time.tick < 5100 and s.ops.request(id) != null) try s.step();
    try equal(1, s.ops.services.totals.collected);
    try equal(missed, s.ops.stats.expired);
    const alive = control.stockAt(s, pig) orelse return error.LostPig;
    const c = m.cellOf(alive.x, alive.z);
    try equal(m.regionOf(57, 37), m.regionOf(c.x, c.z));
    try expect(!alive.has(park.animals.SF.SF_DEAD) and stock.wild(alive) == null);
    try ops.validate(s);
}
