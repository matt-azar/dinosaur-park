//! The shipping note view is a loose card on the walk camera. The Journal
//! remains the permanent, dated record of every first discovery.
const std = @import("std");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const station = @import("../game/survival/survival_outpost.zig");
const truck = @import("../game/survival/survival_truck.zig");
const Point = @import("park").map.Point;
const Canvas = @import("../ui/hud/hud.zig").Canvas;
const Body = @import("../ui/management/counsel.zig").Body;
const font = @import("../ui/font.zig");
const print = std.fmt.bufPrint;
const Text = []const u8;
const paper = 0xebe2c9;
const ink = 0x29231e;
const faded = 0x635943;
const back = 0x202c26;
const warm = 0xfffcee;
const beacon = 0xbff1be;
const gold = 0xffd067;

fn key(c: Canvas) Text {
    return c.ui.settings.label(.notes);
}

fn relay(s: *const Sim) Point {
    const lot = s.buildings.get(s.survival.outpost.sites[0].lot).?;
    return station.center(s, lot);
}

pub fn bearing(c: Canvas, s: *const Sim, strip: *@import("../ui/hud/camp_hud.zig").Compass) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    const down = st.flight == .landed;
    const dest = if (down) station.point(st.pad) else relay(s);
    try strip.mark(c, dest.x - s.owner.x, dest.z - s.owner.z, if (down) "Helicopter" else "Radio relay", if (down) gold else beacon, false);
}

fn mark(c: Canvas, x: f32, y: f32, side: f32, extent: f32, at: Point, color: u32) !void {
    const map = &c.ui.map;
    const px = side * (1 - @as(f32, @floatCast(at.x)) / extent - map.origin[0]) / map.span;
    const py = side * (1 - @as(f32, @floatCast(at.z)) / extent - map.origin[1]) / map.span;
    if (px < 4 or py < 4 or px > side - 4 or py > side - 4) return;
    try c.box(x + px - 4, y + py - 4, 8, 8, 4, ink);
    try c.box(x + px - 2.8, y + py - 2.8, 5.6, 5.6, 2.8, color);
}

pub fn mapMarks(c: Canvas, s: *const Sim, x: f32, y: f32, side: f32, extent: f32) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    try mark(c, x, y, side, extent, relay(s), beacon);
    if (st.flight == .landed) try mark(c, x, y, side, extent, station.point(st.pad), gold);
}

fn card(c: Canvas, st: *const station.State, view: station.Card) !void {
    const note = station.note(view.index);
    const index = std.mem.findScalar(u8, st.read[0..st.written], view.index) orelse return;
    const w = @min(c.width - 60, 460);
    const short = c.height < 640;
    const font_size: f32 = if (short) 11 else 12.5;
    const line: f32 = if (short) 18 else 22;
    var b = Body{ .w = w - 40 };
    try b.paragraph(0, b.w, note.text, font_size, line, ink);
    const h = b.y + 93;
    const x = (c.width - w) / 2;
    const y = @max(125, (c.height - h) / 2 - 40);
    try c.box(x + 4, y + 4, w, h, 2, 0x302c22);
    try c.box(x, y, w, h, 2, 0x9f8f6b);
    try c.rect(x + 1.5, y + 1.5, w - 3, h - 3, paper);
    try c.title(x + 20, y + 17, note.title, 14, ink);
    try c.rect(x + 20, y + 41, w - 40, 1, 0xaf9c77);
    b.c = c;
    b.x = x + 20;
    b.y = y + 51;
    b.hi = c.height;
    try b.paragraph(0, b.w, note.text, font_size, line, ink);
    var buf: [128]u8 = undefined;
    const next: Text = if (index + 1 < st.written) "Next note" else "Put away";
    try c.text(x + 20, y + h - 25, try print(&buf, "Note {d} of {d} found       {s}   {s}", .{ index + 1, st.written, key(c), next }), 10, faded);
}

