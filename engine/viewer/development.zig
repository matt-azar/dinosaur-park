//! Shared order controls for the science, engineering and hatchery windows.
//! Only a simulation command can accept an order. Row IDs refer to the
//! catalog embedded in the active park, never to translated labels.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation.zig").Simulation;
const research = @import("../research.zig");
const Data = @import("../catalog.zig").Data;
const Handle = @import("../entities.zig").Handle;
const hud = @import("hud.zig");
const Text = []const u8;
const Canvas = hud.Canvas;
const print = std.fmt.bufPrint;
const eq = std.mem.eql;
pub const teal = 0x1e4a48;
pub const jade = 0x347568;
pub const ink = 0x2b231d;
pub const sand = 0xd8c49a;
pub const bone = 0xf3e7cb;
pub const tan = 0xe9dbbd;
pub const red = 0x993f2c;
pub const paper = 0xfff6df;
pub const Tab = enum { species, studies, sites, advice };
pub const Buy = struct { kind: research.Action, index: u8 };
pub const Sale = union(enum) { baby: u8, animal: Handle };
pub const Action = union(enum) {
    tab: Tab,
    select: u8,
    order: Buy,
    study: u8,
    incubate: u8,
    hatchery: u8,
    place: u8,
    sell: Sale,
    cancel,
    spay: Handle,
    show: u8,
};

pub const State = struct {
    tab: Tab = .species,
    species: u8 = 1,
    egg: u8 = 0,
    sale: ?Sale = null,
};

pub fn f(i: anytype) f32 {
    return @floatFromInt(i);
}
pub fn nameOf(rows: anytype, id: Text) ?u8 {
    for (rows, 0..) |row, i| if (eq(u8, row.id, id)) return @intCast(i);
    return null;
}

pub fn reason(err: anyerror) Text {
    return switch (err) {
        error.DuplicateBuilding => "You already have one. Inspect it to move it.",
        error.HeadquartersRequired => "Finish Park HQ before placing the entrance.",
        error.ExhibitDinosaurRequired => "Exhibit a living animal before placing the entrance.",
        error.EntranceLimit => "This park already has two entrances.",
        error.InsufficientFunds => "Not enough cash. Check Finances.",
        error.SurveyRequired => "Complete the site survey in Studies.",
        error.ResearchPrerequisite => "Finish the listed prerequisite first.",
        error.NoDigTeamAvailable => "All dig teams are in the field.",
        error.AlreadyStudied, error.AlreadyDeveloped => "Completed",
        error.ResearchDisabled => "Sandbox has every species and building.",
        error.InsufficientGenome => "Decode fossils to reach the hatch threshold.",
        error.EmbryologyRequired => "Finish embryology in Studies.",
        error.StudyInProgress => "Finish the current study first.",
        error.FossilLabRequired => "Build a Fossil Lab under Operations.",
        error.NoProjectSlot => "All project teams are busy.",
        error.ProjectInProgress => "Under development",
        error.HatchSiteBlocked => "Clear trees or choose open ground inside the fence.",
        error.HatcheryRequired => "Build a Hatchery under Operations.",
        error.HatcheryBusy => "All incubators are busy.",
        error.NoHatchlingReady => "No hatchling is ready to release.",
        error.NoSuchBuilding, error.StaleHandle, error.UnsaleableDinosaur => "This animal is no longer available.",
        error.DevelopmentRequired => "Unlock this in Engineering first.",
        error.ExhibitRequired => "Choose a clear spot inside a closed exhibit.",
        error.RangerRequired, error.RangerStationRequired => "Build and staff a Ranger Station.",
        else => @errorName(err),
    };
}

fn request(s: *const Simulation, buy: Buy) !@import("../command.zig").Action {
    const data = s.catalog.?.data();
    const i = buy.index;
    return switch (buy.kind) {
        .study => if (i < data.paleo.len) .{ .study = data.paleo[i].id } else error.UnknownResearch,
        .expedition => if (i < data.dig_sites.len) .{ .expedition = data.dig_sites[i].id } else error.UnknownResearch,
        .project => if (i < data.tech.len) .{ .project = data.tech[i].id } else error.UnknownResearch,
    };
}

