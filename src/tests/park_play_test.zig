//! A clean title-screen park through the same hit regions, terrain picks,
//! drag bounds and buttons as interactive play. No fixture or command load.
const std = @import("std");
const park = @import("park");
const palette = @import("../ui/palette.zig");
const hud = @import("../ui/hud/hud.zig");
const Tools = @import("../ui/management/build_tools.zig").Tools;
const dev = @import("../ui/management/development.zig");
const sdl = @import("../presentation/rendering/gpu.zig").sdl;
const Cell = [2]u16;
const Action = hud.Action;
const eq = std.mem.eql;
const print = std.debug.print;

fn visible(s: anytype, a: Action) bool {
    for (s.ui.hits[0..s.ui.used]) |hit| if (std.meta.eql(a, hit.action)) return true;
    return false;
}
fn press(s: anytype, a: Action) !void {
    try s.pressButton(a);
    try s.draw(true);
}
fn choose(s: anytype, choice: palette.Choice) !void {
    const data = s.world.catalog.?.data();
    const tools = Tools.init(data);
    const group = choice.group(data, &tools);
    if (!visible(s, .{ .select = choice })) {
        try press(s, .{ .category = group });
        if (!s.editor.active) try press(s, .{ .category = group });
    }
    while (!visible(s, .{ .select = choice }) and s.ui.scroll < (s.ui.max_scroll orelse 0)) {
        s.ui.scrollBy(1);
        try s.draw(true);
    }
    try press(s, .{ .select = choice });
}

fn aim(s: anytype, at: Cell) !void {
    const m = &park.world.get().map;
    const x = (@as(f64, @floatFromInt(at[0])) + 0.28) * m.cellSize();
    const z = (@as(f64, @floatFromInt(at[1])) + 0.28) * m.cellSize();
    s.orbit.target = .{ @floatCast(x), @floatCast(@max(m.groundY(x, z), m.water_level)), @floatCast(z) };
    s.orbit.pitch = 1.48;
    s.orbit.distance = 58;
    s.ui.mouse = .{ @as(f32, @floatFromInt(s.width)) / (2 * s.ui.scale), @as(f32, @floatFromInt(s.height)) / (2 * s.ui.scale) };
    if (s.ui.hit(s.ui.mouse[0], s.ui.mouse[1]) != null) return error.PointerBlocked;
    const pos = s.terrainPoint() orelse return error.NoTerrain;
    const pick = m.cellOf(pos[0], pos[2]);
    if (pick.x != at[0] or pick.z != at[1]) return error.WrongCell;
    s.cursor = pos;
}
fn stroke(s: anytype, at: Cell, end: ?Cell) !void {
    try aim(s, at);
    s.anchor = null;
    s.drag = 0;
    if (end) |dest| {
        s.beginStroke();
        s.drag = 30;
        try aim(s, dest);
    }
    defer {
        s.anchor = null;
        s.drag = 0;
        s.cursor = null;
    }
    const before = s.world.economy.?.cash;
    try s.draw(true);
    const preview = s.ui.quote.last;
    _ = try s.click(sdl.SDL_BUTTON_RIGHT);
    if (s.editor.feedback == .rejected) {
        print("Stopped at {any} on {s}\n", .{ at, s.editor.feedback.rejected });
        return error.ToolRejected;
    }
    if (preview.reason != null or before - s.world.economy.?.cash != preview.cost) {
        print("Brush at {any} quote {any} paid {d}\n", .{ at, preview, before - s.world.economy.?.cash });
        return error.QuoteMismatch;
    }
}
fn place(s: anytype, id: []const u8, x: u16, z: u16, turn: u2) !void {
    try stroke(s, try hold(s, id, x, z, turn), null);
    if (s.world.buildings.at(s.world.catalog.?.data(), x, z) == null) return error.MissedSite;
}

