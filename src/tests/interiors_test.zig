//! Living Paleo Art comparisons against tools/comparison/interiors.gd.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const fixture = @import("open_operate_test.zig");
const rooms = @import("../game/buildings/rooms.zig");
const owner = @import("../game/player/owner.zig");
const guest = @import("../presentation/room_guests.zig");

test "interior parity a treated visitor occupies one bed across a clinic checkpoint" {
    var f = try fixture.operations();
    defer f.deinit();
    const s = &f.sim;
    const id = try fixture.lotOf(s, "first_aid");
    try fixture.admitFamily(s);
    const index = s.visits.parties.items.len - 1;
    const msg = s.visits.parties.items[index].members[0].handle;
    const decisions = @import("../game/visitors/visitor_decisions.zig");
    try decisions.prepare(s);
    const m = &park.world.get().map;
    const door = s.visits.loads.items[s.buildings.index(id).?].door;
    const pos = m.cellCenter(@mod(door, m.n), @divTrunc(door, m.n));
    try owner.place(s, pos.x, pos.z, 0);
    try rooms.enter(s, id);
    const clinic = rooms.current(s).?.layout;
    var state = guest.State{};
    _ = state.frame(s, clinic, 0);
    try fixture.purchase(s, index, id, .first_aid);
    s.time.paused = false;
    const entering = state.frame(s, clinic, 0.25);
    try t.expectEqual(@as(usize, 1), entering.len);
    try t.expect(entering[0].gait[1] > 0);
    const rested = state.frame(s, clinic, 20)[0];
    try t.expectEqual(@as(f32, 1), rested.recline);
    try t.expect(state.bodies[0].guest.eql(msg));
    try f.restart();
    var reloaded = guest.State{};
    const figures = reloaded.frame(s, rooms.current(s).?.layout, 0);
    try t.expectEqual(@as(usize, 1), figures.len);
    try t.expectEqualDeep(rested, figures[0]);
    try t.expect(reloaded.bodies[0].guest.eql(msg));
    owner.leaveLot(s);
    try t.expectEqual(@as(usize, 0), reloaded.frame(s, clinic, 0).len);
    try t.expectEqual(.foot, s.owner.mode);
    try t.expectApproxEqAbs(pos.x, s.owner.x, 0.001);
    try t.expectApproxEqAbs(pos.z, s.owner.z, 0.001);
}
