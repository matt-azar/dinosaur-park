//! Player-facing save actions. Keep a stable list while a confirmation is
//! pending. The store checks the identity again before touching the file.
const std = @import("std");
const slots = @import("../../saves/slots.zig");
const browser = @import("browser.zig");
const Action = browser.Action;
const Session = @import("../../presentation/platform/session.zig").Session;
const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const legacy = @import("../../import_park.zig");

fn getStore(scene: anytype) !slots.Store {
    // Every other use of the saves waits for an autosave still writing.
    settle(scene);
    return .{ .alloc = scene.mesh.allocator, .io = scene.io, .dir = scene.profile orelse return error.ProfileUnavailable };
}

/// The daily autosave: the park's bytes are taken in the frame, and the
/// rest (their digest, the scan of every save's header, reading back and
/// checking the previous autosave, two written and synced files) runs on a
/// worker, so the frame waits on neither the hash nor the disk. One at a
/// time, process-wide.
const Background = struct {
    thread: std.Thread = undefined,
    done: std.atomic.Value(bool) = .init(false),
    store: slots.Store,
    park: slots.Id,
    current: slots.Id,
    known: slots.Generations,
    summary: slots.Summary,
    bytes: []u8,
    result: anyerror!slots.Info = error.Pending,

    fn run(self: *Background) void {
        defer self.done.store(true, .release);
        const trace = @import("park").trace;
        trace.threadName("Autosave writer");
        const zone = trace.zone(@src(), "Autosave write");
        defer zone.end();
        @import("../../saves/save.zig").seal(self.bytes);
        self.result = self.store.saveVisit(self.park, self.current, &self.known, .auto, self.summary, self.bytes);
    }
};
var background: ?*Background = null;

/// Start an autosave. A platform without threads writes it at once.
pub fn autosave(scene: anytype) !void {
    if (@import("builtin").single_threaded) return save(scene, .auto, null, "");
    if (scene.world.scenario.mission() or scene.world.scenario.status == .editing) return;
    const zone = @import("park").trace.zone(@src(), "Autosave checkpoint");
    defer zone.end();
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    // Sealed by the worker: the digest is most of a checkpoint's cost.
    const bytes = try scene.world.checkpointOpen(store.alloc);
    const job = store.alloc.create(Background) catch |err| {
        store.alloc.free(bytes);
        return err;
    };
    job.* = .{ .store = store, .park = b.park, .current = b.current, .known = b.known, .summary = scene.session.summary(), .bytes = bytes };
    job.thread = std.Thread.spawn(.{}, Background.run, .{job}) catch {
        store.alloc.destroy(job);
        store.alloc.free(bytes);
        return save(scene, .auto, null, "");
    };
    background = job;
    if (b.mode != .closed) close(scene);
}

/// Finish an autosave once its worker is done (each frame), with the same
/// bookkeeping and message as a save written in the frame.
pub fn poll(scene: anytype) void {
    const job = background orelse return;
    if (job.done.load(.acquire)) settle(scene);
}

/// Wait for an autosave still writing, then finish it.
pub fn settle(scene: anytype) void {
    const job = background orelse return;
    background = null;
    job.thread.join();
    const a = job.store.alloc;
    defer {
        a.free(job.bytes);
        a.destroy(job);
    }
    const row = job.result catch |err| return report(scene, err);
    const b = &scene.ui.browser;
    // Leaving the park while it wrote: only the file matters.
    if (scene.ui.at_title or b.park != job.park) return;
    const separate = row.park != b.park;
    if (separate) b.known = .{};
    b.park = row.park;
    b.known.remember(row);
    if (row.current == 0) b.select(null);
    scene.ui.message(if (separate) "The original save changed. Saved as a separate park." else "Park autosaved");
}

pub fn close(scene: anytype) void {
    const b = &scene.ui.browser;
    scene.mesh.allocator.free(b.rows);
    b.* = .{ .park = b.park, .current = b.current, .known = b.known, .title = b.title, .title_len = b.title_len };
    scene.ui.used = 0;
}