fn hold(s: anytype, id: []const u8, x: u16, z: u16, turn: u2) !Cell {
    const data = s.world.catalog.?.data();
    const t = Tools.init(data);
    for (t.choices[0..t.count], 0..) |index, i| {
        if (!eq(u8, data.buildings[index].id, id)) continue;
        try choose(s, .{ .kind = .building, .index = i });
        for (0..4) |_| {
            if (s.tools.?.turn == turn) break;
            _ = try s.keyboard(sdl.SDLK_R);
            try s.draw(true);
        }
        const size = @import("../game/buildings/building_site.zig").dimensions(&data.buildings[index], turn);
        return .{ x + (size[0] - 1) / 2, z + (size[1] - 1) / 2 };
    }
    print("Not in picker: {s}\n", .{id});
    return error.NoSuchTool;
}

fn tick(s: anytype, n: usize) !void {
    for (0..n) |i| {
        try s.world.step();
        if (i % 30 == 0) s.observe();
    }
    try s.draw(true);
}

pub fn run(s: anytype, init: std.process.Init, opts: anytype) !void {
    const w = s.world;
    const shot = opts.shot;
    if (w.economy.?.cash != 250000 or w.commands.count() != 0) return error.ExpectedCleanPark;
    try s.draw(true);
    try press(s, .report);
    if (visible(s, .gate)) return error.PrematureGate;
    try s.screen(shot, "needs");
    try press(s, .close);
    try choose(s, palette.findTool(.level));
    _ = try s.activate(.brush_shape);
    try s.draw(true);
    const land = park.world.get().map.cellHeight(64, 10);
    print("Landing grade {d:.2}\n", .{land});
    for ([_]Cell{ .{ 44, 5 }, .{ 83, 5 }, .{ 44, 53 }, .{ 83, 53 } }) |corner| try stroke(s, .{ 64, 10 }, corner);
    try choose(s, palette.extraChoice(.bulldoze));
    try stroke(s, .{ 49, 30 }, .{ 78, 51 });
    for (30..52) |z| for (49..79) |x| {
        if (park.world.get().map.treeAt(@intCast(x), @intCast(z)) != 0) return error.IncompleteClear;
    };
    try choose(s, palette.findTool(.path));
    for ([_][4]u16{ .{ 64, 12, 64, 27 }, .{ 49, 28, 78, 28 }, .{ 54, 12, 63, 12 }, .{ 58, 16, 58, 17 }, .{ 49, 18, 77, 27 }, .{ 49, 19, 49, 27 }, .{ 65, 13, 67, 13 } }) |p| try stroke(s, p[0..2].*, p[2..4].*);
    try choose(s, palette.findTool(.fence));
    for ([_][4]u16{ .{ 49, 30, 79, 30 }, .{ 49, 52, 79, 52 }, .{ 49, 30, 49, 52 }, .{ 79, 30, 79, 52 }, .{ 64, 30, 64, 52 } }) |p| try stroke(s, p[0..2].*, p[2..4].*);
    try choose(s, palette.extraChoice(.pond));
    try stroke(s, .{ 52, 42 }, .{ 57, 45 });
    try stroke(s, .{ 68, 42 }, .{ 73, 45 });
    try place(s, "park_hq", 54, 9, 0);
    try place(s, "hatchery", 57, 14, 0);
    try place(s, "herbivore_feeder", 58, 36, 0);
    try place(s, "viewing_platform", 60, 29, 2);
    try place(s, "viewing_platform", 68, 29, 2);
    try place(s, "fossil_lab", 60, 13, 2);
    try place(s, "rd_workshop", 65, 14, 2);
    try place(s, "guest_office", 59, 10, 0);
    try tick(s, 60);
    try press(s, .{ .category = .inspect });
    try press(s, .dinosaurs);
    const id = dev.nameOf(w.catalog.?.data().species, "edmontosaurus").?;
    try press(s, .{ .dev = .{ .incubate = id } });
    try s.screen(shot, "incubation");
    try press(s, .close);
    try place(s, "food_stand", 58, 26, 0);
    try place(s, "drinks_stand", 61, 27, 0);
    try place(s, "restroom", 68, 26, 0);
    try place(s, "picnic_area", 71, 26, 0);
    try tick(s, 452);
    try press(s, .{ .category = .inspect });
    try press(s, .dinosaurs);
    try press(s, .{ .dev = .{ .place = id } });
    try stroke(s, .{ 60, 37 }, null);
    if (w.population.?.registry.count(.dinosaur) != 1) return error.NoRelease;
    try s.draw(true);
    try press(s, .{ .category = .inspect });
    try place(s, "entrance", 62, 6, 0);
    try tick(s, 135);
    try press(s, .{ .category = .inspect });
    if (!w.buildings.open) {
        try press(s, .report);
        try press(s, .gate);
        try press(s, .close);
    }
    try press(s, .engineering);
    const data = w.catalog.?.data();
    try press(s, .{ .dev = .{ .order = .{ .kind = .project, .index = dev.nameOf(data.tech, "engineering").? } } });
    try press(s, .paleo);
    try press(s, .{ .dev = .{ .tab = .sites } });
    try press(s, .{ .dev = .{ .order = .{ .kind = .study, .index = dev.nameOf(data.paleo, "survey_kestrel").? } } });
    try press(s, .{ .dev = .{ .order = .{ .kind = .expedition, .index = dev.nameOf(data.dig_sites, "ashfall").? } } });
    try s.screen(shot, "fieldwork");
    if (w.research.?.r.digs[0] == null) return error.NoDig;
    try press(s, .close);
    while (w.visits.count() == 0 and w.time.tick < 14400) {
        try w.step();
        if (w.time.tick % 60 == 0) s.observe();
    }
    try s.draw(true);
    if (!w.buildings.open or w.visits.count() == 0 or w.commands.count() != 0) return error.NoGuests;
    try press(s, .report);
    try s.screen(shot, "open");
    try press(s, .close);
    // Exercise the actual hover selector, then inspect a live fence and
    // set two ruler pins. None of them should issue a park command.
    const untouched = try w.digest(init.gpa);
    s.ui.mouse = .{ @as(f32, @floatFromInt(s.width)) / s.ui.scale - 70, @as(f32, @floatFromInt(s.height)) / s.ui.scale - 150 };
    try s.draw(true);
    try press(s, .{ .map_control = .toggle });
    try press(s, .{ .map_control = .{ .choose = .viewing } });
    try s.screen(shot, "coverage");
    try press(s, .{ .map_control = .toggle });
    try press(s, .{ .map_control = .{ .choose = .terrain } });
    try aim(s, .{ 53, 30 });
    _ = try s.click(sdl.SDL_BUTTON_LEFT);
    try s.draw(true);
    if (s.ui.inspected_fence == null) return error.MissingFenceInspection;
    try s.screen(shot, "fence");
    try press(s, .close);
    try press(s, .ruler);
    for ([_]Cell{ .{ 52, 32 }, .{ 58, 38 } }) |p| {
        try aim(s, p);
        _ = try s.click(sdl.SDL_BUTTON_RIGHT);
    }
    try s.draw(true);
    try s.screen(shot, "measure");
    try press(s, .ruler);
    const before = try w.digest(init.gpa);
    if (!eq(u8, &untouched, &before)) return error.InspectionChangedPark;
    try press(s, .menu);
    try press(s, .{ .file = .save });
    try press(s, .{ .menu_action = .confirm_quit });
    try s.pressButton(.to_title);
    try @import("../ui/management/filing.zig").save(s, .exit, null, "");
    try s.leave();
    try s.lobby.draw(s, 0);
    try s.pressButton(.{ .title = .resume_park });
    try s.enter(init, opts);
    try s.draw(true);
    if (!eq(u8, &before, &try s.world.digest(init.gpa))) return error.ResumeMismatch;
    try s.screen(shot, "resumed");
    print("PASS player-built park, tick {d}, {d} guests, cash {d}, dig dispatched, identical Continue\n", .{ s.world.time.tick, s.world.visits.count(), s.world.economy.?.cash });
    try secondSpecies(s, shot);
    if (opts.save) |path| try s.world.saveTo(init.gpa, init.io, path);
    try management(s, shot);
    try garage(s, shot);
    try choose(s, palette.findTool(.raise));
    if (s.editor.settings.rectangular) {
        _ = try s.activate(.brush_shape);
        try s.draw(true);
    }
    try aim(s, .{ 81, 48 });
    s.down = sdl.SDL_BUTTON_RIGHT;
    s.beginStroke();
    defer {
        s.down = 0;
        s.anchor = null;
    }
    try s.draw(true);
    try s.screen(shot, "round");
    const cash = s.world.economy.?.cash;
    const step = s.world.catalog.?.data().settings.cost_terrain;
    s.holdBrush(0.01);
    s.holdBrush(0.04);
    if (cash - s.world.economy.?.cash != step) return error.TerrainRate;
    s.holdBrush(0.041);
    if (cash - s.world.economy.?.cash != 2 * step) return error.TerrainRepeat;
}

