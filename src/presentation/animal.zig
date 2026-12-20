//! Follow and inspect one dinosaur, or manage a park's clutches in the
//! Dinosaurs window. Keep handles and nest IDs stable across live updates.
const std = @import("std");
const clay = @import("../ui/clay.zig");
const Rect = clay.Rect;
const park = @import("park");
const sdl = @import("sdl");
const hud = @import("../ui/hud/hud.zig");
const Canvas = hud.Canvas;
const Orbit = @import("rendering/camera.zig").Orbit;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Handle = @import("../game/simulation/entities.zig").Handle;
const Command = @import("../game/simulation/command.zig").Action;
const ecology = @import("../game/dinosaurs/ecology.zig");
const dev = @import("../ui/management/development.zig");
const economy = @import("../game/economy/economy.zig");
const ranger = @import("../game/staff/dispatch_ranger.zig");
const print = std.fmt.bufPrint;
const Text = []const u8;

pub const Choice = union(enum) {
    move: Handle,
    move_nest: u32,

    pub fn command(self: Choice, x: u16, z: u16) Command {
        return .{ .wildlife = switch (self) {
            .move => |h| .{ .move = .{ .subject = h, .x = x, .z = z } },
            .move_nest => |id| .{ .move_nest = .{ .id = id, .x = x, .z = z } },
        } };
    }
};
pub const Effect = union(enum) {
    none,
    follow: usize,
    play: @import("../game/player/played_animal.zig").Target,
    command: Command,
    place: Choice,
    locate: u32,
};
pub const Sale = union(enum) { animal: Handle, nest: u32 };
pub const Action = union(enum) {
    follow: Handle,
    play: Handle,
    /// Be the first egg of a clutch until it hatches.
    play_egg: u32,
    rename: Handle,
    name_field,
    confirm_name,
    open_nests: u32,
    roster,
    locate: u32,
    sell: Sale,
    cancel,
    move: Choice,
    spay: Handle,
    ranger: struct { subject: Handle, task: enum { settle, rescue, care } },
};
pub const Ui = struct {
    subject: ?Handle = null,
    typing: bool = false,
    all_selected: bool = false,
    buffer: [96]u8 = undefined,
    used: usize = 0,
    sale: ?Sale = null,
    until: u64 = 0,
    list: bool = false,
    selected: u32 = 0,

    pub const character_limit = 24;

    pub fn confirming(self: *const Ui, who: Sale) bool {
        return self.sale != null and std.meta.eql(self.sale.?, who) and sdl.SDL_GetTicksNS() < self.until;
    }
};

fn present(s: *const Sim, h: Handle) !*const park.animals.Dino {
    const p = &s.population.?;
    if (h.kind != .dinosaur or !p.registry.contains(h)) return error.StaleHandle;
    const d = p.herd.kernel.dinoRow(h.index);
    if (d.has(park.spatial.GONE | park.spatial.CARRIED)) return error.StaleHandle;
    return d;
}

fn living(s: *const Sim, h: Handle) !*const park.animals.Dino {
    const d = try present(s, h);
    if (d.has(park.spatial.DEAD)) return error.StaleHandle;
    return d;
}

pub fn find(s: *const Sim, number: u32) ?Handle {
    if (number == 0) return null;
    const p = &s.population.?;
    const n: f64 = @floatFromInt(number);
    for (p.herd.kernel.d_live, 0..) |alive, i| {
        if (alive == 0) continue;
        const d = p.herd.kernel.dinoRow(i);
        if (d.number == n and !d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) return p.registry.handle(.dinosaur, i);
    }
    return null;
}

