//! Staff, wages and housing. The five-column table and the notes under it
//! follow Hud._fill_staff. The other pages inspect the very same posts.
const std = @import("std");
const hud = @import("hud.zig");
const staff = @import("staff.zig");
const Simulation = @import("../simulation.zig").Simulation;
const payroll = @import("../economy_payroll.zig");
const font = @import("font.zig");
const print = std.fmt.bufPrint;
const Role = staff.Role;
pub const Body = @import("counsel.zig").Body;
pub const Text = []const u8;
pub const ink = 0x2b231d;
pub const dim = 0x635948;
pub const teal = 0x1e4a48;
pub const good = 0x225746;
pub const warn = 0x745034;
pub const bad = 0x993f2c;
pub const stripe = 0xe8dcc1;
pub const bone = 0xf3e7cb;

pub fn title(r: Role) Text {
    return switch (r) {
        .ranger => "Rangers",
        .maintenance => "Mechanics",
        .tour => "Tour drivers",
        .bus_depot => "Bus drivers",
        .cleaning => "Cleaners",
        .landscaping => "Landscapers",
        .guest_services => "Guest services",
        .security => "Security",
        .hq => "Park manager",
        .lab => "Head paleontologist",
    };
}
pub fn draw(c: hud.Canvas, r: staff.Report, world: ?*Simulation) !void {
    const x: f32 = if (c.ui.settings.labels) 168 else 66;
    const w: f32 = 576;
    const y: f32 = 64;
    const h = @min(490, c.height - 136);
    _ = c.area(x, y, w, h, .block);
    try c.plate(x, y, w, h);
    try c.title(x + 9, y + 13, "Staff", 16, teal);
    var left = x + 85;
    for (std.enums.values(staff.Page), [_]Text{ "Pay", "Shifts", "Vehicles", "Dispatch", "Repairs", "Transport" }, [_]f32{ 48, 59, 75, 78, 69, 88 }) |page, label, width| {
        try c.button(left, y + 7, width, 30, label, .{ .staff = .{ .page = page } }, r.page == page);
        left += width + 5;
    }
    try c.button(x + w - 42, y + 7, 34, 30, "", .{ .key = 'j' }, false);
    const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    try font.symbol(c.mesh, c.width, c.height, c.inset + x + w - 34, y + 13, 18, "ui_close", if (hot) bone else teal);
    if (world) |s| {
        if (r.page != .staff) try @import("../staff_roster.zig").ensureRoutes(s);
        var top = Body{ .c = c, .x = x + 8, .y = y + 43, .lo = y + 43, .hi = y + h - 8, .w = w - 16 };
        if (r.page == .vehicles or r.page == .shifts) try @import("roster_people.zig").selected(&top, s, r);
        var measure = Body{ .w = w - 32 };
        try contents(&measure, s, r);
        var b = try Body.scroll(c, top.x, top.y, top.w, top.hi - top.y, measure.y);
        try contents(&b, s, r);
    } else {
        var money: [28]u8 = undefined;
        try c.text(x + 11, y + 63, if (r.role) |role| title(role) else "Emergency crews", 13, ink);
        try c.centered(x + 405, y + 63, 144, hud.dollars(&money, @intCast(r.bill.salaries), 138), 13, teal);
    }
}

