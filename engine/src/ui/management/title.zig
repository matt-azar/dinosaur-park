//! Lobby and loading plate. The title owns no park and never advances a tick.
const std = @import("std");
const slots = @import("../../saves/slots.zig");
const models = @import("../../presentation/models.zig");
const islands = @import("islands.zig");
const credits = @import("credits.zig");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const gpu = @import("../../presentation/rendering/gpu.zig");
const Mesh = @import("../../presentation/rendering/mesh.zig").Mesh;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const Text = []const u8;
const gold = 0xfac75c;
const bone = 0xffefd4;
const mint = 0xa4c7b2;

pub const Request = union(enum) {
    path: Text,
    slot: slots.Info,
    challenge: @import("scenario.zig").Launch,
    fresh: struct { seed: u64, size: u32, staffed: bool = false, mode: @import("../../world/island.zig").Mode = .park },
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
    frame_time: f32 = 1.0 / 60.0,
    moved_at: f32 = 0,
    picker_ready: bool = false,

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

    pub fn toggleNew(self: *State, random: u64, size: u32) void {
        self.picker.act(.dismiss, 0);
        if (self.page == .islands) {
            self.page = .home;
        } else {
            // Folding the panel preserves the island the player picked.
            if (!self.picker_ready) {
                self.picker.reset(1 + random % 999999, size);
                self.picker_ready = true;
            }
            self.page = .islands;
        }
    }

    pub fn wheel(self: *State, ui: *const hud.Ui, by: i32) void {
        if (self.page != .home and self.page != .islands) return;
        if (ui.hit(ui.mouse[0], ui.mouse[1])) |hit| {
            if (hit.action == .island) self.picker.wheel(hit.action.island, by);
        } else self.exhibit.cycle(by > 0);
    }

    pub fn turn(self: *State, dx: f32) void {
        const delta = dx * 0.008;
        self.exhibit.yaw += delta;
        self.exhibit.spin = 0.5 * self.exhibit.spin + 0.5 * std.math.clamp(delta / self.frame_time, -12, 12);
        self.moved_at = self.time;
    }

    pub fn draw(self: *State, scene: anytype, dt: f32) !void {
        const ui = &scene.ui;
        var c = canvas(scene);
        self.time += dt;
        self.frame_time = @max(0.001, dt);
        if (scene.down == 0) {
            self.exhibit.yaw += self.exhibit.spin * dt;
            self.exhibit.spin *= @exp(-3 * dt);
        } else if (self.time - self.moved_at > 0.12) self.exhibit.spin = 0;
        const cam = if (scene.models) |lib|
            try self.exhibit.draw(lib, c.width / c.height, self.time, ui.settings.shadow)
        else
            null;

        // The shipping title fits a 1300 x 900 design. Dialogs keep their
        // usual scaling and take all input while the title stays behind them.
        const w: f32 = @floatFromInt(scene.width);
        const h: f32 = @floatFromInt(scene.height);
        const scale = @min(w / 1300, h / 900, 3);
        var front_canvas = c;
        front_canvas.width = w / scale;
        front_canvas.height = h / scale;
        const modal = ui.menu != null or self.page == .challenge or self.page == .credits;
        if (!modal) {
            c = front_canvas;
            ui.scale = scale;
        }
        {
            const mouse = ui.mouse;
            defer ui.mouse = mouse;
            if (modal) ui.mouse = .{ -1, -1 };
            try self.front(front_canvas, cam != null);
        }
        if (modal) {
            ui.used = 0;
            _ = c.area(0, 0, c.width, c.height, .block);
            try c.shade(0, 0, c.width, c.height, 0, 0, 0.45);
            if (ui.menu != null) {
                try @import("menu.zig").draw(c, null);
            } else if (self.page == .challenge) {
                try @import("scenario.zig").browse(c);
            } else try self.notices.draw(c);
        }
        if (ui.remaining > 0) {
            const x = (c.width - 470) / 2;
            try c.box(x, c.height - 38, 470, 32, 6, 0x923e2f);
            try c.centered(x, c.height - 29, 470, ui.notice[0..ui.notice_len], 13, bone);
        }
        try submit(scene, cam);
    }

    fn front(self: *State, c: hud.Canvas, live: bool) !void {
        if (!live) {
            const side = @min(c.width * 0.37, c.height * 0.64);
            try c.picture(c.width * 0.69 - side / 2, (c.height - side) / 2, side, "dino_triceratops");
        }
        // One gradient across the left of the stage, using interpolated
        // per-vertex opacity. The fading edge reaches 60% of the screen.
        const first = c.mesh.vertices.items.len;
        try c.shade(0, 0, c.width * 0.6, c.height, 0, 0x090d0b, 0.86);
        for (c.mesh.vertices.items[first..]) |*v| {
            if (v.pos[0] > 0) v.normal[0] = 0;
        }

        const web = @import("../../../web/edition.zig").browser;
        const expanded = self.page == .islands;
        const x = 110;
        // Minimal browser builds can generate the staffed island without
        // bundling either of the example saves.
        const example = web or self.showcase != null or self.starter != null;
        const width: f32 = if (expanded) islands.width else if (example) 431 else if (self.latest != null) 377 else 320;
        const count: f32 = @floatFromInt(@as(usize, if (web) 6 else 7) + @intFromBool(self.latest != null) + @intFromBool(example));
        const rows = count * 46 + @as(f32, if (expanded) islands.height else 0);
        const gaps = count - 1 + @as(f32, if (expanded) 1 else 0);
        var y = @round((c.height + 262 - rows - gaps * 8) / 2);
        // With both Continue and Showcase, the open picker pushes Quit below
        // a 900-high viewport in the original. Tighten only the gaps to fit.
        const gap = @min(8, (c.height - 6 - y - rows) / gaps);
        const stride = 46 + gap;
        try wordmark(c, x, @max(2, y - 232), "DINOSAUR");
        try wordmark(c, x, y - 139, "PARK");
        try c.shade(x, y - 44, 250, 2, 0, gold, 0.45);

        if (self.latest) |save| {
            try row(c, x, y, width, "Continue", .{ .title = .resume_park });
            var buf: [slots.name_limit + 32]u8 = undefined;
            const prefix: Text = switch (save.kind) {
                .manual => "",
                .auto => "Autosave: ",
                .quick => "Quick save: ",
                .exit => "Last visit: ",
            };
            const name = if (save.kind != .manual and save.current == 0) "unsaved park" else save.name();
            try about(c, x + width - 14, y + 9, try std.fmt.bufPrint(&buf, "{s}{s}", .{ prefix, name }));
            try about(c, x + width - 14, y + 28, try std.fmt.bufPrint(&buf, "{d} dinosaurs, {d} guests", .{ save.animals, save.guests }));
            y += stride;
        }
        try row(c, x, y, width, "New park", .{ .title = .new });
        y += stride;
        const picker_y = y;
        if (expanded) y += islands.height + gap;
        if (example) {
            const both = self.showcase != null and self.starter != null;
            const alt = both and c.ui.mouse[0] >= x and c.ui.mouse[0] < x + width and c.ui.mouse[1] >= y and c.ui.mouse[1] < y + 46;
            try row(c, x, y, width, if (self.showcase != null) "Showcase park" else "Staffed park", .{ .title = if (self.showcase != null) .showcase else .starter });
            try about(c, x + width - 14, y + 9, if (alt) "Click for the full showcase." else "A good place to start if you're trying the");
            try about(c, x + width - 14, y + 28, if (alt) "Shift-click for the smaller staffed park." else "game for the first time.");
            y += stride;
        }
        try row(c, x, y, width, "Load park", .{ .file = .open });
        try row(c, x, y + stride, width, "Exercises", .{ .challenge = .{ .browse = .exercises } });
        try row(c, x, y + stride * 2, width, "Missions", .{ .challenge = .{ .browse = .missions } });
        try row(c, x, y + stride * 3, width, "Settings", .{ .title = .settings });
        try row(c, x, y + stride * 4, width, "Credits", .{ .title = .credits });
        if (!web) try row(c, x, y + stride * 5, width, "Quit", .quit);
        // Drop-downs and tooltips can overlap later rows.
        if (expanded) try self.picker.draw(c, x, picker_y, self.time);
    }
};

