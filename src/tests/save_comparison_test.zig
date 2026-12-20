//! End-to-end checks against 0.3.1, always in disposable profiles.
//! Keep a real store and restore whole maps through the same Session used by the viewer.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const slots = @import("../saves/slots.zig");
const island = @import("../world/island.zig");
const Catalog = @import("../integration/catalog.zig").Catalog;
const title = @import("../ui/management/title.zig");
const browser = @import("../ui/management/browser.zig");
const files = @import("../ui/management/filing.zig");
const Session = @import("../presentation/platform/session.zig").Session;
const Scene = @import("../view.zig").Scene;

fn fresh(seed: u64, mode: island.Mode) ![]u8 {
    defer park.world.shutdown();
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    return (try island.start(t.allocator, &catalog, seed, 128, mode, if (mode == .reserve) .empty else .normal)).bytes;
}

fn damage(dir: std.Io.Dir, row: slots.Info) !void {
    // Damage the payload's own checksum while preserving all menu metadata.
    const file = try dir.openFile(t.io, &slots.filename(row.id), .{ .mode = .write_only });
    defer file.close(t.io);
    try file.writePositionalAll(t.io, &.{row.digest[31] ^ 1}, try file.length(t.io) - 1);
}

const Meter = struct {
    threadlocal var bodies: usize = 0;

    fn read(ctx: ?*anyopaque, file: std.Io.File, data: []const []u8, offset: u64) std.Io.File.ReadPositionalError!usize {
        const n = try t.io.vtable.fileReadPositional(ctx, file, data, offset);
        if (n > 1024) bodies += 1;
        return n;
    }
};

// Called by the viewer test so Continue goes through its real launch path.
pub fn continueVisit(comptime launch: anytype, comptime LoadResult: type) !void {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var vtable = t.io.vtable.*;
    vtable.fileReadPositional = Meter.read;
    var io = t.io;
    io.vtable = &vtable;
    const store = slots.Store{ .io = io, .alloc = t.allocator, .dir = tmp.dir };
    const first = try fresh(1202, .park);
    defer t.allocator.free(first);
    const second = try fresh(1743, .reserve);
    defer t.allocator.free(second);
    var lobby = title.State{};
    defer lobby.deinit(t.allocator);
    try lobby.refresh(store);
    try t.expect(lobby.latest == null);
    const normal = slots.Summary{ .cells = 128, .guests = 0, .animals = 0 };
    for (0..13) |_| _ = try store.put(store.newId(), 0, .manual, null, "My park", normal, first);
    const older = try store.put(store.newId(), 0, .manual, null, "Fern Bay", normal, first);
    const quick = try store.put(store.newId(), 0, .quick, null, "", .{ .cells = 128, .guests = 0, .animals = 0, .details = .{ .day = 1, .cash = 0, .reserve = true } }, second);
    Meter.bodies = 0;
    try lobby.refresh(store);
    try t.expectEqual(quick.id, lobby.latest.?.id);
    try t.expect(lobby.latest.?.details().?.reserve);
    try t.expectEqual(1, Meter.bodies);
    try damage(tmp.dir, quick);
    try t.expectError(error.CorruptPark, store.read(quick));
    Meter.bodies = 0;
    try lobby.refresh(store);
    const reads = Meter.bodies;

    // This request path uses only the allocator and file interface.
    const init = std.process.Init{ .io = io, .gpa = t.allocator, .minimal = undefined, .arena = undefined, .environ_map = undefined, .preopens = undefined };
    var selection = browser.Browser{};
    var result: LoadResult = .current;
    defer park.world.shutdown();
    var visit = try launch(init, .{ .path = "--continue" }, tmp.dir, &selection, &result);
    defer visit.deinit();
    try t.expectEqual(.earlier, result);
    try t.expectEqual(older.id, selection.current);
    try t.expectEqual(1202, visit.world.input.seed);
    try t.expectEqual(selection.current, lobby.latest.?.id);
    try t.expectEqualStrings("Fern Bay", lobby.latest.?.name());
    try t.expectEqual(2, reads);
}

