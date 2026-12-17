//! Player-facing save actions. Keep a stable list while a confirmation is
//! pending. The store checks the identity again before touching the file.
const std = @import("std");
const slots = @import("../../saves/slots.zig");
const browser = @import("browser.zig");
const Action = browser.Action;
const Session = @import("../../presentation/platform/session.zig").Session;
const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;

fn getStore(scene: anytype) !slots.Store {
    return .{ .alloc = scene.mesh.allocator, .io = scene.io, .dir = scene.profile orelse return error.ProfileUnavailable };
}

pub fn close(scene: anytype) void {
    const b = &scene.ui.browser;
    scene.mesh.allocator.free(b.rows);
    b.* = .{ .park = b.park, .current = b.current, .title = b.title, .title_len = b.title_len };
    scene.ui.used = 0;
}

fn refresh(scene: anytype, backups: bool) !void {
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    const rows = try store.browse(if (backups) .backups else .current, &b.unsupported);
    b.backups = backups;
    store.alloc.free(b.rows);
    b.rows = rows;
    b.first = @min(b.first, ((rows.len -| 1) / browser.page_size) * browser.page_size);
    b.armed = null;
    scene.ui.used = 0;
}

fn manual(b: *const browser.Browser, rows: []const slots.Info) ?*const slots.Info {
    if (b.current == 0) return null;
    for (rows) |*row| {
        if (!row.backup and !row.damaged and row.kind == .manual and row.park == b.park and row.id == b.current) return row;
    }
    return null;
}

pub fn save(scene: anytype, kind: slots.Kind, replace: ?slots.Info, name: []const u8) !void {
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    if (scene.world.scenario.mission() or scene.world.scenario.status == .editing) {
        if (kind == .auto or kind == .exit) return;
        return error.ScenarioSaveDisabled;
    }
    const bytes = try scene.world.checkpoint(store.alloc);
    defer store.alloc.free(bytes);
    const row = try store.put(b.park, b.current, kind, replace, name, scene.session.summary(), bytes);
    if (kind == .manual) b.select(&row) else if (row.current == 0) b.select(null);
    if (b.mode != .closed) close(scene);
    scene.ui.message(switch (kind) {
        .auto => "Park autosaved",
        .quick => "Quick save complete",
        .manual, .exit => "Park saved",
    });
}

fn load(scene: anytype, row: slots.Info) !void {
    if (scene.ui.at_title) {
        scene.lobby.pending = .{ .slot = row };
        return;
    }
    const store = try getStore(scene);
    try scene.session.load(store, row);
    const b = &scene.ui.browser;
    b.resumePark(store, row, b.rows);
    close(scene);
    // Nothing owned by the old simulation (including text in journal events)
    // may be used after switching parks. Keep device preferences and GPU art.
    scene.walk = .{};
    scene.ui.map.deinit();
    scene.ui = .{ .browser = b.*, .awards = scene.ui.awards, .settings = scene.ui.settings, .seed = if (scene.world.catalog != null) scene.world.input.seed else null };
    scene.syncChallenge();
    scene.editor = .{};
    scene.cursor = null;
    scene.tools = null;
    scene.finances = null;
    scene.inspector = null;
    scene.roster = null;
    scene.graph_version = null;
    if (scene.models) |models| models.resetPark();
    const map = &@import("park").world.get().map;
    scene.orbit = Orbit.home(scene.world, @floatCast(map.cellSize() * @as(f64, @floatFromInt(map.n))));
    scene.just_loaded = true;
    scene.ui.message(if (row.backup) "Opened a backup as a separate park." else "Park loaded");
}

