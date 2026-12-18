//! Exercise the slot service across a real world shutdown. The control keeps
//! running while the family is on its way from the gate to its first stop.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const slots = @import("slots.zig");
const sim = @import("../game/simulation/simulation.zig");
const Capture = @import("format.zig").Capture;
const Party = @import("../game/visitors/visitor_records.zig").Party;
const cell = @import("../game/visitors/visitor_people.zig").cell;

fn continueVisit(s: *sim.Simulation, family: Party) ![32]u8 {
    const p = s.visits.party(family.id) orelse return error.MissingFamily;
    try t.expectEqualDeep(family, p.*);
    const from = cell(s, p);
    // A party may move in memory as new guests arrive.
    for (0..120) |_| try s.step();
    const later = s.visits.party(family.id) orelse return error.MissingFamily;
    try t.expect(family.leader().eql(later.leader()));
    try t.expect(cell(s, later) != from);
    return s.digest(t.allocator);
}

test "player slots resume a family walk and keep same-name parks independent" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const id = store.newId();
    const other = store.newId();
    const name = "Fern Bay";
    var family: Party = undefined;
    var manual_id: slots.Id = undefined;
    const expected = control: {
        defer park.world.shutdown();
        var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer data.deinit();
        const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
        defer t.allocator.free(island.bytes);
        const empty = slots.Summary{ .cells = 128, .guests = 0, .animals = 0 };
        const manual = try store.put(id, 0, .manual, null, name, empty, island.bytes);
        manual_id = manual.id;
        const first = try store.put(id, manual.id, .quick, null, name, empty, island.bytes);
        // A stale reference from a different park must never become the parent.
        const second = try store.put(other, manual.id, .quick, null, name, empty, island.bytes);
        try t.expect(first.id != second.id);
        try t.expectEqual(0, second.current);

        var s = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator);
        defer s.deinit();
        try @import("../game/simulation/command.zig").load(&s, @import("content").file("examples/open.json"));
        while (s.time.tick < 959) try s.step();
        try t.expect(s.buildings.open);
        // Bring the first family through now instead of waiting for demand.
        s.visits.stats.credit = 5;
        while (s.time.tick < 1200) {
            try s.step();
            if (s.visits.parties.items.len == 0) continue;
            family = s.visits.parties.items[0];
            if (family.phase == .walking and family.goal.cell != family.entrance) break;
        } else return error.NoFamilyWalk;
        try t.expect(family.size >= 2);
        const stats = slots.Summary{
            .cells = 128,
            .guests = s.visits.count(),
            .animals = @intCast(s.population.?.registry.count(.dinosaur)),
        };
        const bytes = try s.checkpoint(t.allocator);
        defer t.allocator.free(bytes);
        const automatic = try store.put(id, manual.id, .auto, null, name, stats, bytes);
        const quick = try store.put(id, manual.id, .quick, null, name, stats, bytes);
        try t.expectEqual(manual.id, automatic.current);
        try t.expectEqual(manual.id, quick.current);
        try t.expectEqual(first.id, quick.id);
        try t.expectEqual(s.time.tick, quick.tick);
        try t.expectEqual(stats.guests, automatic.guests);
        try store.delete(quick);
        const untouched = try store.read(second);
        defer t.allocator.free(untouched);
        try t.expectEqualSlices(u8, island.bytes, untouched);
        break :control try continueVisit(&s, family);
    };

    // Reopen from the menu records alone, without any in-memory slot handle.
    const entries = try store.list();
    defer t.allocator.free(entries);
    try t.expectEqual(3, entries.len);
    const autosave = for (entries) |info| {
        if (info.park == id and info.kind == .auto) break info;
    } else return error.MissingAutosave;
    try t.expectEqual(manual_id, autosave.current);
    const saved = try store.read(autosave);
    defer t.allocator.free(saved);
    {
        defer park.world.shutdown();
        const input = try Capture.parse(saved);
        try sim.loadMap(input, t.allocator);
        var s = try sim.Simulation.init(input, t.allocator);
        defer s.deinit();
        try t.expectEqual(expected, try continueVisit(&s, family));
    }

    // Flip one byte of the checkpoint digest without touching the menu header.
    {
        const file = try tmp.dir.openFile(t.io, &slots.filename(autosave.id), .{ .mode = .write_only });
        defer file.close(t.io);
        try file.writePositionalAll(t.io, &.{saved[saved.len - 1] ^ 1}, try file.length(t.io) - 1);
    }
    try t.expectError(error.CorruptPark, store.read(autosave));
}

