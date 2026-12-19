//! Species, Studies, Dig sites and Paula's advice share one working window.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const research = @import("../../game/research/research.zig");
const Data = @import("../../integration/catalog.zig").Data;
const dev = @import("development.zig");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const f = dev.f;
const print = std.fmt.bufPrint;
const Text = []const u8;
const teal = dev.teal;
const ink = dev.ink;
const sand = dev.sand;
const red = dev.red;
const width = 576;
const colors = [_]u32{ 0x9c452e, 0xb99a3a, 0x386e67, 0x8b774c, 0x70638e, 0xa2653e };
const eq = std.mem.eql;

pub fn draw(c: Canvas, s: *const Sim) !void {
    if (c.window == null) return window(c, s);
    const ui = c.ui;
    try dev.frame(c, "Paleontology", width, 448);
    const tab = ui.dev.tab;
    try tabs(c, "Advice");
    switch (tab) {
        .species => try species(c, s),
        .studies => try dev.jobs(c, s, .study),
        .sites => try sites(c, s),
        .advice => try paula(c, s),
    }
}

fn paula(c: Canvas, s: *const Sim) !void {
    try @import("counsel.zig").paula(c, s, 27, 143, 554, 354);
}

fn ring(c: Canvas, x: f32, y: f32, p: f64, threshold: f64, color: u32) !void {
    const arc = comptime @import("../../presentation/rendering/directions.zig").circle(48, .fixed_step);
    const steps = arc.len - 1;
    const done: f32 = @floatCast(std.math.clamp(p, 0, 1) * steps);
    for (0..steps) |i| {
        const ax = arc[i].sin;
        const az = -arc[i].cos;
        const bx = arc[i + 1].sin;
        const bz = -arc[i + 1].cos;
        try c.quad(.{ x + ax * 22, y + az * 22 }, .{ x + bx * 22, y + bz * 22 }, .{ x + bx * 18, y + bz * 18 }, .{ x + ax * 18, y + az * 18 }, if (f(i) < done) color else if (c.window == null) 0xd3c5a3 else sand);
    }
    // The saved catalog owns the egg threshold, including custom parks.
    if (threshold > 0 and threshold < 1) {
        const angle: f32 = @floatCast(2 * std.math.pi * threshold);
        const dx = @sin(angle);
        const dy = -@cos(angle);
        try c.quad(.{ x + dx * 16 - dy, y + dy * 16 + dx }, .{ x + dx * 24 - dy, y + dy * 24 + dx }, .{ x + dx * 24 + dy, y + dy * 24 - dx }, .{ x + dx * 16 + dy, y + dy * 16 - dx }, ink);
    }
    var buf: [24]u8 = undefined;
    try c.centered(x - 22, y - @as(f32, if (c.window == null) 4 else 5), 44, try print(&buf, "{d:.0}%", .{@floor(p * 100)}), if (c.window == null) 8 else 11, ink);
}

fn fossilsToHatch(data: *const Data, i: usize, genome: f64) u32 {
    // Research.fossils_to_hatch deducts a rounding allowance before ceiling.
    const remaining = (data.settings.hatch_genome - genome) * @as(f64, @floatFromInt(data.species[i].fossils));
    return @intFromFloat(@max(0, @ceil(remaining - 0.001)));
}

fn incubating(s: *const Sim) [256]bool {
    const data = s.catalog.?.data();
    var eggs: [256]bool = @splat(false);
    for (s.buildings.rows.items) |*b| if (b.definition(data).kind == .hatchery) {
        for (b.eggs) |maybe| if (maybe) |egg| {
            eggs[egg.species] = true;
        };
    };
    return eggs;
}

fn chance(site: anytype, id: Text) f64 {
    var sum: u32 = 0;
    var match: u32 = 0;
    for (site.species) |item| {
        sum += item.weight;
        if (eq(u8, item.id, id)) match += item.weight;
    }
    return @as(f64, @floatFromInt(match)) / @as(f64, @floatFromInt(sum));
}

fn findSite(s: *const Sim, id: Text) ?usize {
    var best: f64 = 0;
    var selected: ?usize = null;
    const data = s.catalog.?.data();
    for (data.dig_sites, 0..) |site, i| {
        var score = chance(site, id);
        if (score == 0) continue;
        if (s.research == null or s.research.?.r.siteOpen(data, site.id)) score += 1;
        if (score > best) {
            selected = i;
            best = score;
        }
    }
    return selected;
}

fn waiting(s: *const Sim) u64 {
    var total: u64 = 0;
    if (s.research) |*state| for (state.r.species) |sp| {
        total += sp.fossils;
    };
    return total;
}

fn studyFor(data: *const Data, id: Text, comptime kind: enum { site, species }) ?u8 {
    for (data.paleo, 0..) |p, i| {
        const key = if (kind == .site) p.site else p.species;
        if (eq(u8, key orelse continue, id)) return @intCast(i);
    }
    return null;
}

