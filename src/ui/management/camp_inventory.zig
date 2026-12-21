//! The pack window stays on the right like the shipping inventory.
//! The same slots expose their counts, actions and keyboard shortcuts.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const play = @import("../../game/survival/survival.zig");
const camp = @import("../../game/survival/camp.zig");
const hud = @import("../hud/hud.zig");
const panel = @import("../../presentation/survival.zig");
const dev = @import("development.zig");
const Canvas = hud.Canvas;
const Text = []const u8;
const f = dev.f;
const print = std.fmt.bufPrint;
const dark = 0x313b33;
const gold = 0xffce62;
const dim = 0x685541;
const Slot = enum { rifle, timber, spear, wood, fiber, raw, cooked, bandage, water, fence, gate, fire, cabin, tower, snare, empty };

const project_keys = std.enums.EnumArray(play.Build, @import("../bindings.zig").Id).init(.{
    .fence = .pack_fence,
    .gate = .pack_gate,
    .fire = .pack_fire,
    .cabin = .pack_cabin,
    .tower = .pack_lookout,
    .snare = .pack_snare,
});

fn projectHint(buf: []u8, kind: play.Build) !Text {
    if (kind.fiber() == 0) return print(buf, "{s}    {d} wood", .{ kind.name(), kind.wood() });
    return print(buf, "{s}    {d} wood and {d} fiber", .{ kind.name(), kind.wood(), kind.fiber() });
}

test "pack shortcuts and costs follow the displayed projects" {
    var buf: [128]u8 = undefined;
    try std.testing.expectEqual(.pack_lookout, project_keys.get(.tower));
    try std.testing.expectEqualStrings("Lookout    40 wood", try projectHint(&buf, .tower));
    try std.testing.expectEqualStrings("Snare    1 wood and 3 fiber", try projectHint(&buf, .snare));
}

fn icon(c: Canvas, x: f32, y: f32, slot: Slot) !void {
    switch (slot) {
        .rifle => try c.centered(x - 24, y - 4, 48, "Rifle", 10, dev.paper),
        .timber => try c.centered(x - 24, y - 4, 48, "Axe", 10, dev.paper),
        .spear => try c.centered(x - 24, y - 4, 48, "Spear", 10, dev.paper),
        .cabin => try c.picture(x - 19, y - 19, 38, "landscaping_shed"),
        .tower => try c.picture(x - 19, y - 19, 38, "viewing_tower"),
        .gate, .fence => try c.picture(x - 19, y - 19, 38, @tagName(slot)),
        .wood => {
            for (0..3) |i| {
                const dy = y + f(i) * 7 - 10;
                const dx = x - 14 + @as(f32, if (i == 1) 5 else 0);
                try c.box(dx, dy, 25, 8, 2, 0x976334);
                try c.box(dx + 20, dy, 8, 8, 4, 0xe5ba76);
                try c.box(dx + 22, dy + 2, 4, 4, 2, 0x955a2c);
            }
        },
        .fiber => {
            for (0..6) |i| {
                const a = x - 9 + f(i) * 3;
                try c.quad(.{ a, y - 12 }, .{ a + 2, y - 13 }, .{ 2 * x - a + 3, y + 12 }, .{ 2 * x - a, y + 13 }, if (i % 2 == 0) 0xefe0a7 else 0xaeb553);
            }
            try c.box(x - 9, y - 2, 18, 5, 2, 0x976334);
        },
        .raw, .cooked => {
            try c.quad(.{ x + 1, y - 1 }, .{ x + 13, y - 14 }, .{ x + 16, y - 11 }, .{ x + 5, y + 2 }, dev.bone);
            try c.box(x + 10, y - 16, 8, 8, 4, dev.bone);
            try c.box(x - 14, y - 9, 25, 22, 10, if (slot == .raw) 0xdb5042 else 0xaa6b39);
            for (0..3) |i| {
                const xx = x - 11 + 6 * f(i);
                try c.quad(.{ xx, y + 3 }, .{ xx + 5, y - 4 }, .{ xx + 7, y - 4 }, .{ xx + 2, y + 3 }, if (slot == .raw) 0xff9c84 else 0x683916);
            }
        },
        .bandage => {
            try c.box(x - 16, y - 7, 32, 14, 5, 0xeed9bb);
            try c.box(x - 7, y - 7, 14, 14, 2, dev.paper);
            try c.rect(x - 2, y - 5, 4, 10, 0xc34837);
            try c.rect(x - 5, y - 2, 10, 4, 0xc34837);
        },
        .water => {
            try c.box(x - 5, y - 14, 10, 7, 2, 0x6b966b);
            try c.box(x - 12, y - 8, 24, 23, 8, 0x638a68);
            try c.box(x - 14, y - 3, 28, 10, 4, 0x99bcac);
            try c.tri(.{ x, y - 6 }, .{ x - 5, y + 2 }, .{ x + 5, y + 2 }, 0x419dc9);
            try c.box(x - 5, y, 10, 7, 3, 0x419dc9);
        },
        .fire => {
            try c.box(x - 13, y + 9, 26, 5, 2, 0xaf7136);
            try c.tri(.{ x - 11, y + 9 }, .{ x + 1, y - 16 }, .{ x + 10, y + 9 }, 0xea613a);
            try c.tri(.{ x - 6, y + 9 }, .{ x - 1, y - 8 }, .{ x + 5, y + 9 }, 0xffce45);
        },
        .snare => {
            try c.box(x - 13, y - 12, 26, 25, 10, 0xc6a36b);
            try c.box(x - 10, y - 9, 20, 19, 8, dark);
            try c.rect(x + 6, y + 7, 10, 3, 0xc6a36b);
        },
        .empty => {},
    }
}

