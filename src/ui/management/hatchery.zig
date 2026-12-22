//! Hatchery at the top, living animals below. Orders stay bound to the
//! original species or generation even if the roster changes under the mouse.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const felt = park.animals.felt;
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const dev = @import("development.zig");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const cons = @import("../../game/buildings/construction.zig");
const economy = @import("../../game/economy/economy.zig");
const wildlife = @import("../../game/wildlife/wildlife.zig");
const DS = park.animals.DS;
const Text = []const u8;
const f = dev.f;
const print = std.fmt.bufPrint;
const teal = dev.teal;
const ink = dev.ink;
const width = 669;
const kit = @import("kit.zig");

/// Dinosaur.problems counts each living animal once. Use the same
/// body clearance as drinking, even when someone else occupies a bank.
fn trouble(s: *const Simulation, i: usize) ?Text {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    const w = &herd.plans[i].wild;
    if (w.loose) return "Loose";
    if (d.state == DS.DS_SLEEP) return "Asleep";
    if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0) return "Sick";
    if (felt(d.hunger) > 0.75) return "Hungry";
    if (felt(d.thirst) > 0.75) return "Thirsty";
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
        .body = @import("../../game/dinosaurs/behavior.zig").straightBody(d, &shapes),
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
        26 => "Waiting to feed",
        DS.DS_PLAY => "Playing",
        29 => "Wallowing",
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
        try c.buttonLabel(500, 133, 153, 28, button, 0x786039);
    }
    if (ready > 0) {
        try c.text(35, 175, try print(&buf, "{d} ready for release", .{ready}), 13, teal);
        try c.button(243, 168, 128, 27, "Release", .{ .dev = .{ .place = idx } }, true);
        try sale(c, .{ .baby = idx }, economy.salePrice(data, sp.cost), 500, 168, 153);
    } else if (eggs > 0) {
        const left = due -| s.time.tick;
        try c.text(35, 175, try print(&buf, "{d} incubating   •   {d} s to next hatch", .{ eggs, (left + 14) / 15 }), 13, teal);
        try dev.progress(c, 343, 176, 302, 10, 1 - @as(f64, @floatFromInt(left)) / @as(f64, @floatFromInt(@import("../../game/buildings/building_records.zig").incubation(data))), teal);
    } else if (problem) |err| {
        try c.text(35, 175, dev.reason(err), 12, dev.red);
        switch (err) {
            error.InsufficientGenome, error.EmbryologyRequired => try c.button(500, 168, 153, 27, "View genome", .{ .dev = .{ .select = idx } }, false),
            error.HatcheryRequired => try dev.tipFor(c, data, "hatchery", 500, 168, 153, "Build Hatchery"),
            else => {},
        }
    } else try c.text(35, 175, try print(&buf, "Hatches in {d} seconds. Choose an exhibit or sell once it hatches.", .{(@import("../../game/buildings/building_records.zig").incubation(data) + 14) / 15}), 12, ink);
    if (next) |i| try c.button(365, 104, 296, 22, try print(&buf, "{s} ready for release", .{data.species[i].name}), .{ .dev = .{ .hatchery = i } }, false);
}