const Orbit = @import("../presentation/rendering/camera.zig").Orbit;
const Mesh = @import("../presentation/rendering/mesh.zig").Mesh;
const keys = @import("../presentation/rendering/gpu.zig").sdl;
const economy = @import("../game/economy/economy.zig");

pub fn sessionAt(seed: u64, before_midnight: bool) !Session {
    var catalog = try Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const tick = if (before_midnight) economy.dayTicks(catalog.data()) - 1 else 0;
    const initial = try island.startAt(t.allocator, &catalog, seed, 128, .park, .normal, tick);
    errdefer t.allocator.free(initial.bytes);
    return .{
        .source = initial.bytes,
        .world = try @import("../game/simulation/simulation.zig").Simulation.init(try @import("../saves/format.zig").Capture.parse(initial.bytes), t.allocator),
    };
}

pub fn open(store: slots.Store, session: *Session, identity: ?browser.Browser) !*Scene {
    const scene = try t.allocator.create(Scene);
    scene.* = .{
        .world = &session.world,
        .session = session,
        .window = null,
        .io = store.io,
        .profile = store.dir,
        .orbit = Orbit.home(&session.world, 256),
        .renderer = undefined,
        .width = 900,
        .height = 580,
        .mesh = Mesh.init(t.allocator),
    };
    scene.ui.browser = identity orelse .{ .park = store.newId() };
    return scene;
}

pub fn close(scene: *Scene) void {
    files.settle(scene);
    files.close(scene);
    scene.ui.map.deinit();
    scene.lobby.deinit(t.allocator);
    scene.mesh.deinit();
    t.allocator.destroy(scene);
}

fn rowIn(rows: []const slots.Info, id: slots.Id, kind: slots.Kind) !slots.Info {
    for (rows) |row| if (row.park == id and row.kind == kind) return row;
    return error.MissingSlot;
}

fn midnight(scene: *Scene) !void {
    const day = economy.dayTicks(scene.world.catalog.?.data());
    try t.expectEqual(day - 1, scene.world.time.tick);
    scene.ui.menu = null;
    scene.world.time.paused = false;
    scene.world.time.speed = 4;
    _ = try scene.advance(1.0 / 30.0, 33_333_334, .interactive, 0);
    files.settle(scene);
    try t.expect(scene.world.time.tick >= day);
    try t.expectEqual(2, scene.world.economy.?.day);
}

fn namePark(scene: *Scene, name: []const u8) !void {
    try files.act(scene, .save_as);
    files.typeName(&scene.ui.browser, name);
    try files.act(scene, .create);
}

fn continueGame(comptime launch: anytype, comptime LoadResult: type, store: slots.Store, selection: *browser.Browser, expected: LoadResult) !Session {
    const init = std.process.Init{ .io = store.io, .gpa = t.allocator, .minimal = undefined, .arena = undefined, .environ_map = undefined, .preopens = undefined };
    var result: LoadResult = .current;
    var visit = try launch(init, .{ .path = "--continue" }, store.dir, selection, &result);
    errdefer visit.deinit();
    try t.expectEqual(expected, result);
    return visit;
}

