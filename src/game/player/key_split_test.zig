//! Matt's key split (2026-12-12, restated 2026-12-20): F (use) talks,
//! enters and gets out; E (drive) takes the controls of every vehicle
//! alike. Beside each vehicle the prompt names both keys, also when the
//! use key points at the vehicle's own building.
const std = @import("std");
const t = std.testing;
const fixture = @import("../staff/operation_test.zig");
const interaction = @import("interaction.zig");
const rides = @import("owner_ride.zig");
const owner = @import("owner.zig");
const Handle = @import("../simulation/entities.zig").Handle;

test "key split every vehicle is taken with the drive key and named beside the use key" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    _ = try fixture.helipad(s);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    var handles: [64]Handle = undefined;
    var n: usize = 0;
    for (s.ops.actors.items) |*a| if (a.duty.person.kind == .vehicle and n < handles.len) {
        handles[n] = a.duty.person;
        n += 1;
    };
    var seen = std.EnumSet(@import("../simulation/entities.zig").Role).empty;
    var boarding = false;
    for (handles[0..n]) |h| {
        try fixture.resumePark(s, saved);
        const e = s.population.?.registry.read(h).?;
        const role = e.role;
        try owner.place(s, e.x + 2.5, e.z, 0);
        s.owner.x = e.x + 2.2;
        s.owner.z = e.z;
        s.owner.y = e.y;
        if (rides.nearby(s) == null) continue;
        boarding = boarding or rides.boardable(s, h);
        const target = interaction.target(s).?;
        var buf: [180]u8 = undefined;
        const line = target.promptKeys(&buf, "F", "E");
        const verb: []const u8 = if (role == .helicopter) "E  Fly " else "E  Drive ";
        if (std.mem.indexOf(u8, line, verb) == null or !std.mem.startsWith(u8, line, "F")) {
            std.debug.print("{s}: '{s}'\n", .{ @tagName(role), line });
            return error.MissingDriveKey;
        }
        try s.submit(.{ .owner = .drive });
        try t.expectEqual(if (role == .helicopter) owner.Mode.fly else .drive, s.owner.mode);
        try t.expect(s.owner.vehicle.?.eql(h));
        seen.insert(role);
    }
    // The test park has every kind, a bus waiting at its stop among them.
    for ([_]@import("../simulation/entities.zig").Role{ .tour, .medic, .security, .ranger, .maintenance, .bus, .helicopter }) |r|
        try t.expect(seen.contains(r));
    try t.expect(boarding);
}
