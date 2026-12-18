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

fn sessionAt(seed: u64, before_midnight: bool) !Session {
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

fn open(store: slots.Store, session: *Session, identity: ?browser.Browser) !*Scene {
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

fn close(scene: *Scene) void {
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
        try t.expectEqual(123456,session.world.economy.?.cash);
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
        try t.expectEqual(234567,session.world.economy.?.cash);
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
