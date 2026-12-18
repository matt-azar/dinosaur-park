//! Staff, wages and housing. The five-column table and the notes under it
//! follow Hud._fill_staff. The other pages inspect the very same posts.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const staff = @import("../../presentation/staff.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const payroll = @import("../../game/economy/economy_payroll.zig");
const font = @import("../font.zig");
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
    if (c.window == null and world != null and r.on_map) return @import("roster_people.zig").onMap(c, world.?, r);
    const w: f32 = 576;
    const x = if (c.window != null) (c.width - w) * 0.5 else c.besideDock().inset - c.inset + 16;
    const y: f32 = 64;
    const h = @min(620, c.height - 136);
    try c.plate(x, y, w, h);
    var head: [3]clay.Rect = undefined;
    clay.row(.{ .x = x + 10, .y = y + 8, .w = w - 20, .h = 32 }, 6, &.{ 64, 0, 34 }, &head);
    try c.title(head[0].x, head[0].y + 8, "Staff", 16, teal);
    const labels = [_]Text{ "Pay", "Shifts", "Vehicles", "Dispatch", "Repairs", "Transport" };
    var tabs: [labels.len]clay.Rect = undefined;
    clay.row(head[1], 4, &.{ 48, 57, 76, 79, 68, 0 }, &tabs);
    for (std.enums.values(staff.Page), labels, tabs) |page, label, slot| try c.control(slot, label, .{ .staff = .{ .page = page } }, r.page == page);
    try c.control(head[2], "", .{ .key = 'j' }, false);
    const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    const pressed = hot and c.ui.pressed != null and c.ui.pressed.? == .key and c.ui.pressed.?.key == 'j';
    const glyph = clay.anchor(head[2], 18, 18, .center, .center);
    try font.symbol(c.mesh, c.width, c.height, c.inset + glyph.x, glyph.y, glyph.w, "ui_close", if (pressed) bone else if (hot) teal else ink);
    if (world) |s| {
        if (r.page != .staff) try @import("../../game/staff/staff_roster.zig").ensureRoutes(s);
        var top = Body{ .c = c, .x = x + 8, .y = y + 48, .lo = y + 48, .hi = y + h - 8, .w = w - 16 };
        if (r.page == .vehicles or r.page == .shifts) try @import("roster_people.zig").selected(&top, s, r);
        var measure = Body{ .w = w - 32 };
        try contents(&measure, s, r);
        var b = try Body.scroll(c, top.x, top.y, top.w, top.hi - top.y, measure.y);
        try contents(&b, s, r);
    } else {
        var money: [28]u8 = undefined;
        try c.text(x + 11, y + 63, if (r.role) |role| title(role) else "Emergency crews", 13, ink);
        try c.centered(x + 405, y + 63, 144, hud.dollars(&money, @intCast(r.bill.salaries)), 13, teal);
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
    if (index % 2 != 0) return;
    const c = b.c.?;
    if (c.window == null) try c.shade(b.x, y, b.w, h - 1, 4, teal, 0.06) else try c.rect(b.x, y, b.w, h, stripe);
}
pub fn cell(b: Body, x: f32, y: f32, width: f32, text: Text, size: f32, rgb: u32) !void {
    try b.c.?.line(b.x + x, y, width - 2, text, size, rgb);
}
pub fn cash(b: Body, right: f32, y: f32, w: f32, value: u64, rgb: u32) !void {
    var tmp: [28]u8 = undefined;
    try b.c.?.right(b.x + right - w, y, w, hud.dollars(&tmp, @intCast(value)), 11.5, rgb);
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
            k += b.c.?.bodyWidth(label, 11) + 31;
        }
    }
    var buf: [180]u8 = undefined;
    var rent: [28]u8 = undefined;
    var fare: [28]u8 = undefined;
    if (bill.lodged > 0) try note(b, try print(&buf, "{d} in employee lodges, paying {s} in rent each day.", .{ bill.lodged, hud.dollars(&rent, @intCast(bill.rent)) }));
    if (bill.hotel > 0) try note(b, try print(&buf, "{d} in {d} free hotel room{s}.", .{ bill.hotel, bill.rooms, if (bill.rooms == 1) "" else "s" }));
    if (bill.commuters > 0) try note(b, try print(&buf, "{d} commuting from the mainland for {s} a day.", .{ bill.commuters, hud.dollars(&fare, @intCast(bill.transport)) }));
    try note(b, "Two people take turns at each shift post, 06:00 to 14:00 and 14:00 to 22:00. They share a bed.");
    if (bill.lodged < people) try note(b, try print(&buf, "An Employee Lodge houses 12. Each pays ${d} a day in rent. Staff without beds take unused hotel rooms, {d} to a room. Each remaining commuter costs ${d} a day.", .{ payroll.lodge_rent, payroll.staff_per_room, payroll.commute_cost }));
}