pub fn draw(c: Canvas, s: *Simulation) !void {
    const pop = &s.population.?;
    const data = s.catalog.?.data();
    const reg = &pop.registry;
    const herd = &pop.herd;
    if (try @import("../../presentation/animal.zig").nests(c, s)) return;
    if (c.window == null) return roster(c, s);
    try dev.frame(c, "Dinosaurs", width, 448);
    try @import("../../presentation/animal.zig").nestButton(c, s);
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
        for ([_]f64{ d.health, 1 - felt(d.hunger), 1 - felt(d.thirst), bio.comfort }, 0..) |v, j| try dev.progress(c, 191 + f(j) * 53, y + 14, 44, 9, v, if (v < 0.25) dev.red else dev.jade);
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

const Entry = struct {
    region: i32,
    index: usize,
    nest: bool,

    const loose = -2;
    const dead = -3;
    const island = -4;

    fn less(_: void, a: Entry, b: Entry) bool {
        if (a.region != b.region) return a.region < b.region;
        if (a.nest != b.nest) return b.nest;
        return a.index < b.index;
    }
};

const Section = struct {
    rows: []const Entry,
    name: [256]u8 = undefined,
    len: usize = 0,
    living: usize = 0,
    eggs: usize = 0,

    fn less(_: void, a: Section, b: Section) bool {
        const ar = a.rows[0].region;
        const br = b.rows[0].region;
        if (ar == br) return false;
        if (ar == Entry.loose or br == Entry.dead) return true;
        if (ar == Entry.dead or br == Entry.loose) return false;
        return std.mem.lessThan(u8, a.name[0..a.len], b.name[0..b.len]);
    }

    fn label(group: *Section, s: *const Simulation) !void {
        const herd = &s.population.?.herd;
        const data = s.catalog.?.data();
        var kinds: [256]u8 = undefined;
        var count: usize = 0;
        for (group.rows) |entry| {
            if (entry.nest) {
                group.eggs += herd.ecology.nests.items[entry.index].count;
                continue;
            }
            group.living += 1;
            const id = herd.plans[entry.index].wild.species;
            if (std.mem.indexOfScalar(u8, kinds[0..count], id) == null) {
                kinds[count] = @intCast(id);
                count += 1;
            }
        }
        var out = std.Io.Writer.fixed(&group.name);
        switch (group.rows[0].region) {
            Entry.loose => try out.writeAll("Loose"),
            Entry.dead => try out.writeAll("Dead"),
            Entry.island => try out.writeAll("On the island"),
            -1 => try out.writeAll("Elsewhere"),
            else => {
                if (count == 0) try out.writeAll("Empty");
                if (count > 2) try out.writeAll("Mixed exhibit (");
                for (kinds[0..count], 0..) |id, i| {
                    const title = data.species[id].name;
                    if (out.end + title.len > 240) {
                        try out.writeAll("...");
                        break;
                    }
                    if (i > 0) try out.writeAll(if (count == 2) " and " else ", ");
                    try out.writeAll(title);
                }
                try out.writeAll(if (count > 2) ")" else " exhibit");
            },
        }
        group.len = out.end;
        for (group.name[0..group.len]) |*ch| ch.* = std.ascii.toUpper(ch.*);
    }
};

fn roster(c: Canvas, s: *const Simulation) !void {
    const pop = &s.population.?;
    const herd = &pop.herd;
    const reserve = s.isReserve();
    const data = s.catalog.?.data();
    const nests = herd.ecology.nests.items;
    const storage = try s.allocator.alloc(Entry, pop.registry.count(.dinosaur) + nests.len);
    defer s.allocator.free(storage);
    var count: usize = 0;
    var counts: [256]usize = @splat(0);
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0 or pop.registry.handle(.dinosaur, i) == null) continue;
        const d = herd.kernel.dinoRow(i);
        const bio = &herd.plans[i].wild;
        if (d.has(park.spatial.GONE)) continue;
        const dead = d.has(park.spatial.DEAD);
        const region = if (dead) Entry.dead else if (bio.loose) Entry.loose else if (reserve) Entry.island else @import("../../game/visitors/exhibits.zig").regionOf(herd, i);
        if (!dead) counts[bio.species] += 1;
        storage[count] = .{ .region = region, .index = i, .nest = false };
        count += 1;
    }
    c.ui.animal_count = count;
    const map = &park.world.get().map;
    const n: u32 = @intCast(map.n);
    for (nests, 0..) |nest, i| {
        const region = map.regionOf(nest.cell % n, nest.cell / n);
        storage[count] = .{ .region = if (map.isExhibit(region)) @intCast(region) else -1, .index = i, .nest = true };
        count += 1;
    }
    const rows = storage[0..count];
    std.mem.sort(Entry, rows, {}, Entry.less);
    var groups: std.ArrayList(Section) = .empty;
    defer groups.deinit(s.allocator);
    var first: usize = 0;
    while (first < count) {
        var end = first + 1;
        while (end < count and rows[first].region == rows[end].region) end += 1;
        const group = try groups.addOne(s.allocator);
        group.* = .{ .rows = rows[first..end] };
        try group.label(s);
        first = end;
    }
    std.mem.sort(Section, groups.items, {}, Section.less);
    var have: [256]u8 = undefined;
    var available: usize = 0;
    var incubating: usize = 0;
    var total: f32 = if (count == 0) 49 else 35 * f(count) + 52 * f(groups.items.len) - 10;
    if (!reserve) {
        for (data.species, 0..) |_, i| {
            if (s.buildings.waiting[i] == 0 and s.research != null and s.research.?.r.species[i].genome < data.settings.hatch_genome) continue;
            have[available] = @intCast(i);
            available += 1;
        }
        for (s.buildings.rows.items) |*b| {
            if (b.definition(data).kind == .hatchery) for (b.eggs) |egg| {
                incubating += @intFromBool(egg != null);
            };
        }
        total += 44 + 35 * f(available);
        if (incubating > 0) total += 26 + f(incubating) * 26;
        total += 26;
    }
    var sheet = try dev.Sheet.init(c, "Dinosaurs", width, 106, total);
    if (!reserve) try hatchRows(c, s, &sheet, have[0..available], &counts, incubating);
    if (count == 0) {
        if (sheet.take(49)) |y| {
            _ = try kit.section(c, 24, y, sheet.w, if (reserve) "On the island" else "In the park", reserve, teal);
            try c.text(24, y + 36 - kit.body, "No dinosaurs yet.", kit.body, kit.dim);
        }
        return;
    }
    var buf: [320]u8 = undefined;
    const shift = 653 - sheet.w;
    const bars = healthColumns(0, shift);
    for (groups.items) |*group| {
        if (sheet.take(26)) |y| {
            const title = group.name[0..group.len];
            const text = if (group.eggs == 0) try print(&buf, "{s}  ({d})", .{ title, group.living }) else try print(&buf, "{s}  ({d}, {d} EGG{s})", .{ title, group.living, group.eggs, if (group.eggs == 1) @as(Text, "") else "S" });
            _ = try kit.section(c, 24, y, sheet.w, text, false, if (group.rows[0].region == Entry.loose) kit.bad else teal);
        }
        if (sheet.take(19)) |y| {
            try c.text(33, kit.capTop(y, 12), "ANIMAL", kit.tiny, teal);
            for ([_]Text{ "HEALTH", "FOOD", "WATER", "MOOD" }, 0..) |key, i| try c.centered(bars[i].x, kit.capTop(y, 12), bars[i].w, key, kit.tiny, teal);
            try c.text(418 - shift, kit.capTop(y, 12), "DOING", kit.tiny, teal);
        }
        for (group.rows, 0..) |row, j| {
            const y = sheet.take(35) orelse continue;
            if (j % 2 == 0) try c.shade(24, y, sheet.w, 34, 4, ink, 0.05);
            if (row.nest) try nestRow(c, s, row.index, y, shift) else try animalRow(c, s, row.index, y, shift);
        }
        sheet.y += 10;
    }
}