/// Every operation can be refused again here because time keeps moving
/// between a button's paint and its release.
pub fn activate(scene: anytype, action: Action) !void {
    const ui = &scene.ui;
    const s = scene.world;
    if (s.catalog == null) return error.GeneratedParkRequired;
    const data = s.catalog.?.data();
    const state = &ui.dev;
    const pending = state.sale;
    state.sale = null;
    switch (action) {
        .tab => |tab| {
            ui.panel = .paleo;
            state.tab = tab;
            if (tab == .advice and s.advisers.unseen(.paula) > 0) try s.submit(.{ .adviser = .{ .seen = .paula } });
            ui.scroll = 0;
        },
        .select => |i| {
            ui.panel = .paleo;
            state.tab = .species;
            state.species = i;
        },
        .study => |i| {
            ui.panel = .paleo;
            state.tab = .studies;
            ui.scroll = i;
        },
        .order => |buy| {
            try s.submit(try request(s, buy));
            ui.message(switch (buy.kind) {
                .study => "Study started.",
                .expedition => "Dig team dispatched.",
                .project => "Development started.",
            });
        },
        .incubate => |i| {
            if (i >= data.species.len) return error.UnknownSpecies;
            try s.submit(.{ .incubate = .{ .species = data.species[i].id } });
            ui.message("Incubating. Release or sell the hatchling when ready.");
        },
        .hatchery => |i| {
            state.egg = i;
            ui.scroll = 0;
            ui.panel = .dinosaurs;
        },
        .place => |i| {
            if (i >= data.species.len or s.buildings.waiting[i] == 0) return error.NoHatchlingReady;
            _ = try scene.activate(.{ .select = .{ .kind = .egg, .index = i } });
            // A player in a moving vehicle can be refused the map transition.
            const tool = if (scene.tools) |*t| t else return;
            tool.release_only = true;
            ui.message("Choose a clear spot in a fenced exhibit.");
        },
        .sell => |who| {
            if (pending == null or !std.meta.eql(pending.?, who)) {
                state.sale = who;
                return;
            }
            switch (who) {
                .animal => |h| try s.submit(.{ .sell = h }),
                .baby => |i| {
                    if (i >= data.species.len) return error.UnknownSpecies;
                    try s.submit(.{ .sell_hatchling = .{ .species = data.species[i].id } });
                },
            }
            ui.message("Sale recorded in Finances.");
        },
        .cancel => {},
        .spay => |h| {
            try s.submit(.{ .wildlife = .{ .spay = h } });
            ui.message("Ranger care requested.");
        },
        .show => |i| {
            const tools = @import("build_tools.zig").Tools.init(data);
            for (tools.choices[0..tools.count], 0..) |idx, n| {
                if (idx == i) {
                    _ = try scene.activate(.{ .advice_action = n });
                    return;
                }
            }
        },
    }
}

pub fn frame(c: Canvas, name: Text, width: f32, height: f32) !void {
    try c.plate(16, 64, width, height);
    try c.title(27, 77, name, 20, teal);
    try c.button(width - 33, 72, 38, 29, "", .close, false);
    try @import("font.zig").symbol(c.mesh, c.width, c.height, c.inset + width - 23, 77, 18, "ui_close", if (c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1])) bone else teal);
}

pub fn stat(c: Canvas, x: f32, y: f32, w: f32, title: Text, value: Text) !void {
    try c.box(x, y, w, 39, 4, tan);
    try c.text(x + 6, y + 6, title, 10, teal);
    try c.text(x + 6, y + 20, value, 13, ink);
}

pub fn progress(c: Canvas, x: f32, y: f32, w: f32, h: f32, p: f64, col: u32) !void {
    try c.box(x, y, w, h, h / 2, sand);
    const n = @as(f32, @floatCast(std.math.clamp(p, 0, 1))) * w;
    if (n > 0.25) try c.box(x, y, n, h, @min(h, n) / 2, col);
}