fn status(c: Canvas, text: Text, color: u32) !void {
    if (c.ui.remaining > 0) return;
    const width = @min(c.width - 32, font.measure(text, 10.75, .sans) + 32);
    const left = (c.width - width) / 2;
    try c.box(left, 85, width, 23, 5, back);
    try c.centered(left, 90, width, text, 10.75, color);
}

pub fn draw(c: Canvas, s: *const Sim) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    var buf: [192]u8 = undefined;
    const seconds = st.remaining();
    switch (st.flight) {
        .called, .approaching => try status(c, try print(&buf, "Helicopter in {d}:{d:0>2}   •   Wait by the relay", .{ seconds / 60, seconds % 60 }), warm),
        .landed => try status(c, try print(&buf, "Helicopter down by the relay   •   Leaves in {d}:{d:0>2}", .{ seconds / 60, seconds % 60 }), gold),
        .leaving => if (st.missed) try status(c, "The helicopter left. Call again from the relay.", gold),
        .idle => {
            if (truck.target(s) != null and !st.fixed) {
                const count = @popCount(st.tools);
                try status(c, if (st.tools == truck.complete) "All three parts found. Return to the truck." else try print(&buf, "Truck parts {d} of 3   •   Search the garage", .{count}), gold);
            } else if (st.card != null) {
                // The parts list belongs with the player's field notes.
                if (st.found() == station.parts.len) {
                    try status(c, "Radio complete   •   Summit relay", beacon);
                } else {
                    var row = std.Io.Writer.fixed(&buf);
                    try row.print("Radio parts {d} of 4    •    Missing ", .{st.found()});
                    var first = true;
                    for (station.parts) |part| if (!st.has(part)) {
                        if (!first) try row.writeAll(", ");
                        try row.writeAll(part.name());
                        first = false;
                    };
                    try status(c, row.buffered(), warm);
                }
            }
        },
    }
    if (st.card) |note| try card(c, st, note);
}

/// UI feedback comes from the completed command so repeated presses, a
/// failed search or an interrupted flight never award anything on screen.
pub fn feedback(ui: *@import("../ui/hud/hud.zig").Ui, s: *const Sim) void {
    const stream = &s.events;
    if (stream.len == 0) return;
    const e = stream.rows[(stream.head + stream.len - 1) % stream.rows.len];
    if (e.kind != .survival_action or e.tick != s.time.tick) return;
    var buf: [128]u8 = undefined;
    const eq = std.mem.eql;
    if (eq(u8, e.detail, "rescued")) {
        const st = &s.survival.outpost;
        ui.panel = .none;
        const hours = @as(f64, @floatFromInt(st.last)) / 450;
        const line: Text = if (st.last == st.best) "Fastest rescue" else "Rescued";
        ui.message(print(&buf, "{s} after {d:.1} hours. The station is ready for another run.", .{ line, hours }) catch "Rescued.");
        ui.remaining = 5;
        return;
    }
    for (station.parts) |part| if (eq(u8, e.detail, part.name())) {
        ui.message(if (e.value == station.parts.len) "All four radio parts found. Return to the summit relay." else print(&buf, "Found the radio's {s} ({d} of 4).", .{ e.detail, e.value }) catch "Radio part found.");
        return;
    };
    for (truck.spots) |spot| if (eq(u8, e.detail, spot.part())) {
        ui.message(print(&buf, "Found the truck's {s} ({d} of 3).", .{ e.detail, e.value }) catch "Truck part found.");
        return;
    };
    if (eq(u8, e.detail, "rounds")) {
        ui.message(print(&buf, "Picked up {d} rifle rounds.", .{e.value}) catch "Supplies collected.");
    } else if (eq(u8, e.detail, "truck_ready")) {
        ui.message("The engine turns over. You can drive the truck now.");
    } else if (eq(u8, e.detail, "search_the_garage")) {
        ui.message("Search the workbench, the boxes and the crate by the door.");
    } else if (eq(u8, e.detail, "empty_ruin")) {
        ui.message("Rust and leaves. Nothing left to recover here.");
    } else if (eq(u8, e.detail, "coast_station")) {
        ui.message("Coast station heard your call. Wait by the mast.");
    }
}