pub fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn heading(b: *Body, name: Text) !void {
    try b.label(0, b.y + 4, name, 10.5, teal);
    b.y += 24;
}
pub fn note(b: *Body, text: Text) !void {
    try b.paragraph(0, b.w, text, 11.5, 19, dim);
    b.y += 4;
}
pub fn row(b: *Body, h: f32) ?f32 {
    const y = b.y;
    b.y += h;
    return if (b.visible(y, h)) y else null;
}
pub fn band(b: *Body, y: f32, h: f32, index: usize) !void {
    if (index % 2 == 0) try b.c.?.rect(b.x, y, b.w, h, stripe);
}
pub fn cell(b: Body, x: f32, y: f32, width: f32, text: Text, size: f32, rgb: u32) !void {
    const len = font.measure(text, size, .sans);
    const scaled = size * @min(1, (width - 2) / @max(1, len));
    try b.c.?.text(b.x + x, y + (size - scaled) * 0.45, text, scaled, rgb);
}
pub fn cash(b: Body, right: f32, y: f32, w: f32, value: u64, rgb: u32) !void {
    var tmp: [28]u8 = undefined;
    const text = hud.dollars(&tmp, @intCast(value), w);
    const size = @min(11.5, 11.5 * w / @max(1, font.measure(text, 11.5, .sans)));
    const x = right - font.measure(text, size, .sans);
    try b.c.?.text(b.x + x, y + (11.5 - size) * 0.5, text, size, rgb);
}
pub fn button(b: Body, x: f32, y: f32, w: f32, label: Text, a: staff.Action, on: bool) !void {
    try b.c.?.button(b.x + x, y, w, 28, label, .{ .staff = a }, on);
}
pub fn crew(job: Role) Text {
    return switch (job) {
        .ranger => "Rangers bring escapees home and treat sick animals. A smaller crew takes longer to respond.",
        .maintenance => "Mechanics repair broken buildings, gates and fences. A smaller crew takes longer to reach a job.",
        .tour => "Each safari tour station needs its driver to open.",
        .bus_depot => "A bus needs a driver to serve the park's stops.",
        .cleaning => "Each cleaner can keep the paths clean for 80 more guests.",
        .landscaping => "Landscapers mow pathsides and tend gardens within 80 m of their shed.",
        .guest_services => "Surveyors ask visitors for feedback. A larger crew publishes more frequent reports.",
        .security => "Two guards patrol near their post. A third drives its cart. They deter theft, calm rowdy guests and give first aid.",
        .hq => "Dave reviews the park and advises you from headquarters.",
        .lab => "Paula runs studies and advises you on fossils, expeditions and hatchlings.",
    };
}
fn location(s: *const Simulation, role: Role) Text {
    for (s.catalog.?.data().buildings) |d| if (!d.hidden and Role.fromKind(d.kind) == role) return d.name;
    return "";
}
fn wageLine(b: *Body, label: Text, dollars: u64, rgb: u32) !void {
    const y = row(b, 26) orelse return;
    try cell(b.*, 0, y + 6, b.w - 143, label, 11.5, dim);
    try cash(b.*, b.w - 5, y + 6, 130, dollars, rgb);
}

fn housing(b: *Body, bill: payroll.Bill) !void {
    const people = bill.employees;
    if (people == 0) return;
    try heading(b, "HOUSING");
    const counts = [_]u32{ bill.lodged, bill.hotel, bill.commuters };
    const colors = [_]u32{ good, warn, dim };
    const labels = [_]Text{ "In lodges", "In hotel rooms", "From the mainland" };
    if (row(b, 39)) |y| {
        var left: f32 = 0;
        var k: f32 = 0;
        for (counts, colors, labels) |count, rgb, label| {
            if (count == 0) continue;
            const width = b.w * f(count) / f(people);
            try b.c.?.rect(b.x + left, y, width, 12, rgb);
            try b.c.?.rect(b.x + k, y + 21, 10, 10, rgb);
            try cell(b.*, k + 14, y + 19, 144, label, 11, dim);
            left += width;
            k += font.measure(label, 11, .sans) + 31;
        }
    }
    var buf: [180]u8 = undefined;
    var rent: [28]u8 = undefined;
    var fare: [28]u8 = undefined;
    if (bill.lodged > 0) try note(b, try print(&buf, "{d} in employee lodges, paying {s} in rent each day.", .{ bill.lodged, hud.dollars(&rent, @intCast(bill.rent), 100) }));
    if (bill.hotel > 0) try note(b, try print(&buf, "{d} in {d} free hotel room{s}.", .{ bill.hotel, bill.rooms, if (bill.rooms == 1) "" else "s" }));
    if (bill.commuters > 0) try note(b, try print(&buf, "{d} commuting from the mainland for {s} a day.", .{ bill.commuters, hud.dollars(&fare, @intCast(bill.transport), 100) }));
    try note(b, "Two people take turns at each shift post, 06:00 to 14:00 and 14:00 to 22:00. They share a bed.");
    if (bill.lodged < people) try note(b, try print(&buf, "An Employee Lodge houses 12. Each pays ${d} a day in rent. Staff without beds take unused hotel rooms, {d} to a room. Each remaining commuter costs ${d} a day.", .{ payroll.lodge_rent, payroll.staff_per_room, payroll.commute_cost }));
}