pub fn scroll(c: Canvas, total: usize, visible: usize, y: f32, w: f32) !usize {
    const ui = c.ui;
    ui.max_scroll = total -| visible;
    ui.scroll = @min(ui.max_scroll.?, ui.scroll);
    if (total <= visible) return 0;
    var buf: [56]u8 = undefined;
    if (ui.scroll != 0) try c.button(28, y, 99, 26, "Previous", .{ .scroll = -@as(i32, @intCast(visible)) }, false);
    if (ui.scroll + visible < total) try c.button(w - 94, y, 99, 26, "Next", .{ .scroll = @intCast(visible) }, false);
    try c.centered(130, y + 6, w - 225, try print(&buf, "{d}–{d} of {d}", .{ ui.scroll + 1, ui.scroll + visible, total }), 12, teal);
    return ui.scroll;
}

pub fn tipFor(c: Canvas, data: *const Data, id: Text, x: f32, y: f32, w: f32, caption: Text) !void {
    const i = nameOf(data.buildings, id) orelse return;
    try c.button(x, y, w, 28, caption, .{ .dev = .{ .show = i } }, false);
}

pub fn costLabel(buf: []u8, verb: Text, cost: u64) !Text {
    var money: [28]u8 = undefined;
    return print(buf, "{s} {s}", .{ verb, hud.dollars(&money, @intCast(cost), 184) });
}

pub fn order(c: Canvas, s: *const Simulation, kind: research.Action, i: usize, id: Text, verb: Text, amount: u32, x: f32, y: f32, w: f32) !?anyerror {
    var buf: [100]u8 = undefined;
    const label = try costLabel(&buf, verb, amount);
    _ = research.quote(s, kind, id) catch |err| {
        try c.box(x, y, w, 28, 4, sand);
        try c.centered(x, y + 7, w, label, 13, 0x62553a);
        return @as(?anyerror, err);
    };
    try c.button(x, y, w, 28, label, .{ .dev = .{ .order = .{ .kind = kind, .index = @intCast(i) } } }, true);
    return null;
}