pub fn quickLoad(scene: anytype) !void {
    const b = &scene.ui.browser;
    if (b.mode == .open) {
        if (b.armed) |a| {
            if (a == .load and b.rows[a.load].kind == .quick and b.rows[a.load].park == b.park)
                return act(scene, a);
        }
    }
    try act(scene, .open);
    const store = try getStore(scene);
    for ([_]bool{ false, true }) |backup| {
        if (backup) try refresh(scene, true);
        for (b.rows, 0..) |row, i| {
            if (row.kind != .quick or row.park != b.park or row.damaged) continue;
            const bytes = store.read(row) catch |err| switch (err) {
                error.CorruptPark, error.DamagedSlot, error.UnknownParkVersion => continue,
                else => return err,
            };
            store.alloc.free(bytes);
            b.first = i / browser.page_size * browser.page_size;
            b.armed = .{ .load = i };
            var prompt: [96]u8 = undefined;
            const op = if (backup) @as([]const u8, "recover the previous") else "load the";
            scene.ui.message(try std.fmt.bufPrint(&prompt, "Press {s} again to {s} quick save.", .{ scene.ui.settings.label(.quick_load), op }));
            return;
        }
    }
    try refresh(scene, false);
    scene.ui.message("No usable quick save for this park.");
}

pub fn act(scene: anytype, action: Action) !void {
    const b = &scene.ui.browser;
    const armed = b.armed;
    b.armed = null;
    scene.ui.used = 0;
    switch (action) {
        .back => return close(scene),
        .next => if (b.first + browser.page_size < b.rows.len) {
            b.first += browser.page_size;
        },
        .previous => b.first -|= browser.page_size,
        .backups => {
            if (b.mode != .open) return;
            try refresh(scene, !b.backups);
            b.first = 0;
        },
        .save_as, .open, .save => {
            if (action == .save and b.current == 0)
                return save(scene, .manual, null, "My park");
            try refresh(scene, false);
            if (action == .save) {
                if (manual(b, b.rows)) |row| return save(scene, .manual, row.*, row.name());
                b.select(null);
                scene.ui.message("Original save unavailable. Choose a new name.");
            }
            b.mode = if (action == .open) .open else .save;
            b.first = 0;
            b.len = 0;
            scene.ui.menu = .game;
            scene.overlay = true;
        },
        .create => {
            const name = std.mem.trim(u8, b.buffer[0..b.len], " ");
            if (name.len == 0) return scene.ui.message("Enter a name for your park.");
            try save(scene, .manual, null, name);
        },
        .delete, .load, .overwrite, .export_save => |i| {
            if (i >= b.rows.len) return error.UnknownSlot;
            const row = b.rows[i];
            if (action != .export_save and !(scene.ui.at_title and action == .load) and (armed == null or !std.meta.eql(action, armed.?))) {
                b.armed = action;
                return;
            }
            const store = try getStore(scene);
            switch (action) {
                .load => try load(scene, row),
                .delete => {
                    try store.delete(row);
                    if (!row.backup and b.current == row.id) b.select(null);
                    try refresh(scene, b.backups);
                    scene.ui.message("Save deleted");
                },
                .overwrite => try save(scene, .manual, row, row.name()),
                .export_save => {
                    try Session.exportSave(store, row);
                    scene.ui.message(if (@import("../../../web/edition.zig").browser) "Downloading a copy of this park." else "Saved a copy in the exports folder.");
                },
                else => unreachable,
            }
        },
        .import_save => sdl.SDL_ShowOpenFileDialog(chosen, null, scene.window, &filters, 1, null, false),
    }
}

pub fn importSave(scene: anytype, path: []const u8) !void {
    if (scene.ui.browser.mode != .open) return;
    _ = try Session.importSave(try getStore(scene), path);
    try refresh(scene, false);
    scene.ui.browser.first = 0;
    scene.ui.message("Park imported. Choose Load to visit.");
}