pub fn click(ui: *hud.Ui, s: *const Sim, action: Action) !Effect {
    if (s.catalog == null or s.population == null) return error.GeneratedParkRequired;
    const a = &ui.animal;
    const data = s.catalog.?.data();
    const b = &s.population.?.herd;
    const e = &b.ecology;
    if (action != .sell) a.sale = null;
    if (action != .confirm_name and action != .name_field) a.typing = false;
    switch (action) {
        .follow => |h| {
            _ = try present(s, h);
            a.list = false;
            return .{ .follow = h.index };
        },
        .play => |h| {
            _ = try living(s, h);
            if (s.owner.active()) return error.LeaveWalkModeFirst;
            a.list = false;
            return .{ .play = .{ .dinosaur = h } };
        },
        .play_egg => |id| {
            if (e.index(id) == null) return error.MissingNest;
            if (s.owner.active()) return error.LeaveWalkModeFirst;
            a.list = false;
            return .{ .play = .{ .egg = id } };
        },
        .rename => |h| {
            _ = try living(s, h);
            const name = b.plans[h.index].wild.label();
            @memcpy(a.buffer[0..name.len], name);
            a.used = name.len;
            a.all_selected = name.len != 0;
            a.typing = true;
            a.subject = h;
        },
        .name_field => a.all_selected = false,
        .confirm_name => {
            if (!a.typing) return .none;
            const h = a.subject orelse return error.StaleHandle;
            _ = try living(s, h);
            const name = std.mem.trim(u8, a.buffer[0..a.used], " ");
            if (!ecology.validName(name)) {
                ui.message("Choose a name of at most 24 characters.");
                return .none;
            }
            a.typing = false;
            return .{ .command = .{ .wildlife = .{ .rename = .{ .subject = h, .name = name } } } };
        },
        .open_nests => |id| {
            ui.scroll = if (id != 0) e.index(id) orelse return error.MissingNest else 0;
            a.selected = id;
            a.list = true;
            ui.panel = .dinosaurs;
        },
        .roster => {
            ui.scroll = 0;
            a.list = false;
            ui.panel = .dinosaurs;
        },
        .locate => |id| {
            const i = e.index(id) orelse return error.MissingNest;
            a.list = false;
            return .{ .locate = e.nests.items[i].cell };
        },
        .sell => |who| {
            if (s.isReserve()) return error.ParkRequired;
            const cmd: Command = switch (who) {
                .animal => |h| blk: {
                    _ = try economy.sale(s, h);
                    break :blk .{ .sell = h };
                },
                .nest => |id| if (e.index(id) != null) .{ .wildlife = .{ .sell_nest = id } } else return error.MissingNest,
            };
            if (a.confirming(who)) {
                a.sale = null;
                return .{ .command = cmd };
            }
            a.sale = who;
            a.until = sdl.SDL_GetTicksNS() + 4 * std.time.ns_per_s;
        },
        .move => |which| {
            if (s.isReserve()) return error.ParkRequired;
            switch (which) {
                .move => |h| {
                    if ((try living(s, h)).state != park.animals.DS.DS_SLEEP) return error.SleepRequired;
                    if (s.buildings.count(data, .helipad, s.time.tick) == 0) {
                        ui.message("Build a helipad to move a sleeping dinosaur.");
                        return .none;
                    }
                },
                .move_nest => |id| if (e.index(id) == null) return error.MissingNest,
            }
            a.list = false;
            return .{ .place = which };
        },
        .spay => |h| {
            _ = try living(s, h);
            try ranger.requireCrew(s);
            return .{ .command = .{ .wildlife = .{ .spay = h } } };
        },
        .ranger => |r| {
            if (s.isReserve()) return error.ParkRequired;
            _ = try living(s, r.subject);
            if (r.task == .rescue) {
                if (s.buildings.count(data, .ranger, s.time.tick) == 0) return error.RangerStationRequired;
            } else try ranger.requireCrew(s);
            if (!ranger.ready(s, r.subject)) return error.InvalidDispatch;
            if (ranger.reserved(s, r.subject)) return error.AlreadyDispatched;
            const task: @import("../game/staff/operation_records.zig").Task = switch (r.task) {
                .care => .care,
                .rescue => .rescue,
                .settle => .settle,
            };
            return .{ .command = .{ .dispatch = .{ .task = task, .subject = r.subject } } };
        },
        .cancel => {},
    }
    return .none;
}