// Use only the store between launches. An old Scene, browser or world should
// never be keeping a successful resume alive.
pub fn roundTrip(comptime launch: anytype, comptime LoadResult: type, comptime leave: anytype) !void {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = slots.Store{ .io = t.io, .alloc = t.allocator, .dir = tmp.dir };
    const first: slots.Id = blk: {
        defer park.world.shutdown();
        var session = try sessionAt(1202, true);
        defer session.deinit();
        const scene = try open(store, &session, null);
        defer close(scene);
        session.world.economy.?.record(.{ .category = .construction, .amount = 126544 }, &session.world.events, session.world.time.tick, 0);
        try t.expectEqual(123456, session.world.economy.?.cash);
        scene.ui.settings.autosave = true;
        try midnight(scene);
        try namePark(scene, "Fern Bay");
        try t.expect(try scene.keyboard(keys.SDLK_F5));
        try t.expect(leave(scene));
        const rows = try store.browse(.current, null);
        defer t.allocator.free(rows);
        const id = scene.ui.browser.park;
        try t.expectEqual(4, rows.len);
        try t.expectEqualStrings("Autosave: unsaved park", (try rowIn(rows, id, .auto)).name());
        try t.expectEqualStrings("Fern Bay", (try rowIn(rows, id, .manual)).name());
        try t.expectEqual(scene.ui.browser.current, (try rowIn(rows, id, .quick)).current);
        break :blk id;
    };
    var second: slots.Id = undefined;
    var selected: slots.Id = undefined;
    var expected: [32]u8 = undefined;
    var summary: slots.Summary = undefined;
    var tick: u64 = undefined;
    {
        defer park.world.shutdown();
        var session = try sessionAt(1743, true);
        defer session.deinit();
        const scene = try open(store, &session, null);
        defer close(scene);
        const b = &scene.ui.browser;
        second = b.park;
        try t.expect(first != second);
        session.world.economy.?.record(.{ .category = .construction, .amount = 15433 }, &session.world.events, session.world.time.tick, 0);
        try t.expectEqual(234567, session.world.economy.?.cash);
        try namePark(scene, "fern bay");
        const collision = b.armed.?.overwrite;
        try t.expectEqual(first, b.rows[collision].park);
        try files.act(scene, .cancel_overwrite);
        try files.act(scene, .{ .confirm_overwrite = collision });
        try t.expectEqual(0, b.current);
        try files.act(scene, .create);
        try files.act(scene, .{ .new_copy = collision });
        try t.expectEqualStrings("fern bay 2", b.title[0..b.title_len]);
        selected = b.current;
        try t.expect(try scene.keyboard(keys.SDLK_F5));
        scene.ui.settings.autosave = true;
        try midnight(scene);
        try t.expect(try scene.activate(.menu));
        try t.expect(try scene.activate(.{ .menu_action = .confirm_quit }));
        try t.expect(try scene.keyboard(keys.SDLK_ESCAPE));
        try t.expect(!scene.ui.menu_nav.quitting and !scene.returning);
        try t.expect(try scene.activate(.{ .menu_action = .confirm_quit }));
        try t.expect(!try scene.activate(.to_title));
        try t.expect(scene.returning and leave(scene));
        summary = session.summary();
        expected = try session.world.digest(t.allocator);
        tick = session.world.time.tick;
        const rows = try store.browse(.current, null);
        defer t.allocator.free(rows);
        try t.expectEqual(8, rows.len);
        try t.expectEqual(second, rows[0].park);
        try t.expectEqual(.exit, rows[0].kind);
        try t.expectEqualStrings("Autosave: fern bay 2", (try rowIn(rows, second, .auto)).name());
        try t.expectEqual(tick, (try rowIn(rows, second, .auto)).tick);
        try t.expectEqual(1, (try rowIn(rows, second, .quick)).details().?.day);
        try t.expectEqual(2, (try rowIn(rows, second, .exit)).details().?.day);
    }
    var imported: slots.Info = undefined;
    {
        defer park.world.shutdown();
        var selection = browser.Browser{};
        var session = try continueGame(launch, LoadResult, store, &selection, .current);
        defer session.deinit();
        const scene = try open(store, &session, selection);
        defer close(scene);
        const b = &scene.ui.browser;
        try t.expectEqual(second, b.park);
        try t.expectEqual(selected, b.current);
        try t.expectEqualDeep(summary, session.summary());
        try t.expectEqual(expected, try session.world.digest(t.allocator));
        try t.expectEqual(tick, session.world.time.tick);
        try files.act(scene, .open);
        var path: [128]u8 = undefined;
        const export_name = try Session.exportSave(store, b.rows[0], &path);
        var buf: [180]u8 = undefined;
        const portable = try tmp.dir.realPathFileAlloc(t.io, try std.fmt.bufPrint(&buf, "exports/{s}", .{export_name}), t.allocator);
        defer t.allocator.free(portable);
        try files.importSave(scene, portable);
        try t.expectEqual(9, b.rows.len);
        imported = b.rows[0];
        try t.expect(imported.park != b.park and imported.park != first);
        try t.expectEqual(.manual, imported.kind);
        try t.expectEqual(second, b.park);
        try t.expectEqual(selected, b.current);
        try t.expectEqual(expected, try session.world.digest(t.allocator));
        try t.expectEqual(imported.digest, (try rowIn(b.rows, second, .exit)).digest);
        try damage(tmp.dir, imported);
    }
    {
        defer park.world.shutdown();
        var selection = browser.Browser{};
        var session = try continueGame(launch, LoadResult, store, &selection, .earlier);
        defer session.deinit();
        try t.expectEqual(expected, try session.world.digest(t.allocator));
        try t.expectEqualDeep(summary, session.summary());
        try t.expectEqual(second, selection.park);
        try t.expectEqual(selected, selection.current);
        try t.expectEqual(tick, session.world.time.tick);
        try t.expectError(error.CorruptPark, store.read(imported));
    }
}