fn species(c: Canvas, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const state = &c.ui.dev;
    const r = if (s.research) |*rs| &rs.r else null;
    var buf: [192]u8 = undefined;
    const eggs = incubating(s);
    var counts: [256]u16 = @splat(0);
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |active, i| {
        if (active != 0 and !herd.kernel.dinoRow(i).has(park.spatial.DEAD)) counts[herd.plans[i].wild.species] += 1;
    }
    if (state.species >= data.species.len) state.species = 0;
    const idx = state.species;
    const sp = data.species[idx];
    try c.picture(27, 140, 40, "paula");
    const labs = research.labs(s);
    const fossils = waiting(s);
    const line = if (r == null) @as(Text, "All species are available in Sandbox.") else if (labs == 0 and fossils > 0) "Build a Fossil Lab to decode your finds." else if (fossils != 0) try print(&buf, "{d} fossil{s} waiting   •   {d} lab{s}   •   Decoding {d:.0}%", .{ fossils, if (fossils == 1) @as(Text, "") else "s", labs, if (labs == 1) @as(Text, "") else "s", r.?.lab_progress * 100 }) else if (r.?.study) |job| try print(&buf, "Studying {s}   •   {d:.0} s left", .{ data.paleo[job.index].name, @ceil(job.left) }) else "Send a team to a dig site to find more fossils.";
    try c.text(76, 152, line, 13, ink);
    if (labs == 0 and r != null) try dev.tipFor(c, data, "fossil_lab", 456, 143, 124, "Build Fossil Lab");
    try c.text(28, 188, "SPECIES IN RESEARCH ORDER", 11, teal);
    const start = try dev.scroll(c, data.species.len, 12, 178, width);
    for (data.species[start..@min(start + 12, data.species.len)], start..) |item, i| {
        const x = 27 + 93 * f((i - start) % 6);
        const y = 204 + 91 * f((i - start) / 6);
        const hot = c.area(x, y, 89, 87, .{ .dev = .{ .select = @intCast(i) } });
        try c.box(x, y, 89, 87, 7, if (idx == i) teal else if (hot) dev.jade else dev.tan);
        try c.box(x + 1, y + 1, 87, 85, 6, if (idx == i or hot) dev.paper else dev.tan);
        const genome = if (r) |record| record.species[i].genome else 1;
        const step = try Step.get(s, @intCast(i), counts[i], eggs[i], &buf);
        try ring(c, x + 44.5, y + 26, genome, data.settings.hatch_genome, if (step.color == good) good else if (item.diet == .carnivore) 0xa8432f else teal);
        try c.centered(x + 1, y + 53, 87, item.name, 12, ink);
        try c.centered(x, y + 70, 89, step.status, 11, step.color);
    }
    const genome = if (r) |record| record.species[idx].genome else 1;
    const needed = fossilsToHatch(data, idx, genome);
    try c.box(27, 389, 554, 110, 6, dev.tan);
    try c.text(35, 401, try print(&buf, "{s}, {s}", .{ sp.name, @tagName(sp.diet) }), 14, teal);
    var blocked: ?Text = null;
    const step = try Step.get(s, idx, counts[idx], eggs[idx], &buf);
    switch (step.action) {
        .release => try step.button(c, s, idx, 572, 393),
        .hatch => try c.button(434, 393, 138, 28, "Hatchery", .{ .dev = .{ .hatchery = idx } }, true),
        .survey, .study => try c.button(405, 393, 167, 28, if (step.action == .study) "Study embryology" else "Survey site", .{ .dev = .{ .study = step.index } }, true),
        .dig => {
            const site = data.dig_sites[step.index];
            if (try dev.order(c, s, .expedition, step.index, site.id, "Dig", site.cost, 435, 393, 137)) |err| blocked = dev.reason(err);
        },
        .none => {},
    }
    try dev.stat(c, 29, 426, 135, "GENOME", try print(&buf, "{d:.0}%", .{@floor(genome * 100)}));
    try dev.stat(c, 167, 426, 135, "FOSSILS TO GO", if (needed > 0) try print(&buf, "{d}", .{needed}) else "none");
    try dev.stat(c, 305, 426, 135, "IN THE LAB", try print(&buf, "{d}", .{if (r) |record| record.species[idx].fossils else @as(u32, 0)}));
    try dev.stat(c, 443, 426, 135, "IN THE PARK", try print(&buf, "{d}", .{counts[idx]}));
    var w = std.Io.Writer.fixed(&buf);
    for (data.dig_sites) |site| {
        const p = chance(site, sp.id);
        if (p == 0) continue;
        w.print("{s}{s} {d:.0}%", .{ if (w.end == 0) @as(Text, "Found at ") else ", ", std.mem.sliceTo(site.name, ' '), 100 * p }) catch break;
    }
    try dev.line(c, 35, 476, 536, blocked orelse w.buffered(), 13, if (blocked == null) ink else red);
}

fn sites(c: Canvas, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const r = if (s.research) |*rs| &rs.r else {
        try c.text(27, 155, "Every genome is complete in Sandbox.", 14, teal);
        return;
    };
    var buf: [128]u8 = undefined;
    var away: usize = 0;
    for (r.digs) |d| away += @intFromBool(d != null);
    try dev.stat(c, 27, 143, 135, "TEAMS OUT", try print(&buf, "{d} of {d}", .{ away, r.teams(data) }));
    try dev.stat(c, 165, 143, 135, "FOSSILS WAITING", try print(&buf, "{d}", .{waiting(s)}));
    try dev.stat(c, 303, 143, 135, "FOSSIL LABS", try print(&buf, "{d}", .{research.labs(s)}));
    try dev.stat(c, 441, 143, 138, "DIGS DONE", try print(&buf, "{d}", .{r.completed}));
    const start = try dev.scroll(c, data.dig_sites.len, 4, 476, width);
    for (data.dig_sites[start..@min(start + 4, data.dig_sites.len)], start..) |site, i| {
        const y = 188 + 71 * f(i - start);
        try c.box(27, y, 554, 68, 5, if (i % 2 == 0) dev.tan else dev.paper);
        try c.centered(29, y + 11, 228, site.name, 14, teal);
        var count: usize = 0;
        var left: f64 = 1e9;
        for (r.digs) |maybe| if (maybe) |d| {
            if (d.index == i) {
                count += 1;
                left = @min(left, d.left);
            }
        };
        try c.centered(258, y + 12, 174, if (count == 0) try print(&buf, "{d}–{d} finds   •   {d:.0} h", .{ site.finds[0], site.finds[1], site.days * 16 }) else try print(&buf, "{d} away   •   {d:.0} s left", .{ count, @ceil(left) }), 12, ink);
        var why: ?anyerror = null;
        if (!r.siteOpen(data, site.id)) {
            try c.button(435, y + 4, 134, 28, "Survey required", .{ .dev = .{ .study = studyFor(data, site.id, .site) orelse 0 } }, false);
        } else why = try dev.order(c, s, .expedition, i, site.id, "Send", site.cost, 435, y + 4, 134);
        var x: f32 = 35;
        for (site.species, 0..) |item, j| {
            const part: f32 = @floatCast(chance(site, item.id) * 534);
            try c.rect(x, y + 35, part, 7, colors[j % colors.len]);
            x += part;
        }
        if (why) |err| {
            try c.text(35, y + 47, dev.reason(err), 12, red);
        } else {
            const col = 534 / f(site.species.len);
            for (site.species, 0..) |item, j| {
                const idx = dev.nameOf(data.species, item.id) orelse continue;
                const xx = 35 + f(j) * col;
                _ = c.area(xx, y + 43, col, 22, .{ .dev = .{ .select = idx } });
                try c.rect(xx, y + 50, 8, 8, colors[j % colors.len]);
                try c.centered(xx + 9, y + 47, col - 10, data.species[idx].name, 11, ink);
            }
        }
    }
}