fn refresh(scene: anytype) !void {
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    var rows = try store.browse(&b.unsupported);
    errdefer store.alloc.free(rows);
    if (b.mode == .save) {
        // The autosave can be loaded or exported, never overwritten by
        // hand. Keep it out of the Save As choices.
        var kept: usize = 0;
        for (rows) |row| {
            if (row.kind == .auto or row.kind == .exit) continue;
            rows[kept] = row;
            kept += 1;
        }
        rows = try store.alloc.realloc(rows, kept);
        b.suggestion = try slots.suggest(store.alloc, rows, b.parentName(rows));
    }
    b.dates = .init(store.io);
    b.old_parks = if (scene.ui.at_title and b.mode == .open) blk: {
        const found = oldParks(scene, store) catch break :blk 0;
        defer freeOld(store.alloc, found);
        break :blk @intCast(@min(found.len, std.math.maxInt(u16)));
    } else 0;
    store.alloc.free(b.rows);
    b.rows = rows;
    b.first = @min(b.first, ((rows.len -| 1) / browser.page_size) * browser.page_size);
    b.armed = null;
    scene.ui.used = 0;
}

pub fn save(scene: anytype, kind: slots.Kind, replace: ?slots.Info, name: []const u8) !void {
    const zone = @import("park").trace.zone(@src(), "Save in frame");
    defer zone.end();
    const store = try getStore(scene);
    const b = &scene.ui.browser;
    if (scene.world.scenario.mission() or scene.world.scenario.status == .editing) {
        if (kind == .auto or kind == .exit) return;
        return error.ScenarioSaveDisabled;
    }
    const bytes = try scene.world.checkpoint(store.alloc);
    defer store.alloc.free(bytes);
    const row = if (replace) |target|
        try store.overwriteManual(b.park, target, scene.session.summary(), bytes)
    else if (name.len != 0)
        try store.put(b.park, b.current, kind, null, name, scene.session.summary(), bytes)
    else
        try store.saveVisit(b.park, b.current, &b.known, kind, scene.session.summary(), bytes);
    const separate = row.park != b.park;
    if (separate) b.known = .{};
    b.park = row.park;
    b.known.remember(row);
    if (kind == .manual) b.select(&row) else if (row.current == 0) b.select(null);
    if (b.mode != .closed) close(scene);
    var note: [slots.name_limit + 32]u8 = undefined;
    scene.ui.message(if (separate) "The original save changed. Saved as a separate park." else switch (kind) {
        .auto => "Park autosaved",
        .quick => "Quick save complete",
        .manual => try std.fmt.bufPrint(&note, "Park saved as \"{s}\".", .{row.name()}),
        .exit => "Park saved",
    });
}