fn tile(c: Canvas, r: Rect, slot: Slot, badge: Text, value: Text, action: ?panel.Action, active: bool) !bool {
    const x = r.x;
    const y = r.y;
    const w = r.w;
    const h = r.h;
    const hot = c.area(x, y, w, h, if (action) |a| .{ .survival = a } else .block);
    const show = hot or active;
    const pad: f32 = if (show) 2 else 1;
    try c.box(x, y, w, h, 6, if (show) gold else 0xa49e83);
    try c.box(x + pad, y + pad, w - 2 * pad, h - 2 * pad, 5, if (hot and action != null) dev.teal else dark);
    try icon(c, x + w / 2, y + h / 2 - 2, slot);
    if (badge.len > 0) try dev.line(c, x + 4, y + 4, w - 8, badge, 10, gold);
    if (value.len > 0) {
        const len = c.bodyWidth(value, 10);
        try c.text(x + w - len - 4, y + h - 14, value, 10, dev.paper);
    }
    return hot;
}

fn name(kind: play.Item) Text {
    return switch (kind) {
        .wood => "Wood",
        .fiber => "Fiber",
        .bandage => "Bandages",
        .raw => "Raw meat",
        .cooked => "Cooked meat",
    };
}

const supplies = @import("../../game/survival/camp_supplies.zig");