const advice = @import("../../game/advisers/advisers.zig");
const good = 0x205644;
const dim = 0x554b3f;
const warn = 0x6b5139;
const kit = @import("kit.zig");

fn window(c: Canvas, s: *const Sim) !void {
    const tips = advice.list(s, .paula);
    const tab = c.ui.dev.tab;
    switch (tab) {
        .species => try strip(c, s, &tips),
        .studies => try studies(c, s),
        .sites => try digs(c, s),
        .advice => {
            const h = @min(@max(110, c.height - 130), 490, 166 + f(tips.len) * 116);
            try dev.frame(c, "Paleontology", width, h);
            try @import("counsel.zig").paula(c, s, 24, 140, 560, h - 84);
            if (c.ui.scroll == 0 and c.ui.max_scroll == 0) try dev.info(c, 466, 157, "Paula reviews fossils, field work and the hatchery. Ask Dave in the Manager window to hear her advice.");
        },
    }
    var buf: [24]u8 = undefined;
    const title: Text = if (tips.len == 0) "Advice" else try print(&buf, "Advice ({d})", .{tips.len});
    try tabs(c, title);
}

fn tabs(c: Canvas, title: Text) !void {
    var x: f32 = 24;
    for ([_]Text{ "Species", "Studies", "Dig sites", title }, std.enums.values(dev.Tab)) |name, tab| {
        const bw = Canvas.labelWidth(name, kit.body) + 18;
        try c.button(x, 106, bw, 30, name, .{ .dev = .{ .tab = tab } }, c.ui.dev.tab == tab);
        x += bw + 4;
    }
}

fn headline(c: Canvas, y: f32, w: f32, tips: *const advice.List) !void {
    try c.picture(24, y, 40, "paula");
    if (tips.len == 0) return c.text(72, y + 25 - kit.body, "Paula has nothing to suggest at the moment.", kit.body, dim);
    const first = &tips.cards[0];
    var right = 24 + w;
    var buf: [64]u8 = undefined;
    if (tips.len > 1) {
        const more = try print(&buf, "+{d} more", .{tips.len - 1});
        const mw = Canvas.labelWidth(more, kit.body) + 18;
        right -= mw;
        try c.button(right, y + 5, mw, 30, more, .{ .dev = .{ .tab = .advice } }, false);
        right -= 6;
    }
    if (first.action != .none) {
        const label = first.action.label();
        const bw = @max(68, Canvas.labelWidth(label, kit.body) + 18);
        right -= bw;
        try c.button(right, y + 5, bw, 30, label, .{ .counsel = .{ .accept = @import("counsel.zig").Offer.from(first) } }, false);
        right -= 6;
    }
    const hot = c.area(72, y, right - 72, 40, .{ .dev = .{ .tab = .advice } });
    var words = first.line.text();
    const top = dev.wrap(c, &words, right - 72, kit.body);
    const color: u32 = if (first.priority >= 2) warn else if (hot) good else teal;
    try dev.line(c, 72, y + @as(f32, if (words.len == 0) 25 else 15) - kit.body, right - 72, top, kit.body, color);
    if (words.len != 0) try dev.line(c, 72, y + 36 - kit.body, right - 72, dev.wrap(c, &words, right - 72, kit.body), kit.body, color);
}