pub fn draw(c: Canvas, info: hud.Info, s: *const Sim, orbit: Orbit) !void {
    const i = orbit.follow orelse return;
    const h = s.population.?.registry.handle(.dinosaur, i) orelse return;
    if (h.generation != orbit.generation) return;
    const d = present(s, h) catch return;
    const number: u32 = @intFromFloat(d.number);
    if (info.following != number) return;
    const a = &c.ui.animal;
    if (a.subject == null or !a.subject.?.eql(h)) {
        a.* = .{ .subject = h };
        c.ui.scroll = 0;
    }
    if (d.has(park.spatial.DEAD)) {
        a.typing = false;
        a.sale = null;
    }
    try @import("../ui/management/animal_card.zig").draw(c, s, h, number);
}

pub fn nestButton(c: Canvas, s: *const Sim) !void {
    var buf: [48]u8 = undefined;
    const e = &s.population.?.herd.ecology;
    const r = clay.anchor(.{ .x = 24, .y = 72, .w = 562, .h = 30 }, 122, 30, .center, .center);
    try c.control(r, try print(&buf, "Nests   {d}", .{e.nests.items.len}), .{ .animal_action = .{ .open_nests = 0 } }, false);
}

fn parent(c: Canvas, s: *const Sim, r: Rect, label: Text, number: u32) !void {
    var buf: [140]u8 = undefined;
    const h = find(s, number) orelse {
        try c.centered(r.x, r.y + (r.h - 12) / 2, r.w, try print(&buf, "{s} #{d}", .{ label, number }), 12, dev.ink);
        return;
    };
    const name = s.population.?.herd.plans[h.index].wild.label();
    const title = if (name.len == 0) try print(&buf, "{s} #{d}", .{ label, number }) else try print(&buf, "{s}   {s}", .{ label, name });
    try c.control(r, title, .{ .animal_action = .{ .follow = h } }, false);
}