fn load(scene: anytype, row: slots.Info) !void {
    if (scene.ui.at_title) {
        scene.lobby.pending = .{ .slot = row };
        return;
    }
    const store = try getStore(scene);
    try scene.session.load(store, row);
    scene.audio.leavePark();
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
    scene.ui.message(if (b.park != row.park) "Opened an earlier save as a separate park." else "Park loaded");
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
    for (b.rows, 0..) |row, i| {
        if (row.kind != .quick or row.park != b.park or row.damaged or !@import("../../web/edition.zig").playable(row.cells)) continue;
        const bytes = store.read(row) catch |err| switch (err) {
            error.CorruptPark, error.DamagedSlot, error.UnknownParkVersion => continue,
            else => return err,
        };
        store.alloc.free(bytes);
        b.first = i / browser.page_size * browser.page_size;
        b.armed = .{ .load = i };
        var prompt: [96]u8 = undefined;
        scene.ui.message(try std.fmt.bufPrint(&prompt, "Press {s} again to load the quick save.", .{scene.ui.settings.label(.quick_load)}));
        return;
    }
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
        .save => return save(scene, .manual, null, ""),
        .save_as, .open => {
            const previous = b.mode;
            b.mode = if (action == .open) .open else .save;
            errdefer b.mode = previous;
            try refresh(scene);
            b.first = 0;
            b.len = 0;
            if (!scene.ui.at_title) scene.ui.menu = .game;
            scene.overlay = true;
        },
        .cancel_overwrite => {},
        .overwrite, .confirm_overwrite, .new_copy => |i| {
            if (i >= b.rows.len) return error.UnknownSlot;
            const row = b.rows[i];
            if (!b.canOverwrite(&row)) return error.ProtectedSlot;
            if (action == .overwrite) {
                b.armed = action;
                return;
            }
            if (armed == null or armed.? != .overwrite or armed.?.overwrite != i) return;
            if (action == .new_copy) {
                if (b.typedSlot() == i) try save(scene, .manual, null, b.buffer[0..b.len]);
            } else try save(scene, .manual, row, "");
        },
        .create => {
            // Enter and New Save reveal the matching slot, never silently
            // replace it or create a numbered duplicate on a second press.
            if (b.typedSlot()) |i| {
                if (!b.canOverwrite(&b.rows[i])) return error.ProtectedSlot;
                b.first = @min(i, b.rows.len -| browser.page_size);
                b.armed = .{ .overwrite = i };
                return;
            }
            const name = std.mem.trim(u8, b.buffer[0..b.len], " ");
            // Pass the base rather than the numbered preview. The store
            // checks for conflicts again under the cross-process lock.
            try save(scene, .manual, null, if (name.len == 0) b.parentName(b.rows) else name);
        },
        .delete, .load, .export_save => |i| {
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
                    if (b.current == row.id) b.select(null);
                    try refresh(scene);
                    scene.ui.message("Save deleted");
                },
                .export_save => {
                    if (comptime @hasDecl(sdl, "SDL_ShowSaveFileDialog")) {
                        try @import("save_dialog.zig").begin(scene.window, row, scene.export_folder);
                    } else try fallbackExport(scene, store, row);
                },
                else => unreachable,
            }
        },
        .import_old => try importOld(scene),
        .import_save => sdl.SDL_ShowOpenFileDialog(chosen, null, scene.window, &filters, 1, null, false),
    }
}

fn fallbackExport(scene: anytype, store: slots.Store, row: slots.Info) !void {
    var path: [80]u8 = undefined;
    var note: [160]u8 = undefined;
    const file = try Session.exportSave(store, row, &path);
    const message = if (@import("../../web/edition.zig").browser) "Downloading {s}" else "No file picker available. Saved to exports/{s}";
    scene.ui.message(try std.fmt.bufPrint(&note, message, .{file}));
}

pub fn selectedFile(scene: anytype, event: *const sdl.SDL_Event) !void {
    if (comptime @hasDecl(sdl, "SDL_ShowSaveFileDialog")) {
        const dialog = @import("save_dialog.zig");
        if (event.user.code == dialog.code) {
            const request: *dialog.Pending = @ptrCast(@alignCast(event.user.data1 orelse return error.InvalidArguments));
            defer request.release();
            const store = try getStore(scene);
            const path = request.selected orelse return fallbackExport(scene, store, request.row);
            try Session.exportSelected(store, request.row, path);
            var message: [slots.name_limit + 36]u8 = undefined;
            scene.ui.message(try std.fmt.bufPrint(&message, "Exported “{s}”.", .{request.row.name()}));
            return;
        }
    }
    if (event.user.data1) |path| {
        defer sdl.SDL_free(path);
        try importSave(scene, std.mem.span(@as([*:0]const u8, @ptrCast(path))));
    } else scene.ui.message("Drop a .save file here to import it.");
}

pub fn importSave(scene: anytype, path: []const u8) !void {
    if (scene.ui.browser.mode == .closed) return;
    // Native file drops can bypass the chooser's pattern. Match the browser
    // and reject unrelated files before opening or allocating their contents.
    if (!std.ascii.endsWithIgnoreCase(path, ".save")) return error.NotASave;
    const imported = try Session.importSave(try getStore(scene), path);
    try refresh(scene);
    scene.ui.browser.first = 0;
    var note: [slots.name_limit + 48]u8 = undefined;
    const hint: []const u8 = if (scene.ui.browser.mode == .open) " Choose Load to visit." else "";
    scene.ui.message(try std.fmt.bufPrint(&note, "Imported as \"{s}\".{s}", .{ imported.name(), hint }));
}

