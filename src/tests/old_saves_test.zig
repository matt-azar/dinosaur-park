//! 0.3 saves beside the profile are offered in Load park at the title,
//! brought over once each, and open as ordinary 0.5.0 saves.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const browser = @import("../ui/management/browser.zig");
const files = @import("../ui/management/filing.zig");
const fixture = @import("save_comparison_test.zig");
const Session = @import("../presentation/platform/session.zig").Session;

fn copy(to: std.Io.Dir, from: []const u8, name: []const u8) !void {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, from, t.allocator, .limited(64 * 1024 * 1024));
    defer t.allocator.free(bytes);
    try to.writeFile(t.io, .{ .sub_path = name, .data = bytes });
}

test "0.3 saves are brought over from the Load window once and then load" {
    var profile = t.tmpDir(.{ .iterate = true });
    defer profile.cleanup();
    var old = t.tmpDir(.{ .iterate = true });
    defer old.cleanup();
    try copy(old.dir, "tests/fixtures/v2_park.json", "park-1.json");
    try copy(old.dir, "assets/parks/showcase.json", "autosave.json");
    // 0.3's own test saves stay hidden and a damaged file is reported.
    try copy(old.dir, "tests/fixtures/v2_park.json", "mtest.json");
    try old.dir.writeFile(t.io, .{ .sub_path = "notes.txt", .data = "not a save" });
    try old.dir.writeFile(t.io, .{ .sub_path = "broken.json", .data = "{\"version\": 9}" });
    const store = fixture.parkStore(&profile);
    defer park.world.shutdown();
    var session = try fixture.sessionAt(863, false);
    const scene = try fixture.open(store, &session, null);
    defer fixture.close(scene);
    // At the title no park is open.
    session.deinit();
    park.world.shutdown();
    scene.ui.at_title = true;
    scene.legacy = old.dir;
    const b = &scene.ui.browser;
    try files.act(scene, .open);
    try t.expectEqual(3, b.old_parks);
    try t.expectEqual(0, b.rows.len);
    try files.act(scene, .import_old);
    try t.expectEqual(0, b.old_parks);
    try t.expectEqual(2, b.rows.len);
    var saw_showcase = false;
    for (b.rows) |row| {
        try t.expect(std.mem.endsWith(u8, row.name(), " (0.3)"));
        try t.expectEqual(.manual, row.kind);
        if (row.animals == 30) saw_showcase = true;
    }
    try t.expect(saw_showcase);
    // Offered once: closing and reopening offers nothing new.
    try files.act(scene, .back);
    try files.act(scene, .open);
    try t.expectEqual(0, b.old_parks);
    // 0.3 writing the save again offers it again.
    try copy(old.dir, "assets/parks/showcase.json", "park-1.json");
    try files.act(scene, .back);
    try files.act(scene, .open);
    try t.expectEqual(1, b.old_parks);
    // A brought-over save loads from the title like any other.
    try files.act(scene, .{ .load = 0 });
    try t.expectEqual(b.rows[0].id, scene.lobby.pending.?.slot.id);
    for (b.rows) |row| {
        const bytes = try store.read(row);
        var opened = try Session.init(t.allocator, bytes);
        try opened.world.step();
        opened.deinit();
        park.world.shutdown();
    }
}
