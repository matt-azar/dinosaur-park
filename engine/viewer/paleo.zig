//! Species, Studies, Dig sites and Paula's advice share one working window.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation.zig").Simulation;
const research = @import("../research.zig");
const Data = @import("../catalog.zig").Data;
const dev = @import("development.zig");
const hud = @import("hud.zig");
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
    const ui = c.ui;
    try dev.frame(c, "Paleontology", width, 448);
    const tab = ui.dev.tab;
    var x: f32 = 27;
    for ([_]Text{ "Species", "Studies", "Dig sites", "Advice" }, [_]f32{ 70, 68, 76, 66 }, std.enums.values(dev.Tab)) |name, w, t| {
        try c.button(x, 106, w, 29, name, .{ .dev = .{ .tab = t } }, t == tab);
        x += w + 5;
    }
    switch (tab) {
        .species => try species(c, s),
        .studies => try dev.jobs(c, s, .study),
        .sites => try sites(c, s),
        .advice => try paula(c, s),
    }
}

fn paula(c: Canvas, s: *const Sim) !void {
    const old = @import("advice.zig");
    const survey = old.Survey.read(s, s.catalog.?.data());
    var buf: [200]u8 = undefined;
    const tip = try old.paula(s, survey, 0, &buf);
    try c.picture(32, 158, 55, "paula");
    try c.title(105, 163, "Paula", 18, teal);
    try c.paragraph(105, 191, 431, tip.message, 5);
    try c.button(105, 278, 172, 33, tip.label, tip.action, true);
}

fn ring(c: Canvas, x: f32, y: f32, p: f64) !void {
    const steps = 48;
    const angle: f32 = 2 * @as(f32, std.math.pi) / steps;
    const done: f32 = @floatCast(std.math.clamp(p, 0, 1) * steps);
    for (0..steps) |i| {
        const a = f(i) * angle;
        const b = f(i + 1) * angle;
        const ax = @sin(a);
        const az = -@cos(a);
        const bx = @sin(b);
        const bz = -@cos(b);
        try c.quad(.{ x + ax * 22, y + az * 22 }, .{ x + bx * 22, y + bz * 22 }, .{ x + bx * 18, y + bz * 18 }, .{ x + ax * 18, y + az * 18 }, if (f(i) < done) teal else sand);
    }
    try c.rect(x - 0.7, y + 16, 1.4, 8, ink);
    var buf: [24]u8 = undefined;
    try c.centered(x - 22, y - 5, 44, try print(&buf, "{d:.0}%", .{@floor(p * 100)}), 11, ink);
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
    const line = if (r == null) @as(Text, "All species are available in Sandbox.") else if (labs == 0 and fossils > 0) "Build a Fossil Lab to decode your finds." else if (fossils != 0) try print(&buf, "{d} fossils waiting   •   {d} labs   •   Decoding {d:.0}%", .{ fossils, labs, r.?.lab_progress * 100 }) else if (r.?.study) |job| try print(&buf, "Studying {s}   •   {d:.0} s left", .{ data.paleo[job.index].name, @ceil(job.left) }) else "Send a team to a dig site to find more fossils.";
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
        try ring(c, x + 44.5, y + 26, genome);
        try c.centered(x + 1, y + 53, 87, item.name, 12, ink);
        const status = if (counts[i] > 0) try print(&buf, "{d} in park", .{counts[i]}) else if (s.buildings.waiting[i] > 0) "Ready" else if (genome >= data.settings.hatch_genome) blk: {
            if (s.research) |*rs| rs.canHatch(data, i) catch break :blk "Study";
            break :blk "Hatch";
        } else if (findSite(s, item.id)) |site| try print(&buf, "Dig {s}", .{std.mem.sliceTo(data.dig_sites[site].name, ' ')}) else "No site";
        try c.centered(x, y + 70, 89, status, 11, if (counts[i] != 0) teal else ink);
    }
    const genome = if (r) |record| record.species[idx].genome else 1;
    const threshold = if (genome < data.settings.hatch_genome) data.settings.hatch_genome else 1;
    const needed = @ceil(@max(0, threshold - genome) * @as(f64, @floatFromInt(sp.fossils)));
    try c.box(27, 389, 554, 110, 6, dev.tan);
    try c.text(35, 401, try print(&buf, "{s}, {s}", .{ sp.name, @tagName(sp.diet) }), 14, teal);
    var blocked: ?Text = null;
    if (genome < data.settings.hatch_genome) {
        if (findSite(s, sp.id)) |i| {
            const site = data.dig_sites[i];
            if (!r.?.siteOpen(data, site.id)) {
                try c.button(428, 393, 144, 28, "Survey site", .{ .dev = .{ .study = studyFor(data, site.id, .site) orelse 0 } }, true);
            } else if (try dev.order(c, s, .expedition, i, site.id, "Dig", site.cost, 435, 393, 137)) |err| blocked = dev.reason(err);
        }
    } else {
        const study = studyFor(data, sp.id, .species);
        if (r != null and study != null and !r.?.studied[study.?]) {
            try c.button(405, 393, 167, 28, "Study embryology", .{ .dev = .{ .study = study.? } }, true);
        } else try c.button(434, 393, 138, 28, "Hatchery", .{ .dev = .{ .hatchery = idx } }, true);
    }
    try dev.stat(c, 29, 426, 135, "GENOME", try print(&buf, "{d:.1}%", .{genome * 100}));
    try dev.stat(c, 167, 426, 135, "FOSSILS TO GO", try print(&buf, "{d:.0}", .{needed}));
    try dev.stat(c, 305, 426, 135, "IN THE LAB", try print(&buf, "{d}", .{if (r) |record| record.species[idx].fossils else @as(u32, 0)}));
    try dev.stat(c, 443, 426, 135, "IN THE PARK", try print(&buf, "{d}", .{counts[idx]}));
    var w = std.Io.Writer.fixed(&buf);
    for (data.dig_sites) |site| {
        const p = chance(site, sp.id);
        if (p == 0) continue;
        w.print("{s}{s} {d:.0}%", .{ if (w.end == 0) @as(Text, "Found at ") else ", ", std.mem.sliceTo(site.name, ' '), 100 * p }) catch break;
    }
    try c.text(35, 476, blocked orelse w.buffered(), 13, if (blocked == null) ink else red);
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
