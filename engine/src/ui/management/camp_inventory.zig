//! The pack window stays on the right like the shipping inventory.
//! The same slots expose their counts, actions and keyboard shortcuts.
const std = @import("std");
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

fn tile(c: Canvas, x: f32, y: f32, w: f32, h: f32, slot: Slot, badge: Text, value: Text, action: ?panel.Action, active: bool) !bool {
    const hot = c.area(x, y, w, h, if (action) |a| .{ .survival = a } else .block);
    const show = hot or active;
    const pad: f32 = if (show) 2 else 1;
    try c.box(x, y, w, h, 6, if (show) gold else 0xa49e83);
    try c.box(x + pad, y + pad, w - 2 * pad, h - 2 * pad, 5, if (hot and action != null) dev.teal else dark);
    try icon(c, x + w / 2, y + h / 2 - 2, slot);
    if (badge.len > 0) try c.text(x + 4, y + 5, badge, 8.75, gold);
    if (value.len > 0) {
        const len = @import("../font.zig").measure(value, 9, .sans);
        try c.text(x + w - len - 3, y + h - 12, value, 9, dev.paper);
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

fn store(c: Canvas, s: *const Sim, x: f32, y: f32, end: f32, lot: u32) !void {
    const bag = &s.survival.life.pack;
    const cabin = camp.contents(s, lot);
    var buf: [112]u8 = undefined;
    try c.text(x, y, "Item", 10, dim);
    try c.centered(x + 99, y, 53, "Pack", 10, dim);
    try c.centered(x + 158, y, 53, "Locker", 10, dim);
    const row = std.math.clamp((end - y - 110) / 5, 42, 65);
    for (std.enums.values(play.Item), 0..) |kind, i| {
        const yy = y + 19 + row * f(i);
        const own = bag.count(kind);
        const stored = cabin.count(kind);
        const n = supplies.stack(kind);
        const can_store = own > 0 and stored < std.math.maxInt(u16);
        const can_take = stored > 0 and bag.room(kind) > 0;
        try c.text(x, yy + 9, name(kind), 10.5, dev.ink);
        const have = try print(&buf, "{d}", .{own});
        if (can_store and n > 1) {
            try c.button(x + 99, yy, 53, 28, have, .{ .survival = .{ .command = .{ .stash = .{ .item = kind, .count = n } } } }, false);
        } else try c.centered(x + 99, yy + 9, 53, have, 10.5, dev.ink);
        const left = try print(&buf, "{d}", .{stored});
        if (can_take and n > 1) {
            try c.button(x + 158, yy, 53, 28, left, .{ .survival = .{ .command = .{ .take = .{ .item = kind, .count = n } } } }, false);
        } else try c.centered(x + 158, yy + 9, 53, left, 10.5, dev.ink);
        if (can_store) try c.button(x + 225, yy, 78, 28, "Store 1", .{ .survival = .{ .command = .{ .stash = .{ .item = kind } } } }, false);
        if (can_take) try c.button(x + 311, yy, 78, 28, "Take 1", .{ .survival = .{ .command = .{ .take = .{ .item = kind } } } }, false);
        if (stored > 0 and (kind == .raw or kind == .cooked)) try c.text(x, yy + 30, try print(&buf, "Keeps for {d:.1} hours in the locker", .{cabin.left(kind) / 30}), 9.5, dim);
    }
    const bulk_y = y + 21 + 5 * row;
    try c.button(x, bulk_y, 190, 31, "Store all", .{ .survival = .store_all }, false);
    try c.button(x + 199, bulk_y, 190, 31, "Take all", .{ .survival = .take_all }, false);
    try c.text(x, bulk_y + 43, "Store all and Take all move wood and meat.", 10, dev.teal);
    try c.text(x, bulk_y + 62, "Click a count to move up to 10 wood or 5 meat.", 10, dim);
}

pub fn draw(c: Canvas, s: *const Sim) !void {
    const keys = &c.ui.settings;
    const short = c.height < 780;
    const height: f32 = @min(c.height - 90, if (short) @as(f32, 540) else 690);
    const width: f32 = 430;
    const x = c.width - width - 24;
    const y = @max(77, (c.height - height) / 2);
    const left = x + 19;
    const end = y + height - 20;
    const controls = &c.ui.survival;
    const l = &s.survival.life;
    const bag = &l.pack;
    const lot = camp.locker(s);
    const side_by_side = lot != null and c.width >= 930;
    const locker = lot != null and controls.locker and !side_by_side;
    var buf: [128]u8 = undefined;
    try c.plate(x, y, width, height);
    try c.text(left, y + 20, if (locker) "Cabin locker" else "Inventory", 14, dev.ink);
    if (lot != null and !side_by_side) try c.button(x + 279, y + 11, 132, 29, if (locker) "Inventory" else "Cabin locker", .{ .survival = .locker }, locker);
    try c.button(left, end - 30, width - 38, 30, try print(&buf, "Close   {s}", .{keys.label(.inventory)}), .{ .survival = .close }, false);
    if (locker) return store(c, s, left, y + 61, end - 36, lot.?);
    if (side_by_side) {
        const other = x - width - 12;
        try c.plate(other, y, width, height);
        try c.text(other + 19, y + 20, "Cabin locker", 14, dev.ink);
        try store(c, s, other + 19, y + 61, end, lot.?);
    }
    const row_h: f32 = if (short) 46 else 60;
    const gap: f32 = if (short) 6 else 10;
    var yy = y + 48;
    var hintbuf: [128]u8 = undefined;
    var hint: Text = if (lot != null) "Right-click a stack of wood or meat to store it." else "Pick a tool or use a supply.";
    try c.text(left, yy, "In your hands", 10.5, dev.teal);
    const taken = s.survival.gear.current;
    try c.text(left + 160, yy, try print(&buf, "Game taken  {d}    •    Best  {d}    •    Hits  {d}/{d}", .{ taken.total(), @max(taken.total(), s.survival.gear.best), taken.hits, taken.shots }), 9.5, dim);
    yy += 19;
    const gear = &s.survival.gear;
    for ([_]Slot{ .rifle, .timber, .spear }, 0..) |slot, i| {
        const tool: panel.Tool = @fromBackingInt(@intCast(i));
        const shortcut = [_]Text{ keys.label(.slot_1), keys.label(.slot_2), "" };
        const craft = tool == .spear and gear.spear != .carried;
        const action: panel.Action = if (craft) .{ .command = .make_spear } else .{ .equip = tool };
        const quantity: Text = if (craft) "2 + 1" else if (tool == .rifle) try print(&buf, "{d}/{d}", .{ gear.loaded, gear.spare }) else "";
        if (try tile(c, left + 66 * f(i), yy, 62, row_h, slot, if (craft) "Make" else shortcut[i], quantity, action, controls.held == tool)) {
            hint = switch (tool) {
                .rifle => try print(&hintbuf, "Rifle    {d} loaded    •    {d} spare    •    {s} to reload", .{ gear.loaded, gear.spare, keys.label(.reload) }),
                .spear => if (craft) "Make a spear from 2 wood and 1 fiber." else "Thrust with a click or throw with right-click.",
                .timber => "Gather timber or dismantle a camp structure.",
                .darts, .build => unreachable,
            };
        }
    }
    try c.text(left + 310, yy + 4, "Wheel", 10, dev.teal);
    try c.text(left + 310, yy + 21, "Switch", 10, dim);
    if (!short) try c.text(left + 310, yy + 38, try print(&buf, "{s}  Last", .{keys.label(.swap)}), 10, dim);
    try c.text(left + 211, yy + 4, try print(&buf, "Wood    {d} / 40", .{bag.wood}), 10, dim);
    try c.text(left + 211, yy + 21, try print(&buf, "Meat     {d} / 10", .{bag.meat()}), 10, dim);
    if (!short) try c.text(left + 211, yy + 38, try print(&buf, "Fiber     {d} / 20", .{bag.fiber}), 10, dim);
    yy += row_h + gap;
    try c.text(left, yy, "Pack", 10.5, dev.teal);
    if (s.survival.drop) |lost| {
        const b = lost.bag;
        try c.text(left + 58, yy, try print(&buf, "Dropped pack    {d} wood    {d} raw    {d} cooked", .{ b.wood, b.raw, b.cooked }), 9.5, dim);
    }
    yy += 19;
    const slots = packSlots(bag, l.water);
    const columns: usize = if (short) 6 else 4;
    for (slots, 0..) |cell, i| {
        const slot = cell.slot;
        const count = cell.count;
        const xx = left + 66 * f(i % columns);
        const y0 = yy + (row_h + 5) * f(i / columns);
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
        if (try tile(c, xx, y0, 62, row_h, slot, shortcut, value, act, false)) {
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
        const right = left + 272;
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
    yy += (row_h + 5) * f(slots.len / columns) - 5 + gap;
    try c.text(left, yy, "Build", 10.5, dev.teal);
    try c.text(left + 49, yy, "Choose a project, then right-click to place it.", 10, dim);
    yy += 19;
    for (std.enums.values(play.Build), 0..) |kind, i| {
        const slot: Slot = switch (kind) {
            inline else => |k| @field(Slot, @tagName(k)),
        };
        const projects = [_]@import("../bindings.zig").Id{ .pack_fence, .pack_gate, .pack_fire, .pack_cabin, .pack_lookout, .pack_snare };
        const shortcut = keys.label(projects[i]);
        const label = if (kind.fiber() == 0) try print(&buf, "{d}", .{kind.wood()}) else try print(&buf, "{d}+{d}", .{ kind.wood(), kind.fiber() });
        const xx = left + 66 * f(i);
        if (try tile(c, xx, yy, 62, row_h, slot, shortcut, label, .{ .select = kind }, controls.held == .build and controls.build == kind)) {
            hint = try print(&hintbuf, "{s}    {d} wood{s}", .{ kind.name(), kind.wood(), if (kind.fiber() == 0) @as(Text, "") else " and 3 fiber" });
        }
        try c.centered(xx, yy + row_h + 4, 62, kind.name(), 8.75, if (bag.canBuild(kind)) dev.teal else dim);
    }
    yy += row_h + 22;
    try c.centered(left, yy, 391, hint, 10, dim);
    yy += 23;
    try c.button(left, yy, 149, 30, "Make bandage", .{ .survival = .{ .command = .make_bandage } }, false);
    if (s.scenario.darts() != 0) {
        try c.button(left + 155, yy, 113, 30, try print(&buf, "Darts    {d}", .{s.scenario.attempts}), .{ .survival = .{ .equip = .darts } }, controls.held == .darts);
    } else if (s.scenario.mission()) {
        try c.button(left + 155, yy, 113, 30, "Reload", .{ .survival = .{ .command = .reload } }, false);
    } else try c.button(left + 155, yy, 113, 30, try print(&buf, "Sleep   {s}", .{keys.label(.sleep)}), .{ .survival = .{ .command = .rest } }, false);
    try c.button(left + 274, yy, 118, 30, try print(&buf, "Torch {s}   {s}", .{ if (l.torch) @as(Text, "off") else "on", keys.label(.torch) }), .{ .survival = .{ .command = .light } }, l.torch);
    yy += 47;
    const r = &s.survival.records;
    if (yy + 35 <= end - 34) {
        try c.text(left, yy, "Survival record", 11, dev.teal);
        const st = &s.survival.outpost;
        try c.text(left + 116, yy, try print(&buf, "Longest shot  {d:.1} m", .{s.survival.longest_shot}), 9.5, dim);
        if (st.count != 0 and (st.written > 0 or st.found() > 0)) try c.centered(left + 263, yy, 129, try print(&buf, "Parts {d}/4   •   Notes {d}", .{ st.found(), st.written }), 9.5, dim);
        try c.text(left, yy + 23, try print(&buf, "This life {d:.1} hours    •    Best {d:.1} hours    •    {d} deaths", .{ @as(f64, @floatFromInt(l.elapsed)) / 450, @as(f64, @floatFromInt(@max(l.elapsed, r.longest))) / 450, r.deaths }), 10, dev.ink);
        if (st.rescues > 0 and yy + 62 <= end - 34) {
            try c.centered(left, yy + 45, 392, try print(&buf, "Rescues  {d}    •    Fastest  {d:.1} h    •    Last  {d:.1} h", .{ st.rescues, @as(f64, @floatFromInt(st.best)) / 450, @as(f64, @floatFromInt(st.last)) / 450 }), 10, dev.teal);
        } else if (yy + 79 <= end - 34) try c.text(left, yy + 45, try print(&buf, "Meals cooked  {d}    •    Handfuls picked  {d}    •    Fires built  {d}", .{ r.cooked, r.foraged, r.fires }), 10, dim);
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
