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