fn full(_: ?*anyopaque, _: std.Io.File) std.Io.File.SyncError!void {
    return error.NoSpaceLeft;
}

pub fn blockedExit(comptime launch: anytype, comptime LoadResult: type, comptime leave: anytype) !void {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = slots.Store{ .io = t.io, .alloc = t.allocator, .dir = tmp.dir };
    var manual: slots.Id = undefined;
    var original: [32]u8 = undefined;
    {
        defer park.world.shutdown();
        var session = try sessionAt(4000, false);
        defer session.deinit();
        var table = t.io.vtable.*;
        table.fileSync = full;
        const scene = try open(store, &session, null);
        defer close(scene);
        try files.act(scene, .save);
        manual = scene.ui.browser.current;
        try t.expect(leave(scene));
        try session.world.step();
        try t.expect(leave(scene));
        original = try session.world.digest(t.allocator);
        try session.world.step();
        scene.io.vtable = &table;
        scene.returning = true;
        try t.expect(!leave(scene));
        try t.expect(scene.failed_exit == true and scene.ui.menu == .game and !scene.returning);
        try t.expectEqualStrings("Save failed. Choose again to leave unsaved.", scene.ui.notice[0..scene.ui.notice_len]);
        // The same warning may not authorize a different destination.
        try t.expect(!leave(scene));
        try t.expect(scene.failed_exit == false);
        scene.ui.remaining = 0;
        try t.expect(!leave(scene));
        try t.expect(leave(scene));
        const rows = try store.browse(.both, null);
        defer t.allocator.free(rows);
        try t.expectEqual(3, rows.len);
        for (rows) |row| {
            const bytes = try store.read(row);
            defer t.allocator.free(bytes);
            try t.expectEqual(@as(u64, if (row.backup or row.kind == .manual) 0 else 1), row.tick);
        }
    }
    defer park.world.shutdown();
    var selection = browser.Browser{};
    var fresh_visit = try continueGame(launch, LoadResult, store, &selection, .current);
    defer fresh_visit.deinit();
    try t.expectEqual(manual, selection.current);
    try t.expectEqual(original, try fresh_visit.world.digest(t.allocator));
}

pub fn parkStore(tmp: *t.TmpDir) slots.Store {
    return .{ .io = t.io, .alloc = t.allocator, .dir = tmp.dir };
}

pub fn indexOf(rows: []const slots.Info, slot: slots.Id) !usize {
    for (rows, 0..) |r, i| if (r.id == slot) return i;
    return error.MissingSlot;
}

