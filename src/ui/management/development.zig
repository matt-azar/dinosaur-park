//! Shared order controls for the science, engineering and hatchery windows.
//! Only a simulation command can accept an order. Row IDs refer to the
//! catalog embedded in the active park, never to translated labels.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const research = @import("../../game/research/research.zig");
const Data = @import("../../integration/catalog.zig").Data;
const Handle = @import("../../game/simulation/entities.zig").Handle;
const hud = @import("../hud/hud.zig");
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

fn request(s: *const Simulation, buy: Buy) !@import("../../game/simulation/command.zig").Action {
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
            if (!ui.at_desk and (ui.panel != .paleo or state.tab != .species)) ui.scroll = 0;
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
    const panel = clay.Rect{ .x = 16, .y = 64, .w = width, .h = height };
    try c.plate(panel.x, panel.y, panel.w, panel.h);
    const office = c.window != null;
    var head: [2]clay.Rect = undefined;
    clay.row(.{ .x = 26, .y = 72, .w = width - 20, .h = 30 }, 8, &.{ 0, 34 }, &head);
    const size: f32 = if (office) 20 else 16;
    try c.title(head[0].x, head[0].y + (head[0].h - size) / 2, name, size, teal);
    try c.control(head[1], "", .close, false);
    const hot = c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    const mark = clay.anchor(head[1], 18, 18, .center, .center);
    try @import("../font.zig").symbol(c.mesh, c.width, c.height, c.inset + mark.x, mark.y, mark.w, "ui_close", if (hot) bone else teal);
}

pub fn stat(c: Canvas, x: f32, y: f32, w: f32, title: Text, value: Text) !void {
    const box = clay.Rect{ .x = x, .y = y, .w = w, .h = if (c.window == null) 42 else 39 };
    if (c.window == null) try c.shade(x, y, w, box.h, 4, ink, 0.05) else try c.box(x, y, w, box.h, 4, tan);
    var lines: [2]clay.Rect = undefined;
    clay.column(box.inset(6, 5), 3, &.{ 12, 0 }, &lines);
    try line(c, lines[0].x, lines[0].y, lines[0].w, title, 10, teal);
    try line(c, lines[1].x, lines[1].y, lines[1].w, value, 12, ink);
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
    return print(buf, "{s} {s}", .{ verb, hud.dollars(&money, @intCast(cost)) });
}

pub fn order(c: Canvas, s: *const Simulation, kind: research.Action, i: usize, id: Text, verb: Text, amount: u32, x: f32, y: f32, w: f32) !?anyerror {
    var buf: [100]u8 = undefined;
    const label = try costLabel(&buf, verb, amount);
    _ = research.quote(s, kind, id) catch |err| {
        if (c.window == null) {
            try disabled(c, x, y, w, if (err == error.ProjectInProgress) "Under way" else label, reason(err));
            return @as(?anyerror, err);
        }
        try c.box(x, y, w, 28, 4, sand);
        try c.centered(x, y + 7, w, label, 13, 0x62553a);
        return @as(?anyerror, err);
    };
    try c.button(x, y, w, if (c.window == null) 30 else 28, label, .{ .dev = .{ .order = .{ .kind = kind, .index = @intCast(i) } } }, c.window != null);
    return null;
}

pub fn jobs(c: Canvas, s: *const Simulation, comptime kind: research.Action) !void {
    const data = s.catalog.?.data();
    if (kind == .project and c.window == null) return engineering(c, s);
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
    const rate = if (kind == .project) 1 else @max(1, research.studyRate(labs));
    const summary = if (kind == .project) (if (workshop) "Two teams   •   Park HQ and R&D Workshop" else "One team   •   Add an R&D Workshop for a second.") else if (labs == 0) "A Fossil Lab is required for studies." else try print(&buf, "One study at a time   •   {d} {s}   •   {d}% speed", .{ labs, if (labs == 1) @as(Text, "lab") else "labs", @as(usize, @intFromFloat(@round(100 * rate))) });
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
        const hours = row.days * 16 / rate;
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
            try c.centered(425, y + 4, 143, if (paused) "Paused" else try print(&buf, "{d:.0} s remaining", .{@ceil(remaining / rate)}), 11, teal);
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
    const pg = @import("../../game/progression/progress.zig");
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
        try c.centered(469, y + 16, 104, hud.dollars(&money, o.reward), 14, jade);
    }
}

pub const dim = 0x534b40;