const Step = struct {
    status: Text,
    color: u32 = ink,
    action: enum { none, release, hatch, study, survey, dig } = .none,
    index: u8 = 0,

    fn get(s: *const Sim, id: u8, count: usize, eggs: bool, buf: []u8) !Step {
        const data = s.catalog.?.data();
        const sp = data.species[id];
        const r = if (s.research) |*rs| &rs.r else null;
        if (r == null or r.?.species[id].genome >= data.settings.hatch_genome) {
            if (studyFor(data, sp.id, .species)) |i| {
                if (r != null and !r.?.studied[i]) {
                    if (r.?.study != null and r.?.study.?.index == i) return .{ .status = "Studying", .color = teal };
                    return .{ .status = "Study", .color = warn, .action = .study, .index = i };
                }
            }
            if (s.buildings.waiting[id] > 0) return .{ .status = "Release", .color = good, .action = .release };
            return .{ .status = if (eggs) "Incubating" else if (count > 0) try print(buf, "{d} in park", .{count}) else "Hatch", .color = good, .action = .hatch };
        }
        if (r.?.species[id].fossils > 0) {
            if (research.labs(s) == 0) return .{ .status = "Needs a lab", .color = warn };
            return .{ .status = "In the lab", .color = teal };
        }
        for (r.?.digs) |maybe| if (maybe) |job| {
            if (chance(data.dig_sites[job.index], sp.id) > 0) return .{ .status = "Digging", .color = teal };
        };
        if (findSite(s, sp.id)) |i| {
            const site = data.dig_sites[i];
            if (r.?.siteOpen(data, site.id)) return .{ .status = try print(buf, "Dig: {s}", .{std.mem.sliceTo(site.name, ' ')}), .action = .dig, .index = @intCast(i) };
            if (studyFor(data, site.id, .site)) |study| return .{ .status = "Survey", .action = .survey, .color = dim, .index = study };
        }
        return .{ .status = "-", .color = dim };
    }

    fn button(self: Step, c: Canvas, s: *const Sim, id: u8, right: f32, y: f32) !void {
        const data = s.catalog.?.data();
        var buf: [96]u8 = undefined;
        var money: [28]u8 = undefined;
        const i = self.index;
        switch (self.action) {
            .none => {},
            .release => {
                const lbl = try print(&buf, "Release ({d})", .{s.buildings.waiting[id]});
                const w = Canvas.labelWidth(lbl, kit.body) + 18;
                try c.button(right - w, y, w, 30, lbl, .{ .dev = .{ .place = id } }, false);
            },
            .hatch => {
                const sp = data.species[id];
                const lbl = try print(&buf, "Hatch  {s}", .{hud.dollars(&money, sp.cost)});
                const w = Canvas.labelWidth(lbl, kit.body) + 18;
                try @import("hatchery.zig").hatch(c, s, id, right - w, y, w, false);
            },
            .study, .survey => {
                const p = data.paleo[i];
                const verb: Text = if (self.action == .study) "Study " else "Survey ";
                const w = Canvas.labelWidth(try dev.costLabel(&buf, verb, p.cost), kit.body) + 18;
                _ = try dev.order(c, s, .study, i, p.id, verb, p.cost, right - w, y, w);
            },
            .dig => {
                const site = data.dig_sites[i];
                const w = Canvas.labelWidth(try dev.costLabel(&buf, "Dig ", site.cost), kit.body) + 18;
                _ = try dev.order(c, s, .expedition, i, site.id, "Dig ", site.cost, right - w, y, w);
            },
        }
    }
};

fn strip(c: Canvas, s: *const Sim, tips: *const advice.List) !void {
    const data = s.catalog.?.data();
    const state = &c.ui.dev;
    const r = if (s.research) |*rs| &rs.r else null;
    if (state.species >= data.species.len) state.species = 0;
    var counts: [256]usize = @splat(0);
    const eggs = incubating(s);
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live != 0 and !herd.kernel.dinoRow(i).has(park.spatial.DEAD)) counts[herd.plans[i].wild.species] += 1;
    }
    var away: usize = 0;
    if (r) |rec| for (rec.digs) |job| {
        if (job != null) away += 1;
    };
    const pending = waiting(s);
    const jobs = (away + 1) / 2 + @as(usize, @intFromBool(r != null and r.?.study != null)) + @as(usize, @intFromBool(pending > 0));
    const tileRows = (data.species.len + 5) / 6;
    const total = 48 + 26 + 94 * f(tileRows) + 109 + @as(f32, if (jobs == 0) 0 else 28 + 26 * f(jobs));
    var sheet = try dev.Sheet.init(c, "Paleontology", width, 140, total);
    if (sheet.take(44)) |y| try headline(c, y, sheet.w, tips);
    if (sheet.take(30)) |y| _ = try kit.section(c, 24, y, sheet.w, "Species, in research order", false, teal);
    var buf: [160]u8 = undefined;
    const em11 = Canvas.em(11);
    for (0..tileRows) |row| {
        const y = sheet.take(94) orelse continue;
        const first = row * 6;
        for (data.species[first..@min(first + 6, data.species.len)], first..) |item, i| {
            const x = 24 + 91 * f(i % 6);
            const id: u8 = @intCast(i);
            const hot = c.area(x, y, 87, 90, .{ .dev = .{ .select = id } });
            const step = try Step.get(s, id, counts[i], eggs[i], &buf);
            if (state.species == i) {
                try c.shade(x, y, 87, 90, 6, 0xc68a2e, 0.18);
                try c.rule(x, y, 87, 90, 6, teal);
            } else try c.shade(x, y, 87, 90, 6, ink, if (hot) 0.11 else 0.05);
            const genome = if (r) |rec| rec.species[i].genome else 1;
            try ring(c, x + 43, y + 28, genome, data.settings.hatch_genome, if (step.color == good) good else if (item.diet == .carnivore) 0xa8432f else teal);
            try c.centered(x, y + 64 - em11, 87, item.name, em11, ink);
            try c.centered(x, y + 81 - em11, 87, step.status, em11, step.color);
        }
    }
    const id = state.species;
    if (sheet.take(109)) |y| {
        const step = try Step.get(s, id, counts[id], eggs[id], &buf);
        try speciesCard(c, s, id, step, counts[id], sheet.w, y);
    }
    if (jobs == 0) return;
    if (sheet.take(28)) |y| _ = try kit.section(c, 24, y, sheet.w, "Under way", false, teal);
    if (r.?.study) |job| {
        if (sheet.take(26)) |y| {
            const study = data.paleo[job.index];
            try dev.line(c, 24, y + 16 - kit.body, 212, study.name, kit.body, teal);
            try taskBar(c, 244, y + 5, sheet.w - 220, job.left / data.settings.day_length, study.days, research.studyRate(research.labs(s)));
        }
    }
    var j: usize = 0;
    var rowY: ?f32 = null;
    for (r.?.digs) |maybe| {
        const job = maybe orelse continue;
        const site = data.dig_sites[job.index];
        const col = j % 2;
        if (col == 0) rowY = sheet.take(26);
        j += 1;
        const y = rowY orelse continue;
        const x = 24 + f(col) * 274;
        try dev.line(c, x, y + 16 - kit.body, 103, try print(&buf, "Dig at {s}", .{std.mem.sliceTo(site.name, ' ')}), kit.body, teal);
        try taskBar(c, x + 106, y + 5, 157, job.left / data.settings.day_length, site.days, 1);
    }
    if (pending > 0) if (sheet.take(26)) |y| {
        const labs = research.labs(s);
        if (labs == 0) {
            if (dev.nameOf(data.buildings, "fossil_lab")) |b| _ = c.area(24, y, sheet.w, 26, .{ .dev = .{ .show = b } });
        }
        try c.text(24, kit.capTop(y + 2, 13), try print(&buf, "{d} fossil{s} waiting, {d} lab{s} decoding.", .{ pending, if (pending == 1) @as(Text, "") else "s", labs, if (labs == 1) @as(Text, "") else "s" }), kit.small, if (labs == 0) warn else dim);
    };
}

