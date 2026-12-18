//! Opt-in Showcase fixtures for the animal inspector and a live ranger
//! visit. Keep the stock park and its transport network, advance a fertile
//! pair to their due date and introduce a single illness beside a fence.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const areas = @import("src/game/wildlife/wildlife.zig");
const Event = @import("src/game/simulation/events.zig").Event;
const ai = @import("src/game/dinosaurs/behavior.zig");
const ranger = @import("src/game/staff/dispatch_ranger.zig");
const format = @import("src/saves/format.zig");
const sp = park.spatial;
const out = std.debug.print;
const sick = park.animals.DF.DF_SICK;

fn save(s: *Simulation, io: std.Io, dir: []const u8, name: []const u8) !void {
    var path: [4096]u8 = undefined;
    const file = try std.fmt.bufPrint(&path, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, file);
    out("SAVED {s} tick={d}\n", .{ name, s.time.tick });
}

fn family(s: *Simulation, io: std.Io, dir: []const u8) !void {
    const b = &s.population.?.herd;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or b.kernel.dinoRow(i).has(sp.DEAD | sp.CARRIED | sp.CARNIVORE)) continue;
        const wild = &b.plans[i].wild;
        wild.sterile = false;
        wild.breed_days = wild.kind.profile().every;
    }
    for (0..600) |_| {
        try s.step();
        if (b.ecology.nests.items.len > 0) break;
    }
    if (b.ecology.nests.items.len == 0) return error.NoNest;
    const nest = b.ecology.nests.items[0];
    const m = &park.world.get().map;
    const point = m.cellCenter(@rem(nest.cell, m.n), @divTrunc(nest.cell, m.n));
    for (0..80) |_| try s.step();
    out("NEST id={d} eggs={d} xyz={d:.2},{d:.2},{d:.2}\n", .{ nest.id, nest.count, point.x, point.y, point.z });
    var event = Event{ .tick = s.time.tick, .kind = undefined };
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        const n: u32 = @intFromFloat(d.number);
        if (n != nest.mother and n != nest.sire) continue;
        const h = s.population.?.registry.handle(.dinosaur, i).?;
        const name: []const u8 = if (n == nest.mother) "Hazel" else "Oak";
        try areas.apply(s, .{ .rename = .{ .subject = h, .name = name } }, n, &event);
        const wild = &b.plans[i].wild;
        out("PARENT {s} {s} #{d} row={d} breeding={s} xyz={d:.2},{d:.2},{d:.2}\n", .{ name, @tagName(wild.kind), n, i, @tagName(wild.breeding), d.x, d.y, d.z });
    }
    try save(s, io, dir, "family");
}

