//! Lobby and loading plate. The title owns no park and never advances a tick.
const std = @import("std");
const clay = @import("../clay.zig");
const slots = @import("../../saves/slots.zig");
const models = @import("../../presentation/models.zig");
const islands = @import("islands.zig");
const tips = @import("loading_tips.zig");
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
    clock: tips.Clock = .{},

    pub fn deinit(self: *State, alloc: std.mem.Allocator) void {
        self.picker.deinit(alloc);
        self.notices.deinit(alloc);
    }

    pub fn refresh(self: *State, store: slots.Store) !void {
        self.latest = null;
        const rows = try store.browse(.both, null);
        defer store.alloc.free(rows);
        for (rows) |entry| if (!entry.damaged and @import("../../web/edition.zig").playable(entry.cells)) {
            // The directory header can outlive a damaged payload. Match Continue's
            // recovery order, checking only as far as the first intact candidate.
            const bytes = store.read(entry) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => continue,
            };
            store.alloc.free(bytes);
            self.latest = entry;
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
            try c.shade(0, 0, c.width, c.height, 0, 0x04130b, 0.62);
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
        try @import("development.zig").tooltip(c);
        try submit(scene, cam);
    }

    fn front(self: *State, c: hud.Canvas, live: bool) !void {
        if (!live) {
            const side = @min(c.width * 0.37, c.height * 0.64);
            // The atlas stand-in has no skinned geometry to cast a shadow.
            // Ground the feet with a soft, low oval on the studio floor.
            const x = c.width * 0.69;
            const y = c.height / 2;
            const cx = x + side * 0.055;
            const cy = y + side * 0.256;
            const first = c.mesh.vertices.items.len;
            var last = [2]f32{ cx + side * 0.32, cy };
            for (1..25) |i| {
                const angle = @as(f32, @floatFromInt(i)) * (2 * std.math.pi / 24.0);
                const next = [2]f32{ cx + side * 0.32 * @cos(angle), cy + side * 0.05 * @sin(angle) };
                try c.tri(.{ cx, cy }, last, next, 0x040b07);
                last = next;
            }
            for (c.mesh.vertices.items[first..], 0..) |*v, i| v.normal = .{ if (i % 3 == 0) 0.72 else 0, 0, -1 };
            try c.picture(x - side / 2, y - side / 2, side, "dino_triceratops");
        }
        // One gradient across the left of the stage, using interpolated
        // per-vertex opacity. The fading edge reaches 60% of the screen.
        const first = c.mesh.vertices.items.len;
        try c.shade(0, 0, c.width * 0.6, c.height, 0, 0x090d0b, 0.86);
        for (c.mesh.vertices.items[first..]) |*v| {
            if (v.pos[0] > 0) v.normal[0] = 0;
        }

        const web = @import("../../web/edition.zig").browser;
        const expanded = self.page == .islands;
        // Minimal browser builds can generate the staffed island without
        // bundling either of the example saves.
        const example = web or self.showcase != null or self.starter != null;
        const stack = frontLayout(c.width, c.height, self.latest != null, example, expanded, web);
        const x = stack[0].x;
        const width = stack[0].w;
        const y = stack[0].y;
        try wordmark(c, x, y - 232, "DINOSAUR");
        try wordmark(c, x, y - 139, "PARK");
        try c.shade(x, y - 44, 250, 2, 0, gold, 0.45);

        var at: usize = 0;
        if (self.latest) |save| {
            const box = stack[at];
            try row(c, x, box.y, width, "Continue", .{ .title = .resume_park });
            var buf: [slots.name_limit + 32]u8 = undefined;
            try about(c, x + width - 14, box.y + 9, try save.displayName(&buf));
            try about(c, x + width - 14, box.y + 28, try @import("browser.zig").population(&buf, &save));
            at += 1;
        }
        try row(c, x, stack[at].y, width, "New park", .{ .title = .new });
        at += 1;
        const picker = stack[at];
        if (expanded) at += 1;
        if (example) {
            const box = stack[at];
            const both = self.showcase != null and self.starter != null;
            const alt = both and box.contains(c.ui.mouse[0], c.ui.mouse[1]);
            try row(c, x, box.y, width, if (self.showcase != null) "Showcase park" else "Staffed park", .{ .title = if (self.showcase != null) .showcase else .starter });
            try about(c, x + width - 14, box.y + 9, if (alt) "Click for the full showcase." else "Explore a working park");
            try about(c, x + width - 14, box.y + 28, if (alt) "Shift-click for a smaller park." else "with guests and dinosaurs.");
            at += 1;
        }
        try row(c, x, stack[at].y, width, "Load park", .{ .file = .open });
        try row(c, x, stack[at + 1].y, width, "Exercises", .{ .challenge = .{ .browse = .exercises } });
        try row(c, x, stack[at + 2].y, width, "Missions", .{ .challenge = .{ .browse = .missions } });
        try row(c, x, stack[at + 3].y, width, "Settings", .{ .title = .settings });
        try row(c, x, stack[at + 4].y, width, "Credits", .{ .title = .credits });
        if (!web) try row(c, x, stack[at + 5].y, width, "Quit", .quit);
        // Drop-downs and tooltips can overlap later rows.
        if (expanded) try self.picker.draw(c, picker.x, picker.y, self.time);
    }
};