fn hatchRows(c: Canvas, s: *const Simulation, sheet: *dev.Sheet, available: []const u8, counts: []const usize, incubating: usize) !void {
    const data = s.catalog.?.data();
    var buf: [128]u8 = undefined;
    const cols = [_]kit.Col{
        .{ .title = "Species" },
        .{ .title = "Diet", .width = 92 },
        .{ .title = "Here", .width = 40, .alignment = .center },
        .{ .title = "", .width = 132 },
        .{ .title = "", .width = 104 },
        .{ .title = "", .width = 124 },
    };
    var cells: [cols.len]clay.Rect = undefined;
    kit.cells(24, sheet.w, &cols, 9, &cells);
    if (sheet.take(22)) |y| _ = try kit.section(c, 24, y, sheet.w, "Hatchery", true, teal);
    if (sheet.take(19)) |y| {
        if (available.len == 0) {
            _ = c.area(24, y, sheet.w, 20, .paleo);
            try c.text(24, kit.capTop(y, 15), "No species can be hatched yet. Paleontology shows how far each genome has come.", kit.body, kit.dim);
        } else {
            _ = try kit.header(c, 24, y, sheet.w, &cols);
        }
    }
    var row_cells: [cols.len]clay.Rect = undefined;
    kit.rowCells(24, sheet.w, &cols, &row_cells);
    for (available, 0..) |i, j| {
        const y = sheet.take(35) orelse continue;
        const sp = data.species[i];
        const ready = s.buildings.waiting[i];
        const hot = c.area(row_cells[0].x, y, row_cells[0].w, 34, .{ .dev = .{ .select = i } });
        try kit.row(c, 24, y, sheet.w, 34, j, hot, null);
        try dev.line(c, row_cells[0].x, y + 22 - kit.body, row_cells[0].w, sp.name, kit.body, if (hot) teal else kit.text);
        try dev.chip(c, cells[1].x, y + 5, 92, @tagName(sp.diet), if (sp.diet == .carnivore) kit.bad else kit.good);
        try c.centered(cells[2].x, y + 22 - kit.body, 40, try print(&buf, "{d}", .{counts[i]}), kit.body, kit.dim);
        try hatch(c, s, i, cells[3].x, y + 2, cells[3].w, true);
        if (ready == 0) continue;
        const target = dev.Sale{ .baby = i };
        if (!confirming(c, target)) try c.button(cells[4].x, y + 2, cells[4].w, 30, try print(&buf, "Release ({d})", .{ready}), .{ .dev = .{ .place = i } }, true);
        try sell(c, target, economy.salePrice(data, sp.cost), cells[5].x, y + 2, cells[5].w);
    }
    if (incubating > 0) {
        if (sheet.take(26)) |y| _ = try kit.section(c, 24, y, sheet.w, "Incubating", false, teal);
        for (s.buildings.rows.items) |*b| {
            if (b.definition(data).kind != .hatchery) continue;
            for (b.eggs) |maybe| {
                const egg = maybe orelse continue;
                const y = sheet.take(26) orelse continue;
                const left = @as(f64, @floatFromInt(egg.due -| s.time.tick));
                const full = @as(f64, @floatFromInt(@import("../../game/buildings/building_records.zig").incubation(data)));
                try c.text(24, y + 16 - kit.body, try print(&buf, "{s} egg", .{data.species[egg.species].name}), kit.body, kit.text);
                try kit.miniBar(c, 200, y + 7, 200, 8, @floatCast(1 - left / full), teal);
                try c.text(408, y + 16 - kit.body, try dev.duration(&buf, left / (15 * data.settings.day_length)), kit.body, kit.dim);
            }
        }
    }
    sheet.y += 16;
}

