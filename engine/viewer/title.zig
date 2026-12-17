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
    challenge: @import("scenario.zig").Launch,
    fresh: struct { seed: u64, size: u32, staffed: bool = false, mode: @import("../island.zig").Mode = .park },
};

pub const State = struct {
    page: enum { home, islands, credits, challenge } = .home,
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
        const rows = try store.browse(.both, null);
        defer store.alloc.free(rows);
        for (rows) |entry| if (!entry.damaged) {
            self.latest = entry;
            // Recovery points have generic labels. Prefer their manual park name.
            if (entry.current != 0 and entry.kind != .manual) {
                for (rows) |parent| {
                    if (parent.backup or parent.id != entry.current or parent.park != entry.park or parent.damaged) continue;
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
        const home = ui.menu == null and (self.page == .home or self.page == .challenge);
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
            try @import("menu.zig").draw(c, null);
        } else switch (self.page) {
            .home => try self.front(c, cam != null),
            .challenge => {
                try self.front(c, cam != null);
                ui.used = 0;
                try @import("scenario.zig").browse(c);
            },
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
        const width = @min(346, c.width * 0.325);
        const x = @round(c.width * 0.061);
        const height = @min(610, c.height - 24);
        const top = @round((c.height - height) / 2);
        const size = @min(61, width / @max(font.measure("DINOSAUR", 1, .sans), 1));
        try c.text(x - 2, top + 3, "DINOSAUR", size, gold);
        try c.text(x - 2, top + size * 1.16 + 3, "PARK", size, gold);
        try c.rect(x, top + size * 2.48, width * 0.57, 2, 0x946733);
        const stride = @min(47, (height - size * 2.65 - 76) / 8);
        var y = top + size * 2.65 + 9;
        if (self.latest) |save| {
            var buf: [196]u8 = undefined;
            try row(c, x, y, width, stride - 5, "Continue", try std.fmt.bufPrint(&buf, "{d} animals   •   {d} guests", .{ save.animals, save.guests }), .{ .title = .resume_park });
            y += stride;
        }
        try row(c, x, y, width, stride - 5, "New park", "Choose an island", .{ .title = .new });
        y += stride;
        if (self.showcase != null) {
            try row(c, x, y, width, stride - 5, "Showcase park", "Explore the park", .{ .title = .showcase });
            y += stride;
        }
        try row(c, x, y, width, stride - 5, "Staffed park", "Sandbox", .{ .title = .starter });
        y += stride;
        try row(c, x, y, width, stride - 5, "Load park", "", .{ .file = .open });
        y += stride;
        try row(c, x, y, width, stride - 5, "Exercises", "", .{ .challenge = .{ .browse = .exercises } });
        y += stride;
        try row(c, x, y, width, stride - 5, "Missions", "", .{ .challenge = .{ .browse = .missions } });
        y += stride;
        try row(c, x, y, width * 0.41 - 3, stride - 5, "Settings", "", .{ .title = .settings });
        try row(c, x + width * 0.41 + 3, y, width * 0.59 - 3, stride - 5, "Developer tools", "", .{ .challenge = .{ .browse = .developer } });
        y += stride;
        try link(c, x, y + 1, width * 0.44, "Achievements", .{ .challenge = .{ .browse = .achievements } });
        const web = @import("../web/edition.zig").browser;
        try link(c, x + width * 0.46, y + 1, width * @as(f32, if (web) 0.54 else 0.28), "Credits", .{ .title = .credits });
        if (!web) try link(c, x + width * 0.76, y + 1, width * 0.24, "Quit", .quit);
        if (self.page == .challenge) return;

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

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, h: f32, name: Text, desc: Text, a: hud.Action) !void {
    const hot = c.area(x, y, w, h, a);
    try c.box(x, y, w, h, 5, if (hot) 0x42765a else 0x25553d);
    try c.text(x + 10, y + (h - 16) / 2, name, 16, if (hot) gold else bone);
    if (desc.len != 0) try c.text(x + w - 10 - font.measure(desc, 11, .sans), y + (h - 11) / 2, desc, 11, 0xd1ddc6);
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