pub fn nests(c: Canvas, s: *const Sim) !bool {
    const a = &c.ui.animal;
    if (!a.list) return false;
    const data = s.catalog.?.data();
    const e = &s.population.?.herd.ecology;
    const all = e.nests.items;
    const m = &park.world.get().map;
    const side: u32 = @intCast(m.n);
    const width = @min(c.bounds().w - 32, 722);
    const height = std.math.clamp(c.height - 128, 448, 514);
    try dev.frame(c, "Nests", width, height);
    var sections: [3]Rect = undefined;
    clay.column(.{ .x = 27, .y = 72, .w = width - 22, .h = height - 17 }, 7, &.{ 30, 0, 26 }, &sections);
    var head: [4]Rect = undefined;
    clay.row(sections[0], 6, &.{ 96, 0, 194, 42 }, &head);
    try c.control(head[2], if (s.isReserve()) "Back to animals" else "Animals and hatchery", .{ .animal_action = .roster }, false);
    var buf: [180]u8 = undefined;
    try c.text(head[1].x, head[1].y + 9, try print(&buf, "{d} nests    •    {d} eggs", .{ all.len, e.eggCount() }), 12, dev.ink);
    if (all.len == 0) {
        var notice: [2]Rect = undefined;
        clay.flow(sections[1], true, .center, .center, 12, &.{ 20, 16 }, -1, &notice);
        try c.centered(notice[0].x, notice[0].y, notice[0].w, "There are no unhatched clutches.", 16, dev.teal);
        const hint: Text = if (s.isReserve()) "Look for mature pairs with enough food." else "Keep a healthy adult pair in the same exhibit with room for their young.";
        try c.centered(notice[1].x, notice[1].y, notice[1].w, hint, 13, dev.ink);
        return true;
    }
    var rows: [5]Rect = undefined;
    clay.column(sections[1], 4, &.{ 0, 0, 0, 0, 0 }, &rows);
    const start = try dev.scroll(c, all.len, rows.len, sections[2].y, width);
    for (all[start..@min(all.len, start + 5)], 0..) |nest, i| {
        const def = data.species[nest.species];
        const x = nest.cell % side;
        const z = nest.cell / side;
        const row = rows[i];
        if (nest.id == a.selected or i % 2 == 0) try c.box(row.x, row.y, row.w, row.h, 5, if (nest.id == a.selected) dev.sand else dev.tan);
        var bands: [2]Rect = undefined;
        clay.column(row.inset(7, 5), 4, &.{ 0, 28 }, &bands);
        var top: [4]Rect = undefined;
        clay.row(bands[0], 8, &.{ 0, 166, 145, 64 }, &top);
        const nursery = !s.isReserve() and !m.isExhibit(m.regionOf(x, z));
        const name = try print(&buf, "{s}   •   {d} {s}", .{ def.name, nest.count, if (nest.count == 1) @as(Text, "egg") else "eggs" });
        try dev.line(c, top[0].x, top[0].y + if (nursery) @as(f32, 0) else (top[0].h - 13) / 2, top[0].w, name, 13, dev.teal);
        if (nursery) try dev.line(c, top[0].x, top[0].y + 16, top[0].w, "Young will go to the hatchery", 10.5, dev.red);
        const when = if (nest.days <= 1e-10) @as(Text, "Ready to hatch") else if (nest.days < 1) @as(Text, "Hatching in under a day") else try print(&buf, "Hatching in {d:.1} days", .{nest.days});
        try c.centered(top[1].x, top[1].y + (top[1].h - 12) / 2, top[1].w, when, 12, dev.ink);
        try c.control(top[2], try print(&buf, "Locate   {d}, {d}", .{ x, z }), .{ .animal_action = .{ .locate = nest.id } }, false);
        try c.featured(top[3], "Play", .{ .animal_action = .{ .play_egg = nest.id } });
        var actions: [4]Rect = undefined;
        const count: usize = if (s.isReserve()) 2 else 4;
        clay.row(bands[1], 6, (&[_]f32{ 0, 0, 142, 166 })[0..count], actions[0..count]);
        try parent(c, s, actions[0], "Mother", nest.mother);
        try parent(c, s, actions[1], "Father", nest.sire);
        if (s.isReserve()) continue;
        const target = Sale{ .nest = nest.id };
        const sure = a.confirming(target);
        if (sure) {
            try c.control(actions[2], "Cancel", .{ .animal_action = .cancel }, false);
        } else {
            try c.control(actions[2], try dev.costLabel(&buf, "Move", data.settings.move_cost), .{ .animal_action = .{ .move = .{ .move_nest = nest.id } } }, false);
        }
        const price = economy.salePrice(data, def.cost) * nest.count;
        try c.control(actions[3], try dev.costLabel(&buf, if (sure) "Confirm sale" else "Sell", price), .{ .animal_action = .{ .sell = target } }, sure);
    }
    const foot = sections[2];
    if (all.len <= rows.len) try c.centered(foot.x, foot.y + 7, foot.w, "Choose a parent to follow it or locate the nest on the map.", 12, dev.teal);
    return true;
}

pub fn pick(s: *const Sim, x: f64, z: f64) ?u32 {
    if (s.population == null or s.catalog == null) return null;
    return @import("animal_world.zig").pick(s, x, z);
}

pub fn world(mesh: *@import("rendering/mesh.zig").Mesh, models: ?*@import("models.zig").Library, s: *const Sim, camera: @import("rendering/types.zig").Camera, egg: @import("animal_world.zig").Egg) !void {
    if (s.population == null or s.catalog == null) return;
    try @import("animal_world.zig").draw(mesh, models, s, camera, egg);
}