// Replace just the sync or final publish operation in this temporary store.
// Use the real lock, checkpoint writer, backup and cleanup path throughout.
const Interrupt = struct {
    fn full(_: ?*anyopaque, _: std.Io.File) std.Io.File.SyncError!void {
        return error.NoSpaceLeft;
    }

    fn publish(ctx: ?*anyopaque, from: std.Io.Dir, a: []const u8, to: std.Io.Dir, b: []const u8) std.Io.Dir.RenameError!void {
        if (std.mem.endsWith(u8, b, ".dps")) return error.AccessDenied;
        return t.io.vtable.dirRename(ctx, from, a, to, b);
    }
};

test "recover both paid digs after a full disk, interrupted publication and damaged primary" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = slots.Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const id = store.newId();
    const expected = control: {
        defer park.world.shutdown();
        var catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const island = try @import("../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park);
        defer t.allocator.free(island.bytes);
        var s = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator);
        defer s.deinit();
        try @import("../game/simulation/command.zig").load(&s, @import("content").file("examples/research.json"));
        while (s.time.tick < 1100) try s.step();
        try t.expect(s.research.?.r.digs[0] != null and s.research.?.r.digs[1] != null);
        const active = try s.checkpoint(t.allocator);
        defer t.allocator.free(active);
        const initial = try store.put(id, 0, .auto, null, "", summary, active);
        while (s.time.tick < 1350) try s.step();
        const newer = try s.checkpoint(t.allocator);
        defer t.allocator.free(newer);
        var fault = t.io.vtable.*;
        var interrupted = store;
        interrupted.io.vtable = &fault;
        fault.fileSync = Interrupt.full;
        try t.expectError(error.NoSpaceLeft, interrupted.put(id, 0, .auto, null, "", summary, newer));
        const after_full = try store.read(initial);
        defer t.allocator.free(after_full);
        try t.expectEqualSlices(u8, active, after_full);
        fault = t.io.vtable.*;
        fault.dirRename = Interrupt.publish;
        try t.expectError(error.AccessDenied, interrupted.put(id, 0, .auto, null, "", summary, newer));
        const after_failure = try store.read(initial);
        defer t.allocator.free(after_failure);
        try t.expectEqualSlices(u8, active, after_failure);
        try tmp.dir.writeFile(t.io, .{ .sub_path = &slots.filename(initial.id), .data = "damaged" });
        while (s.time.tick < 2999) try s.step();
        try t.expectEqual(2, s.research.?.r.completed);
        break :control try s.digest(t.allocator);
    };

    const rows = try store.browse(.both, null);
    defer t.allocator.free(rows);
    try t.expectEqual(2, rows.len);
    const backup = if (rows[0].backup) rows[0] else rows[1];
    try t.expect(backup.backup and backup.tick == 1100);
    const bytes = try store.read(backup);
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var restored = try sim.Simulation.init(input, t.allocator);
    defer restored.deinit();
    while (restored.time.tick < 2999) try restored.step();
    try t.expectEqual(2, restored.research.?.r.completed);
    try t.expectEqual(expected, try restored.digest(t.allocator));
}

test "an older quick save cannot silently adopt a newer manual save" {
    const Browser = @import("../ui/management/browser.zig").Browser;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    var visit = Browser{};
    const parent = slots.Info{ .park = 10, .id = 11, .current = 11, .saved_at = 400, .nanos = 1, .digest = @splat(1) };
    var quick = slots.Info{ .park = 10, .id = 12, .current = 11, .kind = .quick, .saved_at = 400 };
    visit.resumePark(store, quick, &.{parent});
    try t.expect(visit.park != parent.park and visit.current == 0);
    quick.nanos = 1;
    visit.resumePark(store, quick, &.{parent});
    try t.expect(visit.park != parent.park and visit.current == 0);
    quick.nanos = 2;
    visit.resumePark(store, quick, &.{parent});
    try t.expectEqual(parent.park, visit.park);
    try t.expectEqual(parent.id, visit.current);
    try t.expect(visit.known.matches(parent));
    quick.backup = true;
    visit.resumePark(store, quick, &.{parent});
    try t.expect(visit.park != parent.park and visit.current == 0);
}

