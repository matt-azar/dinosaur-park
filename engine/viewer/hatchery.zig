//! Hatchery at the top, living animals below. Orders stay bound to the
//! original species or generation even if the roster changes under the mouse.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation.zig").Simulation;
const dev = @import("development.zig");
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const cons = @import("../construction.zig");
const economy = @import("../economy.zig");
const wildlife = @import("../wildlife.zig");
const DS = park.animals.DS;
const Text = []const u8;
const f = dev.f;
const print = std.fmt.bufPrint;
const teal = dev.teal;
const ink = dev.ink;
const width = 658;

/// Dinosaur.problems counts each living animal once. Use the same
/// body clearance as drinking, even when someone else occupies a bank.
fn trouble(s: *const Simulation, i: usize) ?Text {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    const w = &herd.plans[i].wild;
    if (w.loose) return "Loose";
    if (d.state == DS.DS_SLEEP) return "Asleep";
    if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0) return "Sick";
    if (d.hunger > 0.75) return "Hungry";
    if (d.thirst > 0.75) return "Thirsty";
    if (d.health < 0.4) return "Injured";
    if (w.comfort < 0.35) return "Unhappy";
    if (d.age > d.life * 0.9) return "Old";
    if (d.has(park.spatial.CARRIED)) return null;
    const m = &park.world.get().map;
    const cell = m.cellOf(d.x, d.z);
    if (m.isWater(cell.x, cell.z) and !m.isBridge(cell.x, cell.z)) return null;
    const region = m.regionOf(cell.x, cell.z);
    var shapes: [3]park.map.Shape = undefined;
    if (region < 0 or herd.kernel.bank(.{
        .x = d.x,
        .z = d.z,
        .region = region,
        .body = @import("../behavior.zig").straightBody(d, &shapes),
        .any = true,
    }) < 0) return "No water";
    return null;
}

pub fn alerts(s: *const Simulation) usize {
    var count: usize = 0;
    for (s.buildings.waiting) |ready| count +|= @intCast(@min(ready, 100));
    if (s.population == null) return count;
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (count > 99) break;
        if (live == 0 or herd.kernel.dinoRow(i).has(park.spatial.DEAD)) continue;
        if (trouble(s, i) != null) count += 1;
    }
    return count;
}

pub fn activity(d: anytype) Text {
    return switch (@as(i32, @intFromFloat(d.state))) {
        DS.DS_EAT => "Eating",
        5 => "Drinking",
        DS.DS_SLEEP, DS.DS_DOZE => "Sleeping",
        DS.DS_IDLE => "Resting",
        DS.DS_WATCH => "Watching",
        DS.DS_RAMPAGE => "Rampaging",
        DS.DS_HUNT, DS.DS_AMBUSH => "Hunting",
        DS.DS_FLEE => "Fleeing",
        DS.DS_GREET => "Greeting",
        DS.DS_FIGHT => "Fighting",
        DS.DS_DEFEND => "Defending",
        DS.DS_PLAY => "Playing",
        DS.DS_BASK => "Basking",
        DS.DS_SWIM, DS.DS_RETURN_BANK => "Swimming",
        else => "Roaming",
    };
}

fn sale(c: Canvas, target: dev.Sale, price: u64, x: f32, y: f32, w: f32) !void {
    var buf: [48]u8 = undefined;
    const confirm = if (c.ui.dev.sale) |pending| std.meta.eql(pending, target) else false;
    if (confirm) try c.button(x - 77, y, 71, 27, "Cancel", .{ .dev = .cancel }, false);
    try c.button(x, y, w, 27, try dev.costLabel(&buf, if (confirm) "Confirm" else "Sell", price), .{ .dev = .{ .sell = target } }, confirm);
}