/// Natural content height for short reports. The list scrolls below the title
/// and tabs. One thumb serves every section, including variable-height rows.
pub const Sheet = struct {
    y: f32,
    top: f32,
    bottom: f32,
    w: f32,

    pub fn init(c: Canvas, title: Text, width: f32, top: f32, content: f32) !Sheet {
        const visible = @min(content, @max(145, @min(490, c.height - 130) - (top - 64) - 8));
        try frame(c, title, width, top - 64 + visible + 8);
        const page: usize = @intFromFloat(@ceil(visible / 26));
        const extra: usize = @intFromFloat(@ceil((content - visible) / 26));
        var fields: [2]clay.Rect = undefined;
        clay.row(.{ .x = 24, .y = 108, .w = width - 16, .h = top + visible - 108 }, 4, &.{ 0, 12 }, &fields);
        const track = fields[1];
        const offset = try c.scrollbar(track.x, track.y, track.h, page, page + extra);
        return .{ .top = top, .bottom = top + visible, .y = top - @min(content - visible, f(offset) * 26), .w = width - 16 - @as(f32, if (extra == 0) 0 else 12) };
    }

    pub fn take(sheet: *Sheet, h: f32) ?f32 {
        defer sheet.y += h;
        if (sheet.y < sheet.top or sheet.y + h > sheet.bottom + 0.1) return null;
        return sheet.y;
    }
};

pub fn disabled(c: Canvas, x: f32, y: f32, w: f32, label: Text, why: Text) !void {
    const hot = c.area(x, y, w, 30, .block);
    try c.shade(x, y, w, 30, 3, ink, 0.09);
    try c.centered(x, y + 10, w, label, 10, dim);
    if (hot) hint(c, why);
}

pub fn duration(buf: []u8, days: f64) !Text {
    const hours = 16 * days;
    if (hours < 1) return print(buf, "{d:.0} min", .{@max(5, @round(hours * 12) * 5)});
    if (days >= 1) return print(buf, "{d:.1} days", .{days});
    return print(buf, "{d:.0} h", .{@round(hours)});
}

pub fn line(c: Canvas, x: f32, y: f32, w: f32, s: Text, size: f32, rgb: u32) !void {
    const scale = @min(1, w / @max(1, c.bodyWidth(s, size)));
    try c.text(x, y + size * (1 - scale) / 2, s, size * scale, rgb);
}

pub fn wrap(c: Canvas, rest: *Text, w: f32, size: f32) Text {
    var n: usize = 0;
    var it = std.mem.tokenizeScalar(u8, rest.*, ' ');
    while (it.next()) |word| {
        const end = @intFromPtr(word.ptr) - @intFromPtr(rest.ptr) + word.len;
        if (n != 0 and c.bodyWidth(rest.*[0..end], size) > w) break;
        n = end;
    }
    const row = rest.*[0..n];
    rest.* = std.mem.trimStart(u8, rest.*[n..], " ");
    return row;
}

fn projectDescription(buf: []u8, data: *const Data, project: anytype) !Text {
    var out = std.Io.Writer.fixed(buf);
    try out.print("{s}: {s} Unlocks ", .{ project.name, project.desc });
    try unlockNames(&out, data, project.unlocks);
    try out.writeByte('.');
    return out.buffered();
}

pub fn unlockNames(out: *std.Io.Writer, data: *const Data, keys: []const Text) !void {
    for (keys, 0..) |id, i| {
        if (i > 0) try out.writeAll(", ");
        for (data.buildings) |building| {
            if (eq(u8, building.id, id)) {
                try out.writeAll(building.name);
                break;
            }
        } else {
            const label: Text = if (eq(u8, id, "track")) "Tour Track" else if (eq(u8, id, "road")) "Roads" else if (eq(u8, id, "bridge_foot")) "Footbridges" else if (eq(u8, id, "bridge_road")) "Road Bridges" else if (eq(u8, id, "high_fence")) "High-Security Fence" else id;
            try out.writeAll(label);
        }
    }
}