fn speciesCard(c: Canvas, s: *const Sim, id: u8, step: Step, count: usize, w: f32, y: f32) !void {
    const data = s.catalog.?.data();
    const sp = data.species[id];
    const r = if (s.research) |*rs| &rs.r else null;
    const genome = if (r) |rec| rec.species[id].genome else 1;
    const needed = fossilsToHatch(data, id, genome);
    var buf: [512]u8 = undefined;
    try card(c, 24, y, w, 109, if (step.action == .none) null else step.color);
    try c.text(32, y + 25 - Canvas.em(16), try print(&buf, "{s}, {s}", .{ sp.name, @tagName(sp.diet) }), Canvas.em(16), teal);
    try step.button(c, s, id, 24 + w - 8, y + 5);
    const right = if (step.action == .none) 24 + w - 8 else c.ui.hits[c.ui.used - 1].rect.x - c.inset;
    try dev.info(c, right - 21, y + 5, sp.desc);
    const stride = (w - 12) / 4;
    try dev.statColor(c, 32, y + 38, stride - 4, "GENOME", try print(&buf, "{d:.0}%", .{@floor(genome * 100)}), if (genome >= data.settings.hatch_genome) good else ink);
    try dev.stat(c, 32 + stride, y + 38, stride - 4, "FOSSILS TO GO", if (needed > 0) try print(&buf, "{d}", .{needed}) else "none");
    try dev.stat(c, 32 + stride * 2, y + 38, stride - 4, "IN THE LAB", try print(&buf, "{d}", .{if (r) |rec| rec.species[id].fossils else @as(u32, 0)}));
    try dev.stat(c, 32 + stride * 3, y + 38, stride - 4, "IN THE PARK", try print(&buf, "{d}", .{count}));
    var out = std.Io.Writer.fixed(&buf);
    for (data.dig_sites) |site| {
        const p = chance(site, sp.id);
        if (p == 0) continue;
        const locked = r != null and !r.?.siteOpen(data, site.id);
        out.print("{s}{s} {d:.0}%{s}", .{ if (out.end == 0) @as(Text, "Found at ") else ", ", std.mem.sliceTo(site.name, ' '), @round(100 * p), if (locked) @as(Text, " (not surveyed)") else "" }) catch break;
    }
    if (out.end == 0) try out.writeAll("Known from the start");
    out.writeByte('.') catch {};
    if (studyFor(data, sp.id, .species)) |study| {
        if (r != null and !r.?.studied[study]) out.print(" Needs {s} before its first egg.", .{data.paleo[study].name}) catch {};
    }
    try dev.line(c, 32, y + 97 - kit.small, w - 32, out.buffered(), kit.small, dim);
    const message = try print(&buf, "An egg needs {d:.0}% genome. Each fossil adds about {d:.0}%.", .{ 100 * data.settings.hatch_genome, 100 / f(sp.fossils) });
    try dev.info(c, 24 + w - 21, y + 83, message);
}

fn card(c: Canvas, x: f32, y: f32, w: f32, h: f32, accent: ?u32) !void {
    try c.shade(x, y, w, h, 6, ink, 0.05);
    if (accent) |color| try c.box(x, y + 1, 3, h - 2, 1.5, color);
}

fn taskBar(c: Canvas, x: f32, y: f32, w: f32, days: f64, full: f64, rate: f64) !void {
    var buf: [48]u8 = undefined;
    try kit.miniBar(c, x, y + 1, w - 64, 8, @floatCast(1 - days / full), teal);
    try c.centered(x + w - 63, y + 10 - kit.small, 63, if (rate == 0) "waiting" else try dev.duration(&buf, days / rate), kit.small, dim);
}

fn slotLine(c: Canvas, s: *const Sim, y: f32, w: f32) !void {
    try dev.info(c, 24 + w - 13, y, "More Fossil Labs make studies and surveys faster, up to five.");
    const labs = research.labs(s);
    var buf: [104]u8 = undefined;
    if (labs == 0) {
        if (dev.nameOf(s.catalog.?.data().buildings, "fossil_lab")) |id| _ = c.area(24, y, 460, 21, .{ .dev = .{ .show = id } });
        return c.text(24, kit.capTop(y, 13), "Studies and surveys need a Fossil Lab.", kit.small, warn);
    }
    try c.text(24, kit.capTop(y, 13), try print(&buf, "One study or survey at a time. {d} lab{s}: {d:.0}% speed.", .{ labs, if (labs == 1) @as(Text, "") else "s", 100 * research.studyRate(labs) }), kit.small, dim);
}

