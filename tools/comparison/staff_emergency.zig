//! Frozen staff-emergency journey on the real operations island. The only
//! forced incidents are a road cut, a breach and one critical medical call.
//! Usage: staff_emergency <fresh output directory> [handover].
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const command = @import("src/game/simulation/command.zig");
const Catalog = @import("src/integration/catalog.zig").Catalog;
const Capture = @import("src/saves/format.zig").Capture;
const ops = @import("src/game/staff/operations.zig");
const economy = @import("src/game/economy/economy.zig");
const people = @import("src/game/visitors/visitor_people.zig");
const wild = @import("src/game/wildlife/wildlife.zig");
const Handle = @import("src/game/simulation/entities.zig").Handle;
const edge = @import("src/world/edit_fence.zig").Edge{ .axis = .x, .x = 62, .z = 52 };
const hz = @import("src/integration/clock.zig").HZ;
const out = std.debug.print;

const Journey = struct {
    io: std.Io,
    dir: []const u8,
    handover: bool,

    fn save(j: Journey, s: *Sim, name: []const u8) !void {
        var path: [4096]u8 = undefined;
        try s.saveTo(s.allocator, j.io, try std.fmt.bufPrint(&path, "{s}/{s}.save", .{ j.dir, name }));
        out("SAVE {s} tick={d}\n", .{ name, s.time.tick });
    }

    fn where(s: *Sim, name: []const u8, h: Handle) !void {
        const e = s.population.?.registry.get(h) orelse return error.MissingPerson;
        out("LOCATE {s} {s} #{d} row={d} xyz={d:.2},{d:.2},{d:.2} visible={}\n", .{ name, @tagName(e.role), e.number, h.index, e.x, e.y, e.z, e.visible });
    }

    fn encourage(j: Journey, s: *Sim, h: Handle) !void {
        const e = s.population.?.registry.get(h) orelse return error.MissingWorker;
        const actions = @import("src/game/player/owner.zig");
        const boost = @import("src/game/staff/staff_effort.zig");
        s.owner = .{ .mode = .foot, .x = e.x, .y = e.y, .z = e.z };
        const target = @import("src/game/player/interaction.zig").target(s) orelse return error.MissingWorker;
        if (target.kind != .worker or !target.h.?.eql(h)) return error.WrongWorker;
        var prompt: [150]u8 = undefined;
        out("PROMPT {s}\n", .{target.promptKeys(&prompt, "F", "U")});
        var event = @import("src/game/simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
        for ([_][]const u8{ "worker_fresh", "worker" }, 1..) |expected, id| {
            try actions.apply(s, .use, @intCast(id), &event);
            if (event.subject == null or !event.subject.?.eql(h) or !std.mem.eql(u8, event.detail, expected) or boost.remaining(s, h) != 120) return error.MissingReply;
            out("SPEECH {s} remaining={d}\n", .{ event.detail, boost.remaining(s, h) });
        }
        try j.save(s, "reply");
        try actions.apply(s, .map, 3, &event);
    }

    fn start(j: Journey, s: *Sim) !Cases {
        while (s.time.tick < 1100) try s.step();
        try ops.validate(s);
        try s.submit(.{ .grant = 100000 });
        const original = economy.projected(s);
        try s.submit(.{ .staff = .{ .role = .cleaning, .count = 1 } });
        const reduced = economy.projected(s);
        try s.submit(.{ .staff = .{ .role = .cleaning, .count = 2 } });
        const hired = economy.projected(s);
        const wages = @import("src/game/economy/economy_payroll.zig").Role.cleaning.wage(s.catalog.?.data());
        if (hired.employees != 18 or hired.lodged != 12 or hired.hotel != 6 or hired.rooms != 3 or
            hired.salaries != original.salaries or reduced.salaries + wages != hired.salaries) return error.WrongHiring;
        out("HIRE tick={d} staff={d} lodged={d} rooms={d} hotel={d} wage={d} total={d} rent={d}\n", .{ s.time.tick, hired.employees, hired.lodged, hired.rooms, hired.hotel, wages, hired.salaries, hired.rent });
        const cleaner = s.ops.at(18, 0).?.duty.person;
        var identity = s.population.?.registry.get(cleaner).?.number;
        const day = economy.dayTicks(s.catalog.?.data());
        const limit = s.time.tick + day + day / 2;
        var changed: u8 = 0;
        var deadline = s.ops.find(cleaner).?.duty.next_shift;
        while (s.time.tick < limit and changed < 2) {
            try s.step();
            while (s.events.pop()) |ev| {
                if (ev.kind != .handover or ev.subject == null or !ev.subject.?.eql(cleaner)) continue;
                const duty = s.ops.find(cleaner).?.duty;
                const new_id = s.population.?.registry.get(cleaner).?.number;
                if (new_id == identity or duty.shift != (changed ^ 1) or economy.projected(s).salaries != hired.salaries) return error.InvalidShift;
                out("HANDOVER tick={d} due={d} #{d} to #{d} shift={d} {s}\n", .{ s.time.tick, deadline, identity, new_id, duty.shift, ev.detail });
                identity = new_id;
                deadline = duty.next_shift;
                changed += 1;
            }
        }
        if (changed != 2) return error.MissingShift;
        try where(s, "cleaner", cleaner);
        try j.save(s, "shift");
        const ledger = &s.economy.?.lifetime;
        if (ledger.get(.salaries) != hired.salaries or ledger.get(.staff_rent) != hired.rent or ledger.get(.staff_transport) != hired.transport) return error.WrongWage;
        out("PAYDAY wage={d} rent={d} transport={d}\n", .{ ledger.get(.salaries), ledger.get(.staff_rent), ledger.get(.staff_transport) });
        try j.encourage(s, cleaner);
        if (!j.handover) {
            // Give the incoming ranger one minute to reach the post. In
            // the second replay break the fence during the handoff.
            const until = s.time.tick + 60 * hz;
            while (s.time.tick < until) try s.step();
        }
        try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 83, .z = 16, .depth = 4 }} });
        try s.submit(.{ .relocate = .{ .id = 19, .x = 84, .z = 18, .rotation = 3 } });
        if (s.network.transfer(32, 33) == null) return error.MissingLine;
        try s.submit(.{ .edit = &.{.{ .tool = .remove_road, .x = 80, .z = 44, .width = 4, .depth = 4 }} });
        try s.step();
        if (s.network.transfer(32, 33) != null) return error.StillConnected;
        out("LINE lost tick={d}\n", .{s.time.tick});
        try j.save(s, "cut");
        try s.submit(.{ .edit = &.{.{ .tool = .road, .x = 80, .z = 44, .width = 4, .depth = 4 }} });
        try s.step();
        if (s.network.transfer(32, 33) == null) return error.Disconnected;
        out("LINE resumed tick={d}\n", .{s.time.tick});
        s.visits.stats.credit = 100;
        try people.arrivals(s);
        const patient = for (s.visits.parties.items) |*p| {
            if (p.size >= 2 and s.population.?.registry.get(p.leader()).?.visible) break p.leader();
        } else return error.MissingGuest;
        const animal = s.population.?.registry.handle(.dinosaur, 0) orelse return error.MissingDinosaur;
        const d = s.population.?.herd.kernel.dinoRow(animal.index);
        if (!wild.sedate(s, animal)) return error.CouldNotSedate;
        try @import("src/world/edit.zig").damageFence(s, edge, 3000);
        const rescue = try ops.request(s, .{ .task = .rescue, .subject = animal });
        const opened_log = s.events.log.total;
        if (!try ops.emergency(s, patient, .heart)) return error.MissingEmergency;
        out("BREACH tick={d} rescue={d} dinosaur={d} xyz={d:.2},{d:.2},{d:.2} notices={d} unread={d}\n", .{ s.time.tick, rescue, animal.index, d.x, d.y, d.z, s.events.log.total, s.events.log.unread });
        try where(s, "patient", patient);
        try j.save(s, "emergency");
        const before = Cases{ .patient = patient, .handover = j.handover, .animal = animal, .rescue = rescue, .opened = s.time.tick, .expired = s.ops.stats.expired, .treated = s.ops.stats.treated, .mended = s.ops.mended, .rescued = s.ops.services.totals.rescued, .billed = s.ops.stats.work_cost };
        var medic: ?Handle = null;
        var ranger: ?Handle = null;
        var crew: ?Handle = null;
        while (s.time.tick < before.opened + 90 * hz) {
            try s.step();
            for (s.ops.orders.items) |o| {
                const h = o.worker orelse continue;
                const slot = switch (o.work.task) {
                    .medical => &medic,
                    .rescue => &ranger,
                    .mend => &crew,
                    else => continue,
                };
                if (slot.* != null) continue;
                slot.* = h;
                out("DISPATCH +{d} order={d} {s} deadline={d}\n", .{ s.time.tick - before.opened, o.id, @tagName(o.work.task), o.deadline });
                try where(s, @tagName(o.work.task), h);
            }
            if (medic != null and ranger != null and crew != null) break;
        }
        if (medic == null or ranger == null or crew == null) return error.MissingCrew;
        try ops.validate(s);
        var reports: u32 = 0;
        for (opened_log + 1..s.events.log.total + 1) |serial| {
            const line = s.events.log.find(serial) orelse return error.MissingNotice;
            if (line.kind != .emergency or line.subject == null or !line.subject.?.eql(patient)) continue;
            if (!line.history_only or !line.display().minor) return error.UnneededAlert;
            reports += 1;
            out("NOTICE kind={s} cause={s} history_only={}\n", .{ @tagName(line.kind), line.detail(), line.history_only });
        }
        if (reports != 1) return error.WrongNoticeCount;
        try j.save(s, "dispatched");
        return before;
    }
};

