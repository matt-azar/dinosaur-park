const std = @import("std");
const t = std.testing;
const park = @import("park");
const Population = @import("population.zig").Population;
const Registry = @import("entities.zig").Registry;
const GuestBatch = @import("guests.zig").GuestBatch;
const dinos = @import("dinos.zig");

test "rows, handles, party links and traffic survive births and removals" {
    defer park.world.shutdown();
    var batch = GuestBatch{
        .kernel = undefined,
        .traffic = .init(),
        .version = 0,
        .slots = 0,
        .starts = 1,
        .budget = 7,
        .every = 1,
        .space = 0.6,
        .most = 0.36,
    };
    batch.kernel.init();
    defer batch.deinit();
    var p = Population{ .registry = Registry.init(t.allocator), .herd = try dinos.DinoBatch.empty(&.{}) };
    defer p.deinit();

    const lead = try p.admit(&batch, .{ .number = 300, .x = 2 });
    const member = try p.admit(&batch, .{ .number = 301, .x = 1 });
    p.registry.get(member).?.leader = lead;
    try t.expectError(error.GuestLinkMismatch, p.validate(&batch));
    batch.kernel.setF(member.index, park.guests.LEADER, @floatFromInt(lead.index));
    const bus = try p.registry.create(.vehicle, .{ .role = .bus, .x = 21, .vz = 3, .half_width = 1.2 });
    const staff = try p.registry.create(.staff, .{ .role = .commuter, .vehicle = bus, .target = lead });
    try t.expectError(error.TrafficMismatch, p.validate(&batch));
    try p.traffic(&batch);
    try p.validate(&batch);
    const dinosaur = try p.hatch(dinos.defaultRow(), .{});
    p.registry.get(member).?.target = dinosaur;
    try p.validate(&batch);
    p.herd.kernel.dinoRow(dinosaur.index).z = 1.25;
    try t.expectError(error.DinosaurMismatch, p.validate(&batch));
    p.sync(&batch);
    try p.validate(&batch);
    try t.expect(try p.remove(&batch, lead));
    try t.expect(p.registry.get(member).?.leader == null);
    try t.expect(p.registry.get(staff).?.target == null);
    try t.expectEqual(-1, batch.kernel.getF(member.index, park.guests.LEADER));
    const new_lead = try p.admit(&batch, .{ .number = 302, .x = 2 });
    try t.expectEqual(lead.index, new_lead.index);
    try t.expect(!try p.remove(&batch, lead));
    try t.expect(try p.remove(&batch, dinosaur));
    try t.expect(p.registry.get(member).?.target == null);
    const new_dino = try p.hatch(dinos.defaultRow(), .{});
    try t.expectEqual(dinosaur.index, new_dino.index);
    try t.expect(!try p.remove(&batch, dinosaur));
    try t.expect(try p.remove(&batch, bus));
    try t.expect(p.registry.get(staff).?.vehicle == null);
    try t.expectEqual(0, batch.traffic.len());
    try t.expect(try p.remove(&batch, staff));
    try t.expectError(error.InvalidEntityMotion, p.admit(&batch, .{ .x = std.math.inf(f64) }));
    try p.validate(&batch);
}