fn blocker(s: *const Sim, i: usize, buf: []u8) !Text {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    const p = data.paleo[i];
    for (p.needs) |need| {
        const j = dev.nameOf(data.paleo, need) orelse continue;
        if (r.studied[j]) continue;
        var name = data.paleo[j].name;
        if (std.mem.startsWith(u8, name, "Survey ")) name = name["Survey ".len..];
        if (std.mem.endsWith(u8, name, " Embryology")) name = name[0 .. name.len - " Embryology".len];
        return print(buf, "After {s}", .{name});
    }
    if (p.species) |key| {
        const id = dev.nameOf(data.species, key) orelse return "";
        const genome = r.species[id].genome;
        if (genome < data.settings.hatch_genome) return print(buf, "Genome {d:.0}% of {d:.0}%", .{ @floor(100 * genome), 100 * data.settings.hatch_genome });
    }
    return "";
}

fn studying(s: *const Sim, i: usize) bool {
    if (s.research) |*rs| if (rs.r.study) |job| return job.index == i;
    return false;
}

fn studyFoot(c: Canvas, s: *const Sim, i: usize, x: f32, y: f32, w: f32) !void {
    const data = s.catalog.?.data();
    const p = data.paleo[i];
    const r = &s.research.?.r;
    if (studying(s, i)) {
        try c.text(x, y + 16 - kit.small, "Under way", kit.small, teal);
        return taskBar(c, x + 70, y + 10, w - 70, r.study.?.left / data.settings.day_length, p.days, research.studyRate(research.labs(s)));
    }
    var buf: [160]u8 = undefined;
    var time: [32]u8 = undefined;
    const reason = try blocker(s, i, &buf);
    const kind: Text = if (p.site != null) "Survey" else if (p.species != null) "Embryology" else "Field work";
    const col: u32 = if (p.site != null) 0x347568 else if (p.teams != null) 0x705486 else teal;
    const chipW = Canvas.labelWidth(kind, kit.small) + 14;
    try dev.chip(c, x, y + 3, chipW, kind, if (reason.len > 0) dim else col);
    const duration = try dev.duration(&time, p.days / @max(1, research.studyRate(research.labs(s))));
    try c.text(x + chipW + 6, y + 19 - kit.small, duration, kit.small, dim);
    if (reason.len > 0) {
        const used = chipW + Canvas.labelWidth(duration, kit.small) + 14;
        const rw = @min(w - used, Canvas.labelWidth(reason, kit.small));
        if (p.species) |key| {
            if (dev.nameOf(data.species, key)) |id| _ = c.area(x + w - rw, y, rw, 30, .{ .dev = .{ .select = id } });
        }
        return dev.line(c, x + w - rw, y + 19 - kit.small, rw, reason, kit.small, dim);
    }
    const bw = @min(113, Canvas.labelWidth(try dev.costLabel(&buf, "Start ", p.cost), kit.body) + 18);
    _ = try dev.order(c, s, .study, i, p.id, "Start ", p.cost, x + w - bw, y, bw);
}

fn studyCard(c: Canvas, s: *const Sim, i: usize, x: f32, y: f32, w: f32) !void {
    const data = s.catalog.?.data();
    const p = data.paleo[i];
    var buf: [160]u8 = undefined;
    const locked = (try blocker(s, i, &buf)).len != 0;
    const col: u32 = if (studying(s, i)) good else if (locked) dim else if (p.teams != null) 0x705486 else teal;
    try card(c, x, y, w, 84, col);
    try dev.line(c, x + 8, y + 19 - kit.body, w - 16, p.name, kit.body, if (locked) dim else teal);
    if (p.species) |key| {
        if (dev.nameOf(data.species, key)) |id| {
            const hot = c.area(x + 8, y + 3, w - 16, 43, .{ .dev = .{ .select = id } });
            try dev.line(c, x + 8, y + 40 - kit.small, w - 16, try print(&buf, "First {s} egg", .{data.species[id].name}), kit.small, if (hot) teal else if (locked) dim else ink);
        }
    } else if (p.teams) |teams| {
        try c.text(x + 8, y + 40 - kit.small, try print(&buf, "+{d} dig team", .{teams}), kit.small, ink);
    } else try dev.line(c, x + 8, y + 40 - kit.small, w - 16, p.desc, kit.small, dim);
    try studyFoot(c, s, i, x + 8, y + 49, w - 16);
}