pub fn jobs(c: Canvas, s: *const Simulation, comptime kind: research.Action) !void {
    const data = s.catalog.?.data();
    const rows = if (kind == .project) data.tech else data.paleo;
    const top: f32 = if (kind == .project) 108 else 144;
    if (kind == .project) try frame(c, "Engineering", 576, 448);
    const r = if (s.research) |*r| &r.r else {
        try c.text(29, top + 4, if (kind == .project) "All park development is available in Sandbox." else "All studies are complete in Sandbox.", 14, teal);
        return;
    };
    var buf: [256]u8 = undefined;
    const labs = research.labs(s);
    const workshop = research.workshop(s);
    const summary = if (kind == .project) (if (workshop) "Two teams   •   Park HQ and R&D Workshop" else "One team   •   Add an R&D Workshop for a second.") else if (labs == 0) "A Fossil Lab is required for studies." else try print(&buf, "One study at a time   •   {d} {s}   •   {d}% speed", .{ labs, if (labs == 1) @as(Text, "lab") else "labs", 100 + @as(usize, @intFromFloat(@round(100 * @import("../data/rules.zig").study_lab_gain * f(@min(labs, @import("../data/rules.zig").study_labs_max) - 1)))) });
    try c.text(28, top + 5, summary, 13, ink);
    if (kind == .project and !workshop) try tipFor(c, data, "rd_workshop", 439, top - 2, 138, "R&D Workshop");
    if (kind == .study and labs == 0) try tipFor(c, data, "fossil_lab", 439, top - 2, 138, "Build Fossil Lab");
    const count = 4;
    const start = try scroll(c, rows.len, count, 476, 576);
    const gap: f32 = if (kind == .project) 83 else 74;
    const done = if (kind == .project) r.unlocked else r.studied;
    for (rows[start..@min(rows.len, start + count)], start..) |row, i| {
        const y = top + 32 + f(i - start) * gap;
        try c.box(27, y, 554, gap - 4, 5, if (i % 2 == 0) tan else paper);
        try c.rect(27, y + 5, 3, gap - 14, if (done[i]) jade else teal);
        try c.text(37, y + 8, row.name, 14, teal);
        const hours = row.days * 16;
        try c.text(352, y + 10, try print(&buf, "{d:.1} h", .{hours}), 12, ink);
        var pending: ?f64 = null;
        var paused = false;
        if (kind == .project) {
            for (r.projects, 0..) |job, n| if (job != null and job.?.index == i) {
                pending = job.?.left;
                paused = n == 1 and !workshop;
            };
        } else if (r.study) |job| {
            if (job.index == i) {
                pending = job.left;
                paused = labs == 0;
            }
        }
        var why: ?anyerror = null;
        if (done[i]) {
            try c.centered(430, y + 9, 141, "Completed", 13, teal);
        } else if (pending) |remaining| {
            try progress(c, 425, y + 21, 143, 6, 1 - remaining / (data.settings.day_length * row.days), teal);
            try c.centered(425, y + 4, 143, if (paused) "Paused" else try print(&buf, "{d:.0} s remaining", .{@ceil(remaining)}), 11, teal);
        } else why = try order(c, s, kind, i, row.id, if (kind == .project) "Develop" else "Study", row.cost, 425, y + 3, 144);
        var text: Text = row.desc;
        var color: u32 = ink;
        if (why) |err| {
            color = red;
            text = reason(err);
            if (err == error.ResearchPrerequisite) {
                for (row.needs) |need| {
                    const at = nameOf(rows, need) orelse continue;
                    if (!done[at]) {
                        text = try print(&buf, "Complete {s} first.", .{rows[at].name});
                        break;
                    }
                }
            }
            if (kind == .study and err == error.InsufficientGenome) {
                const species = nameOf(data.species, row.species.?) orelse continue;
                text = try print(&buf, "{s} genome {d:.0}%   •   Need {d:.0}% to begin", .{ data.species[species].name, 100 * r.species[species].genome, 100 * data.settings.hatch_genome });
                try c.button(432, y + 35, 135, 26, "Find fossils", .{ .dev = .{ .select = species } }, false);
            }
        }
        if (color == ink) try c.paragraph(37, y + 33, 528, text, 2) else try c.text(37, y + 38, text, 13, color);
    }
}

pub fn goals(c: Canvas, s: *const Simulation) !void {
    const pg = @import("../progress.zig");
    const data = s.catalog.?.data();
    try frame(c, "Objectives", 576, 442);
    if (s.progress.mode != .park) {
        try c.text(28, 117, "Start a regular park to earn objective rewards.", 14, ink);
        return;
    }
    const report = pg.Report.collect(s);
    const start = try scroll(c, data.objectives.len, 7, 469, 576);
    var buf: [120]u8 = undefined;
    var money: [28]u8 = undefined;
    for (data.objectives[start..@min(start + 7, data.objectives.len)], start..) |o, i| {
        const g = std.meta.stringToEnum(pg.Goal, o.id) orelse continue;
        const m = report.measure(s, g);
        const y = 109 + 51 * f(i - start);
        const done = s.progress.done(g);
        try c.box(27, y, 554, 47, 5, if (i % 2 == 0) tan else paper);
        try c.text(36, y + 7, o.text, 13, ink);
        try progress(c, 36, y + 30, 232, 7, if (done) 1 else m.value / m.target, teal);
        try c.text(287, y + 25, if (done) "Completed" else if (m.raters_missing > 0) try print(&buf, "{d} more reviews", .{m.raters_missing}) else if (m.target == 1) "In progress" else try print(&buf, "{d:.1} / {d:.1}", .{ m.value, m.target }), 12, teal);
        try c.centered(469, y + 16, 104, hud.dollars(&money, o.reward, 100), 14, jade);
    }
}
