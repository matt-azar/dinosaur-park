//! The board reads the dispatcher's real orders. It never creates a
//! disturbance, a patient or a breakdown just to produce a task.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const rec = @import("../../game/staff/operation_records.zig");
const ranger = @import("../../game/staff/dispatch_ranger.zig");
const wildlife = @import("../../game/wildlife/wildlife.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const staff = @import("../../presentation/staff.zig");
const ro = @import("roster.zig");
const people = @import("roster_people.zig");
const Body = ro.Body;
const Text = ro.Text;
const print = std.fmt.bufPrint;

fn target(buf: []u8, s: *const Sim, job: rec.Assignment) !Text {
    if (job.subject) |h| {
        const e = s.population.?.registry.read(h) orelse return "Target unavailable";
        if (h.kind == .guest) return print(buf, "Guest #{d}", .{e.number});
        const w = &s.population.?.herd.plans[h.index].wild;
        const name = if (w.name_len != 0) w.label() else s.catalog.?.data().species[w.species].name;
        return print(buf, "{s} #{d}", .{ name, e.number });
    }
    if (job.task == .mend) {
        const edge = @import("../../world/edit_fence.zig").Edge.decode(job.lot);
        return print(buf, "Fence at {d}, {d}", .{ edge.x, edge.z });
    }
    if (job.task == .collect or job.task == .care) return print(buf, "Livestock #{d}", .{job.lot});
    return print(buf, "{s} #{d}", .{ people.site(s, job.lot), job.lot });
}

fn orders(b: *Body, s: *const Sim) !void {
    var cols: [3]clay.Rect = undefined;
    clay.row(.{ .x = 8, .w = b.w - 16, .h = 32 }, 7, &.{ 0, 86, 82 }, &cols);
    var buf: [160]u8 = undefined;
    try ro.heading(b, try print(&buf, "OPEN ORDERS    {d}", .{s.ops.orders.items.len}));
    if (s.ops.orders.items.len == 0) try ro.note(b, "No outstanding calls. Crews respond automatically to emergencies, escapes, sickness and breakdowns.");
    var pos: usize = 0;
    for ([_]bool{ true, false }) |urgent| {
        for (s.ops.orders.items) |*o| {
            if (o.urgent() != urgent) continue;
            const index = pos;
            pos += 1;
            const y = ro.row(b, 49) orelse continue;
            try ro.band(b, y, 49, index);
            const site = try target(&buf, s, o.work);
            var title: [232]u8 = undefined;
            try ro.cell(b.*, cols[0].x, y + 7, cols[0].w, try print(&title, "#{d}    {s}    •    {s}", .{ o.id, people.task(o.work.task), site }), 12, if (urgent) ro.bad else ro.ink);
            const actor = if (o.worker) |h| s.ops.find(h) else if (o.work.task == .security) @import("../../game/staff/staff_security.zig").responder(s, o.work.lot) else null;
            const case = s.ops.cases.get(o.id);
            const note = if (actor) |a|
                try print(&buf, "{s} from #{d}    •    {s}", .{ people.role(a.duty.post.role), a.duty.post.lot, people.activity(s, a) })
            else if (case != null and case.?.visit.clinic != 0)
                try print(&buf, "{s} clinic #{d}", .{ if (o.helped) "Being treated at" else "Walking to", case.?.visit.clinic })
            else if (o.aided != 0) "First aid given by a guard" else "Awaiting a crew";
            try ro.cell(b.*, cols[0].x, y + 27, cols[0].w, note, 11, ro.dim);
            const left = (o.deadline -| s.time.tick + HZ - 1) / HZ;
            try ro.cell(b.*, cols[1].x, y + 17, cols[1].w, if (o.helped) (if (o.work.task == .medical) "In care" else "On site") else try print(&buf, "{d}:{d:0>2} left", .{ left / 60, left % 60 }), 11, if (o.helped) ro.good else if (left <= 20) ro.bad else ro.dim);
            if (actor) |a| try b.c.?.button(b.x + cols[2].x, y + 8, cols[2].w, cols[2].h, "Follow", .{ .staff = .{ .inspect = a.duty.person } }, false);
        }
    }
}

fn requestButton(b: Body, slot: clay.Rect, y: f32, h: rec.Handle, task: rec.Task, label: Text, cost: u32) !void {
    var buf: [48]u8 = undefined;
    const text = if (cost == 0) label else try print(&buf, "{s} ${d}", .{ label, cost });
    try b.c.?.button(b.x + slot.x, y + 3, slot.w, slot.h, text, .{ .staff = .{ .request = .{ .task = task, .subject = h } } }, false);
}

fn animals(b: *Body, s: *const Sim, r: staff.Report) !void {
    var cols: [4]clay.Rect = undefined;
    clay.row(.{ .x = 8, .w = b.w - 12, .h = 30 }, 6, &.{ 0, 88, 122, 122 }, &cols);
    const available = r.bill.filled.get(.ranger);
    var buf: [154]u8 = undefined;
    try ro.heading(b, try print(&buf, "RANGER CALLS    •    {d} STAFFED", .{available}));
    if (available == 0) {
        try ro.note(b, "A staffed Ranger Station can treat sick animals, answer sterilization requests, sedate animals and recover escapees.");
        return;
    }
    const pop = &s.population.?;
    const rates = &s.catalog.?.data().settings;
    var count: usize = 0;
    for ([_]bool{ true, false }) |priority| {
        for (0..pop.registry.slots(.dinosaur)) |i| {
            const h = pop.registry.handle(.dinosaur, i) orelse continue;
            if (!ranger.ready(s, h)) continue;
            const d = pop.herd.kernel.dinoRow(i);
            const sick = @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0;
            const escaped = wildlife.escaped(s, h);
            const request = wildlife.canSpay(s, h);
            if (priority != (sick or escaped or request)) continue;
            const index = count;
            count += 1;
            const y = ro.row(b, 37) orelse continue;
            const asleep = d.state == park.animals.DS.DS_SLEEP;
            try ro.band(b, y, 37, index);
            const name = try target(&buf, s, .{ .subject = h });
            try ro.cell(b.*, cols[0].x, y + 11, cols[0].w, name, 11.5, ro.ink);
            const condition = if (escaped) "Loose" else if (sick) "Sick" else if (request) "Requested" else if (asleep) "Sleeping" else "Awake";
            try ro.cell(b.*, cols[1].x, y + 11, cols[1].w, condition, 11.5, if (priority) ro.bad else ro.dim);
            if (ranger.reserved(s, h)) {
                try ro.cell(b.*, cols[3].x, y + 11, cols[3].w, "Order open", 11.5, ro.good);
                continue;
            }
            var slot: usize = 3;
            if (escaped) {
                try requestButton(b.*, cols[slot], y, h, .rescue, "Rescue", if (asleep) 0 else rates.tranq_cost);
                slot -= 1;
            }
            if (sick) {
                try requestButton(b.*, cols[slot], y, h, .care, "Treat", rates.treat_cost);
                slot -= 1;
            }
            if (request and slot >= 2)
                try requestButton(b.*, cols[slot], y, h, .spay, if (d.has(park.spatial.MALE)) "Neuter" else "Spay", wildlife.spayCost(s, h))
            else if (!asleep and !escaped) try requestButton(b.*, cols[slot], y, h, .settle, "Sedate", rates.tranq_cost);
        }
    }
    if (count == 0) try ro.note(b, "No animals within reach. Airborne animals can be treated once they land.");
}

pub fn dispatch(b: *Body, s: *const Sim, r: staff.Report) !void {
    const stats = s.ops.stats;
    const counts = s.ops.services.totals;
    var buf: [240]u8 = undefined;
    try orders(b, s);
    b.y += 6;
    try animals(b, s, r);
    b.y += 6;
    try ro.heading(b, "RESPONSE RECORD");
    try summary(b, 0, "Medical calls", try print(&buf, "{d} treated    •    {d} airlifts    •    {d} walk-ins", .{ stats.treated, counts.flown, counts.walked }));
    try summary(b, 1, "Emergencies", try print(&buf, "{d} treated on site    •    {d} evacuated    •    {d} deaths", .{ counts.onsite, counts.evacuated, counts.lost }));
    try summary(b, 2, "Security", try print(&buf, "{d} settled    •    {d} thefts prevented    •    ${d} lost", .{ stats.resolved, counts.prevented, counts.losses }));
    try summary(b, 3, "Rangers", try print(&buf, "{d} treated    •    {d} sterilized    •    {d} returned home", .{ stats.care, counts.sterilized, counts.recovered }));
    try summary(b, 4, "Other work", try print(&buf, "{d} livestock recovered    •    {d} orders expired", .{ counts.collected, stats.expired }));
}
fn summary(b: *Body, i: usize, label: Text, value: Text) !void {
    const y = ro.row(b, 29) orelse return;
    try ro.band(b, y, 29, i);
    try ro.cell(b.*, 8, y + 8, 121, label, 11.5, ro.ink);
    try ro.cell(b.*, 136, y + 8, b.w - 144, value, 11.5, ro.dim);
}

fn pending(s: *const Sim, task: rec.Task, lot: u32) bool {
    for (s.ops.orders.items) |o| if (o.work.task == task and o.work.lot == lot) return true;
    return false;
}
fn fences(b: *Body, s: *const Sim, ids: []const u32, broken: bool, mechanics: u32) !void {
    if (ids.len == 0) return;
    try ro.heading(b, if (broken) "FENCE BREACHES" else "DAMAGED FENCES");
    for (ids, 0..) |id, index| {
        const y = ro.row(b, 36) orelse continue;
        const e = @import("../../world/edit_fence.zig").Edge.decode(id);
        var buf: [84]u8 = undefined;
        try ro.band(b, y, 36, index);
        try ro.cell(b.*, 8, y + 11, b.w - 215, try print(&buf, "{s} fence at {d}, {d}    •    {s}", .{ if (e.axis == .x) "Horizontal" else "Vertical", e.x, e.z, if (broken) "Breach" else "Damaged" }), 11.5, if (broken) ro.bad else ro.warn);
        if (pending(s, .mend, id) or mechanics == 0) {
            try ro.cell(b.*, b.w - 147, y + 11, 144, if (pending(s, .mend, id)) "Repair ordered" else "No mechanics", 11.5, ro.dim);
        } else try ro.button(b.*, b.w - 130, y + 4, 126, try print(&buf, "Mend ${d}", .{s.catalog.?.data().settings.repair_cost}), .{ .request = .{ .task = .mend, .lot = id } }, false);
    }
}

pub fn repairs(b: *Body, s: *Sim, r: staff.Report) !void {
    try s.ops.fences.refresh(s);
    const data = s.catalog.?.data();
    const rates = &data.settings;
    const mechanics = r.bill.filled.get(.maintenance);
    var buf: [232]u8 = undefined;
    var broken: u32 = 0;
    var claimed: u32 = 0;
    for (s.buildings.rows.items) |e| if (e.broken) {
        broken += 1;
        if (s.ops.repairing(e.id)) claimed += 1;
    };
    try ro.heading(b, try print(&buf, "MAINTENANCE    •    {d} MECHANICS    •    {d} BROKEN BUILDINGS", .{ mechanics, broken }));
    try ro.note(b, try print(&buf, "Mechanics mend breaches first, then fix broken buildings and damaged fences. Fence repairs cost ${d} each. A building costs ${d} to fix, or ${d} for immediate contractor service.", .{ rates.repair_cost, rates.fix_cost, rates.contractor_cost }));
    if (broken > 1 and claimed == 0) {
        if (ro.row(b, 35)) |y|
            try ro.button(b.*, 0, y + 2, 262, try print(&buf, "Contract all {d} repairs    ${d}", .{ broken, @as(u64, broken) * rates.contractor_cost }), .{ .contractor = 0 }, false);
    }
    try fences(b, s, s.ops.fences.gaps.items, true, mechanics);
    for ([_]bool{ true, false }) |only_broken| {
        if (!only_broken) try fences(b, s, s.ops.fences.damaged.items, false, mechanics);
        var count: usize = 0;
        for (s.buildings.rows.items) |e| {
            if (e.broken != only_broken or e.ready > s.time.tick or !e.canBreak(data)) continue;
            if (count == 0) try ro.heading(b, if (only_broken) "BROKEN BUILDINGS" else "BUILDING CONDITION");
            const index = count;
            count += 1;
            const y = ro.row(b, 39) orelse continue;
            try ro.band(b, y, 39, index);
            const repairing = s.ops.repairing(e.id);
            const tone: u32 = if (e.broken) ro.bad else if (e.wear > 70) ro.warn else ro.ink;
            try ro.cell(b.*, 8, y + 13, 199, try print(&buf, "{s} #{d}", .{ e.definition(data).name, e.id }), 11.5, tone);
            if (!e.broken and !repairing) {
                try b.c.?.box(b.x + 215, y + 18, 61, 7, 3, 0xcebc9b);
                if (e.wear > 0) try b.c.?.box(b.x + 215, y + 18, @max(3, 61 * ro.f(e.wear) / 100), 7, 3, tone);
            } else try ro.cell(b.*, 214, y + 13, 96, if (repairing) "Ordered" else "Closed", 11.5, tone);
            if (repairing) continue;
            const right = b.w - 4;
            if (mechanics != 0) {
                if (!e.broken and !pending(s, .inspect, e.id))
                    try ro.button(b.*, right - 242, y + 5, 94, "Inspect", .{ .request = .{ .task = .inspect, .lot = e.id } }, false);
                if (e.broken or (e.wear > 0 and !s.visits.activeAt(e.id) and !s.ops.held(e.id)))
                    try ro.button(b.*, if (e.broken) right - 242 else right - 140, y + 5, if (e.broken) 94 else 140, try print(&buf, "Fix ${d}", .{rates.fix_cost}), .{ .request = .{ .task = .repair, .lot = e.id } }, false);
            }
            if (e.broken)
                try ro.button(b.*, right - 140, y + 5, 140, try print(&buf, "Contract ${d}", .{rates.contractor_cost}), .{ .contractor = e.id }, false)
            else if (mechanics == 0 or e.wear == 0 or s.visits.activeAt(e.id) or s.ops.held(e.id))
                try ro.cell(b.*, right - 129, y + 13, 125, try print(&buf, "{d}% wear", .{e.wear}), 11.5, ro.dim);
        }
    }
    try ro.note(b, "Wear grows with use. A repair resets it. Busy buildings finish serving their guests before preventive work can start.");
    try ro.heading(b, "WORK COMPLETED");
    try ro.note(b, try print(&buf, "{d} inspections, {d} buildings repaired, {d} contractor repairs and {d} fences mended.", .{ s.ops.stats.inspections, s.ops.stats.repaired, s.ops.contracted, s.ops.mended }));
}
