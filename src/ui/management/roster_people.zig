//! A post is the stable payroll slot. Its two employees, any relief
//! walking to work and the operating vehicle retain distinct lifetimes.
const std = @import("std");
const clay = @import("../clay.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const rec = @import("../../game/staff/operation_records.zig");
const entities = @import("../../game/simulation/entities.zig");
const names = @import("../../game/simulation/people_names.zig");
const manual = @import("../../game/vehicles/vehicle_manual.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const staff = @import("../../presentation/staff.zig");
const ro = @import("roster.zig");
const Body = ro.Body;
const Text = ro.Text;
const print = std.fmt.bufPrint;

pub fn role(id: entities.Role) Text {
    return switch (id) {
        .cleaner => "Cleaner",
        .gardener => "Landscaper",
        .surveyor => "Surveyor",
        .guard => "Security guard",
        .manager => "Dave",
        .paleontologist => "Paula",
        .commuter => "Off duty",
        .none => "Staff",
        .old_truck => "Truck",
        else => @import("../../game/player/owner_ride.zig").label(id),
    };
}
pub fn task(id: rec.Task) Text {
    return switch (id) {
        .patrol => "Patrol",
        .sweep => "Collect litter",
        .tend => "Tend garden",
        .survey => "Survey guests",
        .assist => "First aid",
        .inspect => "Inspect site",
        .repair => "Repair building",
        .care => "Treat animal",
        .medical => "Medical call",
        .security => "Disturbance",
        .mend => "Mend fence",
        .mow => "Mow grass",
        .spay => "Sterilize",
        .rescue => "Rescue animal",
        .collect => "Return livestock",
        .shield => "Protect guests",
        .settle => "Sedate animal",
    };
}
pub fn site(s: *const Sim, id: u32) Text {
    const e = s.buildings.get(id) orelse return "Site";
    return e.definition(s.catalog.?.data()).name;
}
pub fn activity(s: *const Sim, a: *const rec.Actor) Text {
    const d = &a.duty;
    if (manual.active(s, d.person)) return "Owner at the controls";
    const adviser = @import("../../game/staff/staff_adviser.zig");
    if (adviser.role(d.post.role) != null) return if (d.base < 0) "No path to the office" else adviser.status(d);
    if (a.crew.stage == .walking) return "Walking to the job";
    if (a.crew.stage == .returning) {
        if (d.blocked_since != 0) return "Way back blocked";
        if (d.job.task == .medical) return "Escorting a patient";
        return if (a.crew.from_post) "Walking to base" else "Walking to the vehicle";
    }
    if (d.blocked_since != 0) return "Waiting for traffic";
    if (a.garage.stage == .docking) return "Parking";
    if (a.garage.stage == .reversing) return "Backing out";
    if (d.phase == .idle and d.base < 0) return switch (d.post.role) {
        .tour => "No track loop",
        .bus => "No road access",
        else => "No access",
    };
    return switch (d.phase) {
        .idle => if (d.post.role == .tour) "At the station" else if (d.post.role == .bus and s.network.line(d.post.lot) == null) "No route" else "On standby",
        .working => task(d.job.task),
        .outbound => if (d.job.task == .patrol) "On patrol" else "On the way",
        .boarding => "Taking passengers",
        .touring => "On safari",
        .calling => "At the stop",
        .driving => "On route",
        .delivering => "Carrying an animal",
        .returning => if (d.seats > 0 and d.job.task == .medical) "Carrying a patient" else if (d.post.role == .tour) "Rejoining the track" else "Returning to base",
    };
}
fn relief(a: *const rec.Actor) Text {
    if (a.outing.active()) return if (a.outing.venue != 0) "Visiting a venue" else "Out for a walk";
    return if (a.duty.change.?.coming) "Relief on the way" else "Going home";
}

fn commutePhase(s: *const Sim, h: rec.Handle) ?Text {
    for (s.ops.rides.items) |ride| {
        if (ride.commuter == null or !ride.commuter.?.eql(h)) continue;
        return switch (ride.phase) {
            .walking => "To the stop",
            .waiting => "Waiting for a bus",
            .boarding => "Boarding",
            .aboard => "On the shuttle",
            .alighting => "Getting off",
        };
    }
    return null;
}

// Direct selections use the compact card in Hud._fill_info. The shift
// roster and dispatch tables stay in the Staff window.
// The worker keeps the same name as the walking prompt, including
// during a shift change when the relief is walking to or from the post.
pub fn onMap(c: @import("../hud/hud.zig").Canvas, s: *const Sim, r: staff.Report) !void {
    const h = r.selected orelse return;
    const a = s.ops.find(h) orelse return;
    const d = &a.duty;
    const subject = r.commuter orelse h;
    const vehicle = subject.kind == .vehicle;
    const take = vehicle and manual.canTake(s, subject);
    const boost = @import("../../game/staff/staff_effort.zig").remaining(s, subject);
    var buf: [224]u8 = undefined;
    const overlay = @import("../hud/overlay.zig");
    const layout = overlay.bounds(c, false);
    const who = names.staff(s, subject);
    const job_row: f32 = if (who != null) 22 else 0;
    const height: f32 = 121 + job_row + @as(f32, if (boost > 0) 23 else 0) + @as(f32, if (take) 35 else 0);
    const right = if (c.ui.settings.minimap and layout.top < height + 108) layout.left else c.width;
    const x = clay.anchor(.{ .w = right - 10, .h = c.height }, 336, height, .end, .start).x;
    const name = if (r.commuter != null) relief(a) else role(d.post.role);
    try @import("guests.zig").frame(c, x, 64, 336, height, if (who) |person| try person.full(&buf) else name);
    if (who != null) try c.line(x + 8, 114, 320, name, 11, ro.teal);
    const source = if (r.commuter != null)
        try print(&buf, "{s}, off duty. {s}", .{ role(d.post.role), if (d.post.home == 0) "Lives on the mainland" else site(s, d.post.home) })
    else if (d.post.lot != 0) try print(&buf, "From the {s}", .{site(s, d.post.lot)}) else "Park staff";
    try c.line(x + 8, 114 + job_row, 320, source, 10, ro.dim);
    const phase = if (r.commuter != null) (commutePhase(s, subject) orelse if (a.outing.until > s.time.tick) "Inside" else "Walking") else activity(s, a);
    try c.line(x + 8, 138 + job_row, 320, phase, 11, if (d.blocked_since != 0) ro.bad else ro.ink);
    const progress = if (r.commuter != null)
        try print(&buf, "Assigned to the {s}", .{site(s, d.post.lot)})
    else if (vehicle and (d.post.role == .bus or d.post.role == .tour))
        try print(&buf, "{d} / {d} aboard    •    {d} trips", .{ d.seats, @as(u8, if (d.post.role == .bus) 22 else 6), d.trips })
    else if (d.job.order != 0)
        try print(&buf, "{s}    •    Order #{d}", .{ task(d.job.task), d.job.order })
    else
        try print(&buf, "Tasks finished   {d}", .{d.finished});
    try c.line(x + 8, 161 + job_row, 320, progress, 10, ro.ink);
    if (boost > 0) try c.line(x + 8, 184 + job_row, 320, try print(&buf, "Working 30% faster for {d}:{d:0>2}", .{ boost / 60, boost % 60 }), 10, ro.good);
    if (take) try c.button(x + 8, 64 + height - 37, 156, 29, if (d.post.role == .helicopter) "Fly it yourself" else "Drive it yourself", .{ .take_vehicle = subject }, true);
}

fn detail(b: *Body, s: *const Sim, r: staff.Report, a: *const rec.Actor) !void {
    const d = &a.duty;
    const h = r.commuter orelse d.person;
    const driving = h.kind == .vehicle;
    if (s.population.?.registry.read(h) == null) return;
    const y = ro.row(b, 132) orelse return;
    const c = b.c.?;
    var text: [224]u8 = undefined;
    var distance: [32]u8 = undefined;
    const x: f32 = 114;
    try c.box(b.x, y, b.w, 129, 6, ro.stripe);
    try @import("roster_map.zig").draw(c, b.x + 8, y + 7, s, a, h);
    const w = b.w - x - 10;
    const name = if (r.commuter != null) relief(a) else role(d.post.role);
    const who = names.staff(s, h);
    try ro.cell(b.*, x, y + 9, w - 100, if (who) |person| try person.full(&text) else name, 13, ro.teal);
    const post = if (who != null)
        try print(&text, "{s}  •  {s} #{d}", .{ name, site(s, d.post.lot), d.post.lot })
    else
        try print(&text, "{s} #{d}", .{ site(s, d.post.lot), d.post.lot });
    try ro.cell(b.*, x, y + 34, w, post, 11.5, ro.dim);
    if (r.page == .vehicles or r.filled > 1) try ro.button(b.*, b.w - 91, y + 5, 84, "Next", .next, false);
    const phase = if (r.commuter != null) (commutePhase(s, h) orelse if (a.outing.until > s.time.tick) "Inside" else "Walking") else activity(s, a);
    const tone: u32 = if (d.base < 0 or d.blocked_since > 0) ro.bad else ro.ink;
    const live = if (d.job.order != 0 and r.commuter == null)
        try print(&text, "{s}    •    Order #{d}    {s}", .{ phase, d.job.order, task(d.job.task) })
    else if (driving and d.post.role == .bus)
        try print(&text, "{s}    •    {d} / 22 aboard    •    {d} calls", .{ phase, d.seats, d.trips })
    else if (driving and d.post.role == .tour)
        try print(&text, "{s}    •    {d} / 6 aboard    •    {d} tours", .{ phase, d.seats, d.trips })
    else if (r.commuter == null)
        try print(&text, "{s} • {d} task{s} done • {s}", .{ phase, d.finished, if (d.finished == 1) "" else "s", @import("preferences.zig").length(&distance, d.distance, c.ui.settings.dist_unit) })
    else if (a.outing.venue != 0)
        try print(&text, "{s}    •    {s} #{d}", .{ phase, site(s, a.outing.venue), a.outing.venue })
    else
        phase;
    try ro.cell(b.*, x, y + 54, w, live, 11.5, tone);
    const bonus = @import("../../game/staff/staff_effort.zig").remaining(s, h);
    var boost_text: [52]u8 = undefined;
    const boosted = if (bonus > 0) try print(&boost_text, "    •    +30% today, {d}:{d:0>2} left", .{ bonus / 60, bonus % 60 }) else "";
    const timing = if (d.post.rotates())
        try print(&text, "{s} shift    •    {s}    •    {s}", .{
            if ((d.shift ^ @as(u8, @intFromBool(r.commuter != null))) == 0) "Early" else "Late",
            if (d.post.home == 0) "Mainland" else site(s, d.post.home),
            if (d.change != null) relief(a) else if (d.next_shift <= s.time.tick) "Relief due" else "On duty",
        })
    else if (d.post.job == null) "Fixed crew salary" else "Permanent adviser";
    var info: [288]u8 = undefined;
    try ro.cell(b.*, x, y + 74, w, try print(&info, "{s}{s}", .{ timing, boosted }), 11.5, ro.dim);
    try ro.button(b.*, x, y + 96, 90, "Follow", .{ .inspect = h }, false);
    if (driving and manual.canTake(s, h)) {
        try c.button(b.x + x + 97, y + 96, 144, 28, if (d.post.role == .helicopter) "Fly it yourself" else "Drive it yourself", .{ .take_vehicle = h }, true);
    } else if (r.commuter != null) {
        try ro.button(b.*, x + 97, y + 96, 144, "On-duty crew", .{ .inspect = d.person }, false);
    } else if (d.change) |change| {
        try ro.button(b.*, x + 97, y + 96, 144, "Follow relief", .{ .inspect = change.person }, false);
    }
    if (d.post.rotates()) {
        const sec = (d.next_shift -| s.time.tick + HZ - 1) / HZ;
        const caption = if (sec != 0) try print(&text, "Change in {d}:{d:0>2}", .{ sec / 60, sec % 60 }) else "Change due";
        try ro.cell(b.*, x + 251, y + 104, w - 251, caption, 11, ro.dim);
    }
}

// A row already has space for the employee and their role. Use both
// lines for a long activity or station name at the same size as its peers.
fn rowText(b: Body, slot: clay.Rect, y: f32, text: Text, size: f32, color: u32) !void {
    var rest = text;
    const first = b.c.?.wrap(&rest, slot.w - 2, size);
    try ro.cell(b, slot.x, y + @as(f32, if (rest.len == 0) 15 else 5), slot.w, first, size, color);
    if (rest.len != 0) try ro.cell(b, slot.x, y + 24, slot.w, rest, size, color);
}

fn rosterRow(b: *Body, s: *const Sim, a: *const rec.Actor, r: staff.Report, n: usize, h: rec.Handle) !void {
    const d = &a.duty;
    const y = ro.row(b, 44) orelse return;
    const highlighted = if (r.commuter orelse r.selected) |p| p.eql(h) else false;
    const second = !h.eql(d.person);
    const label = if (second) relief(a) else role(d.post.role);
    const status = if (second) (commutePhase(s, h) orelse if (d.change.?.coming) "Coming in" else "Off duty") else activity(s, a);
    const c = b.c.?;
    var slots: [4]clay.Rect = undefined;
    clay.row(.{ .x = 8, .w = b.w - 16, .h = 32 }, 8, &.{ b.w * 0.29, 0, b.w * 0.26, 74 }, &slots);
    const hover = c.area(b.x, y, slots[3].x - 2, 44, .{ .staff = .{ .inspect = h } });
    if (hover or highlighted) try c.box(b.x, y, b.w, 43, 4, 0xdce6d3) else try ro.band(b, y, 44, n);
    var buf: [128]u8 = undefined;
    const who = names.staff(s, h);
    if (who) |person| {
        try ro.cell(b.*, slots[0].x, y + 5, slots[0].w, try person.full(&buf), 11, ro.ink);
        try ro.cell(b.*, slots[0].x, y + 24, slots[0].w, label, 9.5, ro.dim);
    } else try ro.cell(b.*, slots[0].x, y + 15, slots[0].w, label, 11, ro.ink);
    const state = if (r.page == .vehicles and d.post.role == .bus and d.next_stop != 0)
        try print(&buf, "Stop #{d} next", .{d.next_stop})
    else if (r.page == .vehicles and d.job.order != 0)
        try print(&buf, "{s} #{d}", .{ task(d.job.task), d.job.order })
    else
        status;
    try rowText(b.*, slots[1], y, state, 11, if (d.blocked_since != 0 or d.base < 0) ro.bad else ro.dim);
    const seat = @as(u16, d.post.slot) + 1;
    const holder = if (r.page == .vehicles and d.post.job != null and d.post.job.?.crewSize() > 1)
        try print(&buf, "{s} #{d} / {d}", .{ site(s, d.post.lot), d.post.lot, seat })
    else if (r.page == .vehicles or !d.post.rotates())
        try print(&buf, "{s} #{d}", .{ site(s, d.post.lot), d.post.lot })
    else
        try print(&buf, "{s} • Post #{d} / {d}", .{ if ((d.shift ^ @as(u8, @intFromBool(second))) == 0) "Early" else "Late", d.post.lot, seat });
    try rowText(b.*, slots[2], y, holder, 10.5, ro.dim);
    try c.button(b.x + slots[3].x, y + 6, slots[3].w, slots[3].h, "Inspect", .{ .staff = .{ .inspect = h } }, highlighted);
}

pub fn selected(b: *Body, s: *const Sim, r: staff.Report) !void {
    var buf: [220]u8 = undefined;
    if (r.page == .shifts) {
        if (ro.row(b, 35)) |y| {
            const department = if (r.role) |job| ro.title(job) else "Medical and air crews";
            try ro.cell(b.*, 2, y + 10, 296, try print(&buf, "{s}    •    {d} of {d} post{s}", .{ department, r.filled, r.capacity, if (r.capacity == 1) "" else "s" }), 12, ro.teal);
            if (!r.fixed() and r.capacity != 0) {
                try ro.button(b.*, b.w - 165, y + 3, 83, "Dismiss", .{ .change = .{ .role = r.role.?, .hire = false } }, false);
                try ro.button(b.*, b.w - 76, y + 3, 74, "Hire", .{ .change = .{ .role = r.role.?, .hire = true } }, false);
                try ro.cash(b.*, b.w - 176, y + 10, 72, r.wage, ro.dim);
            }
        }
    }
    if (r.selected) |h| {
        if (s.ops.find(h)) |a| try detail(b, s, r, a);
    } else if (r.page == .shifts and r.role != null) try ro.note(b, ro.crew(r.role.?));
}

pub fn draw(b: *Body, s: *const Sim, r: staff.Report) !void {
    var buf: [220]u8 = undefined;
    const stats = s.ops.stats;
    try ro.heading(b, if (r.page == .shifts) "STAFF ON DUTY AND IN TRANSIT" else "PARK VEHICLES");
    var count: usize = 0;
    for (s.ops.actors.items) |*a| {
        if (r.page == .vehicles and a.duty.person.kind != .vehicle) continue;
        try rosterRow(b, s, a, r, count, a.duty.person);
        count += 1;
        if (r.page == .shifts) {
            if (a.duty.change) |other| {
                try rosterRow(b, s, a, r, count, other.person);
                count += 1;
            }
        }
    }
    if (count == 0) try ro.note(b, if (r.page == .vehicles) "Build a garage, clinic, helipad or staffed transport station to put a vehicle in service." else "No staffed posts yet. The Pay tab lists departments and their buildings.");
    if (r.page == .shifts) {
        try ro.heading(b, "HANDOVERS");
        try ro.note(b, try print(&buf, "{d} changes of shift, {d} late. Staff have made {d} journeys between work and home.", .{ stats.changes, stats.late, stats.commuters }));
        try ro.note(b, "Early crews start around 06:00. Late crews take over around 14:00. A driver keeps the wheel until the passengers or cargo are safe.");
    }
}