fn visit(s: *Simulation, io: std.Io, dir: []const u8) !void {
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    const patient = candidate: {
        for (0..1200) |tick| {
            try s.step();
            if (tick == 160) {
                for (b.kernel.d_live, 0..) |live, j| {
                    if (live == 0 or b.plans[j].wild.label().len == 0) continue;
                    const animal = b.kernel.dinoRow(j);
                    out("FAMILY {s} xyz={d:.2},{d:.2},{d:.2}\n", .{ b.plans[j].wild.label(), animal.x, animal.y, animal.z });
                }
                try save(s, io, dir, "family-walk");
            }
            if (tick < 160 or tick % 15 != 10) continue;
            for (b.kernel.d_live, 0..) |live, j| {
                if (live == 0) continue;
                const animal = b.kernel.dinoRow(j);
                if (animal.has(sp.DEAD | sp.CARRIED | sp.CARNIVORE) or animal.thirst >= 0.75 or animal.hunger >= 0.75) continue;
                const h = s.population.?.registry.handle(.dinosaur, j).?;
                var fences: park.map.Fences = .{};
                m.gatherFences(animal.x, animal.z, animal.x, animal.z, 7, park.map.BODY_ALL, &fences);
                if (fences.n == 0 or !ranger.careCovered(s, h)) continue;
                const span = park.animals.Ground.now().cell();
                const close = for (fences.edges[0..fences.n]) |edge| {
                    const vertical = edge & (1 << 24) != 0;
                    const px = span * (@as(f64, @floatFromInt(edge & 4095)) + @as(f64, if (vertical) 0 else 0.5));
                    const pz = span * (@as(f64, @floatFromInt((edge >> 12) & 4095)) + @as(f64, if (vertical) 0.5 else 0));
                    if (park.animals.hyp(px - animal.x, pz - animal.z) < 6.75) break true;
                } else false;
                if (!close) continue;
                break :candidate h;
            }
        }
        return error.NoPatient;
    };
    const i = patient.index;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) | sick);
    ai.pause(p, d, .idle, 0);
    p.think = 0;
    const x = d.x;
    const z = d.z;
    const start = s.time.tick;
    out("PATIENT {s} #{d} row={d} xyz={d:.2},{d:.2},{d:.2}\n", .{ @tagName(p.wild.kind), d.number, i, x, d.y, z });
    try save(s, io, dir, "sick");
    var crew: ?usize = null;
    var waiting = false;
    var gate = false;
    var cured = false;
    var outbound_gate = false;
    var traveled: f64 = 0;
    var longest: f64 = 0;
    var old_x: f64 = 0;
    var old_z: f64 = 0;
    var home_start: u64 = 0;
    const original = s.ops.stats.care;
    var last_phase: ?@import("src/game/staff/operation_records.zig").Phase = null;
    for (0..4500) |_| {
        try s.step();
        if (!cured) {
            for (s.ops.actors.items, 0..) |*a, j| {
                const h = a.duty.job.subject orelse continue;
                if (a.duty.job.task != .care or !h.eql(patient)) continue;
                crew = j;
                break;
            }
        }
        const who = crew orelse continue;
        const a = &s.ops.actors.items[who];
        const e = s.population.?.registry.get(a.duty.person).?;
        if (cured) {
            const gap = park.animals.hyp(e.x - old_x, e.z - old_z);
            if (e.visible) longest = @max(gap, longest);
            traveled += gap;
            if (gap > 3.5) return error.RangerTeleported;
        }
        old_x = e.x;
        old_z = e.z;
        const on_site = for (s.gates.active.items) |motor| {
            const edge = m.cellCenter(motor.edge.x, motor.edge.z);
            if (park.animals.hyp(e.x - edge.x, e.z - edge.z) < 8) break true;
        } else false;
        const well = @as(u32, @intFromFloat(b.kernel.dinoRow(i).dflags)) & sick == 0 and s.ops.stats.care > original;
        if (last_phase != a.duty.phase) {
            out("PHASE +{d} crew={d} {s} ranger={d:.2},{d:.2} care={d}\n", .{ s.time.tick - start, who, @tagName(a.duty.phase), e.x, e.z, s.ops.stats.care });
            last_phase = a.duty.phase;
        }
        const label: []const u8 = if (!waiting and p.routine.errand == .ranger and p.route.empty()) blk: {
            waiting = true;
            break :blk "waiting";
        } else if (!gate and on_site) blk: {
            gate = true;
            break :blk "gate";
        } else if (!cured and well) blk: {
            if (a.duty.phase != .returning) return error.RangerDidNotDepart;
            cured = true;
            home_start = s.time.tick;
            break :blk "cured";
        } else if (cured and !outbound_gate and on_site and traveled > 4) blk: {
            outbound_gate = true;
            break :blk "gate-out";
        } else if (cured and a.duty.phase == .idle) "docked" else continue;
        out("VISIT {s} +{d} patient={d:.2},{d:.2},{d:.2} moved={d:.2}m errand={s} ranger={d:.2},{d:.2},{d:.2} phase={s}\n", .{
            label, s.time.tick - start, d.x, d.y, d.z, park.animals.hyp(d.x - x, d.z - z), @tagName(p.routine.errand), e.x, e.y, e.z, @tagName(a.duty.phase),
        });
        try save(s, io, dir, label);
        if (cured and a.duty.phase == .idle) {
            out("HOME ticks={d} traveled={d:.2}m longest_visible_step={d:.3}m\n", .{ s.time.tick - home_start, traveled, longest });
            if (!waiting or !gate or !outbound_gate or traveled <= 20) return error.MissingMilestone;
            return;
        }
    }
    out("VISIT stopped crew={?d} waiting={} gate={} cured={}\n", .{ crew, waiting, gate, cured });
    return error.IncompleteVisit;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.ExpectedShowcaseSaveAndOutputDirectory;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try Simulation.init(input, init.gpa);
    defer s.deinit();
    try family(&s, init.io, args[2]);
    try visit(&s, init.io, args[2]);
}