test "player save exports use unique portable park names and import without changing checkpoint bytes" {
    const Session = @import("../presentation/platform/session.zig").Session;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    const summary = slots.Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const row = try store.put(store.newId(), 0, .manual, null, "Fern Bay", summary, island.bytes);
    var buf: [80]u8 = undefined;
    try t.expectEqualStrings("fern-bay.dinopark.save", try Session.exportSave(store, row, &buf));
    try t.expectEqualStrings("fern-bay-2.dinopark.save", try Session.exportSave(store, row, &buf));
    const path = try tmp.dir.realPathFileAlloc(t.io, "exports/fern-bay.dinopark.save", t.allocator);
    defer t.allocator.free(path);
    const imported = try Session.importSave(store, path);
    try t.expectEqualStrings("Fern Bay 2", imported.name());
    try t.expectEqual(@as(u64, 1), imported.details().?.day);
    try t.expectEqual(data.data().settings.start_money, imported.details().?.cash);
    try t.expect(imported.id != row.id and imported.park != row.park);
    const restored = try store.read(imported);
    defer t.allocator.free(restored);
    try t.expectEqualSlices(u8, island.bytes, restored);
    const quick = try store.put(row.park, row.id, .quick, null, "", summary, island.bytes);
    const auto = try store.put(row.park, row.id, .auto, null, "", summary, island.bytes);
    try t.expectEqualStrings("quick.dinopark.save", try Session.exportSave(store, quick, &buf));
    try t.expectEqualStrings("autosave.dinopark.save", try Session.exportSave(store, auto, &buf));
    // Slugs drop case, punctuation and non-ASCII characters. The untouched
    // checkpoint and a unique local source identify the actual display title.
    const named = try store.put(store.newId(), 0, .manual, null, "Isla del Río!", summary, island.bytes);
    const file = try Session.exportSave(store, named, &buf);
    try t.expectEqualStrings("isla-del-r-o.dinopark.save", file);
    const source = try tmp.dir.realPathFileAlloc(t.io, "exports/isla-del-r-o.dinopark.save", t.allocator);
    defer t.allocator.free(source);
    const copy = try Session.importSave(store, source);
    try t.expectEqualStrings("Isla del Río! 2", copy.name());
    const automatic = try tmp.dir.realPathFileAlloc(t.io, "exports/autosave.dinopark.save", t.allocator);
    defer t.allocator.free(automatic);
    try t.expectEqualStrings("Fern Bay 3", (try Session.importSave(store, automatic)).name());
    // Two sources with identical data and identical slugs are ambiguous.
    // Respect the filename, never guess which player's title was intended.
    _ = try store.put(store.newId(), 0, .manual, null, "isla del r-o?", summary, island.bytes);
    try t.expectEqualStrings("Isla Del R O", (try Session.importSave(store, source)).name());
    const unsafe = try store.put(row.park, row.id, .manual, null, "../Quick", summary, island.bytes);
    try t.expectEqualStrings("quick-2.dinopark.save", try Session.exportSave(store, unsafe, &buf));
    const portable = @import("portable.zig");
    try t.expectEqualStrings("quick-2.dinopark.save", try portable.suggestedFile(unsafe, &buf));
    try t.expectEqualStrings("quick.dinopark.save", try portable.suggestedFile(quick, &buf));
    try t.expectEqualStrings("fern-bay.dinopark.save", try portable.suggestedFile(row, &buf));

    // A real selected file can be outside the profile's exports directory.
    // A suffix added by the game has no overwrite confirmation.
    const folder = try tmp.dir.realPathFileAlloc(t.io, ".", t.allocator);
    defer t.allocator.free(folder);
    const pick = try std.fs.path.join(t.allocator, &.{ folder, "Player's copy" });
    defer t.allocator.free(pick);
    try Session.exportSelected(store, row, pick);
    try t.expectError(error.PathAlreadyExists, Session.exportSelected(store, row, pick));
    const full = try tmp.dir.realPathFileAlloc(t.io, "Player's copy.dinopark.save", t.allocator);
    defer t.allocator.free(full);
    try Session.exportSelected(store, row, full);
    var stale = row;
    stale.tick += 1;
    try t.expectError(error.StaleSlot, Session.exportSelected(store, stale, full));
    const raw = try tmp.dir.readFileAlloc(t.io, "Player's copy.dinopark.save", t.allocator, .limited(island.bytes.len + 1));
    defer t.allocator.free(raw);
    try t.expectEqualSlices(u8, island.bytes, raw);
    const bad = try std.fs.path.join(t.allocator, &.{ folder, "absent", "file.save" });
    defer t.allocator.free(bad);
    try t.expectError(error.FileNotFound, Session.exportSelected(store, row, bad));
}