test "save parity an import must be a portable park and leave the current visit alone" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    defer park.world.shutdown();
    var session = try sessionAt(981, false);
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    try namePark(scene, "Home");
    try files.act(scene, .open);
    const b = &scene.ui.browser;
    const visit = b.park;
    const manual = b.current;
    const original = try session.world.digest(t.allocator);
    const folder = try tmp.dir.realPathFileAlloc(t.io, ".", t.allocator);
    defer t.allocator.free(folder);
    for ([_][]const u8{ "unrelated.txt", "bad.save", "quick.dinopark.SAVE" }, 0..) |name, i| {
        try tmp.dir.writeFile(t.io, .{ .sub_path = name, .data = if (i == 1) "arbitrary" else session.source });
        const path = try std.fs.path.join(t.allocator, &.{ folder, name });
        defer t.allocator.free(path);
        if (i < 2) {
            try t.expectError(error.NotASave, files.importSave(scene, path));
            try t.expectEqual(1, b.rows.len);
        } else {
            try files.importSave(scene, path);
            try files.importSave(scene, path);
            try t.expectEqual(3, b.rows.len);
            try t.expectEqualStrings("Quick save 2", b.rows[0].name());
            try t.expectEqualStrings("Quick save", b.rows[1].name());
            for (b.rows) |row| try t.expectEqual(.manual, row.kind);
        }
        try t.expectEqual(visit, b.park);
        try t.expectEqual(manual, b.current);
        try t.expectEqual(original, try session.world.digest(t.allocator));
    }
}

test "save parity unnamed copies recycle the first free suffix and deleting the active slot resets Save" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    defer park.world.shutdown();
    var session = try sessionAt(605, false);
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    const b = &scene.ui.browser;
    try files.act(scene, .open);
    try t.expectEqual(0, b.rows.len);
    try files.act(scene, .save);
    try t.expectEqualStrings("My park", b.title[0..b.title_len]);
    const parent = b.current;
    // Reopen the original before each Save As. Its title is the suggested base.
    try namePark(scene, "");
    const middle = b.current;
    try t.expectEqualStrings("My park 2", b.title[0..b.title_len]);
    try files.act(scene, .open);
    const original = browser.Action{ .load = try indexOf(b.rows, parent) };
    try files.act(scene, original);
    try files.act(scene, original);
    try namePark(scene, "");
    try t.expectEqualStrings("My park 3", b.title[0..b.title_len]);
    try files.act(scene, .open);
    try files.act(scene, .{ .delete = 0 });
    const action = browser.Action{ .delete = try indexOf(b.rows, middle) };
    try files.act(scene, action);
    try t.expect(b.rows.len == 3 and std.meta.eql(action, b.armed.?));
    try t.expect(try scene.keyboard(keys.SDLK_ESCAPE));
    try t.expect(b.armed == null and b.rows.len == 3);
    try files.act(scene, action);
    try files.act(scene, action);
    try t.expectEqual(2, b.rows.len);
    const load = browser.Action{ .load = try indexOf(b.rows, parent) };
    try files.act(scene, load);
    try files.act(scene, load);
    try namePark(scene, "");
    try t.expectEqualStrings("My park 2", b.title[0..b.title_len]);
    try t.expect(middle != b.current);
    const recycled = b.current;
    try session.world.step();
    try files.act(scene, .save);
    try files.act(scene, .open);
    const del = browser.Action{ .delete = try indexOf(b.rows, recycled) };
    try files.act(scene, del);
    try files.act(scene, del);
    try t.expectEqual(0, b.current);
    try t.expectEqual(2, b.rows.len);
    var lobby = title.State{};
    defer lobby.deinit(t.allocator);
    try lobby.refresh(store);
    try t.expect(lobby.latest.?.id != middle and lobby.latest.?.id != recycled);
    try files.act(scene, .save);
    try t.expectEqualStrings("My park 2", b.title[0..b.title_len]);
    try t.expect(b.current != recycled and b.current != parent);
    try files.act(scene, .open);
    try files.act(scene, .backups);
    // A healthy deletion also removes its previous version. Otherwise
    // Continue could open a park the user just explicitly deleted.
    try t.expectEqual(0, b.rows.len);
}