pub fn hatch(c: Canvas, s: *const Simulation, i: u8, x: f32, y: f32, w: f32, primary: bool) !void {
    const data = s.catalog.?.data();
    const sp = data.species[i];
    var buf: [64]u8 = undefined;
    var money: [28]u8 = undefined;
    const label = try print(&buf, "Hatch  {s}", .{hud.dollars(&money, sp.cost)});
    _ = cons.incubator(s, sp.id) catch |err| {
        try dev.disabled(c, x, y, w, label, dev.reason(err));
        if (err == error.HatcheryRequired) {
            if (dev.nameOf(data.buildings, "hatchery")) |b| _ = c.area(x, y, w, 30, .{ .dev = .{ .show = b } });
        }
        return;
    };
    try c.button(x, y, w, 30, label, .{ .dev = .{ .incubate = i } }, primary);
}

fn confirming(c: Canvas, target: dev.Sale) bool {
    return c.ui.dev.sale != null and std.meta.eql(c.ui.dev.sale.?, target);
}

fn sell(c: Canvas, target: dev.Sale, price: u64, x: f32, y: f32, w: f32) !void {
    var buf: [64]u8 = undefined;
    const sure = confirming(c, target);
    const expand: f32 = if (sure and w < 100) 70 else 0;
    if (sure) try c.button(x - expand - 65, y, 60, 30, "Cancel", .{ .dev = .cancel }, false);
    const text = if (sure) try dev.costLabel(&buf, "Confirm", price) else if (target == .baby) try dev.costLabel(&buf, "Sell", price) else "Sell";
    try c.button(x - expand, y, w + expand, 30, text, .{ .dev = .{ .sell = target } }, sure);
}

fn healthColumns(y: f32, shift: f32) [4]clay.Rect {
    var bars: [4]clay.Rect = undefined;
    clay.row(.{ .x = 194 - shift, .y = y, .w = 218, .h = 8 }, 6, &.{ 0, 0, 0, 0 }, &bars);
    return bars;
}