/// Which of 0.3's saves this profile has already been offered: one line
/// a file, its name and size, so a save 0.3 wrote again is offered again.
const old_record = "imported-0.3.txt";
const OldSave = struct { name: []u8, size: u64 };

fn freeOld(alloc: std.mem.Allocator, found: []OldSave) void {
    for (found) |f| alloc.free(f.name);
    alloc.free(found);
}

/// 0.3 parks and reserves in the old saves folder not yet brought over.
fn oldParks(scene: anytype, store: slots.Store) ![]OldSave {
    if (comptime @import("../../web/edition.zig").browser) return &.{};
    const folder = scene.legacy orelse return &.{};
    const done = store.dir.readFileAlloc(store.io, old_record, store.alloc, .limited(1 << 20)) catch |err| switch (err) {
        error.FileNotFound => try store.alloc.dupe(u8, ""),
        else => return err,
    };
    defer store.alloc.free(done);
    var dir = try folder.openDir(store.io, ".", .{ .iterate = true });
    defer dir.close(store.io);
    var found: std.ArrayList(OldSave) = .empty;
    errdefer {
        for (found.items) |f| store.alloc.free(f.name);
        found.deinit(store.alloc);
    }
    var it = dir.iterate();
    while (try it.next(store.io)) |entry| {
        if (entry.kind != .file or !legacy.offered(entry.name)) continue;
        const stat = dir.statFile(store.io, entry.name, .{}) catch continue;
        var key: [std.Io.Dir.max_name_bytes + 24]u8 = undefined;
        const line = std.fmt.bufPrint(&key, "{s}\t{d}", .{ entry.name, stat.size }) catch continue;
        var lines = std.mem.splitScalar(u8, done, '\n');
        const seen = while (lines.next()) |l| {
            if (std.mem.eql(u8, l, line)) break true;
        } else false;
        if (seen) continue;
        const name = try store.alloc.dupe(u8, entry.name);
        found.append(store.alloc, .{ .name = name, .size = stat.size }) catch |err| {
            store.alloc.free(name);
            return err;
        };
    }
    const list = try found.toOwnedSlice(store.alloc);
    std.mem.sort(OldSave, list, {}, struct {
        fn less(_: void, x: OldSave, y: OldSave) bool {
            return std.mem.order(u8, x.name, y.name) == .lt;
        }
    }.less);
    return list;
}

/// Convert each 0.3 save not yet brought over into a named save of its own.
/// Only at the title: the conversion builds the park in the native world.
fn importOld(scene: anytype) !void {
    if (!scene.ui.at_title) return;
    const store = try getStore(scene);
    const alloc = store.alloc;
    const folder = scene.legacy orelse return;
    const found = try oldParks(scene, store);
    defer freeOld(alloc, found);
    var record: std.ArrayList(u8) = .empty;
    defer record.deinit(alloc);
    const before = store.dir.readFileAlloc(store.io, old_record, alloc, .limited(1 << 20)) catch try alloc.dupe(u8, "");
    defer alloc.free(before);
    try record.appendSlice(alloc, before);
    var brought: usize = 0;
    var refused: usize = 0;
    var note: [96]u8 = undefined;
    defer {
        // Refresh even after a failure part way, so the saves already
        // written are listed and not offered again.
        refresh(scene) catch {};
        scene.ui.browser.first = 0;
    }
    for (found) |file| {
        const json = try folder.readFileAlloc(store.io, file.name, alloc, .limited(64 * 1024 * 1024));
        defer alloc.free(json);
        if (legacy.convert(alloc, json)) |result| {
            defer alloc.free(result.bytes);
            defer alloc.free(result.name);
            // A failure to write (a full drive) stops here and keeps the
            // save on offer. Only a save that came over or that the
            // converter refuses is recorded.
            _ = try store.put(store.newId(), 0, .manual, null, try oldName(&note, result.name, file.name), result.summary, result.bytes);
            brought += 1;
        } else |err| switch (err) {
            error.OutOfMemory => return err,
            else => {
                std.log.warn("0.3 save {s} not brought over: {s}", .{ file.name, @errorName(err) });
                refused += 1;
            },
        }
        // Record each one at once: a later failure must not bring it over twice.
        try record.print(alloc, "{s}\t{d}\n", .{ file.name, file.size });
        try store.dir.writeFile(store.io, .{ .sub_path = old_record, .data = record.items });
    }
    const plural: []const u8 = if (brought == 1) "" else "s";
    scene.ui.message(if (refused == 0)
        try std.fmt.bufPrint(&note, "Brought over {d} save{s} from 0.3.", .{ brought, plural })
    else
        try std.fmt.bufPrint(&note, "Brought over {d} save{s} from 0.3. {d} could not be read.", .{ brought, plural, refused }));
}

