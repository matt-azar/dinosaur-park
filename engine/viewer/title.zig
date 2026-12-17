//! Lobby and loading plate. The title owns no park and never advances a tick.
const std = @import("std");
const slots = @import("../slots.zig");
const models = @import("models.zig");
const islands = @import("islands.zig");
const credits = @import("credits.zig");
const hud = @import("hud.zig");
const font = @import("font.zig");
const gpu = @import("gpu.zig");
const Mesh = @import("mesh.zig").Mesh;
const Orbit = @import("camera.zig").Orbit;
const Text = []const u8;
const gold = 0xefbd68;
const bone = 0xffefd4;
const mint = 0xa4c7b2;
const ink = 0x0c2929;

pub const Request = union(enum) {
    path: Text,
    slot: slots.Info,
    fresh: struct { seed: u64, size: u32, staffed: bool = false, stock: @import("../island.zig").Stock = .normal, mode: @import("../island.zig").Mode = .park },
};

pub const State = struct {
    page: enum { home, islands, credits } = .home,
    pending: ?Request = null,
    latest: ?slots.Info = null,
    picker: islands.Picker = .{},
    notices: credits.Credits = .{},
    notices_path: Text = "credits.txt",
    notices_loaded: bool = false,
    starter: ?Text = null,
    showcase: ?Text = null,
    exhibit: models.Exhibit = .{},
    time: f32 = 0,

    pub fn deinit(self: *State, alloc: std.mem.Allocator) void {
        self.picker.deinit(alloc);
        self.notices.deinit(alloc);
    }

    pub fn refresh(self: *State, store: slots.Store) !void {
        self.latest = null;
        const rows = try store.list();
        defer store.alloc.free(rows);
        for (rows) |entry| if (!entry.damaged) {
            self.latest = entry;
            // Recovery points have generic labels. Prefer their manual park name.
            if (entry.current != 0 and entry.kind != .manual) {
                for (rows) |parent| {
                    if (parent.id != entry.current or parent.park != entry.park or parent.damaged) continue;
                    self.latest.?.label = parent.label;
                    self.latest.?.used = parent.used;
                    break;
                }
            }
            break;
        };
    }

    pub fn turn(self: *State, dx: f32) void {
        const delta = dx * 0.009;
        self.exhibit.yaw += delta;
        self.exhibit.spin = std.math.clamp(delta * 28, -5, 5);
    }

    pub fn draw(self: *State, scene: anytype, dt: f32) !void {
        const ui = &scene.ui;
        const c = canvas(scene);
        self.time += dt;
        const home = ui.menu == null and self.page == .home;
        if (home and scene.down == 0) {
            self.exhibit.yaw += self.exhibit.spin * dt;
            self.exhibit.spin *= @exp(-5 * dt);
        }
        const aspect = c.width / c.height;
        const cam = if (home and scene.models != null)
            try self.exhibit.draw(scene.models.?, aspect, self.time, ui.settings.shadow)
        else
            null;
        if (ui.menu != null) {
            _ = c.area(0, 0, c.width, c.height, .block);
            try @import("menu.zig").draw(c);
        } else switch (self.page) {
            .home => try self.front(c, cam != null),
            .islands => try self.picker.draw(c),
            .credits => try self.notices.draw(c),
        }
        if (ui.remaining > 0) {
            const x = (c.width - 470) / 2;
            try c.box(x, c.height - 38, 470, 32, 6, 0x923e2f);
            try c.centered(x, c.height - 29, 470, ui.notice[0..ui.notice_len], 13, bone);
        }
        try submit(scene, cam);
    }

    fn front(self: *State, c: hud.Canvas, live: bool) !void {
        const width = @min(338, c.width * 0.333);
        const x = @round(c.width * 0.064);
        const top = @round((c.height - 524) / 2);
        const size = width / @max(font.measure("Dinosaur", 1, .serif), 1);
        try c.title(x - 2, top + 4, "Dinosaur", size, bone);
        try c.title(x - 2, top + size * 1.24 + 4, "Park", size, gold);
        const accent = x + font.measure("Park", size, .serif) + 20;
        try c.rect(accent, top + size * 1.94, x + width - accent, 2, gold);

        const count: f32 = @as(f32, @floatFromInt(@intFromBool(self.latest != null))) + @as(f32, @floatFromInt(@intFromBool(self.showcase != null)));
        var y = top + 162 + (2 - count) * 25;
        if (self.latest) |save| {
            var buf: [192]u8 = undefined;
            const label = try std.fmt.bufPrint(&buf, "{s}  •  {d} animals  •  {d} guests", .{ save.name(), save.animals, save.guests });
            try row(c, x, y, width, "Continue", label, .{ .title = .resume_park }, true);
            y += 63;
        }
        try row(c, x, y, width, "New park", "Choose an island and seed", .{ .title = .new }, self.latest == null);
        y += 63;
        try row(c, x, y, width, "Staffed park", "Sandbox with staff, buses and guests", .{ .title = .starter }, false);
        y += 63;
        if (self.showcase != null) {
            try row(c, x, y, width, "Showcase park", "Explore the reference park", .{ .title = .showcase }, false);
            y += 63;
        }
        try row(c, x, y, width, "Load park", "Browse saves or import a park", .{ .file = .open }, false);
        y += 76;
        try link(c, x, y, width * 0.34, "Settings", .{ .title = .settings });
        try link(c, x + width * 0.36, y, width * 0.34, "Credits", .{ .title = .credits });
        try link(c, x + width * 0.72, y, width * 0.28, "Quit", .quit);

        const center = c.width * 0.69;
        if (live) {
            const base = @min(c.height - 82, c.height * 0.5 + c.width * 0.292);
            const name = self.exhibit.label();
            const size_name = @min(22, 232 / font.measure(name, 1, .serif));
            try c.box(center - 191, base - 10, 382, 48, 23, ink);
            try c.title(center - font.measure(name, size_name, .serif) / 2, base + 2, name, size_name, bone);
            try c.centered(center - 155, base + 46, 310, "Drag to turn", 12, mint);
            try arrow(c, center - 185, base - 5, false);
            try arrow(c, center + 141, base - 5, true);
        } else {
            const side = @min(c.width * 0.37, c.height * 0.64);
            try c.picture(center - side / 2, (c.height - side) / 2, side, "dino_triceratops");
        }
    }
};

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, desc: Text, a: hud.Action, primary: bool) !void {
    const hot = c.area(x, y, w, 56, a);
    const active = hot or primary;
    const fg: u32 = if (active) ink else bone;
    try c.box(x, y, w, 56, 7, if (hot) bone else if (primary) gold else 0x28504b);
    if (!active) try c.box(x + 1, y + 1, w - 2, 54, 6, 0x133735);
    try c.text(x + 16, y + 9, name, 16, fg);
    var end = desc.len;
    while (end > 0 and font.measure(desc[0..end], 11, .sans) > w - 50) {
        end -= 1;
        while (end > 0 and (desc[end] & 0xc0) == 0x80) end -= 1;
    }
    try c.text(x + 16, y + 34, desc[0..end], 11, if (active) 0x3b4539 else mint);
    try c.tri(.{ x + w - 24, y + 23 }, .{ x + w - 17, y + 28 }, .{ x + w - 24, y + 33 }, if (active) ink else gold);
}