fn order(c: Canvas, s: *Simulation, counts: []const u16) !void {
    const data = s.catalog.?.data();
    const ui = c.ui;
    const n = data.species.len;
    if (ui.dev.egg >= n) ui.dev.egg = 0;
    const idx = ui.dev.egg;
    const sp = data.species[idx];
    var buf: [160]u8 = undefined;
    var extra: [64]u8 = undefined;
    var eggs: usize = 0;
    var due: u64 = std.math.maxInt(u64);
    var busy: usize = 0;
    var capacity: usize = 0;
    var next: ?u8 = null;
    for (s.buildings.rows.items) |*entry| {
        if (entry.definition(data).kind != .hatchery or entry.ready > s.time.tick) continue;
        capacity += entry.eggs.len;
        for (entry.eggs) |maybe| if (maybe) |e| {
            busy += 1;
            if (e.species == idx) {
                eggs += 1;
                due = @min(due, e.due);
            }
        };
    }
    for (0..n) |j| {
        const item = (idx + 1 + j) % n;
        if (s.buildings.waiting[item] > 0 and item != idx) {
            next = @intCast(item);
            break;
        }
    }
    try c.text(28, 108, "HATCHERY", 11, teal);
    try c.text(141, 108, try print(&buf, "{d} of {d} incubators in use", .{ busy, capacity }), 12, ink);
    try c.button(377, 72, 117, 28, "Paleontology", .paleo, false);
    const ready = s.buildings.waiting[idx];
    if (ready == 0) {
        try c.button(501, 72, 112, 28, "Hatch on map", .{ .select = .{ .kind = .egg, .index = idx } }, false);
    } else {
        try c.button(501, 72, 112, 28, "View genome", .{ .dev = .{ .select = idx } }, false);
    }
    try c.box(27, 129, 635, 73, 5, dev.tan);
    try c.button(33, 133, 30, 28, "<", .{ .dev = .{ .hatchery = @intCast((idx + n - 1) % n) } }, false);
    try c.centered(65, 140, 158, sp.name, 14, teal);
    try c.button(225, 133, 30, 28, ">", .{ .dev = .{ .hatchery = @intCast((idx + 1) % n) } }, false);
    try c.centered(260, 141, 91, @tagName(sp.diet), 12, ink);
    try c.centered(352, 141, 84, try print(&buf, "{d} here", .{counts[idx]}), 12, ink);
    const button = try dev.costLabel(&extra, "Hatch", sp.cost);
    var problem: ?anyerror = null;
    if (cons.incubator(s, sp.id)) |_| {
        try c.button(500, 133, 153, 28, button, .{ .dev = .{ .incubate = idx } }, true);
    } else |err| {
        problem = err;
        try c.centered(500, 141, 153, button, 13, 0x786039);
    }
    if (ready > 0) {
        try c.text(35, 175, try print(&buf, "{d} ready for release", .{ready}), 13, teal);
        try c.button(243, 168, 128, 27, "Release", .{ .dev = .{ .place = idx } }, true);
        try sale(c, .{ .baby = idx }, economy.salePrice(data, sp.cost), 500, 168, 153);
    } else if (eggs > 0) {
        const left = due -| s.time.tick;
        try c.text(35, 175, try print(&buf, "{d} incubating   •   {d} s to next hatch", .{ eggs, (left + 14) / 15 }), 13, teal);
        try dev.progress(c, 343, 176, 302, 10, 1 - @as(f64, @floatFromInt(left)) / @as(f64, @floatFromInt(@import("../building_records.zig").incubation(data))), teal);
    } else if (problem) |err| {
        try c.text(35, 175, dev.reason(err), 12, dev.red);
        switch (err) {
            error.InsufficientGenome, error.EmbryologyRequired => try c.button(500, 168, 153, 27, "View genome", .{ .dev = .{ .select = idx } }, false),
            error.HatcheryRequired => try dev.tipFor(c, data, "hatchery", 500, 168, 153, "Build Hatchery"),
            else => {},
        }
    } else try c.text(35, 175, try print(&buf, "Hatches in {d} seconds. Choose an exhibit or sell once it hatches.", .{(@import("../building_records.zig").incubation(data) + 14) / 15}), 12, ink);
    if (next) |i| try c.button(365, 104, 296, 22, try print(&buf, "{s} ready for release", .{data.species[i].name}), .{ .dev = .{ .hatchery = i } }, false);
}

