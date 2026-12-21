//! Place the owner beside a guest so F exercises a first meeting, a
//! two-sentence greeting and a repeat reply. The initial park is read only.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const format = @import("src/saves/format.zig");
const interaction = @import("src/game/player/interaction.zig");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.ExpectedInputAndOutputPark;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    defer park.world.shutdown();
    const capture = try format.Capture.parse(bytes);
    try sim.loadMap(capture, init.gpa);
    try park.jobs.start(init.io, 1);
    var s = try sim.Simulation.init(capture, init.gpa);
    defer s.deinit();
    if (s.scenario.id != .none or s.owner.active() or s.economy == null) return error.ExpectedParkView;
    for (s.visits.parties.items) |*group| {
        for (group.people()) |guest| {
            const handle = guest.handle;
            const entry = s.population.?.registry.get(handle).?;
            if (!entry.visible or entry.vehicle != null or s.visits.feedback.note(handle.index).saw(.met_owner)) continue;
            try @import("src/game/player/owner.zig").place(&s, entry.x, entry.z - 1.15, 0);
            const target = interaction.target(&s) orelse continue;
            if (target.kind != .guest or !target.h.?.eql(handle)) continue;
            const row = guest.row(&s.visitors);
            row[park.guests.HUNGER] = 0.86;
            s.owner.first = true;
            s.owner.sync();
            s.time.paused = true;
            try s.saveTo(init.gpa, init.io, args[2]);
            var buf: [160]u8 = undefined;
            std.debug.print("GUEST {s} party {d} at {d:.2},{d:.2} leader {d}\n", .{ target.prompt(&buf), group.id, entry.x, entry.z, group.leader().index });
            var event = @import("src/game/simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
            for ([_][]const u8{ "guest_first", "guest" }) |detail| {
                try interaction.apply(&s, 0, &event);
                if (!std.mem.eql(u8, event.detail, detail) or !event.subject.?.eql(handle)) return error.ChangedGuest;
            }
            std.debug.print("GUEST TALK PASS\n", .{});
            return;
        }
    }
    return error.NoNearbyGuest;
}