/// "<0.3 name> (0.3)", the name cut on a character so the suffix fits the
/// save list's title length.
fn oldName(buf: []u8, saved: []const u8, file: []const u8) ![]const u8 {
    const base = if (saved.len > 0) saved else file[0 .. file.len - 5];
    var view = (std.unicode.Utf8View.init(base) catch return std.fmt.bufPrint(buf, "{s} (0.3)", .{file[0..@min(file.len - 5, slots.title_chars - 6)]})).iterator();
    var end: usize = 0;
    var chars: usize = 0;
    while (view.nextCodepointSlice()) |part| {
        if (chars == slots.title_chars - 6 or end + part.len > buf.len - 6) break;
        end += part.len;
        chars += 1;
    }
    return std.fmt.bufPrint(buf, "{s} (0.3)", .{base[0..end]});
}

pub fn report(scene: anytype, err: anyerror) void {
    scene.ui.browser.armed = null;
    std.log.warn("save browser: {s}", .{@errorName(err)});
    scene.ui.message(switch (err) {
        error.ProfileUnavailable => "Profile unavailable. Check folder permissions.",
        error.NoSpaceLeft => "The drive is full. Save failed.",
        error.AccessDenied => "Cannot access this file.",
        error.NotASave => "Choose a Dinosaur Park .save file.",
        error.UnknownParkVersion, error.UnsupportedSlotVersion => "Unsupported save version. File left unchanged.",
        error.NoUsableSaves => "No readable saves. Check Load.",
        error.ScenarioSaveDisabled => "Missions and the editor cannot save progress.",
        error.DesktopIsland => "Large and Huge parks need the desktop version.",
        error.StaleSlot => "Save changed. Reopen the list.",
        error.ProtectedSlot => "Choose a different save name.",
        error.CorruptPark, error.DamagedSlot => "Damaged save. Try another in Load.",
        error.FileNotFound => "File missing. Reopen the list.",
        error.PathAlreadyExists => "That export already exists. Choose another file name.",
        else => "Could not use this save. Check the file.",
    });
}