fn studies(c: Canvas, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const r = if (s.research) |*rs| &rs.r else null;
    var buf: [256]u8 = undefined;
    var pending: [256]u8 = undefined;
    var count: usize = 0;
    var done: usize = 0;
    var surveying: ?u8 = null;
    for (0..3) |priority| {
        for (data.paleo, 0..) |p, i| {
            if (p.site != null or p.teams != null) {
                if (studying(s, i)) surveying = @intCast(i);
                continue;
            }
            if (r == null or r.?.studied[i]) {
                if (priority == 0) done += 1;
                continue;
            }
            const rank: usize = if (studying(s, i)) 0 else if ((try blocker(s, i, &buf)).len == 0) 1 else 2;
            if (rank == priority) {
                pending[count] = @intCast(i);
                count += 1;
            }
        }
    }
    const rows = (count + 1) / 2;
    var total: f32 = 29 + if (rows == 0) @as(f32, 26) else 90 * f(rows);
    if (done > 0) total += 19;
    if (surveying != null) total += 23;
    var sheet = try dev.Sheet.init(c, "Paleontology", width, 140, total);
    if (sheet.take(29)) |y| try slotLine(c, s, y, sheet.w);
    if (surveying) |i| {
        if (sheet.take(23)) |y| {
            _ = c.area(24, y, sheet.w, 22, .{ .dev = .{ .tab = .sites } });
            try dev.line(c, 24, kit.capTop(y, 13), sheet.w, try print(&buf, "{s} is under way (see Dig sites).", .{data.paleo[i].name}), kit.small, dim);
        }
    }
    if (rows == 0) {
        if (sheet.take(26)) |y| try c.text(24, y + 15 - kit.body, "Every study is done.", kit.body, good);
    }
    const w = (sheet.w - 6) / 2;
    for (0..rows) |j| {
        const y = sheet.take(90) orelse continue;
        try studyCard(c, s, pending[2 * j], 24, y, w);
        if (j * 2 + 1 < count) try studyCard(c, s, pending[2 * j + 1], 30 + w, y, w);
    }
    if (done > 0) if (sheet.take(19)) |y| {
        var names = std.Io.Writer.fixed(&buf);
        for (data.paleo, 0..) |p, i| {
            if (p.site != null or p.teams != null or (r != null and !r.?.studied[i])) continue;
            names.print("{s}{s}", .{ if (names.end == 0) @as(Text, "") else ", ", p.name }) catch break;
        }
        try dev.info(c, 24 + sheet.w - 13, y, names.buffered());
        try c.text(24, y + 13 - kit.small, try print(&buf, "Done: {d} stud{s}", .{ done, if (done == 1) @as(Text, "y") else "ies" }), kit.small, good);
    };
}

const speciesColors = [_]u32{ 0x6d8f45, 0xa8432f, 0xa99a5b, 0x3f7f6d, 0xc68a2e, 0xb67a6e, 0x6b6a42, 0x6a6590, 0x4f6a86, 0xb9a77a, 0x8f6e4e, 0x9e4a37 };

fn digs(c: Canvas, s: *const Sim) !void {
    const data = s.catalog.?.data();
    const r = if (s.research) |*rs| &rs.r else {
        _ = try dev.Sheet.init(c, "Paleontology", width, 140, 27);
        return c.text(24, 156 - kit.body, "Every genome is complete in Sandbox.", kit.body, good);
    };
    var left: [256]?f64 = @splat(null);
    var away: usize = 0;
    for (r.digs) |maybe| if (maybe) |job| {
        away += 1;
        left[job.index] = @min(left[job.index] orelse job.left, job.left);
    };
    var needLab = false;
    var total: f32 = 46;
    for (data.paleo, r.studied) |p, done| {
        if (done) continue;
        if (p.site != null or p.teams != null) needLab = true;
        if (p.teams != null and p.site == null) total += 88;
    }
    if (needLab) total += 24;
    for (data.dig_sites, 0..) |site, i| {
        total += 82;
        if (!r.siteOpen(data, site.id) or left[i] != null) total += 34;
    }
    var sheet = try dev.Sheet.init(c, "Paleontology", width, 140, total);
    var buf: [160]u8 = undefined;
    if (sheet.take(46)) |y| {
        const stride = (sheet.w + 4) / 4;
        try dev.stat(c, 24, y, stride - 4, "TEAMS OUT", try print(&buf, "{d} of {d}", .{ away, r.teams(data) }));
        try dev.stat(c, 24 + stride, y, stride - 4, "FOSSILS WAITING", try print(&buf, "{d}", .{waiting(s)}));
        try dev.stat(c, 24 + 2 * stride, y, stride - 4, "FOSSIL LABS", try print(&buf, "{d}", .{research.labs(s)}));
        try dev.stat(c, 24 + 3 * stride, y, stride - 4, "DIGS DONE", try print(&buf, "{d}", .{r.completed}));
    }
    if (needLab) {
        if (sheet.take(24)) |y| try slotLine(c, s, y, sheet.w);
    }
    for (data.dig_sites, 0..) |site, i| {
        const open = r.siteOpen(data, site.id);
        const survey = studyFor(data, site.id, .site);
        const busy = left[i] != null or (survey != null and studying(s, survey.?));
        const h: f32 = if (!open or left[i] != null) 112 else 78;
        const y = sheet.y;
        sheet.y += h + 4;
        const top = @max(sheet.top, y);
        const bottom = @min(sheet.bottom, y + h);
        if (bottom - top < 14) continue;
        const w = sheet.w - 16;
        try card(c, 24, top, sheet.w, bottom - top, if (busy) good else if (open) teal else null);
        if (y >= top and y + 36 <= bottom) {
            try dev.line(c, 32, y + 25 - kit.body, w - 236, site.name, kit.body, if (open) teal else dim);
            var d: [32]u8 = undefined;
            const meta = try print(&buf, "{d}-{d} fossils, {s}", .{ site.finds[0], site.finds[1], try dev.duration(&d, site.days) });
            const bw = @max(99, Canvas.labelWidth(try dev.costLabel(&d, "Send ", site.cost), kit.body) + 18);
            const x = 32 + w - bw;
            try c.text(x - Canvas.labelWidth(meta, kit.small) - 8, y + 24 - kit.small, meta, kit.small, dim);
            if (left[i] != null) {
                try dev.chip(c, x, y + 8, bw, "Team out", good);
            } else if (open) {
                _ = try dev.order(c, s, .expedition, i, site.id, "Send ", site.cost, x, y + 5, bw);
            } else try dev.chip(c, x, y + 8, bw, if (busy) "Surveying" else "Not surveyed", if (busy) good else dim);
        }
        var bx: f32 = 32;
        var lx: f32 = 32;
        var need: f32 = 0;
        for (site.species) |item| {
            const id = dev.nameOf(data.species, item.id) orelse continue;
            need += Canvas.labelWidth(data.species[id].name, kit.small) + 26;
        }
        const scale = @min(1, w / @max(need, 1));
        for (site.species) |item| {
            const id = dev.nameOf(data.species, item.id) orelse continue;
            const color = speciesColors[id % speciesColors.len];
            const bw = @as(f32, @floatCast(chance(site, item.id))) * w;
            if (y + 38 >= top and y + 48 <= bottom) try c.rect(bx, y + 38, bw, 10, color);
            bx += bw;
            const name = data.species[id].name;
            const lw = (Canvas.labelWidth(name, kit.small) + 26) * scale;
            if (y + 53 >= top and y + 76 <= bottom) {
                const hot = c.area(lx, y + 53, lw, 23, .{ .dev = .{ .select = id } });
                try c.rect(lx, y + 57, 10, 10, color);
                try dev.line(c, lx + 14, y + 66 - kit.small, lw - 16, name, kit.small, if (hot) teal else dim);
            }
            lx += lw;
        }
        if (y + 78 >= top and y + 108 <= bottom) {
            if (left[i]) |seconds| {
                try c.text(32, y + 97 - kit.small, "Back in", kit.small, teal);
                try taskBar(c, 90, y + 88, w - 58, seconds / data.settings.day_length, site.days, 1);
            } else if (!open and survey != null) try studyFoot(c, s, survey.?, 32, y + 78, w);
        }
    }
    for (data.paleo, r.studied, 0..) |p, done, i| {
        if (done or p.teams == null or p.site != null) continue;
        if (sheet.take(88)) |y| try studyCard(c, s, i, 24, y, sheet.w);
    }
}