fn store(c: Canvas, s: *const Sim, body: Rect, lot: u32) !void {
    const bag = &s.survival.life.pack;
    const cabin = camp.contents(s, lot);
    var buf: [112]u8 = undefined;
    const kinds = std.enums.values(play.Item);
    var sections: [4]Rect = undefined;
    clay.column(body, 10, &.{ 17, 0, 32, 45 }, &sections);
    var rows: [kinds.len]Rect = undefined;
    const heights: [kinds.len]f32 = @splat(0);
    clay.column(sections[1], 4, &heights, &rows);
    var cols: [5]Rect = undefined;
    const sizes = [_]f32{ 0, 58, 58, 78, 78 };
    clay.row(sections[0], 7, &sizes, &cols);
    try c.text(cols[0].x, cols[0].y, "Item", 12, dim);
    try c.centered(cols[1].x, cols[1].y, cols[1].w, "Pack", 12, dim);
    try c.centered(cols[2].x, cols[2].y, cols[2].w, "Locker", 12, dim);
    for (kinds, rows) |kind, r| {
        clay.row(clay.anchor(r, r.w, 32, .start, .start), 7, &sizes, &cols);
        const own = bag.count(kind);
        const stored = cabin.count(kind);
        const n = supplies.stack(kind);
        const can_store = own > 0 and stored < std.math.maxInt(u16);
        const can_take = stored > 0 and bag.room(kind) > 0;
        try dev.line(c, cols[0].x, r.y + 10, cols[0].w, name(kind), 12, dev.ink);
        const have = try print(&buf, "{d}", .{own});
        if (can_store and n > 1) {
            try c.control(cols[1], have, .{ .survival = .{ .command = .{ .stash = .{ .item = kind, .count = n } } } }, false);
        } else try c.centered(cols[1].x, r.y + 10, cols[1].w, have, 10.5, dev.ink);
        const left = try print(&buf, "{d}", .{stored});
        if (can_take and n > 1) {
            try c.control(cols[2], left, .{ .survival = .{ .command = .{ .take = .{ .item = kind, .count = n } } } }, false);
        } else try c.centered(cols[2].x, r.y + 10, cols[2].w, left, 10.5, dev.ink);
        if (can_store) try c.control(cols[3], "Store 1", .{ .survival = .{ .command = .{ .stash = .{ .item = kind } } } }, false);
        if (can_take) try c.control(cols[4], "Take 1", .{ .survival = .{ .command = .{ .take = .{ .item = kind } } } }, false);
        if (stored > 0 and (kind == .raw or kind == .cooked)) try c.text(body.x, r.y + 37, try print(&buf, "Keeps for {d:.1} hours in the locker", .{cabin.left(kind) / 30}), 11, dim);
    }
    var bulk: [2]Rect = undefined;
    clay.row(sections[2], 8, &.{ 0, 0 }, &bulk);
    try c.control(bulk[0], "Store all", .{ .survival = .store_all }, false);
    try c.control(bulk[1], "Take all", .{ .survival = .take_all }, false);
    try c.text(body.x, sections[3].y, "Store all and Take all move wood and meat.", 12, dev.teal);
    try c.text(body.x, sections[3].y + 22, "Click a count to move up to 10 wood or 5 meat.", 12, dim);
}

fn window(c: Canvas, frame: Rect, title: Text, toggle: bool, locker: bool) !Rect {
    try c.plate(frame.x, frame.y, frame.w, frame.h);
    var bands: [3]Rect = undefined;
    clay.column(frame.inset(16, 16), 10, &.{ 32, 0, 32 }, &bands);
    try c.title(bands[0].x, bands[0].y + 6, title, 18, dev.teal);
    if (toggle) try c.control(clay.anchor(bands[0], 134, 32, .end, .center), if (locker) "Inventory" else "Cabin locker", .{ .survival = .locker }, locker);
    var buf: [80]u8 = undefined;
    try c.control(bands[2], try print(&buf, "Close   {s}", .{c.ui.settings.label(.inventory)}), .{ .survival = .close }, false);
    return bands[1];
}

pub fn draw(c: Canvas, s: *const Sim) !void {
    try inventory(c, s, camp.locker(s));
}