fn link(c: hud.Canvas, x: f32, y: f32, w: f32, s: Text, a: hud.Action) !void {
    const hot = c.area(x, y, w, 37, a);
    try c.rect(x, y, w, if (hot) 2 else 1, if (hot) gold else 0x54756a);
    try c.centered(x, y + 13, w, s, 13, if (hot) gold else bone);
}

fn arrow(c: hud.Canvas, x: f32, y: f32, next: bool) !void {
    const hot = c.area(x, y, 44, 38, .{ .title = if (next) .next else .previous });
    try c.box(x, y, 44, 38, 18, if (hot) gold else 0x264b46);
    const offset: f32 = if (next) 5 else -5;
    try c.tri(.{ x + 22 - offset, y + 12 }, .{ x + 22 + offset, y + 19 }, .{ x + 22 - offset, y + 26 }, if (hot) ink else bone);
}

/// Install the stage once per visit, replacing any previous park's geometry.
pub fn stage(renderer: *gpu.Renderer, mesh: *Mesh) !void {
    mesh.clear();
    for ([_][2]f32{ .{ -1, -1 }, .{ 3, -1 }, .{ -1, 3 } }) |xy| {
        try mesh.vertices.append(mesh.allocator, .{ .pos = .{ xy[0], xy[1], 1 }, .normal = @splat(0), .color = .{ 0, 0, 0, -6 } });
    }
    try mesh.quad(.{ -25, 0, -25 }, .{ -25, 0, 21 }, .{ 25, 0, 21 }, .{ 25, 0, -25 }, 0);
    for (mesh.vertices.items[3..]) |*v| v.color[3] = -7;
    try renderer.uploadStatic(mesh.vertices.items, 9, 9);
}

fn canvas(scene: anytype) hud.Canvas {
    scene.mesh.clear();
    const ui = &scene.ui;
    const w: f32 = @floatFromInt(scene.width);
    const h: f32 = @floatFromInt(scene.height);
    ui.used = 0;
    ui.scale = @min(ui.settings.scale * @min(1.24, w / 940, h / 680), w / 900, h / 580);
    return .{ .ui = ui, .mesh = &scene.mesh, .width = w / ui.scale, .height = h / ui.scale };
}

fn submit(scene: anytype, cam: ?gpu.Camera) !void {
    const backdrop = Orbit{ .target = .{ 0, 50, 0 }, .distance = 10, .extent = 40 };
    const prior = scene.renderer.models;
    defer scene.renderer.models = prior;
    if (cam == null) scene.renderer.models = null;
    try scene.renderer.draw(scene.mesh.vertices.items, cam orelse backdrop.camera(1), 0, &scene.ui.settings);
}

pub fn loading(scene: anytype, progress: f32, message: Text) !void {
    const c = canvas(scene);
    const x = c.width / 2;
    const y = c.height / 2;
    const label = "Dinosaur Park";
    try c.title(x - font.measure(label, 46, .serif) / 2, y - 68, label, 46, bone);
    try c.box(x - 210, y + 28, 420, 6, 3, 0x34625a);
    try c.box(x - 210, y + 28, 420 * progress, 6, 3, gold);
    try c.centered(x - 240, y + 58, 480, message, 14, mint);
    try submit(scene, null);
}