pub fn draw(c: Canvas, s: *Simulation) !void {
    const pop = &s.population.?;
    const data = s.catalog.?.data();
    const reg = &pop.registry;
    const herd = &pop.herd;
    if (try @import("animal.zig").nests(c, s)) return;
    try dev.frame(c, "Dinosaurs", width, 448);
    try @import("animal.zig").nestButton(c, s);
    var count: usize = 0;
    var counts: [256]u16 = @splat(0);
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0 or herd.kernel.dinoRow(i).has(park.spatial.DEAD | park.spatial.CARRIED)) continue;
        counts[herd.plans[i].wild.species] += 1;
        count += 1;
    }
    const reserve = s.isReserve();
    if (!reserve) try order(c, s, &counts);
    const top: f32 = if (reserve) 115 else 215;
    const rows: usize = if (reserve) 9 else 6;
    try c.text(33, top, "ANIMAL   /   FOLLOW", 11, teal);
    for ([_]Text{ "HEALTH", "FOOD", "WATER", "MOOD" }, 0..) |label, i| try c.centered(187 + 53 * f(i), top, 52, label, 11, teal);
    try c.text(405, top, "DOING", 11, teal);
    if (count == 0) try c.centered(26, 314, 636, "No animals on exhibit yet. Fence an area with water and a feeder.", 14, ink);
    const start = try dev.scroll(c, count, rows, 477, width);
    c.ui.animal_count = count;
    var buf: [160]u8 = undefined;
    var row: usize = 0;
    for (0..reg.slots(.dinosaur)) |i| {
        const h = reg.handle(.dinosaur, i) orelse continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) continue;
        defer row += 1;
        if (row < start) continue;
        if (row >= start + rows) break;
        const bio = &herd.plans[i].wild;
        const species = data.species[bio.species];
        const y = top + 19 + 39 * f(row - start);
        if (row % 2 == 0) try c.box(27, y, 635, 36, 5, dev.tan);
        const hot = c.area(28, y, 158, 35, .{ .animal = i });
        if (hot) try c.box(28, y, 158, 35, 4, teal);
        const name = if (bio.label().len > 0) bio.label() else try print(&buf, "{s} #{d:.0}", .{ species.name, d.number });
        try c.centered(28, y + 11, 158, name, 13, if (hot) dev.paper else ink);
        for ([_]f64{ d.health, 1 - d.hunger, 1 - d.thirst, bio.comfort }, 0..) |v, j| try dev.progress(c, 191 + f(j) * 53, y + 14, 44, 9, v, if (v < 0.25) dev.red else dev.jade);
        const issue = if (reserve) null else trouble(s, i);
        try c.centered(397, y + 11, 80, issue orelse activity(d), 12, if (issue != null) dev.red else ink);
        if (reserve) {
            try c.centered(480, y + 11, 174, try print(&buf, "Group of {d}   •   {d} kills", .{ bio.group_size, bio.kills }), 12, teal);
            continue;
        }
        const target = dev.Sale{ .animal = h };
        if (c.ui.dev.sale == null or !std.meta.eql(c.ui.dev.sale.?, target)) {
            if (bio.sterile or bio.spay_wanted) {
                try c.centered(478, y + 11, 81, if (bio.sterile) "Sterile" else "Assigned", 12, teal);
            } else {
                const verb = if (d.has(park.spatial.MALE)) @as(Text, "Neuter") else "Spay";
                try c.button(477, y + 4, 87, 27, try dev.costLabel(&buf, verb, wildlife.spayCost(s, h)), .{ .dev = .{ .spay = h } }, false);
            }
        }
        if (economy.sale(s, h)) |amount| try sale(c, target, amount, 569, y + 4, 86) else |_| try c.centered(567, y + 11, 90, "Off exhibit", 11, dev.red);
    }
    if (count <= rows) try c.centered(29, 481, 622, try print(&buf, "{d} living   •   Select a name to follow the animal.", .{count}), 12, teal);
}