test "save parity quick keys select only this park and recover a driving backup with its assigned truck" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    defer park.world.shutdown();
    const fixture = try @import("../game/staff/operation_test.zig").Park.init();
    var session = Session{ .source = fixture.input, .world = fixture.s };
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    const b = &scene.ui.browser;
    try t.expect(try scene.keyboard(keys.SDLK_F9));
    try t.expect(b.mode == .open and b.armed == null);
    try t.expectEqualStrings("No usable quick save for this park.", scene.ui.notice[0..scene.ui.notice_len]);
    try files.act(scene, .back);
    const s = scene.world;
    const h = s.ops.at(19, 0).?.duty.person;
    try @import("../game/vehicles/vehicle_manual.zig").take(s, h);
    s.owner = .{ .mode = .drive, .lot = 19, .vehicle = h };
    try namePark(scene, "Night shift");
    const id = b.park;
    const manual = b.current;
    scene.ui.menu = null;
    try t.expect(try scene.keyboard(keys.SDLK_F5));
    const earlier = s.time.tick;
    const expected = try s.digest(t.allocator);
    try s.step();
    try scene.ui.settings.shortcuts.bind(.quick_save, keys.SDLK_F7);
    try scene.ui.settings.shortcuts.bind(.quick_load, keys.SDLK_F8);
    try t.expect(try scene.keyboard(keys.SDLK_F7));
    const active = s.time.tick;
    try s.step();
    // The other park has a newer quick save.
    _ = try store.put(store.newId(), 0, .quick, null, "", session.summary(), session.source);
    try t.expect(try scene.keyboard(keys.SDLK_F8));
    const chosen = b.rows[b.armed.?.load];
    try t.expectEqual(id, chosen.park);
    try t.expectEqual(active, chosen.tick);
    try t.expectEqual(active + 1, s.time.tick);
    try t.expect(std.mem.indexOf(u8, scene.ui.notice[0..scene.ui.notice_len], "F8") != null);
    try t.expect(try scene.keyboard(keys.SDLK_F8));
    try t.expectEqual(.drive, s.owner.mode);
    try t.expectEqual(active, s.time.tick);
    try t.expectEqualDeep(h, s.owner.vehicle.?);
    try t.expectEqual(manual, b.current);
    try files.act(scene, .save);
    try t.expectEqual(manual, b.current);
    try damage(tmp.dir, chosen);
    try t.expect(try scene.keyboard(keys.SDLK_F8));
    try t.expect(b.backups and b.armed != null);
    try t.expectEqual(earlier, b.rows[b.armed.?.load].tick);
    try t.expect(try scene.keyboard(keys.SDLK_F8));
    try t.expectEqual(earlier, s.time.tick);
    try t.expectEqual(expected, try s.digest(t.allocator));
    try t.expectEqual(.drive, s.owner.mode);
    try t.expectEqualDeep(h, s.owner.vehicle.?);
    try t.expect(b.park != id and b.current == 0);
}

test "save parity a replaced parent cannot take a returning driver's one-click Save" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    const other_input = try fresh(777, .park);
    defer t.allocator.free(other_input);
    defer park.world.shutdown();
    var session = try sessionAt(6502, false);
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    const b = &scene.ui.browser;
    try namePark(scene, "Pines");
    try session.world.step();
    try files.save(scene, .quick, null, "");
    const entrance = b.park;
    const parent = b.current;
    try files.quickLoad(scene);
    try files.quickLoad(scene);
    try t.expectEqual(parent, b.current);
    try files.act(scene, .save);
    const first = try store.browse(.current, null);
    defer t.allocator.free(first);
    const before = try rowIn(first, entrance, .manual);
    try t.expectEqual(parent, before.id);
    try t.expectEqual(1, before.tick);
    // Another visit has explicitly acquired the same named slot.
    var handle = try tmp.dir.openDir(t.io, ".", .{ .iterate = true });
    defer handle.close(t.io);
    const other = slots.Store{ .io = t.io, .alloc = t.allocator, .dir = handle };
    const later = try other.overwriteManual(other.newId(), before, session.summary(), other_input);
    try t.expectEqual(parent, later.id);
    try t.expectError(error.StaleSlot, store.overwriteManual(entrance, before, session.summary(), session.source));
    try session.world.step();
    try files.act(scene, .save);
    try t.expectEqualStrings("The original save changed. Saved as a separate park.", scene.ui.notice[0..scene.ui.notice_len]);
    try t.expect(b.park != later.park and b.park != entrance and b.current != parent);
    const rows = try store.browse(.both, null);
    defer t.allocator.free(rows);
    const mine = try rowIn(rows, b.park, .manual);
    try t.expectEqual(b.current, mine.id);
    try t.expectEqual(2, mine.tick);
    try t.expectEqualStrings("Recovered visit", mine.name());
    const saved = try other.read(later);
    defer t.allocator.free(saved);
    try t.expectEqualSlices(u8, other_input, saved);
    const backup = try rowIn(rows, entrance, .manual);
    try t.expect(backup.backup);
    try t.expectEqual(before.digest, backup.digest);
    const bytes = try store.read(backup);
    defer t.allocator.free(bytes);
}