const Cases = struct {
    patient: Handle,
    handover: bool,
    animal: Handle,
    rescue: u32,
    opened: u64,
    expired: u64,
    treated: u64,
    mended: u64,
    rescued: u64,
    billed: u64,

    fn finish(c: Cases, j: ?Journey, s: *Sim) ![32]u8 {
        var closed = false;
        var helped = false;
        var occupied = false;
        var contained = false;
        var treated = false;
        while (s.time.tick < c.opened + 240 * hz) {
            try s.step();
            const elapsed = s.time.tick - c.opened;
            if (s.ops.stats.expired != c.expired) return error.MissedDeadline;
            if (!closed and s.ops.mended > c.mended) {
                closed = true;
                out("REPAIR +{d}\n", .{elapsed});
            }
            if (!helped and s.ops.request(c.rescue) != null and s.ops.request(c.rescue).?.helped) {
                helped = true;
                out("RANGER +{d}\n", .{elapsed});
                if (j) |run| try run.save(s, "ranger");
            }
            if (!occupied and s.ops.at(19, 0).?.duty.seats != 0) {
                occupied = true;
                const medic = s.ops.at(19, 0).?.duty;
                out("MEDIC +{d} passengers={d}\n", .{ elapsed, medic.seats });
                try Journey.where(s, "clinic-buggy", medic.person);
                if (j) |run| try run.save(s, "medic");
            }
            if (!treated and s.ops.stats.treated > c.treated) {
                treated = true;
                if (!s.population.?.registry.contains(c.patient)) return error.MissingPatient;
                out("TREATED +{d}\n", .{elapsed});
            }
            if (!contained and s.ops.request(c.rescue) == null) {
                contained = true;
                if (wild.escaped(s, c.animal)) return error.UnsafeReturn;
                out("CONTAINED +{d}\n", .{elapsed});
            }
            if (closed and contained and treated and elapsed > 120 * hz) break;
        }
        if (!closed or !contained or !treated) return error.FailedRecovery;
        const rescued = s.ops.services.totals.rescued - c.rescued;
        // If the fence closed before the jeep arrived, its patient was
        // already in a legal exhibit. No rescue should be charged.
        if (rescued == 0 and (helped or !c.handover)) return error.MissingRescue;
        out("SERVICE assigned={d} helped={} rescued={d}\n", .{ c.rescue, helped, rescued });
        if (!s.population.?.registry.contains(c.animal) or s.population.?.herd.kernel.dinoRow(c.animal.index).has(park.spatial.DEAD)) return error.AnimalLost;
        try ops.validate(s);
        const digest = try s.digest(s.allocator);
        out("RECOVERED tick={d} charged={d} expired={d} notices={d} unread={d} hash={x}\n", .{ s.time.tick, s.ops.stats.work_cost - c.billed, s.ops.stats.expired - c.expired, s.events.log.total, s.events.log.unread, digest });
        return digest;
    }
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2 or args.len > 3 or (args.len == 3 and !std.mem.eql(u8, args[2], "handover"))) return error.ExpectedFreshDirectory;
    const j = Journey{ .io = init.io, .dir = args[1], .handover = args.len == 3 };
    const a = init.gpa;
    defer park.world.shutdown();
    try park.jobs.start(init.io, 1);
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    const input = try @import("src/world/island.zig").create(a, &catalog, 12345, 128);
    defer a.free(input.bytes);
    const saved, const c, const reference = blk: {
        var s = try Sim.init(try Capture.parse(input.bytes), a);
        defer s.deinit();
        try command.load(&s, @import("content").file("examples/operations.json"));
        const c = try j.start(&s);
        const saved = try s.checkpoint(a);
        errdefer a.free(saved);
        const digest = try c.finish(j, &s);
        try j.save(&s, "recovered");
        break :blk .{ saved, c, digest };
    };
    defer a.free(saved);
    park.world.reset();
    const snapshot = try Capture.parse(saved);
    try sim.loadMap(snapshot, a);
    var s = try Sim.init(snapshot, a);
    defer s.deinit();
    const resumed = try c.finish(null, &s);
    if (!std.mem.eql(u8, &reference, &resumed)) return error.ResumeDiverged;
    out("STAFF EMERGENCY PASS\n", .{});
}