fn table(b: *Body, s: *const Simulation, r: staff.Report) !void {
    const bill = r.bill;
    var cols: [5]clay.Rect = undefined;
    clay.row(.{ .x = 8, .w = b.w - 16, .h = 30 }, 8, &.{ 0, 146, 46, 58, 84 }, &cols);
    const job_name, const staffing, const capacity, const wage_col, const cost_col = cols;
    if (row(b, 26)) |y| {
        try cell(b.*, job_name.x, y + 6, job_name.w, "Role", 10.5, teal);
        try b.c.?.centered(b.x + staffing.x, y + 6, staffing.w, "Employed", 10.5, teal);
        try cell(b.*, capacity.x, y + 6, capacity.w, "Crew", 10.5, teal);
        for (cols[3..], [_]Text{ "Wage", "Daily cost" }) |col, label| try b.c.?.right(b.x + col.x, y + 6, col.w, label, 10.5, teal);
    }
    var control_slots: [3]clay.Rect = undefined;
    clay.row(staffing, 3, &.{ 30, 0, 30 }, &control_slots);
    var visible: usize = 0;
    var buf: [170]u8 = undefined;
    var hover: ?Role = null;
    for (std.enums.values(Role)) |job| {
        const cap = bill.capacity.get(job);
        if (cap == 0) continue;
        const n = bill.filled.get(job);
        const wage = job.wage(s.catalog.?.data());
        const h: f32 = if (job.permanent()) 31 else 39;
        const i = visible;
        visible += 1;
        const y = row(b, h) orelse continue;
        const canvas = b.c.?;
        const hot = canvas.area(b.x, y, b.w, h, .{ .staff = .{ .role = job } });
        if (hot) {
            hover = job;
            try canvas.box(b.x, y, b.w, h - 1, 4, 0xe0e7d0);
        } else try band(b, y, h, i);
        const textY = y + (h - 11.5) / 2;
        try cell(b.*, job_name.x, textY, job_name.w, title(job), 11.5, ink);
        if (job.permanent()) {
            try canvas.centered(b.x + staffing.x, textY, staffing.w, if (job == .hq) "Dave" else "Paula", 11, dim);
        } else {
            const rgb: u32 = if (n == cap) good else if (n == 0) bad else warn;
            for ([_]usize{ 0, 2 }) |id| {
                const hire = id == 2;
                const slot = control_slots[id];
                const enabled = if (hire) n < cap else n > 0;
                const label: Text = if (hire) "+" else "-";
                if (enabled) try canvas.button(b.x + slot.x, y + 4, slot.w, slot.h, label, .{ .staff = .{ .change = .{ .role = job, .hire = hire } } }, false) else {
                    _ = canvas.area(b.x + slot.x, y + 4, slot.w, slot.h, .block);
                    try canvas.box(b.x + slot.x, y + 4, slot.w, slot.h, 4, 0xe9dfc8);
                    try canvas.buttonLabel(b.x + slot.x, y + 4, slot.w, slot.h, label, dim);
                }
            }
            try canvas.centered(b.x + control_slots[1].x, textY, control_slots[1].w, try print(&buf, "{d}/{d}", .{ n, cap }), 11, rgb);
            try @import("development.zig").progress(canvas, b.x + capacity.x, y + 15, capacity.w, 8, f(n) / f(cap), rgb);
        }
        try cash(b.*, wage_col.x + wage_col.w, textY, wage_col.w, wage, ink);
        try cash(b.*, cost_col.x + cost_col.w, textY, cost_col.w, @as(u64, wage) * n, dim);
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
        const width = @min(342, c.width - c.inset - x - 22);
        if (width < 135) return;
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

test "roster labels give employee names their own line in staff and map cards" {
    const t = std.testing;
    var cat = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer cat.deinit();
    defer @import("park").world.shutdown();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &cat, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    const c = hud.Canvas{ .mesh = &mesh, .ui = &ui, .width = 900, .height = 640 };
    ui.settings.minimap = false;
    try t.expect(s.ops.actors.items.len > 0);
    for ([_]bool{ true, false }) |desk| {
        ui.at_desk = desk;
        for (s.ops.actors.items) |*actor| {
            const d = &actor.duty;
            var panel = staff.Panel{ .return_to = undefined, .page = .shifts, .selected = d.person, .role = d.post.job };
            for ([_]bool{ false, true }) |on_map| {
                if (desk and on_map) continue;
                ui.used = 0;
                mesh.clear();
                panel.on_map = on_map;
                // Point at the heading. A truncated name activates the full-text tip.
                ui.mouse = if (on_map) .{ 690, 84 } else .{ c.besideDock().inset + 170, 159 };
                try draw(c, panel.report(&s), &s);
                try t.expectEqual(0, ui.tip_len);
            }
        }
    }
}