fn inventory(c: Canvas, s: *const Sim, lot: ?u32) !void {
    const keys = &c.ui.settings;
    const controls = &c.ui.survival;
    const l = &s.survival.life;
    const bag = &l.pack;
    const space = Rect{ .x = 18, .y = 70, .w = c.bounds().w - 36, .h = c.height - 84 };
    const paired = lot != null and space.w >= 892;
    const locker = lot != null and controls.locker and !paired;
    const stack = clay.anchor(space, if (paired) 892 else 440, @min(space.h, 700), .end, .center);
    var windows: [2]Rect = undefined;
    if (paired) {
        clay.row(stack, 12, &.{ 0, 0 }, &windows);
        const other = windows[0];
        try c.plate(other.x, other.y, other.w, other.h);
        const area = other.inset(16, 16);
        var sides: [2]Rect = undefined;
        clay.column(area, 10, &.{ 32, 0 }, &sides);
        try c.title(sides[0].x, sides[0].y + 6, "Cabin locker", 18, dev.teal);
        try store(c, s, sides[1], lot.?);
    } else windows[1] = stack;
    const body = try window(c, windows[1], if (locker) "Cabin locker" else "Inventory", lot != null and !paired, locker);
    if (locker) return store(c, s, body, lot.?);

    const short = body.h < 564;
    const row_h: f32 = if (short) 52 else 61;
    const pack_h = if (short) 2 * row_h + 6 else 3 * row_h + 12;
    var sections: [10]Rect = undefined;
    clay.column(body, 7, &.{ 17, row_h, 17, pack_h, 17, row_h, 14, 18, 32, 0 }, &sections);
    const left = body.x;
    var buf: [128]u8 = undefined;
    var hintbuf: [128]u8 = undefined;
    var hint: Text = if (lot != null) "Right-click a stack of wood or meat to store it." else "Pick a tool or use a supply.";
    try c.text(left, sections[0].y, "In your hands", 12, dev.teal);
    const taken = s.survival.gear.current;
    try dev.line(c, left + 120, sections[0].y, body.w - 120, try print(&buf, "Game taken  {d}    •    Best  {d}    •    Hits  {d}/{d}", .{ taken.total(), @max(taken.total(), s.survival.gear.best), taken.hits, taken.shots }), 11, dim);
    var tools: [5]Rect = undefined;
    clay.row(sections[1], 6, &.{ 63, 63, 63, 102, 0 }, &tools);
    const gear = &s.survival.gear;
    for ([_]Slot{ .rifle, .timber, .spear }, 0..) |slot, i| {
        const tool: panel.Tool = @fromBackingInt(@intCast(i));
        const shortcut = [_]Text{ keys.label(.slot_1), keys.label(.slot_2), "" };
        const craft = tool == .spear and gear.spear != .carried;
        const action: panel.Action = if (craft) .{ .command = .make_spear } else .{ .equip = tool };
        const quantity: Text = if (craft) "2 + 1" else if (tool == .rifle) try print(&buf, "{d}/{d}", .{ gear.loaded, gear.spare }) else "";
        if (try tile(c, tools[i], slot, if (craft) "Make" else shortcut[i], quantity, action, controls.held == tool)) {
            hint = switch (tool) {
                .rifle => try print(&hintbuf, "Rifle    {d} loaded    •    {d} spare    •    {s} to reload", .{ gear.loaded, gear.spare, keys.label(.reload) }),
                .spear => if (craft) "Make a spear from 2 wood and 1 fiber." else "Thrust with a click or throw with right-click.",
                .timber => "Gather timber or dismantle a camp structure.",
                .darts, .build => unreachable,
            };
        }
    }
    try dev.line(c, tools[4].x, tools[4].y + 4, tools[4].w, "Wheel", 10, dev.teal);
    try dev.line(c, tools[4].x, tools[4].y + 21, tools[4].w, "Switch", 10, dim);
    if (!short) try dev.line(c, tools[4].x, tools[4].y + 38, tools[4].w, try print(&buf, "{s}  Last", .{keys.label(.swap)}), 10, dim);
    try dev.line(c, tools[3].x, tools[3].y + 4, tools[3].w, try print(&buf, "Wood    {d} / 40", .{bag.wood}), 10, dim);
    try dev.line(c, tools[3].x, tools[3].y + 21, tools[3].w, try print(&buf, "Meat     {d} / 10", .{bag.meat()}), 10, dim);
    if (!short) try dev.line(c, tools[3].x, tools[3].y + 38, tools[3].w, try print(&buf, "Fiber     {d} / 20", .{bag.fiber}), 10, dim);
    try c.text(left, sections[2].y, "Pack", 12, dev.teal);
    if (s.survival.drop) |lost| {
        const b = lost.bag;
        try dev.line(c, left + 58, sections[2].y, body.w - 58, try print(&buf, "Dropped pack    {d} wood    {d} raw    {d} cooked", .{ b.wood, b.raw, b.cooked }), 9.5, dim);
    }
    const slots = packSlots(bag, l.water);
    const columns: usize = if (short) 6 else 4;
    const count_rows = slots.len / columns;
    var shelves: [3]Rect = undefined;
    const heights: [3]f32 = @splat(0);
    clay.column(sections[3], 6, heights[0..count_rows], shelves[0..count_rows]);
    var cells: [slots.len]Rect = undefined;
    for (shelves[0..count_rows], 0..) |shelf, i| {
        var cells_area = shelf;
        if (!short) cells_area.w = 270;
        const widths: [6]f32 = @splat(0);
        clay.row(cells_area, 6, widths[0..columns], cells[i * columns ..][0..columns]);
    }
    for (slots, cells) |cell, box| {
        const slot = cell.slot;
        const count = cell.count;
        const shortcut: Text = switch (slot) {
            .cooked => keys.label(.eat),
            .raw => if (bag.cooked == 0) keys.label(.eat) else "",
            .bandage => keys.label(.bandage),
            .water => keys.label(.sip),
            else => "",
        };
        const act: ?panel.Action = switch (slot) {
            .wood => if (lot != null) .{ .stack = .{ .item = .wood, .count = count } } else null,
            .cooked => .{ .stack = .{ .item = .cooked, .count = count } },
            .raw => .{ .stack = .{ .item = .raw, .count = count } },
            .water => .{ .command = .sip },
            .bandage => if (count > 0) .{ .command = .bandage } else null,
            else => null,
        };
        const value: Text = if (slot == .water) try print(&buf, "{d}/4", .{count}) else if (count != 0) try print(&buf, "{d}", .{count}) else "";
        if (try tile(c, box, slot, shortcut, value, act, false)) {
            hint = switch (slot) {
                .cooked, .raw => blk: {
                    const kind: play.Item = if (slot == .raw) .raw else .cooked;
                    const caution: Text = if (slot == .raw) " May cause sickness." else "";
                    const store_hint: Text = if (lot != null) " Right-click to store." else "";
                    break :blk try print(&hintbuf, "{s}. Keeps for {d:.1} hours.{s}{s}", .{ name(kind), bag.left(kind) / 30, caution, store_hint });
                },
                .fiber => "Two fiber make a bandage.",
                .wood => if (lot != null) try print(&hintbuf, "Right-click to store {d} wood.", .{count}) else "Use wood to build or keep a campfire burning.",
                .bandage => "Stop bleeding or bind a sprain.",
                .water => "Drink from your canteen. Refill at a pond.",
                else => hint,
            };
        }
    }
    if (!short) {
        const right = left + 282;
        const yy = sections[3].y;
        try c.text(right, yy + 6, "Canteen", 10.5, dev.teal);
        try c.text(right, yy + 27, try print(&buf, "{d} of 4 sips", .{l.water}), 10, dim);
        try c.text(right, yy + 71, "Bandages", 10.5, dev.teal);
        try c.text(right, yy + 92, try print(&buf, "{d} ready", .{bag.bandage}), 10, dim);
        try c.text(right, yy + 113, "2 fiber each", 10, dim);
        if (bag.meat() > 0) {
            try c.text(right, yy + 147, "Eat within", 10.5, dev.teal);
            const left_s = if (bag.raw == 0) bag.left(.cooked) else if (bag.cooked == 0) bag.left(.raw) else @min(bag.left(.raw), bag.left(.cooked));
            try c.text(right, yy + 168, try print(&buf, "{d:.1} hours", .{left_s / 30}), 10, dim);
        }
    }
    try c.text(left, sections[4].y, "Build", 12, dev.teal);
    try c.text(left + 58, sections[4].y, "Choose a project, then right-click to place it.", 11, dim);
    const projects = std.enums.values(play.Build);
    var tiles: [projects.len]Rect = undefined;
    const tile_widths: [projects.len]f32 = @splat(0);
    clay.row(sections[5], 6, &tile_widths, &tiles);
    for (projects, tiles) |kind, box| {
        const slot: Slot = switch (kind) {
            inline else => |k| @field(Slot, @tagName(k)),
        };
        const shortcut = keys.label(project_keys.get(kind));
        const label = if (kind.fiber() == 0) try print(&buf, "{d}", .{kind.wood()}) else try print(&buf, "{d}+{d}", .{ kind.wood(), kind.fiber() });
        if (try tile(c, box, slot, shortcut, label, .{ .select = kind }, controls.held == .build and controls.build == kind)) {
            hint = try projectHint(&hintbuf, kind);
        }
        try c.centered(box.x - 3, sections[6].y, box.w + 6, kind.name(), 10.5, if (bag.canBuild(kind)) dev.teal else dim);
    }
    try c.centered(left, sections[7].y, body.w, hint, 11, dim);
    var actions: [3]Rect = undefined;
    clay.row(sections[8], 6, &.{ 0, 0, 0 }, &actions);
    try c.control(actions[0], "Make bandage", .{ .survival = .{ .command = .make_bandage } }, false);
    if (s.scenario.darts() != 0) {
        try c.control(actions[1], try print(&buf, "Darts    {d}", .{s.scenario.attempts}), .{ .survival = .{ .equip = .darts } }, controls.held == .darts);
    } else if (s.scenario.mission()) {
        try c.control(actions[1], "Reload", .{ .survival = .{ .command = .reload } }, false);
    } else try c.control(actions[1], try print(&buf, "Sleep   {s}", .{keys.label(.sleep)}), .{ .survival = .{ .command = .rest } }, false);
    try c.control(actions[2], try print(&buf, "Torch {s}   {s}", .{ if (l.torch) @as(Text, "off") else "on", keys.label(.torch) }), .{ .survival = .{ .command = .light } }, l.torch);
    const r = &s.survival.records;
    const history = sections[9];
    if (history.h >= 40) {
        const yy = history.y + 4;
        try c.rect(left, history.y, body.w, 1, 0xd3c4a2);
        try c.text(left, yy, "Survival record", 11, dev.teal);
        const st = &s.survival.outpost;
        try c.text(left + 116, yy, try print(&buf, "Longest shot  {d:.1} m", .{s.survival.longest_shot}), 9.5, dim);
        if (st.count != 0 and (st.written > 0 or st.found() > 0)) try c.centered(left + 263, yy, 129, try print(&buf, "Parts {d}/4   •   Notes {d}", .{ st.found(), st.written }), 9.5, dim);
        try dev.line(c, left, yy + 23, body.w, try print(&buf, "This life {d:.1} hours    •    Best {d:.1} hours    •    {d} deaths", .{ @as(f64, @floatFromInt(l.elapsed)) / 450, @as(f64, @floatFromInt(@max(l.elapsed, r.longest))) / 450, r.deaths }), 10, dev.ink);
        if (st.rescues > 0 and history.h >= 64) {
            try c.centered(left, yy + 45, body.w, try print(&buf, "Rescues  {d}    •    Fastest  {d:.1} h    •    Last  {d:.1} h", .{ st.rescues, @as(f64, @floatFromInt(st.best)) / 450, @as(f64, @floatFromInt(st.last)) / 450 }), 10, dev.teal);
        } else if (history.h >= 64) try dev.line(c, left, yy + 45, body.w, try print(&buf, "Meals cooked  {d}    •    Handfuls picked  {d}    •    Fires built  {d}", .{ r.cooked, r.foraged, r.fires }), 10, dim);
    }
}