test "save parity three pages, switched load confirmations and title single click" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    const reserve = try fresh(778, .reserve);
    defer t.allocator.free(reserve);
    defer park.world.shutdown();
    var session = try sessionAt(863, false);
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    const b = &scene.ui.browser;
    try namePark(scene, "Anchor");
    const manual = b.current;
    for (0..2 * browser.page_size - 1) |_| _ = try store.put(store.newId(), 0, .manual, null, "List", session.summary(), session.source);
    const newest = try store.put(store.newId(), 0, .manual, null, "Reserve", .{
        .cells = 128,
        .guests = 0,
        .animals = 0,
        .details = .{ .day = 1, .cash = 0, .reserve = true },
    }, reserve);
    try files.act(scene, .open);
    try t.expectEqual(13, b.rows.len);
    try t.expectEqual(manual, b.rows[12].id);
    try t.expectEqual(newest.id, b.rows[0].id);
    var text: [128]u8 = undefined;
    try t.expectEqualStrings("Nature reserve, day 1, 0 dinosaurs", try browser.population(&text, &b.rows[0]));
    try t.expectEqualStrings("Day 1, $250,000, 0 dinosaurs, 0 guests", try browser.population(&text, &b.rows[12]));
    for (b.rows[1..], b.rows[0..12]) |older, newer| try t.expect(newer.newerThan(older));
    try files.act(scene, .next);
    try files.act(scene, .{ .delete = 6 });
    try files.act(scene, .next);
    try t.expectEqual(12, b.first);
    try t.expectEqual(null, b.armed);
    try files.act(scene, .next);
    try t.expectEqual(12, b.first);
    try files.act(scene, .previous);
    try t.expectEqual(6, b.first);
    const deleted = b.rows[8].id;
    try files.act(scene, .{ .delete = 8 });
    try files.act(scene, .{ .delete = 8 });
    try t.expectEqual(6, b.first);
    try t.expectEqual(12, b.rows.len);
    try t.expectError(error.MissingSlot, indexOf(b.rows, deleted));
    for (b.rows[1..], b.rows[0..11]) |older, newer| try t.expect(newer.newerThan(older));
    try files.act(scene, .previous);
    try files.act(scene, .{ .load = 0 });
    try files.act(scene, .{ .load = 1 });
    try t.expectEqual(863, scene.world.input.seed);
    try t.expectEqual(manual, b.current);
    try t.expectEqual(1, b.armed.?.load);
    scene.orbit.yaw = 2.75;
    scene.ui.panel = .solitaire;
    // Muted mode still tracks greetings, advice and the previous listener.
    scene.audio.initText(t.allocator, t.io, ".");
    defer scene.audio.deinit();
    const listener = scene.audio.ctx.?;
    listener.observer.on_foot = true;
    listener.hello[0] = true;
    listener.reviewed = 91;
    try files.act(scene, .{ .load = 0 });
    try t.expectEqual(2.75, scene.orbit.yaw);
    try t.expect(scene.ui.panel == .solitaire and listener.observer.on_foot and listener.hello[0] and listener.reviewed == 91);
    try files.act(scene, .{ .load = 0 });
    try t.expect(!listener.observer.on_foot and !listener.hello[0] and listener.reviewed == null);
    try t.expectEqual(newest.park, b.park);
    try t.expectEqual(778, scene.world.input.seed);
    try t.expect(scene.world.isReserve() and scene.ui.menu == null and scene.ui.panel == .none and b.mode == .closed);
    try t.expect(scene.orbit.yaw != 2.75);
    scene.ui.at_title = true;
    try files.act(scene, .open);
    try files.act(scene, .{ .load = try indexOf(b.rows, manual) });
    try t.expectEqual(manual, scene.lobby.pending.?.slot.id);
    try t.expectEqual(778, scene.world.input.seed);
}

