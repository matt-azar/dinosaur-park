//! Staff, wages and housing. The five-column table and the notes under it
//! follow Hud._fill_staff. The other pages inspect the very same posts.
const std = @import("std");
const clay = @import("../clay.zig");
const hud = @import("../hud/hud.zig");
const staff = @import("../../presentation/staff.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const payroll = @import("../../game/economy/economy_payroll.zig");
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
const kit = @import("kit.zig");

pub fn draw(c: hud.Canvas, r: staff.Report, world: ?*Simulation) !void {
    if (r.on_map and c.window == null) if (world) |s| return @import("roster_people.zig").onMap(c, s, r);
    const w: f32 = 576;
    const panel = c.besideDock();
    const x: f32 = 16;
    const y: f32 = 64;
    const s = world orelse {
        try @import("guests.zig").frame(panel, x, y, w, 120, "Staff");
        var money: [28]u8 = undefined;
        try panel.text(x + 8, y + 58, if (r.role) |role| title(role) else "Emergency crews", kit.body, ink);
        return panel.centered(x + 405, y + 58, 144, hud.dollars(&money, @intCast(r.bill.salaries)), kit.body, teal);
    };
    if (r.page != .staff) try @import("../../game/staff/staff_roster.zig").ensureRoutes(s);
    var measure = Body{ .c = panel, .w = w - 28, .lo = 1e9, .hi = 1e9 };
    if (r.page == .vehicles or r.page == .shifts) try @import("roster_people.zig").selected(&measure, s, r);
    const head = measure.y;
    try contents(&measure, s, r);
    const h = @min(490, @max(110, panel.height - 130), @max(60, measure.y + 34) + 50);
    try @import("guests.zig").frame(panel, x, y, w, h, "Staff");
    var top = Body{ .c = panel, .x = x + 8, .y = y + 42, .lo = y + 42, .hi = y + h - 8, .w = w - 16 };
    var tabs: [6]clay.Rect = undefined;
    clay.row(.{ .x = top.x, .y = top.y, .w = top.w, .h = 30 }, 4, &@as([6]f32, @splat(0)), &tabs);
    for (std.enums.values(staff.Page), [_]Text{ "Pay", "Shifts", "Vehicles", "Dispatch", "Repairs", "Transport" }, tabs) |page, label, slot|
        try panel.control(slot, label, .{ .staff = .{ .page = page } }, r.page == page);
    top.y += 34;
    top.lo = top.y;
    if (r.page == .vehicles or r.page == .shifts) try @import("roster_people.zig").selected(&top, s, r);
    measure.y -= head;
    const need_scroll = measure.y > (top.hi - top.y) + 0.1;
    if (!need_scroll) {
        measure = Body{ .c = panel, .w = w - 16, .lo = 1e9, .hi = 1e9 };
        try contents(&measure, s, r);
    }
    var b = try Body.scroll(panel, top.x, top.y, top.w, top.hi - top.y, measure.y);
    if (need_scroll) b.w += 4;
    try contents(&b, s, r);
}

pub fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn heading(b: *Body, name: Text) !void {
    if (b.visible(b.y, 26)) _ = try kit.section(b.c.?, b.x, b.y, b.w, name, false, teal);
    b.y += 26;
}
pub fn note(b: *Body, text: Text) !void {
    var rest = text;
    while (rest.len != 0) {
        const one = b.c.?.wrap(&rest, b.w, kit.small);
        if (b.visible(b.y, 19)) try b.c.?.text(b.x, kit.capTop(b.y, 13), one, kit.small, kit.dim);
        b.y += kit.lineHeight(13);
    }
    b.y += 2;
}
pub fn row(b: *Body, h: f32) ?f32 {
    const y = b.y;
    b.y += h;
    return if (b.visible(y, h)) y else null;
}
pub fn band(b: *Body, y: f32, h: f32, index: usize) !void {
    if (index % 2 != 0) return;
    try b.c.?.shade(b.x, y, b.w, h - 1, 4, ink, 0.05);
}
pub fn cell(b: Body, x: f32, y: f32, width: f32, text: Text, size: f32, rgb: u32) !void {
    try b.c.?.line(b.x + x, y, width - 2, text, size, rgb);
}
pub fn cash(b: Body, right: f32, y: f32, w: f32, value: u64, rgb: u32) !void {
    var tmp: [28]u8 = undefined;
    try b.c.?.right(b.x + right - w, y, w, hud.dollars(&tmp, @intCast(value)), kit.body, rgb);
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
    const y = row(b, 24) orelse return;
    try cell(b.*, 0, y + 16 - kit.body, b.w - 136, label, kit.body, kit.dim);
    try cash(b.*, b.w - 6, y + 16 - kit.body, 120, dollars, rgb);
}

fn housing(b: *Body, bill: payroll.Bill) !void {
    const people = bill.employees;
    if (people == 0) return;
    try heading(b, "HOUSING");
    const counts = [_]u32{ bill.lodged, bill.hotel, bill.commuters };
    const colors = [_]u32{ kit.good, kit.warn, kit.dim };
    const labels = [_]Text{ "In lodges", "In hotel rooms", "From the mainland" };
    if (row(b, 34)) |y| {
        var left: f32 = 0;
        var k: f32 = 0;
        for (counts, colors, labels) |count, rgb, label| {
            if (count == 0) continue;
            const width = b.w * f(count) / f(people);
            try b.c.?.rect(b.x + left, y, width, 12, rgb);
            try b.c.?.rect(b.x + k, y + 21, 10, 10, rgb);
            try cell(b.*, k + 14, y + 30 - kit.small, 144, label, kit.small, kit.dim);
            left += width;
            k += b.c.?.bodyWidth(label, kit.small) + 31;
        }
    }
    var buf: [180]u8 = undefined;
    var rent: [28]u8 = undefined;
    var fare: [28]u8 = undefined;
    if (bill.lodged > 0) try note(b, try print(&buf, "{d} in employee lodges, paying {s} a day.", .{ bill.lodged, hud.dollars(&rent, @intCast(bill.rent)) }));
    if (bill.hotel > 0) try note(b, try print(&buf, "{d} in {d} free hotel room{s}.", .{ bill.hotel, bill.rooms, if (bill.rooms == 1) "" else "s" }));
    if (bill.commuters > 0) try note(b, try print(&buf, "{d} commuting from the mainland for {s} a day.", .{ bill.commuters, hud.dollars(&fare, @intCast(bill.transport)) }));
    if (bill.commuters > 0) try note(b, "An Employee Lodge houses 12.");
}

fn table(b: *Body, s: *const Simulation, r: staff.Report) !void {
    const bill = r.bill;
    const cols = [_]kit.Col{
        .{ .title = "Role" },
        .{ .title = "Employed", .width = 112, .alignment = .center },
        .{ .title = "Crew", .width = 64 },
        .{ .title = "Wage", .width = 60, .alignment = .right },
        .{ .title = "A day", .width = 72, .alignment = .right },
    };
    if (b.visible(b.y, 19)) _ = try kit.header(b.c.?, b.x, b.y, b.w, &cols);
    b.y += 19;
    var rects: [cols.len]clay.Rect = undefined;
    kit.rowCells(b.x, b.w, &cols, &rects);
    var step_slots: [3]clay.Rect = undefined;
    clay.row(.{ .x = rects[1].x, .y = 0, .w = 108, .h = 30 }, 2, &.{ 24, 54, 26 }, &step_slots);
    var visible: usize = 0;
    var buf: [170]u8 = undefined;
    for (std.enums.values(Role)) |job| {
        const cap = bill.capacity.get(job);
        if (cap == 0) continue;
        const n = bill.filled.get(job);
        const wage = job.wage(s.catalog.?.data());
        const h: f32 = if (job.permanent()) 26 else 34;
        const i = visible;
        visible += 1;
        const y = row(b, h + 1) orelse continue;
        const canvas = b.c.?;
        const hot = canvas.area(b.x, y, b.w, h, .{ .staff = .{ .role = job } });
        try kit.row(canvas, b.x, y, b.w, h, i, hot, null);
        if (hot) @import("development.zig").hint(canvas, crew(job));
        const text_y = y + h / 2 + 5 - kit.body;
        try canvas.line(rects[0].x, text_y, rects[0].w, title(job), kit.body, kit.text);
        if (job.permanent()) {
            try canvas.centered(rects[1].x, text_y, rects[1].w, if (job == .hq) "Dave" else "Paula", kit.body, kit.dim);
        } else {
            const rgb: u32 = if (n == cap) kit.good else if (n == 0) kit.bad else kit.warn;
            for ([_]usize{ 0, 2 }) |id| {
                const hire = id == 2;
                const slot = step_slots[id];
                const enabled = if (hire) n < cap else n > 0;
                const label: Text = if (hire) "+" else "-";
                if (enabled) try canvas.button(slot.x, y + 2, slot.w, 30, label, .{ .staff = .{ .change = .{ .role = job, .hire = hire } } }, false) else {
                    _ = canvas.area(slot.x, y + 2, slot.w, 30, .block);
                    try canvas.outlinedBox(slot.x, y + 2, slot.w, 30, 3, 0xb9a77a, 0xe9dcc0);
                    try canvas.buttonLabel(slot.x, y + 2, slot.w, 30, label, kit.dim);
                }
            }
            try canvas.centered(step_slots[1].x, text_y, step_slots[1].w, try print(&buf, "{d} / {d}", .{ n, cap }), kit.body, rgb);
            try kit.miniBar(canvas, rects[2].x, y + 13, rects[2].w, 8, f(n) / f(cap), rgb);
        }
        var money: [28]u8 = undefined;
        try canvas.right(rects[3].x, text_y, rects[3].w, hud.dollars(&money, @intCast(wage)), kit.body, kit.text);
        try canvas.right(rects[4].x, text_y, rects[4].w, hud.dollars(&money, @intCast(@as(u64, wage) * n)), kit.body, kit.dim);
    }
    if (visible == 0) try note(b, "No staff buildings yet.");
    b.y += 4;
    try wageLine(b, "Wages a day", bill.salaries, teal);
    b.y += 4;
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