fn table(b: *Body, s: *const Simulation, r: staff.Report) !void {
    const bill = r.bill;
    const base = b.w - 333;
    if (row(b, 19)) |y| {
        try cell(b.*, 9, y + 3, base - 12, "ROLE", 9, teal);
        try b.c.?.centered(b.x + base, y + 3, 112, "EMPLOYED", 9, teal);
        try cell(b.*, base + 121, y + 3, 60, "CREW", 9, teal);
        try b.c.?.centered(b.x + b.w - 129, y + 3, 58, "WAGE", 9, teal);
        try b.c.?.centered(b.x + b.w - 44, y + 3, 44, "A DAY", 9, teal);
    }
    var visible: usize = 0;
    var buf: [170]u8 = undefined;
    var hover: ?Role = null;
    for (std.enums.values(Role)) |job| {
        const cap = bill.capacity.get(job);
        if (cap == 0) continue;
        const n = bill.filled.get(job);
        const wage = job.wage(s.catalog.?.data());
        const h: f32 = if (job.permanent()) 27 else 35;
        const i = visible;
        visible += 1;
        const y = row(b, h) orelse continue;
        const c = b.c.?;
        const hot = c.area(b.x, y, b.w, h, .{ .staff = .{ .role = job } });
        if (hot) {
            hover = job;
            try c.rect(b.x, y, b.w, h, 0xe0ceb0);
        } else try band(b, y, h, i);
        const textY = y + (h - 11.5) / 2;
        try cell(b.*, 11, textY, base - 15, title(job), 11.5, ink);
        if (job.permanent()) {
            try c.centered(b.x + base, textY, 112, if (job == .hq) "Dave" else "Paula", 11.5, dim);
        } else {
            const rgb: u32 = if (n == cap) good else if (n == 0) bad else warn;
            try button(b.*, base + 1, y + 3.5, 25, "-", .{ .change = .{ .role = job, .hire = false } }, false);
            try c.centered(b.x + base + 27, textY, 55, try print(&buf, "{d} / {d}", .{ n, cap }), 11.5, rgb);
            try button(b.*, base + 83, y + 3.5, 25, "+", .{ .change = .{ .role = job, .hire = true } }, false);
            try c.box(b.x + base + 119, y + 13.5, 64, 8, 3, 0xcebc9b);
            if (n > 0) try c.box(b.x + base + 119, y + 13.5, @max(2, 64 * f(n) / f(cap)), 8, 3, rgb);
        }
        try cash(b.*, b.w - 83, textY, 68, wage, ink);
        try cash(b.*, b.w - 5, textY, 75, @as(u64, wage) * n, dim);
    }
    if (visible == 0) try note(b, "No staff buildings yet. The Staff shelf has the buildings that provide crews.");
    if (bill.fixed_salaries > 0) {
        try wageLine(b, "Crew wages", bill.crew_wages, dim);
        try wageLine(b, "Fixed building salaries", bill.fixed_salaries, dim);
    }
    try wageLine(b, "Wages a day", bill.salaries, teal);
    b.y += 7;
    try housing(b, bill);
    if (visible < std.enums.values(Role).len) {
        try heading(b, "NOT BUILT YET");
        var missing: [1024]u8 = undefined;
        var out = std.Io.Writer.fixed(&missing);
        for (std.enums.values(Role)) |job| {
            if (bill.capacity.get(job) != 0) continue;
            try out.print("{s}{s} ({s})", .{ if (out.end == 0) "" else ", ", title(job), location(s, job) });
        }
        try note(b, out.buffered());
    }
    try note(b, "Click a role to inspect its shifts. Smaller crews lower payroll and slow service. Wages are paid at the end of each day.");
    if (hover) |job| {
        const c = b.c.?;
        const x = b.x + b.w + 24;
        const tip = crew(job);
        const width = @max(104, @min(342, c.width - x - 22));
        var hint = Body{ .x = x + 10, .w = width - 20 };
        try hint.paragraph(0, hint.w, tip, 12, 19, bone);
        const h = hint.y + 18;
        const y = std.math.clamp(c.ui.mouse[1] - 8, 60, c.height - h - 8);
        try c.box(x, y, width, h, 6, teal);
        hint.c = c;
        hint.y = y + 8;
        hint.hi = y + h;
        try hint.paragraph(0, hint.w, tip, 12, 19, bone);
    }
}
fn contents(b: *Body, s: *Simulation, r: staff.Report) !void {
    if (r.feedback == .rejected) try b.paragraph(0, b.w, r.feedback.rejected, 12, 22, bad);
    switch (r.page) {
        .staff => try table(b, s, r),
        .shifts, .vehicles => try @import("roster_people.zig").draw(b, s, r),
        .dispatch => try @import("roster_work.zig").dispatch(b, s, r),
        .repairs => try @import("roster_work.zig").repairs(b, s, r),
        .transport => try @import("roster_routes.zig").draw(b, s),
    }
}