test "save parity damaged bodies, short headers, future saves and protected recovery choices" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = parkStore(&tmp);
    defer park.world.shutdown();
    var session = try sessionAt(651, false);
    defer session.deinit();
    const scene = try open(store, &session, null);
    defer close(scene);
    const b = &scene.ui.browser;
    try namePark(scene, "Harbor");
    const parent = b.current;
    const visit = b.park;
    for ([_]slots.Kind{ .quick, .auto, .exit }) |kind| try files.save(scene, kind, null, "");
    const healthy = try store.browse(.current, null);
    defer t.allocator.free(healthy);
    for (healthy) |row| if (row.kind != .manual) {
        try t.expectError(error.ProtectedSlot, store.overwriteManual(visit, row, session.summary(), session.source));
    };
    const damaged = try store.put(store.newId(), 0, .manual, null, "Drift", session.summary(), session.source);
    try damage(tmp.dir, damaged);
    const truncated = store.newId();
    try tmp.dir.writeFile(t.io, .{ .sub_path = &slots.filename(truncated), .data = "DPS" });
    const unknown = try store.put(store.newId(), 0, .manual, null, "Future", session.summary(), session.source);
    {
        const f = try tmp.dir.openFile(t.io, &slots.filename(unknown.id), .{ .mode = .write_only });
        defer f.close(t.io);
        try f.writePositionalAll(t.io, "DPSLOT99", 0);
    }
    try files.act(scene, .open);
    try t.expect(b.unsupported);
    try t.expectError(error.MissingSlot, indexOf(b.rows, unknown.id));
    const original = try session.world.digest(t.allocator);
    const initial = session.summary();
    for ([_]slots.Id{ truncated, damaged.id }) |id| {
        const index = try indexOf(b.rows, id);
        const action = browser.Action{ .load = index };
        try files.act(scene, action);
        try t.expectError(if (id == truncated) error.DamagedSlot else error.CorruptPark, files.act(scene, action));
        try t.expectEqual(original, try session.world.digest(t.allocator));
        try t.expectEqualDeep(initial, session.summary());
        try t.expectEqual(parent, b.current);
        try t.expectEqual(visit, b.park);
    }
    try files.act(scene, .save_as);
    try t.expectError(error.ProtectedSlot, files.act(scene, .{ .overwrite = try indexOf(b.rows, truncated) }));
    for (b.rows, 0..) |row, i| {
        try t.expect(row.kind != .auto and row.kind != .exit);
        if (row.kind == .quick) try t.expectError(error.ProtectedSlot, files.act(scene, .{ .overwrite = i }));
    }
    try namePark(scene, "Drift");
    try t.expectError(error.DamagedSlot, files.act(scene, .{ .confirm_overwrite = b.armed.?.overwrite }));
    try namePark(scene, "Quick save");
    try t.expectEqualStrings("Quick save 2", b.title[0..b.title_len]);
    try namePark(scene, "Autosave: Harbor");
    for (healthy) |row| {
        const bytes = try store.read(row);
        defer t.allocator.free(bytes);
    }
    try t.expectError(error.CorruptPark, store.read(damaged));
    try tmp.dir.access(t.io, &slots.filename(unknown.id), .{});
}