fn engineering(c: Canvas, s: *const Simulation) !void {
    const data = s.catalog.?.data();
    const r = if (s.research) |*state| &state.r else null;
    const two = research.workshop(s);
    var buf: [1024]u8 = undefined;
    var heights: [256]f32 = @splat(0);
    var total: f32 = if (two) 26 else 78;
    var count: usize = 0;
    if (r) |rec| {
        for (rec.projects) |project| {
            if (project != null) total += 26;
        }
        for (data.tech, rec.unlocked, 0..) |project, unlocked, i| {
            if (unlocked) continue;
            count += 1;
            var text = projectDescription(&buf, data, project) catch project.desc;
            var height: f32 = 0;
            while (text.len != 0) {
                _ = wrap(c, &text, 412, 10);
                height += 22;
            }
            heights[i] = @max(30, height) + 4;
            total += heights[i];
        }
    }
    if (count == 0) total += 20;
    var sheet = try Sheet.init(c, "Engineering", 576, 106, total);
    if (sheet.take(26)) |y| try c.text(24, y + 5, if (two) "Park development (two projects at a time)" else "Park development (one project at a time)", 10, teal);
    if (!two) if (sheet.take(52)) |y| {
        if (nameOf(data.buildings, "rd_workshop")) |i| {
            const b = data.buildings[i];
            var money: [28]u8 = undefined;
            var text: Text = try print(&buf, "An {s} (Operations, {s}) adds a second team, so two projects can run at once.", .{ b.name, hud.dollars(&money, b.cost) });
            const hot = c.area(24, y, sheet.w, 50, .{ .dev = .{ .show = i } });
            const first = wrap(c, &text, sheet.w, 10);
            try line(c, 24, y + 5, sheet.w, first, 10, if (hot) teal else dim);
            if (text.len > 0) try line(c, 24, y + 30, sheet.w, text, 10, if (hot) teal else dim);
        }
    };
    if (count == 0) return c.text(24, sheet.y + 5, "Everything has been developed.", 10, teal);
    for (r.?.projects, 0..) |maybe, n| {
        const job = maybe orelse continue;
        const project = data.tech[job.index];
        const y = sheet.take(26) orelse continue;
        const left = job.left / data.settings.day_length;
        try line(c, 24, y + 5, 155, project.name, 10, ink);
        try progress(c, 184, y + 6, 200, 9, 1 - left / project.days, teal);
        try line(c, 392, y + 5, 178, if (n == 1 and !two) "waiting for an R&D Workshop" else try duration(&buf, left), 10, dim);
    }
    for (data.tech, 0..) |project, i| {
        const height = heights[i];
        if (height == 0) continue;
        const y = sheet.take(height) orelse continue;
        const problem = try order(c, s, .project, i, project.id, "Develop ", project.cost, 24, y + (height - 34) / 2, 130);
        var text = projectDescription(&buf, data, project) catch project.desc;
        var offset: f32 = 5;
        while (text.len != 0) : (offset += 22) {
            const row = wrap(c, &text, 412, 10);
            try line(c, 158, y + offset, sheet.w - 134, row, 10, if (problem != null and problem.? == error.ResearchPrerequisite) dim else ink);
        }
    }
}

pub fn chip(c: Canvas, x: f32, y: f32, w: f32, label: Text, col: u32) !void {
    try c.shade(x, y, w, 24, 11, col, 0.24);
    try c.shade(x + 1, y + 1, w - 2, 22, 10, bone, 0.73);
    try line(c, x + 7, y + 7, w - 14, label, 9, col);
}

pub fn hint(c: Canvas, message: Text) void {
    if (message.len == 0) return;
    if (c.window != null) {
        if (c.ui.remaining > 0.16) return;
        var len = @min(message.len, c.ui.notice.len);
        while (len > 0 and len < message.len and message[len] & 0xc0 == 0x80) len -= 1;
        c.ui.message(message[0..len]);
        c.ui.remaining = 0.15;
        return;
    }
    // Report hover text belongs to this frame, never the ten-second
    // message history. Copy it before the control reuses its buffer.
    var n = @min(message.len, c.ui.tip.len);
    while (n > 0 and n < message.len and message[n] & 0xc0 == 0x80) n -= 1;
    @memcpy(c.ui.tip[0..n], message[0..n]);
    c.ui.tip_len = n;
}

pub fn tooltip(c: Canvas) !void {
    var rest: Text = c.ui.tip[0..c.ui.tip_len];
    if (rest.len == 0) return;
    const w = @min(340, c.bodyWidth(rest, 10) + 22);
    var copy = rest;
    var height: f32 = 16;
    while (copy.len != 0) {
        _ = wrap(c, &copy, w - 20, 10);
        height += 18;
    }
    const m = c.ui.mouse;
    const left = std.math.clamp(m[0] + 12, 8, c.width - 8 - w);
    const top = if (m[1] + 24 + height < c.height - 8) m[1] + 24 else @max(8, m[1] - 10 - height);
    try c.shade(left + 2, top + 3, w, height, 5, ink, 0.18);
    try c.box(left, top, w, height, 5, teal);
    var y = top + 9;
    while (rest.len > 0) : (y += 18)
        try line(c, left + 10, y, w - 20, wrap(c, &rest, w - 20, 10), 10, bone);
}

pub fn info(c: Canvas, x: f32, y: f32, message: Text) !void {
    const hot = c.area(x - 2, y - 2, 15, 15, .block);
    try c.box(x, y, 11, 11, 5.5, if (hot) teal else dim);
    try c.centered(x, y + 2, 11, "i", 7, bone);
    if (hot) hint(c, message);
}

/// Measure and draw with the same face and available width.
pub fn bodyText(b: anytype, text: Text, size: f32, leading: f32, color: u32) !void {
    const c = b.c.?;
    var rest = text;
    while (rest.len > 0) {
        const part = wrap(c, &rest, b.w, size);
        if (b.visible(b.y, leading)) try line(c, b.x, b.y + (leading - size) / 2 - 2, b.w, part, size, color);
        b.y += leading;
    }
}