// Only available species appear in the hatchery. Research the next one
// from its Paleontology card and track the dig teams at Dig sites. This starts
// with the first visitor's save, after returning to the title and continuing.
fn secondSpecies(s: anytype, shot: anytype) !void {
    const w = s.world;
    const data = w.catalog.?.data();
    const r = &w.research.?.r;
    const id = dev.nameOf(data.species, "deinonychus").?;
    const embryo = dev.nameOf(data.paleo, "embryo_deinonychus").?;
    const site = dev.nameOf(data.dig_sites, "ashfall").?;
    const day = @import("../game/economy/economy.zig").dayTicks(data);
    const send = Action{ .dev = .{ .order = .{ .kind = .expedition, .index = site } } };
    try press(s, .dinosaurs);
    if (visible(s, .{ .dev = .{ .incubate = id } })) return error.LockIgnored;
    try s.screen(shot, "locked");
    try press(s, .paleo);
    try press(s, .{ .dev = .{ .tab = .species } });
    try press(s, .{ .dev = .{ .select = id } });
    try s.screen(shot, "finds");
    for (0..6) |_| {
        if (r.species[id].genome >= data.settings.hatch_genome) break;
        // The species card tracks active decoding. While it is busy, the
        // Dig sites tab can dispatch the next expedition.
        if (!visible(s, send)) try press(s, .{ .dev = .{ .tab = .sites } });
        try press(s, send);
        try press(s, .{ .dev = .{ .tab = .sites } });
        if (visible(s, send)) return error.ExcessDigTeam;
        try press(s, .close);
        try tick(s, @intCast(day * 3 / 5));
        try press(s, .paleo);
        try press(s, .{ .dev = .{ .tab = .species } });
        try press(s, .{ .dev = .{ .select = id } });
    }
    if (r.species[id].genome < data.settings.hatch_genome) return error.MissingGenome;
    try s.screen(shot, "decoded");
    if (r.study != null) try tick(s, @intCast(day / 2));
    try press(s, .{ .dev = .{ .order = .{ .kind = .study, .index = embryo } } });
    try s.screen(shot, "studying");
    try press(s, .close);
    try place(s, "carnivore_feeder", 74, 36, 0);
    try press(s, .{ .category = .inspect });
    try tick(s, @intCast(day));
    if (!r.studied[embryo]) return error.MissingStudy;
    try press(s, .paleo);
    try press(s, .{ .dev = .{ .tab = .species } });
    try press(s, .{ .dev = .{ .select = id } });
    try press(s, .{ .dev = .{ .incubate = id } });
    try tick(s, @intCast(@import("../game/buildings/building_records.zig").incubation(data) + 1));
    try s.screen(shot, "ready");
    try press(s, .{ .dev = .{ .place = id } });
    try stroke(s, .{ 68, 32 }, null);
    if (w.population.?.registry.count(.dinosaur) != 2 or w.buildings.waiting[id] != 0) return error.NoRaptor;
    try s.draw(true);
    try s.screen(shot, "raptor");
    try press(s, .{ .category = .inspect });
    print("PASS genome {d:.2}%, paid embryology, two species at tick {d}, cash {d}\n", .{ 100 * r.species[id].genome, w.time.tick, w.economy.?.cash });
}