const Cell = struct { slot: Slot = .empty, count: u16 = 0 };

// Even a full load fits: four stacks of wood, up to three split stacks
// of meat, a canteen, bandages and fiber.
fn packSlots(bag: *const play.Pack, water: u8) [12]Cell {
    var out: [12]Cell = @splat(.{});
    var i: usize = 0;
    inline for ([_]play.Item{ .wood, .cooked, .raw }) |item| {
        var left = bag.count(item);
        while (left > 0) {
            const n = @min(left, supplies.stack(item));
            out[i] = .{ .slot = @field(Slot, @tagName(item)), .count = n };
            i += 1;
            left -= n;
        }
    }
    out[i] = .{ .slot = .water, .count = water };
    i += 1;
    out[i] = .{ .slot = .bandage, .count = bag.bandage };
    i += 1;
    if (bag.fiber > 0) out[i] = .{ .slot = .fiber, .count = bag.fiber };
    return out;
}

test "Clay keeps camp actions reachable with a separate or shared locker" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var sim: Sim = undefined;
    sim.survival = .{};
    sim.scenario = .{};
    sim.survival.life.pack = .{ .wood = 40, .cooked = 6, .raw = 4, .bandage = 2, .fiber = 5 };
    for ([_]f32{ 716, 716, 1440 }, [_]bool{ false, true, false }) |w, locker| {
        const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = w, .height = if (w < 1000) 660 else 900 };
        mesh.clear();
        ui.used = 0;
        ui.survival.locker = locker;
        try inventory(c, &sim, 1);
        var projects: usize = 0;
        var bulk = false;
        var close = false;
        for (ui.hits[0..ui.used]) |h| {
            const r = h.rect;
            try t.expect(r.x >= 0 and r.y >= 0 and r.x + r.w <= w and r.y + r.h <= c.height);
            if (h.action != .survival) continue;
            const target = ui.hit(r.x + r.w / 2, r.y + r.h / 2).?;
            try t.expectEqualDeep(h.action, target.action);
            switch (h.action.survival) {
                .select => projects += 1,
                .store_all => bulk = true,
                .close => close = true,
                else => {},
            }
        }
        try t.expectEqual(if (locker) @as(usize, 0) else std.enums.values(play.Build).len, projects);
        try t.expect(bulk == (locker or w > 1000) and close);
    }
}
