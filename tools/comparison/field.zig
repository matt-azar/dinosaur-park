//! Save repeatable cameras for the reserve rescue on the native viewer.
//! Build with tools/comparison/probe.py. Pass an existing output directory.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const Sim = sim.Simulation;
const island = @import("src/world/island.zig");
const station = @import("src/game/survival/survival_outpost.zig");
const owner = @import("src/game/player/owner.zig");
const truck = @import("src/game/survival/survival_truck.zig");
const entry = @import("src/game/buildings/building_site.zig");

fn approach(s: *Sim, site: station.Site) !void {
    const lot = s.buildings.get(site.lot).?;
    const front = entry.front(128, lot.definition(s.catalog.?.data()), lot.site);
    const at = station.point(@intCast(front));
    const center = station.center(s, lot);
    try owner.place(s, at.x, at.z, std.math.atan2(center.x - at.x, center.z - at.z));
}

fn save(s: *Sim, io: std.Io, dir: []const u8, name: []const u8) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
    const st = &s.survival.outpost;
    const pad = station.point(st.pad);
    std.debug.print("FIELD {s} xyz={d:.2},{d:.2},{d:.2} yaw={d:.3} pad={d:.2},{d:.2},{d:.2} flight={s} timer={d} parts={d} notes={d}\n", .{ name, s.owner.x, s.owner.y, s.owner.z, s.owner.yaw, pad.x, pad.y, pad.z, @tagName(st.flight), st.timer, st.found(), st.written });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedOutputDirectory;
    const alloc = init.gpa;
    var data = try @import("src/integration/catalog.zig").Catalog.defaults(alloc);
    defer data.deinit();
    defer park.world.shutdown();
    const archive = try island.start(alloc, &data, 1002, 128, .reserve, .empty);
    defer alloc.free(archive.bytes);
    const input = try @import("src/saves/format.zig").Capture.parse(archive.bytes);
    var s = try Sim.init(input, alloc);
    defer s.deinit();
    const st = &s.survival.outpost;
    const relay = st.sites[0];
    try approach(&s, relay);
    s.owner.first = true;
    try s.submit(.{ .survival = .use });
    try save(&s, init.io, args[1], "relay");
    for (st.list()) |site| {
        if (!site.kind.searchable()) continue;
        try approach(&s, site);
        if (station.target(&s).?.act == .crate) try s.submit(.{ .survival = .use });
        try s.submit(.{ .survival = .use });
    }
    if (st.found() != station.parts.len) return error.MissingParts;
    const bay = truck.Bay.init(truck.garage(&s).?.site);
    const front = bay.world(5.2, 0);
    try owner.place(&s, front.x, front.z, std.math.atan2(bay.x - front.x, bay.z - front.z));
    if (st.card != null) try s.submit(.{ .survival = .notes });
    try save(&s, init.io, args[1], "garage");
    try approach(&s, relay);
    try s.submit(.{ .survival = .use });
    const pad = station.point(st.pad);
    try owner.place(&s, pad.x, pad.z, 0);
    const m = &park.world.get().map;
    const mid = m.cellCenter(@divTrunc(m.n, 2), @divTrunc(m.n, 2));
    const outward = std.math.atan2(pad.x - mid.x, pad.z - mid.z);
    s.owner.yaw = outward;
    s.owner.pitch = 0.58;
    if (st.flight != .called) return error.CallFailed;
    for (0..station.radio_wait + 300) |_| try s.step();
    if (st.flight != .approaching) return error.ApproachFailed;
    try save(&s, init.io, args[1], "approach");
    for (0..station.arrival - 300) |_| try s.step();
    if (st.flight != .landed) return error.LandingFailed;
    try owner.place(&s, pad.x - 5.2 * @sin(outward), pad.z - 5.2 * @cos(outward), outward);
    s.owner.pitch = -0.05;
    try save(&s, init.io, args[1], "landed");
}
