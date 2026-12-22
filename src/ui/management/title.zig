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
const record = @import("../record.zig");
const gold = 0xfac75c;
const bone = 0xffefd4;
const paper = 0xf3e7cb;
const cream = 0xe9dcc0;
const forest = 0x285638;
const forest_hover = 0x356947;
const ochre = 0xc68a2e;
const teal = 0x1e4a48;
const showcase_label = "Showcase park";
const showcase_line1 = "A good place to start if you're trying the";
const showcase_line2 = "game for the first time.";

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
        const rows = try store.browse(null);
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
        const c = canvas(scene);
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
        try self.drawOverlay(scene, 0, cam != null);
        try submit(scene, cam);
    }

    /// The title interface without the 3D stage or renderer submission.
    pub fn drawOverlay(self: *State, scene: anytype, dt: f32, live: bool) !void {
        const ui = &scene.ui;
        var c = canvas(scene);
        self.time += dt;
        if (dt > 0) self.frame_time = @max(0.001, dt);

        // The shipping title fits a 1300 x 900 design. Dialogs keep their
        // usual scaling and take all input while the title stays behind them.
        const w: f32 = @floatFromInt(scene.width);
        const h: f32 = @floatFromInt(scene.height);
        const scale = std.math.clamp(@min(w / 1300.0, h / 900.0), 0.5, 3.0);
        var front_canvas = c;
        front_canvas.width = w / scale;
        front_canvas.height = h / scale;
        const modal = ui.menu != null or ui.browser.mode != .closed or self.page == .challenge or self.page == .credits;
        if (!modal) {
            c = front_canvas;
            ui.scale = scale;
        }
        {
            const mouse = ui.mouse;
            defer ui.mouse = mouse;
            if (modal) ui.mouse = .{ -1, -1 };
            try self.front(front_canvas, live);
        }
        if (modal) {
            ui.used = 0;
            _ = c.area(0, 0, c.width, c.height, .block);
            try c.shade(0, 0, c.width, c.height, 0, 0x000000, 0.45);
            if (ui.browser.mode != .closed) {
                try @import("browser.zig").draw(c);
            } else if (ui.menu != null) {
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
        const example_label: Text = if (self.showcase != null) showcase_label else "Staffed park";
        const width = frontWidth(c, self.latest != null, example, example_label, expanded);
        const stack = frontLayout(c.width, c.height, self.latest != null, example, expanded, web);
        const x = stack[0].x;
        const y = stack[0].y;
        try wordmark(c, x, y - 172, 84, 10, "DINOSAUR");
        try wordmark(c, x, y - 79, 84, 10, "PARK");
        try c.shade(x, y - 44, 250, 2, 0, gold, 0.45);

        var at: usize = 0;
        if (self.latest) |save| {
            const box = stack[at];
            try row(c, x, box.y, width, "Continue", .{ .title = .resume_park });
            var buf: [slots.name_limit + 32]u8 = undefined;
            try about(c, x + width - 14, box.y + 18, try save.displayName(&buf));
            try about(c, x + width - 14, box.y + 37, try @import("browser.zig").population(&buf, &save));
            at += 1;
        }
        try row(c, x, stack[at].y, width, "New park", .{ .title = .new });
        at += 1;
        const picker = stack[at];
        if (expanded) at += 1;
        // Matt (2026-12-20): Showcase park sits under Load park.
        try row(c, x, stack[at].y, width, "Load park", .{ .file = .open });
        at += 1;
        if (example) {
            const box = stack[at];
            const both = self.showcase != null and self.starter != null;
            const alt = both and box.contains(c.ui.mouse[0], c.ui.mouse[1]);
            try row(c, x, box.y, width, example_label, .{ .title = if (self.showcase != null) .showcase else .starter });
            try about(c, x + width - 14, box.y + 18, if (alt) "Click for the full showcase." else showcase_line1);
            try about(c, x + width - 14, box.y + 37, if (alt) "Shift-click for a smaller park." else showcase_line2);
            at += 1;
        }
        try row(c, x, stack[at].y, width, "Missions", .{ .challenge = .{ .browse = .missions } });
        try row(c, x, stack[at + 1].y, width, "Settings", .{ .title = .settings });
        try row(c, x, stack[at + 2].y, width, "Credits", .{ .title = .credits });
        if (!web) try row(c, x, stack[at + 3].y, width, "Quit", .quit);
        // Drop-downs and tooltips can overlap later rows.
        if (expanded) try self.picker.draw(c, picker.x, picker.y, self.time);
    }
};

fn frontWidth(c: hud.Canvas, latest: bool, example: bool, example_label: Text, expanded: bool) f32 {
    var w: f32 = 320;
    const em21 = hud.Canvas.em(21);
    if (latest) w = @max(w, @ceil(9 + c.bodyWidth("Continue", em21) + 24 + 250 + 14));
    if (example) w = @max(w, @ceil(9 + c.bodyWidth(example_label, em21) + 24 + 250 + 14));
    if (expanded) w = @max(w, islands.width);
    return w;
}

// Match 0.3.1's vertically centered left column at x=110 (scaled for narrow windows).
// Shrink gap and clamp top when both Continue and the expanded picker are open on short heights.
fn frontLayout(w: f32, h: f32, latest: bool, example: bool, expanded: bool, web: bool) [9]clay.Rect {
    const count = @as(usize, if (web) 5 else 6) + @as(usize, @intFromBool(latest)) + @as(usize, @intFromBool(example)) + @as(usize, @intFromBool(expanded));
    var heights: [9]f32 = @splat(46);
    if (expanded) heights[if (latest) 2 else 1] = islands.height;
    var occupied: f32 = 0;
    for (heights[0..count]) |height| occupied += height;
    const header_h: f32 = 262;
    const default_gap: f32 = 8;
    const natural_stack = occupied + default_gap * @as(f32, @floatFromInt(count - 1));
    const btn_y: f32 = if (expanded and latest and header_h + natural_stack > h) blk: {
        const room = h - 248;
        const top = @max(236.0, header_h - 26.0);
        _ = room;
        break :blk top;
    } else @floor((h - (header_h + natural_stack)) * 0.5) + header_h;
    const avail_h = if (expanded and latest and header_h + natural_stack > h) h - btn_y - 6 else natural_stack;
    const gap: u16 = @intFromFloat(std.math.clamp(@floor((avail_h - occupied) / @as(f32, @floatFromInt(count - 1))), 0, default_gap));
    const parent: clay.Rect = .{ .x = @round(@min(110.0, w * 0.085)), .y = btn_y, .w = islands.width, .h = @max(avail_h, occupied) };
    var boxes: [9]clay.Rect = undefined;
    clay.flow(parent, true, .start, .center, gap, heights[0..count], -1, boxes[0..count]);
    return boxes;
}

test "title choices fit the smallest design with an expanded island picker" {
    for ([_]bool{ true, false }) |web| {
        const stack = frontLayout(1300, 900, true, true, true, web);
        try std.testing.expect(stack[0].y >= 232);
        try std.testing.expectEqual(islands.height, stack[2].h);
        const last = stack[if (web) 7 else 8];
        try std.testing.expect(last.y + last.h <= 894);
        for (1..8) |i| try std.testing.expect(stack[i].y > stack[i - 1].y + stack[i - 1].h);
    }
}

fn wordmarkWidth(comptime line: Text, em_size: f32, spacing: f32) f32 {
    const atlas = @import("../../viewer/atlas.zig");
    const scale = em_size / 144.0;
    const cap = hud.Canvas.em(em_size);
    var total: f32 = 0;
    for (line, 0..) |letter, idx| {
        if (idx > 0) total += spacing;
        if (letter == ' ') {
            total += font.measure(" ", cap, .body);
        } else if (std.mem.indexOfScalar(u8, atlas.title_letters, letter)) |i| {
            total += atlas.title_glyphs[i][6] * (scale / 64.0);
        } else unreachable;
    }
    return total;
}

fn wordmark(c: hud.Canvas, x: f32, baseline: f32, em_size: f32, spacing: f32, comptime line: Text) !void {
    const atlas = @import("../../viewer/atlas.zig");
    const scale = em_size / 144.0;
    const cap = hud.Canvas.em(em_size);
    const measured = wordmarkWidth(line, em_size, spacing);
    record.begin(.{
        .kind = .text,
        .x = x + c.inset,
        .y = baseline - cap,
        .w = measured,
        .h = cap,
        .rgb = gold,
        .text = line,
        .size = cap,
        .face = @backingInt(font.Face.body),
    });
    defer record.end();
    var pen = x;
    inline for (line, 0..) |letter, idx| {
        if (idx > 0) pen += spacing;
        if (letter == ' ') {
            pen += font.measure(" ", cap, .body);
        } else {
            const i = comptime std.mem.indexOfScalar(u8, atlas.title_letters, letter) orelse
                @compileError("Missing title glyph " ++ &[1]u8{letter});
            const g = atlas.title_glyphs[i];
            const tex = [4]f32{ g[0] - 2, g[1] - 2, g[2] + 4, g[3] + 4 };
            const left = pen + (g[4] - 2) * scale;
            const top = baseline + (g[5] - 2) * scale;
            const w = tex[2] * scale;
            const h = tex[3] * scale;
            try font.quad(c.mesh, c.width, c.height, .{ left + 3, top + 4, w, h }, tex, 0x050705);
            try font.quad(c.mesh, c.width, c.height, .{ left, top, w, h }, tex, gold);
            pen += g[6] * (scale / 64.0);
        }
    }
}

fn about(c: hud.Canvas, right: f32, baseline: f32, description: Text) !void {
    const em14 = hud.Canvas.em(14);
    try c.right(right - 250, baseline - em14, 250, description, em14, cream);
}

fn row(c: hud.Canvas, x: f32, y: f32, w: f32, name: Text, action: hud.Action) !void {
    const hot = c.area(x, y, w, 46, action);
    const pressed = hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action);
    try c.outlinedBox(x, y, w, 46, 3, if (pressed) teal else if (hot) ochre else forest_hover, if (pressed) teal else if (hot) forest_hover else forest);
    const em21 = hud.Canvas.em(21);
    try c.text(x + 9, y + (46 - em21) * 0.5, name, em21, paper);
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
    const density = @max(1.0, @min(2.0, h / 900.0));
    ui.scale = @min(ui.settings.scale * density, w / 716.0, h / 660.0);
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

pub fn submit(scene: anytype, cam: ?gpu.Camera) !void {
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
    try loadingInterface(scene, now, progress, message);
    try submit(scene, null);
}

/// The loading screen over a reserve whose days run undrawn, with a way out
/// (src/presentation/fast_forward.zig). The caller submits it.
pub fn fastForward(scene: anytype, now: u64, progress: f32, message: Text) !void {
    try loadingInterface(scene, now, progress, message);
    const ui = &scene.ui;
    const w = @as(f32, @floatFromInt(scene.width)) / ui.scale;
    const h = @as(f32, @floatFromInt(scene.height)) / ui.scale;
    const c = hud.Canvas{ .ui = ui, .mesh = &scene.mesh, .width = w, .height = h };
    try c.button(w * 0.5 - 60, h * 0.725, 120, 34, "Stop here", .{ .reserve = .stop }, false);
}

/// The loading screen interface without renderer submission (used by headless tests).
pub fn loadingInterface(scene: anytype, now: u64, progress: f32, message: Text) !void {
    scene.mesh.clear();
    try loadingOver(scene, now, progress, message);
}

/// The loading screen drawn over what the mesh already holds: as the HUD
/// layer over an open park while its shaders compile (src/godot.zig).
pub fn loadingOver(scene: anytype, now: u64, progress: f32, message: Text) !void {
    const ui = &scene.ui;
    const w: f32 = @floatFromInt(scene.width);
    const h: f32 = @floatFromInt(scene.height);
    ui.tip_len = 0;
    ui.used = 0;
    ui.max_scroll = null;
    ui.scroll_area = null;
    ui.scroll_travel = 0;
    const u = @max(0.25, @min(w / 1600.0, h / 900.0));
    ui.scale = u;
    const c = hud.Canvas{ .ui = ui, .mesh = &scene.mesh, .width = w / u, .height = h / u };
    try c.box(0, 0, c.width, c.height, 0, 0x090d0b);
    for (0..6) |i| {
        const band_h = c.height * (0.5 - @as(f32, @floatFromInt(i)) * 0.07);
        try c.shade(0, c.height * 0.36 - band_h * 0.5, c.width, band_h, 0, 0x4d6b5c, 0.022);
    }
    const cx = c.width * 0.5;
    const ty = c.height * 0.33;
    const title_text = "DINOSAUR PARK";
    const tw = wordmarkWidth(title_text, 76, 14);
    try wordmark(c, cx - tw * 0.5, ty, 76, 14, title_text);
    try c.shade(cx - tw * 0.25, ty + 22, tw * 0.5, 2, 0, gold, 0.45);
    try tips.draw(c, scene.lobby.clock, now, progress, message);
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
