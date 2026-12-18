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