pub fn typeName(b: *browser.Browser, text: []const u8) void {
    if (b.mode != .save) return;
    b.armed = null;
    const view = std.unicode.Utf8View.init(text) catch return;
    var chars = view.iterator();
    var count = std.unicode.utf8CountCodepoints(b.buffer[0..b.len]) catch return;
    while (chars.nextCodepointSlice()) |bytes| {
        if (bytes[0] < 32 or bytes[0] == 127) continue;
        if (count >= slots.title_chars or b.len + bytes.len > b.buffer.len) break;
        count += 1;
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
    try saveSandbox(scene);
    scene.audio.hush();
}

fn saveSandbox(scene: anytype) !void {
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
    var story = w.story;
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
    story.deinit(w.allocator);
    b.park = row.park;
    b.known = .{};
    b.select(&row);
    scene.ui.panel = .none;
    scene.ui.scroll = 0;
    scene.ui.notice_ui = .{};
}

test "Save As suggests the active manual park and edits whole UTF-8 characters" {
    const t = std.testing;
    var b: browser.Browser = .{ .mode = .save, .park = 3 };
    var parent: slots.Info = .{ .id = 7, .park = b.park, .used = 8 };
    @memcpy(parent.label[0..parent.used], "Fern Bay");
    const rows = [_]slots.Info{parent};
    try t.expectEqualStrings("My park", b.parentName(&rows));
    b.select(&parent);
    try t.expectEqualStrings("Fern Bay", b.parentName(&rows));
    const preview = try slots.suggest(t.allocator, &rows, b.parentName(&rows));
    try t.expectEqualStrings("Fern Bay 2", preview.name());
    const lead = @as([38]u8, @splat('e')) ++ "é".*;
    typeName(&b, &lead);
    typeName(&b, "🦕!");
    try t.expectEqualStrings(&(lead ++ "🦕".*), b.buffer[0..b.len]);
    backspace(&b);
    typeName(&b, "!");
    try t.expectEqualStrings(&(lead ++ "!".*), b.buffer[0..b.len]);
}

fn fileButton(ui: *const @import("../hud/hud.zig").Ui, action: Action) !@import("../hud/hud.zig").Rect {
    for (ui.hits[0..ui.used]) |hit| {
        if (hit.action == .file and std.meta.eql(hit.action.file, action)) return hit.rect;
    }
    return error.MissingButton;
}

test "Save As asks before overwrite and keeps the selected name" {
    const t = std.testing;
    const hud = @import("../hud/hud.zig");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    defer @import("park").world.shutdown();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const initial = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
    var session = Session{
        .source = initial.bytes,
        .world = try @import("../../game/simulation/simulation.zig").Simulation.init(try @import("../../saves/format.zig").Capture.parse(initial.bytes), t.allocator),
    };
    defer session.deinit();
    var scene = @import("../../view.zig").Scene{
        .world = &session.world,
        .session = &session,
        .window = null,
        .io = t.io,
        .profile = tmp.dir,
        .orbit = Orbit.home(&session.world, 256),
        .renderer = undefined,
        .width = 900,
        .height = 580,
        .mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    defer close(&scene);
    const store = try getStore(&scene);
    const b = &scene.ui.browser;
    b.park = store.newId();
    const old = try store.put(store.newId(), 0, .manual, null, "Fern Bay", session.summary(), initial.bytes);
    try session.world.step();
    try act(&scene, .save_as);
    const canvas = hud.Canvas{ .ui = &scene.ui, .mesh = &scene.mesh, .width = 900, .height = 580 };
    try browser.draw(canvas);
    const button = try fileButton(&scene.ui, .{ .overwrite = 0 });
    try act(&scene, .{ .overwrite = 0 });
    scene.mesh.clear();
    try browser.draw(canvas);
    const confirm = try fileButton(&scene.ui, .{ .confirm_overwrite = 0 });
    try t.expect(confirm.x >= button.x + button.w);
    _ = try fileButton(&scene.ui, .cancel_overwrite);
    try act(&scene, .cancel_overwrite);
    try act(&scene, .{ .confirm_overwrite = 0 });
    try t.expectEqual(0, b.current);
    const saved = try store.read(old);
    defer t.allocator.free(saved);
    try t.expectEqualSlices(u8, initial.bytes, saved);

    typeName(b, " fern  BAY ");
    try t.expectEqual(null, b.typedSlot());
    b.len = 0;
    typeName(b, " fern BAY ");
    try t.expectEqual(0, b.typedSlot().?);
    try act(&scene, .create);
    try act(&scene, .create);
    try t.expectEqual(0, b.current);
    try t.expectEqual(0, b.armed.?.overwrite);
    try act(&scene, .{ .confirm_overwrite = 0 });
    try t.expectEqual(old.id, b.current);
    try t.expectEqualStrings("Fern Bay", b.title[0..b.title_len]);
    try act(&scene, .open);
    try t.expectEqual(1, b.rows.len);
    try t.expectEqual(b.park, b.rows[0].park);
    try t.expectEqual(1, b.rows[0].tick);
    try t.expect(b.known.matches(b.rows[0]));

    try act(&scene, .save_as);
    typeName(b, "Fern Bay");
    try act(&scene, .create);
    try act(&scene, .{ .new_copy = 0 });
    try t.expect(b.current != old.id);
    try t.expectEqualStrings("Fern Bay 2", b.title[0..b.title_len]);
}

test "research-story journal keeps incident details through sandbox conversion and reload" {
    const t = std.testing;
    const hud = @import("../hud/hud.zig");
    const story = @import("../../game/missions/story.zig");
    const display = @import("../../presentation/story.zig");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    defer @import("park").world.shutdown();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const initial = try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park);
    var session = Session{
        .source = initial.bytes,
        .world = try @import("../../game/simulation/simulation.zig").Simulation.init(try @import("../../saves/format.zig").Capture.parse(initial.bytes), t.allocator),
    };
    defer session.deinit();
    const sim = &session.world;
    var scene = @import("../../view.zig").Scene{
        .world = sim,
        .session = &session,
        .window = null,
        .io = t.io,
        .profile = tmp.dir,
        .orbit = Orbit.home(sim, 256),
        .renderer = undefined,
        .width = 900,
        .height = 580,
        .mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator),
    };
    defer scene.mesh.deinit();
    defer close(&scene);
    const store = try getStore(&scene);
    scene.ui.browser.park = store.newId();
    try story.journalDetail(sim, .lost, 1, 0, "Hazel 🦕");
    for (1..256) |i| try story.journal(sim, .closer, @intCast(i));
    var encoded = std.Io.Writer.Allocating.init(t.allocator);
    defer encoded.deinit();
    try sim.story.write(&encoded.writer);
    try t.expectEqualStrings("STY1", encoded.written()[0..4]);
    try sim.submit(.{ .story = .read });
    try t.expectEqual(0, sim.story.unread);
    for (256..513) |i| try story.journalDetail(sim, .lost_again, @intCast(i), 0, "Juniper");
    try t.expectEqual(513, sim.story.written);
    try t.expectEqual(257, sim.story.unread);
    const before = try sim.digest(t.allocator);
    try saveSandbox(&scene);
    try t.expect(sim.progress.mode == .sandbox and sim.story.written == 0);
    const rows = try store.list();
    defer store.alloc.free(rows);
    try t.expectEqual(2, rows.len);
    for (rows) |row| {
        if (!std.mem.eql(u8, row.name(), "Park before sandbox")) continue;
        try session.load(store, row);
        try t.expectEqual(before, try sim.digest(t.allocator));
        try t.expectEqualStrings("STY3", sim.input.story[0..4]);
        try t.expectEqual(513, sim.story.written);
        try t.expectEqual(257, sim.story.unread);
        try t.expect(sim.story.recorded(.lost) and sim.story.recorded(.lost_again));
        var note: [512]u8 = undefined;
        try t.expect(std.mem.startsWith(u8, try sim.story.caption(0, &note), "Hazel 🦕 was gone"));
        try t.expect(std.mem.startsWith(u8, try sim.story.caption(256, &note), "Juniper is gone"));
        try t.expectEqual(512, sim.story.at(512).number);
        // A truncated continuation must reject cleanly, including its allocations.
        const saved = sim.input.story;
        try t.expectError(error.EndOfStream, story.State.restore(t.allocator, saved[0 .. saved.len - 1], sim.catalog.?.data(), sim.time.tick));
        const canvas = hud.Canvas{ .ui = &scene.ui, .mesh = &scene.mesh, .width = 900, .height = 580 };
        var end: u32 = 513;
        while (true) {
            scene.ui.used = 0;
            scene.mesh.clear();
            try display.journal(canvas, sim);
            if (end <= 48) break;
            end -= 48;
            for (scene.ui.hits[0..scene.ui.used]) |hit| {
                if (hit.action != .story_ui or hit.action.story_ui != .journal_end or hit.action.story_ui.journal_end != end) continue;
                _ = try display.click(&scene.ui, sim, hit.action.story_ui);
                break;
            } else return error.OlderButtonMissing;
            try t.expectEqual(end, scene.ui.story_ui.journal_end);
        }
        return;
    }
    return error.MissingPark;
}