test "slot cards match the shipping duplicate names and park and reserve summaries" {
    const browser = @import("../ui/management/browser.zig");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    defer park.world.shutdown();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var stats = slots.Summary{ .cells = 128, .guests = 1, .animals = 3, .details = .{ .day = 1, .cash = 120000, .reserve = false } };
    const first = try store.put(store.newId(), 0, .manual, null, "", stats, island.bytes);
    const a = try store.put(first.park, first.id, .manual, null, "Slot Test: Alpha!", stats, island.bytes);
    const b = try store.put(first.park, a.id, .manual, null, "Slot Test: Alpha!", stats, island.bytes);
    const updated = try store.put(first.park, b.id, .manual, a, "", stats, island.bytes);
    stats.details.?.reserve = true;
    stats.guests = 0;
    const other = try store.put(store.newId(), 0, .manual, null, "", stats, island.bytes);
    try t.expectEqualStrings("My park", first.name());
    try t.expectEqualStrings("Slot Test: Alpha!", a.name());
    try t.expectEqualStrings("Slot Test: Alpha! 2", b.name());
    try t.expectEqualStrings("Slot Test: Alpha!", updated.name());
    try t.expectEqualStrings("My park 2", other.name());
    try t.expect(other.park != first.park);
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("Day 1, $120,000, 3 dinosaurs, 1 guest", try browser.population(&buf, &first));
    try t.expectEqualStrings("Nature reserve, day 1, 3 dinosaurs", try browser.population(&buf, &other));
}

test "0.3.1 save names keep punctuation and spacing while only the export uses a stem" {
    const portable = @import("portable.zig");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = slots.Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try @import("../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    const summary = slots.Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const id = store.newId();
    const original = try store.put(id, 0, .manual, null, "  Fern  Bay / Río!   ", summary, island.bytes);
    try t.expectEqualStrings("Fern  Bay / Río!", original.name());
    const key = "fern  bay / RÍO!";
    try t.expectEqual(0, slots.namedSlot(&.{original}, key).?);
    try t.expectEqual(null, slots.namedSlot(&.{original}, "Fern Bay / Río!"));
    const copy = try store.put(id, original.id, .manual, null, key, summary, island.bytes);
    try t.expectEqualStrings("fern  bay / RÍO! 2", copy.name());
    var stem: [32]u8 = undefined;
    try t.expectEqualStrings("fern-bay-r-o", portable.exportStem(original, &stem));
    try t.expectEqualStrings("fern-bay-r-o-2", portable.exportStem(copy, &stem));
    const back = try store.put(id, 0, .manual, null, "A\\B / C", summary, island.bytes);
    try t.expectEqualStrings("A\\B / C", back.name());
    try t.expectEqualStrings("a-b-c", portable.exportStem(back, &stem));
    const long = try store.put(id, 0, .manual, null, "0123456789012345678901234567890123456789" ++ "overflow", summary, island.bytes);
    try t.expectEqualStrings("0123456789012345678901234567890123456789", long.name());
    try t.expectEqualStrings("01234567890123456789012345678901", portable.exportStem(long, &stem));
}