fn animalRow(c: Canvas, s: *const Simulation, i: usize, y: f32, shift: f32) !void {
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    const bio = &herd.plans[i].wild;
    const h = s.population.?.registry.handle(.dinosaur, i) orelse return;
    const dead = d.has(park.spatial.DEAD);
    const target = dev.Sale{ .animal = h };
    const confirm = confirming(c, target);
    const hot = c.area(24, y, if (confirm) 448 - shift else 511 - shift, 34, .{ .animal = i });
    if (hot) try c.shade(24, y, 653 - shift, 34, 4, 0xc68a2e, 0.18);
    const problem = if (dead or s.isReserve()) null else trouble(s, i);
    const color: u32 = if (dead or bio.loose) kit.bad else if (problem != null) kit.warn else kit.text;
    if (color != kit.text) try c.rect(27, y + 2, 3, 30, color);
    var buf: [160]u8 = undefined;
    var name_buf: [128]u8 = undefined;
    const name = if (bio.label().len > 0) bio.label() else try print(&name_buf, "{s} #{d:.0}", .{ s.catalog.?.data().species[bio.species].name, d.number });
    try dev.line(c, 36, y + 22 - kit.body, 152 - shift, if (!dead and d.growth < 1) try print(&buf, "{s}  (young)", .{name}) else name, kit.body, color);
    if (dead) return c.text(418 - shift, y + 22 - kit.body, "Dead", kit.body, kit.dim);
    for ([_]f64{ d.health, 1 - felt(d.hunger), 1 - felt(d.thirst), bio.comfort }, healthColumns(y + 13, shift)) |v, bar| try kit.miniBar(c, bar.x, bar.y, bar.w, bar.h, @floatCast(v), kit.needColor(@floatCast(v)));
    if (!confirm) try dev.line(c, 418 - shift, y + 22 - kit.body, 116, if (hot and problem != null) problem.? else activity(d), kit.body, kit.dim);
    if (s.isReserve()) return dev.line(c, 540 - shift, y + 22 - kit.body, 128, try print(&buf, "Group of {d}   •   {d} kills", .{ bio.group_size, bio.kills }), kit.body, teal);
    if (!confirm) {
        const male = d.has(park.spatial.MALE);
        if (bio.sterile or bio.spay_wanted) {
            const text: Text = if (bio.sterile) (if (male) "Neutered" else "Spayed") else if (male) "Neutering" else "Spaying";
            try c.text(540 - shift, y + 22 - kit.body, text, kit.body, kit.dim);
        } else {
            const verb: Text = if (male) "Neuter" else "Spay";
            const bw = Canvas.labelWidth(verb, kit.body) + 18;
            try c.button(540 - shift, y + 2, bw, 30, verb, .{ .dev = .{ .spay = h } }, false);
            if (c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1])) dev.hint(c, try dev.costLabel(&buf, verb, wildlife.spayCost(s, h)));
        }
    }
    if (economy.sale(s, h)) |price| try sell(c, target, price, 618 - shift, y + 2, 42) else |_| try c.text(618 - shift, y + 22 - kit.body, "Held", kit.small, kit.dim);
}

fn nestRow(c: Canvas, s: *const Simulation, i: usize, y: f32, shift: f32) !void {
    const nest = s.population.?.herd.ecology.nests.items[i];
    const data = s.catalog.?.data();
    const sp = data.species[nest.species];
    var buf: [120]u8 = undefined;
    const hot = c.area(24, y, 497 - shift, 34, .{ .animal_action = .{ .open_nests = nest.id } });
    try c.text(36, y + 22 - kit.body, try print(&buf, "{s}, {d} egg{s}", .{ sp.name, nest.count, if (nest.count == 1) @as(Text, "") else "s" }), kit.body, if (hot) teal else kit.text);
    const when = if (nest.days < 1) @as(Text, "Hatches today") else try print(&buf, "{d:.0} days to hatch", .{@round(nest.days)});
    try dev.line(c, 418 - shift, y + 22 - kit.body, 104, when, kit.body, kit.dim);
    if (s.isReserve()) return;
    const target = @import("../../presentation/animal.zig").Sale{ .nest = nest.id };
    const sure = c.ui.animal.confirming(target);
    if (sure) {
        try c.button(523 - shift, y + 2, 56, 30, "Cancel", .{ .animal_action = .cancel }, false);
    } else try c.button(540 - shift, y + 2, 58, 30, "Move", .{ .animal_action = .{ .move = .{ .move_nest = nest.id } } }, false);
    const label = if (sure) try dev.costLabel(&buf, "Sell", economy.salePrice(data, sp.cost) * nest.count) else "Sell";
    try c.button(if (sure) 583 - shift else 618 - shift, y + 2, if (sure) 85 else 42, 30, label, .{ .animal_action = .{ .sell = target } }, sure);
}
