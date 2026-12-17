//! Follow and inspect one dinosaur, or manage a park's clutches in the
//! Dinosaurs window. Keep handles and nest IDs stable across live updates.
const std = @import("std");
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
    command: Command,
    place: Choice,
    locate: u32,
};
pub const Sale = union(enum) { animal: Handle, nest: u32 };
pub const Action = union(enum) {
    follow: Handle,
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

fn living(s: *const Sim, h: Handle) !*const park.animals.Dino {
    const p = &s.population.?;
    if (h.kind != .dinosaur or !p.registry.contains(h)) return error.StaleHandle;
    const d = p.herd.kernel.dinoRow(h.index);
    if (d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) return error.StaleHandle;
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
            _ = try living(s, h);
            a.list = false;
            return .{ .follow = h.index };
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
            return .{ .command = .{ .wildlife = .{ .spay = h } } };
        },
        .ranger => |r| {
            if (s.isReserve()) return error.ParkRequired;
            _ = try living(s, r.subject);
            if (s.buildings.count(data, .ranger, s.time.tick) == 0) return error.RangerStationRequired;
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
    const d = living(s, h) catch return;
    const number: u32 = @intFromFloat(d.number);
    if (info.following != number) return;
    const a = &c.ui.animal;
    if (a.subject == null or !a.subject.?.eql(h)) {
        a.* = .{ .subject = h };
        c.ui.scroll = 0;
    }
    try @import("../ui/management/animal_card.zig").draw(c, s, h, number);
}

pub fn nestButton(c: Canvas, s: *const Sim) !void {
    var buf: [48]u8 = undefined;
    const e = &s.population.?.herd.ecology;
    try c.button(251, 72, 117, 28, try print(&buf, "Nests   {d}", .{e.nests.items.len}), .{ .animal_action = .{ .open_nests = 0 } }, false);
}

fn parent(c: Canvas, s: *const Sim, x: f32, y: f32, label: Text, number: u32) !void {
    var buf: [140]u8 = undefined;
    const h = find(s, number) orelse {
        try c.centered(x, y + 7, 148, try print(&buf, "{s} #{d}", .{ label, number }), 11, dev.ink);
        return;
    };
    const name = s.population.?.herd.plans[h.index].wild.label();
    const title = if (name.len == 0) try print(&buf, "{s} #{d}", .{ label, number }) else try print(&buf, "{s}   {s}", .{ label, name });
    try c.button(x, y, 148, 25, title, .{ .animal_action = .{ .follow = h } }, false);
}

pub fn nests(c: Canvas, s: *const Sim) !bool {
    const a = &c.ui.animal;
    if (!a.list) return false;
    const data = s.catalog.?.data();
    const e = &s.population.?.herd.ecology;
    const all = e.nests.items;
    const m = &park.world.get().map;
    const side: u32 = @intCast(m.n);
    try dev.frame(c, "Nests", 658, 448);
    try c.button(430, 72, 182, 28, if (s.isReserve()) "Back to animals" else "Animals and hatchery", .{ .animal_action = .roster }, false);
    var buf: [180]u8 = undefined;
    try c.text(138, 81, try print(&buf, "{d} nests    •    {d} eggs", .{ all.len, e.eggCount() }), 12, dev.ink);
    if (all.len == 0) {
        try c.centered(27, 248, 635, "There are no unhatched clutches.", 14, dev.teal);
        const hint: Text = if (s.isReserve()) "Look for mature pairs with enough food." else "Keep a healthy adult pair in the same exhibit with room for their young.";
        try c.centered(27, 280, 635, hint, 12, dev.ink);
        return true;
    }
    const start = try dev.scroll(c, all.len, 5, 477, 658);
    for (all[start..@min(all.len, start + 5)], 0..) |nest, i| {
        const def = data.species[nest.species];
        const x = nest.cell % side;
        const z = nest.cell / side;
        const y = 109 + 72 * dev.f(i);
        if (nest.id == a.selected or i % 2 == 0) try c.box(27, y, 635, 69, 5, if (nest.id == a.selected) dev.sand else dev.tan);
        try c.text(34, y + 9, try print(&buf, "{s}   •   {d} {s}", .{ def.name, nest.count, if (nest.count == 1) @as(Text, "egg") else "eggs" }), 13, dev.teal);
        const when = if (nest.days < 1) @as(Text, "Hatching in under a day") else try print(&buf, "Hatching in {d:.1} days", .{nest.days});
        try c.centered(318, y + 10, 185, when, 12, dev.ink);
        try c.button(510, y + 4, 145, 26, try print(&buf, "Locate   {d}, {d}", .{ x, z }), .{ .animal_action = .{ .locate = nest.id } }, false);
        try parent(c, s, 34, y + 36, "Mother", nest.mother);
        try parent(c, s, 188, y + 36, "Father", nest.sire);
        if (s.isReserve()) continue;
        const target = Sale{ .nest = nest.id };
        const sure = a.confirming(target);
        if (sure) {
            try c.button(341, y + 36, 141, 25, "Cancel", .{ .animal_action = .cancel }, false);
        } else {
            try c.button(341, y + 36, 141, 25, try dev.costLabel(&buf, "Move", data.settings.move_cost), .{ .animal_action = .{ .move = .{ .move_nest = nest.id } } }, false);
        }
        const price = economy.salePrice(data, def.cost) * nest.count;
        try c.button(487, y + 36, 168, 25, try dev.costLabel(&buf, if (sure) "Confirm sale" else "Sell", price), .{ .animal_action = .{ .sell = target } }, sure);
        if (!m.isExhibit(m.regionOf(x, z))) try c.centered(34, y + 23, 273, "Young will go to the hatchery", 9, dev.red);
    }
    if (all.len <= 5) try c.centered(28, 482, 632, "Choose a parent to follow it or locate the nest on the map.", 12, dev.teal);
    return true;
}

pub fn pick(s: *const Sim, x: f64, z: f64) ?u32 {
    if (s.population == null or s.catalog == null) return null;
    return @import("animal_world.zig").pick(s, x, z);
}

pub fn world(mesh: *@import("rendering/mesh.zig").Mesh, s: *const Sim) !void {
    if (s.population == null or s.catalog == null) return;
    try @import("animal_world.zig").draw(mesh, s);
}