// Exercise the management controls after writing the unmodified second
// exhibit sample. Every amount below comes from an actual park transaction.
fn management(s: anytype, shot: anytype) !void {
    const w = s.world;
    const book = &w.economy.?;
    const before = book.cash;
    try press(s, .{ .key = 'f' });
    try press(s, .{ .account = .ledger });
    try press(s, .{ .key = 'l' });
    const loan = @import("../ui/management/finance.zig").installment;
    if (book.cash - before != loan or book.debt != loan) return error.WrongBorrow;
    try s.screen(shot, "bank");
    try press(s, .{ .key = 'p' });
    if (book.cash != before or book.debt != 0) return error.WrongRepayment;
    try press(s, .close);
    try press(s, .marketing);
    try press(s, .{ .counsel = .{ .campaign = .{ .audience = .families, .days = 3 } } });
    if (!w.visits.market.running(.families, w.time.tick) or book.cash >= before) return error.NoCampaign;
    try s.screen(shot, "campaign");
    try press(s, .close);
    try press(s, .report);
    try press(s, .gate);
    if (w.buildings.open) return error.CloseFailed;
    try s.screen(shot, "closed");
    try press(s, .gate);
    if (!w.buildings.open) return error.OpenFailed;
    try press(s, .close);

    const settings = w.catalog.?.data().settings;
    try choose(s, palette.findTool(.tree));
    for (0..3) |_| _ = try s.activate(.{ .brush_size = 1 });
    try s.draw(true);
    const cash = book.cash;
    try aim(s, .{ 54, 36 });
    try s.draw(true);
    try s.screen(shot, "trees");
    try stroke(s, .{ 54, 36 }, null);
    const planted = cash - book.cash;
    if (planted <= settings.cost_tree or @rem(planted, settings.cost_tree) != 0) return error.TreeCount;
    try choose(s, palette.findTool(.giant_tree));
    const second = book.cash;
    try stroke(s, .{ 71, 36 }, null);
    const giants = second - book.cash;
    if (giants <= 0 or @rem(giants, settings.cost_giant_tree) != 0) return error.GiantCount;
    print("PASS bank, campaign, close and reopen, {d} trees and {d} giants at the quoted prices\n", .{ @divExact(planted, settings.cost_tree), @divExact(giants, settings.cost_giant_tree) });
}

// A workshop can open with the trucks parked outside. The driveway
// message must allow a purchase and keep the real construction quote.
fn garage(s: anytype, shot: anytype) !void {
    try choose(s, palette.findTool(.fence));
    try stroke(s, .{ 45, 13 }, .{ 50, 13 });
    const cell = try hold(s, "maintenance", 45, 10, 0);
    try aim(s, cell);
    try s.draw(true);
    const q = s.ui.quote.last;
    if (q.reason != null or q.warning == null or q.warning.? != error.GarageBlocked or q.cost != 5000) {
        print("Workshop with a fenced driveway quoted {any}\n", .{q});
        return error.GarageQuote;
    }
    try s.screen(shot, "driveway");
    try stroke(s, cell, null);
    if (s.world.buildings.at(s.world.catalog.?.data(), 45, 10) == null) return error.MissedSite;
    print("PASS fenced driveway warns and charges the quoted ${d} workshop price\n", .{q.cost});
}