pub fn report(scene: anytype, err: anyerror) void {
    scene.ui.browser.armed = null;
    std.log.warn("save browser: {s}", .{@errorName(err)});
    scene.ui.message(switch (err) {
        error.ProfileUnavailable => "Profile unavailable. Check folder permissions.",
        error.NoSpaceLeft => "The drive is full. Save failed.",
        error.AccessDenied => "Cannot access this file.",
        error.NotASave => "Choose a Zig park .save file.",
        error.UnknownParkVersion, error.UnsupportedSlotVersion => "Unsupported save version. File left unchanged.",
        error.NoUsableSaves => "No readable saves. Check Load and Backups.",
        error.ScenarioSaveDisabled => "Missions and the editor cannot save progress.",
        error.DesktopIsland => "Large and Huge parks need the desktop version.",
        error.StaleSlot => "Save changed. Reopen the list.",
        error.CorruptPark, error.DamagedSlot => "Damaged save. Try Load, then Backups.",
        error.FileNotFound => "File missing. Reopen the list.",
        else => "Could not use this save. Check the file.",
    });
}

pub fn typeName(b: *browser.Browser, text: []const u8) void {
    if (b.mode != .save) return;
    b.armed = null;
    const view = std.unicode.Utf8View.init(text) catch return;
    var chars = view.iterator();
    while (chars.nextCodepointSlice()) |bytes| {
        if (bytes[0] < 32 or bytes[0] == 127) continue;
        if (b.len + bytes.len > b.buffer.len) break;
        @memcpy(b.buffer[b.len..][0..bytes.len], bytes);
        b.len += bytes.len;
    }
}

pub fn backspace(b: *browser.Browser) void {
    b.armed = null;
    if (b.len == 0) return;
    b.len -= 1;
    while (b.len > 0 and b.buffer[b.len] & 0xc0 == 0x80) b.len -= 1;
}

// SDL may call back on a worker thread. Keep the dialog data alive until
// the event loop takes ownership and never touch the live world here.
const filters = [_]sdl.SDL_DialogFileFilter{.{ .name = "Dinosaur Park", .pattern = "save" }};
fn chosen(_: ?*anyopaque, paths: [*c]const [*c]const u8, _: c_int) callconv(.c) void {
    if (paths != null and paths[0] == null) return;
    var ev = std.mem.zeroes(sdl.SDL_Event);
    ev.user.type = sdl.SDL_EVENT_USER;
    ev.user.data1 = if (paths == null) null else sdl.SDL_strdup(paths[0]);
    if (!sdl.SDL_PushEvent(&ev)) sdl.SDL_free(ev.user.data1);
}

/// Create two named checkpoints. No normal save is overwritten and a full
/// disk during the second write leaves the player in the original park.
pub fn sandboxCopy(scene: anytype) !void {
    const w = scene.world;
    if (w.progress.mode != .park or w.scenario.id != .none or w.research == null) return error.NormalParkRequired;
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    const summary = scene.session.summary();
    const original = try w.checkpoint(store.alloc);
    defer store.alloc.free(original);
    const normal = try store.put(b.park, b.current, .manual, null, "Park before sandbox", summary, original);

    // Sandbox saves have no locked research section. Clear the borrowed
    // section too, otherwise a second checkpoint inherits the original.
    var studies = w.research.?;
    const input = w.input.research;
    const progress = w.progress;
    const story = w.story;
    const advisers = w.advisers;
    w.input.research = &.{};
    w.research = null;
    w.progress = .{ .mode = .sandbox };
    w.story = .{ .memory = story.memory };
    w.advisers = .{};
    errdefer {
        w.research = studies;
        w.input.research = input;
        w.progress = progress;
        w.story = story;
        w.advisers = advisers;
        b.select(&normal);
    }
    const bytes = try w.checkpoint(store.alloc);
    defer store.alloc.free(bytes);
    const row = try store.put(store.newId(), 0, .manual, null, "Sandbox copy", summary, bytes);
    studies.deinit();
    b.park = row.park;
    b.select(&row);
    scene.ui.panel = .none;
    scene.ui.scroll = 0;
    scene.ui.notice_ui = .{};
    scene.audio.hush();
}