// Leave the animal stage and the wordmark clear. All title choices
// share a width, even before a save exists or with the picker open.
fn frontLayout(w: f32, h: f32, latest: bool, example: bool, expanded: bool, web: bool) [10]clay.Rect {
    const count = @as(usize, if (web) 6 else 7) + @as(usize, @intFromBool(latest)) + @as(usize, @intFromBool(example)) + @as(usize, @intFromBool(expanded));
    var heights: [10]f32 = @splat(46);
    if (expanded) heights[if (latest) 2 else 1] = islands.height;
    var occupied: f32 = 0;
    for (heights[0..count]) |height| occupied += height;
    const parent: clay.Rect = .{ .x = @round(@min(160, w * 0.085)), .y = 236, .w = islands.width, .h = h - 248 };
    const gap: u16 = @intFromFloat(std.math.clamp(@floor((parent.h - occupied) / @as(f32, @floatFromInt(count - 1))), 0, 8));
    var boxes: [10]clay.Rect = undefined;
    clay.flow(parent, true, .start, .center, gap, heights[0..count], -1, boxes[0..count]);
    return boxes;
}

test "title choices fit the smallest design with an expanded island picker" {
    for ([_]bool{ true, false }) |web| {
        const stack = frontLayout(1300, 900, true, true, true, web);
        try std.testing.expect(stack[0].y >= 232);
        try std.testing.expectEqual(islands.height, stack[2].h);
        const last = stack[if (web) 8 else 9];
        try std.testing.expect(last.y + last.h <= 894);
        for (1..9) |i| try std.testing.expect(stack[i].y > stack[i - 1].y + stack[i - 1].h);
    }
}

fn wordmark(c: hud.Canvas, x: f32, y: f32, comptime line: Text) !void {
    const atlas = @import("../../viewer/atlas.zig");
    const scale = 60 / @as(f32, atlas.title_cap);
    const indices = comptime blk: {
        var result: [line.len]usize = undefined;
        for (line, &result) |letter, *i| {
            i.* = std.mem.indexOfScalar(u8, atlas.title_letters, letter) orelse
                @compileError("Missing title glyph " ++ &[1]u8{letter});
        }
        break :blk result;
    };
    var pen = x;
    for (indices) |i| {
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
    try c.right(right - 250, y, 250, description, 10.2, 0xe9dcc0);
}

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, action: hud.Action) !void {
    const hot = c.area(x, y, w, 46, action);
    const pressed = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
    try c.box(x, y, w, 46, 5, if (hot) gold else 0x35604a);
    try c.box(x + 1, y + 1, w - 2, 44, 4, if (pressed) 0x1e4a48 else if (hot) 0x356947 else 0x193e30);
    if (hot) try c.box(x + 1, y + 5, 4, 36, 2, gold);
    try c.text(x + 16, y + 15, name, 14, if (hot) gold else 0xfff4db);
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
    ui.tip_len = 0;
    ui.used = 0;
    ui.max_scroll = null;
    ui.scroll_area = null;
    ui.scroll_travel = 0;
    ui.scale = @min(@max(1, @min(1.65, h / 760)) * ui.settings.scale, w / 716, h / 660);
    return .{ .ui = ui, .mesh = &scene.mesh, .width = w / ui.scale, .height = h / ui.scale };
}

fn stillStage(aspect: f32) gpu.Camera {
    // Use the level exhibit camera even when the model pack is missing.
    // A map orbit exposes the far edge of the floor and the outdoor haze.
    const orbit = Orbit{ .target = .{ 0, 2, 0 }, .distance = 16, .extent = 40, .yaw = 0, .pitch = 0.07, .vertical_fov = 38 };
    var view = orbit.camera(aspect);
    view.fog_start = view.fog_end;
    view.sky = .{ 0.06, 0.14, 0.13 };
    return view;
}

fn submit(scene: anytype, cam: ?gpu.Camera) !void {
    const aspect = @as(f32, @floatFromInt(scene.width)) / @as(f32, @floatFromInt(scene.height));
    const prior = scene.renderer.models;
    defer scene.renderer.models = prior;
    if (cam == null) scene.renderer.models = null;
    try scene.renderer.draw(scene.mesh.vertices.items, cam orelse stillStage(aspect), 0, &scene.ui.settings);
}

pub fn loading(scene: anytype, progress: f32, comptime message: Text) !void {
    try loadingAt(scene, gpu.sdl.SDL_GetTicksNS(), progress, message);
    scene.lobby.clock.frame(gpu.sdl.SDL_GetTicksNS(), message);
}

pub fn loadingAt(scene: anytype, now: u64, progress: f32, message: Text) !void {
    const c = canvas(scene);
    const art = @import("../../viewer/atlas.zig").boot;
    // The illustration already includes its wordmark. Leave the lower
    // strip of the canvas for an animated trail, the current stage and tip.
    const ratio = @min(c.width / art[2], (c.height - 240) / (art[3] * 0.83));
    const w = art[2] * ratio;
    const h = art[3] * ratio;
    const plate = clay.anchor(.{ .w = c.width, .h = c.height - 240 }, w, h * 0.83, .center, .center);
    try c.box(0, 0, c.width, c.height, 0, 0x090d0b);
    try font.quad(c.mesh, c.width, c.height, .{ plate.x, plate.y, w, h }, art, 0xffffff);
    try tips.draw(c, scene.lobby.clock, now, progress, message);
    try submit(scene, null);
}

test "title fallback keeps a level studio horizon and no outdoor haze" {
    for ([_]f32{ 1, 1.6, 16.0 / 9.0, 21.0 / 9.0 }) |aspect| {
        const view = stillStage(aspect);
        try std.testing.expectEqual(view.fog_end, view.fog_start);
        try std.testing.expect(view.eye[1] > 0 and view.eye[1] < 4);
        try std.testing.expectEqual(0, view.mvp[1]);
        try std.testing.expectEqual(0, view.mvp[3]);
    }
}

test {
    _ = tips;
}