fn wordmark(c: hud.Canvas, x: f32, y: f32, line: Text) !void {
    const atlas = @import("../../../viewer/atlas.zig");
    const scale = 60 / @as(f32, atlas.title_cap);
    var pen = x;
    for (line) |letter| {
        const i = std.mem.indexOfScalar(u8, atlas.title_letters, letter) orelse unreachable;
        const g = atlas.title_glyphs[i];
        const tex = [4]f32{ g[0] - 2, g[1] - 2, g[2] + 4, g[3] + 4 };
        const left = pen + (g[4] - 2) * scale;
        const top = y + 60 + (g[5] - 2) * scale;
        const w = tex[2] * scale;
        const h = tex[3] * scale;
        try font.quad(c.mesh, c.width, c.height, .{ left + 3, top + 4, w, h }, tex, 0x050705);
        try font.quad(c.mesh, c.width, c.height, .{ left, top, w, h }, tex, gold);
        pen += g[6] * (scale / 64) + 12;
    }
}

fn about(c: hud.Canvas, right: f32, y: f32, description: Text) !void {
    const size = 9.2;
    const color = 0xe9dcc0;
    var text = description;
    const clipped = c.bodyWidth(text, size) > 250;
    const dots = if (clipped) c.bodyWidth("…", size) else 0;
    while (text.len > 0 and c.bodyWidth(text, size) + dots > 250) {
        var n = text.len - 1;
        while (n > 0 and text[n] & 0xc0 == 0x80) n -= 1;
        text = text[0..n];
    }
    try c.text(right - dots - c.bodyWidth(text, size), y, text, size, color);
    if (clipped) try c.text(right - dots, y, "…", size, color);
}

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, action: hud.Action) !void {
    const hot = c.area(x, y, w, 46, action);
    const pressed = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
    try c.box(x, y, w, 46, 5, if (hot) 0xc68a2e else 0x356947);
    try c.box(x + 1, y + 1, w - 2, 44, 4, if (pressed) 0x1e4a48 else if (hot) 0x356947 else 0x285638);
    try c.text(x + 9, y + 15, name, 13.5, 0xf3e7cb);
}