test "research-story twelve species use the same milestones and release buttons at the desk and outside" {
    const t = std.testing;
    var p = try @import("../../game/research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    var canvas = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 660 };
    var layer = @import("../office/workstation.zig").Layer.begin(canvas);
    var buf: [256]u8 = undefined;
    const needed = [_]u32{ 0, 5, 2, 6, 4, 6, 6, 4, 5, 7, 8, 8 };
    try t.expectEqual(needed.len, data.species.len);
    for (data.dig_sites) |site| {
        var sum: f64 = 0;
        for (data.species) |sp| sum += chance(site, sp.id);
        try t.expectApproxEqAbs(@as(f64, 1), sum, 1e-9);
    }
    try t.expectEqual(0.5, chance(data.dig_sites[0], "deinonychus"));
    try t.expectEqual(2.0 / 7.0, chance(data.dig_sites[1], "stegosaurus"));
    for (data.species, 0..) |sp, i| {
        const id: u8 = @intCast(i);
        const genome = &r.species[i].genome;
        const initial = try Step.get(s, id, 0, false, &buf);
        try t.expectEqualStrings(if (i == 0) "Hatch" else if (i <= 3) "Dig: Ashfall" else "Survey", initial.status);
        try t.expectEqual(needed[i], fossilsToHatch(data, i, genome.*));
        if (i != 0) {
            const study = studyFor(data, sp.id, .species) orelse return error.NoStudy;
            r.species[i].fossils = 1;
            try t.expectEqualStrings("Needs a lab", (try Step.get(s, id, 0, false, &buf)).status);
            r.species[i].fossils = 0;
            genome.* = data.settings.hatch_genome;
            const next = try Step.get(s, id, 0, false, &buf);
            try t.expect(next.action == .study and next.index == study);
            r.studied[study] = true;
        }
        try t.expectEqual(0, fossilsToHatch(data, i, genome.*));
        try t.expectEqualStrings("Hatch", (try Step.get(s, id, 0, false, &buf)).status);
        try t.expectEqualStrings("Incubating", (try Step.get(s, id, 0, true, &buf)).status);
        ui.dev.species = id;
        s.buildings.waiting[i] = 1;
        for ([_]bool{ false, true }) |desk| {
            canvas.window = if (desk) &layer else null;
            ui.at_desk = desk;
            ui.used = 0;
            mesh.clear();
            try draw(canvas, s);
            try t.expect(mesh.vertices.items.len > 48 * 6 * 12);
            var choices: usize = 0;
            var release = false;
            for (ui.hits[0..ui.used]) |hit| if (hit.action == .dev) {
                switch (hit.action.dev) {
                    .select => choices += 1,
                    .place => |n| release = n == id,
                    else => {},
                }
            };
            try t.expectEqual(12, choices);
            try t.expect(release);
        }
        s.buildings.waiting[i] = 0;
    }
}

test "research-story unpaid study cards refuse unavailable orders and explain prerequisites" {
    const t = std.testing;
    var p = try @import("../../game/research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    const data = s.catalog.?.data();
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{ .mouse = .{ 42, 40 } };
    const canvas = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 660 };
    var buf: [128]u8 = undefined;
    const study = data.paleo[0];
    try t.expectEqualStrings("After Kestrel Ridge", try blocker(s, 2, &buf));
    try t.expectEqualStrings("Genome 0% of 50%", try blocker(s, 3, &buf));
    try t.expectEqual(error.FossilLabRequired, (try dev.order(canvas, s, .study, 0, study.id, "Study", study.cost, 26, 26, 120)).?);
    try t.expect(ui.hits[0].action == .block and ui.tip_len > 0);
    try p.place("fossil_lab");
    const cash = s.economy.?.cash;
    try t.expect(try dev.order(canvas, s, .study, 0, study.id, "Study", study.cost, 26, 26, 120) == null);
    try t.expect(ui.hits[1].action.dev.order.kind == .study);
    try t.expectEqual(cash, s.economy.?.cash);
    try s.submit(.{ .study = study.id });
    try t.expect(studying(s, 0));
    try t.expectEqual(cash - study.cost, s.economy.?.cash);
}