/// Install the stage once per visit, replacing any previous park's geometry.
pub fn stage(renderer: *gpu.Renderer, mesh: *Mesh) !void {
    mesh.clear();
    for ([_][2]f32{ .{ -1, -1 }, .{ 3, -1 }, .{ -1, 3 } }) |xy| {
        try mesh.vertices.append(mesh.allocator, .{ .pos = .{ xy[0], xy[1], 1 }, .normal = @splat(0), .color = .{ 0, 0, 0, -6 } });
    }
    try mesh.quad(.{ -120, 0, -120 }, .{ -120, 0, 30 }, .{ 120, 0, 30 }, .{ 120, 0, -120 }, 0);
    for (mesh.vertices.items[3..]) |*v| v.color[3] = -7;
    try renderer.uploadStatic(mesh.vertices.items, 9, 9);
}

fn canvas(scene: anytype) hud.Canvas {
    scene.mesh.clear();
    const ui = &scene.ui;
    const w: f32 = @floatFromInt(scene.width);
    const h: f32 = @floatFromInt(scene.height);
    ui.used = 0;
    ui.max_scroll = null;
    ui.scroll_area = null;
    ui.scroll_travel = 0;
    ui.scale = @min(ui.settings.scale, w / 900, h / 600);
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
    try c.box(0, 0, c.width, c.height, 0, 0x0b100e);
    const label = "Dinosaur Park";
    try c.title(x - font.measure(label, 46, .heading) / 2, y - 68, label, 46, bone);
    try c.box(x - 210, y + 28, 420, 6, 3, 0x34625a);
    try c.box(x - 210, y + 28, 420 * progress, 6, 3, gold);
    try c.centered(x - 240, y + 58, 480, message, 14, mint);
    try submit(scene, null);
}
