//! Build with tools/comparison/probe.py and pass an empty output directory.
//! Each checkpoint queues a repeatable scan of the driver's windows.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const command = @import("src/game/simulation/command.zig");
const Capture = @import("src/saves/format.zig").Capture;
const island = @import("src/world/island.zig");
const owner = @import("src/game/player/owner.zig");
const truck = @import("src/game/survival/survival_truck.zig");
const walk = @import("src/game/staff/staff_walk.zig");
const Role = @import("src/game/simulation/entities.zig").Role;
const Sim = sim.Simulation;
const angles = [_]f64{ 0, 0.72, 1.46, -0.72, -1.46, 0 };

fn save(s: *Sim, io: std.Io, dir: []const u8, name: []const u8) !void {
    const p = &s.owner;
    p.first = true;
    const heading = p.driver_yaw;
    for (angles[1..], 0..) |angle, i| {
        try s.commands.schedule(s.allocator, s.time.tick, &.{.{
            .tick = s.time.tick + i * 2 + 1,
            .action = .{ .owner = .{ .move = .{ .yaw = heading + angle, .pitch = -0.1, .ticks = 1 } } },
        }});
    }
    p.pitch = -0.1;
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
}

// Replay the camera inputs from the actual serialized checkpoint.
fn check(a: std.mem.Allocator, io: std.Io, dir: []const u8, name: []const u8) !void {
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(@import("src/saves/format.zig").max_bytes));
    defer a.free(bytes);
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const p = &s.owner;
    if (!p.first or p.vehicle == null) return error.MissingDriver;
    std.debug.print("DRIVE {s} xyz={d:.2},{d:.2},{d:.2} yaw={d:.3}", .{ name, p.x, p.y, p.z, p.yaw });
    for (angles[1..]) |angle| {
        for (0..2) |_| try s.step();
        const delta = park.map.wrapPi(p.yaw - p.driver_yaw);
        std.debug.print(" {d:.2}", .{delta});
        if (@abs(delta - angle) > 0.001) return error.BadCamera;
    }
    std.debug.print("\n", .{});
}

fn start(a: std.mem.Allocator, data: anytype) ![]u8 {
    defer park.world.shutdown();
    const archive = try island.create(a, data, 12345, 128);
    defer a.free(archive.bytes);
    var s = try Sim.init(try Capture.parse(archive.bytes), a);
    defer s.deinit();
    try command.load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    try s.submit(.{ .grant = 100000 });
    try s.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (s.time.tick < 1200) try s.step();
    return s.checkpoint(a);
}

fn fleet(a: std.mem.Allocator, io: std.Io, bytes: []const u8, dir: []const u8, role: Role) !void {
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, a);
    var s = try Sim.init(input, a);
    defer s.deinit();
    const m = &park.world.get().map;
    for (s.ops.actors.items) |*actor| {
        const d = &actor.duty;
        if (d.post.role != role) continue;
        const h = d.person;
        const e = s.population.?.registry.get(h).?;
        if (role != .helicopter) {
            walk.place(e, .{ .x = 164, .y = m.roadY(164, 75), .z = 75 });
            d.motor.yaw = 0;
            d.motor.oriented = true;
        }
        try s.submit(.{ .owner = .{ .take = h } });
        if (role == .helicopter) {
            try owner.steer(&s, .{ .lift = 1, .ticks = 90, .yaw = s.owner.yaw });
            for (0..90) |_| try s.step();
        }
        if (role == .security) try s.submit(.{ .dispatch = .{ .task = .security, .lot = 12 } });
        try save(&s, io, dir, @tagName(role));
        return;
    }
    return error.MissingVehicle;
}

fn station(a: std.mem.Allocator, io: std.Io, data: anytype, dir: []const u8) !void {
    defer park.world.shutdown();
    const archive = try island.start(a, data, 1002, 128, .reserve, .empty);
    defer a.free(archive.bytes);
    var s = try Sim.init(try Capture.parse(archive.bytes), a);
    defer s.deinit();
    const st = &s.survival.outpost;
    const bay = truck.Bay.init(truck.garage(&s).?.site);
    const at = bay.world(1.5, -1.1);
    const entrance = bay.world(5.2, 0);
    try owner.place(&s, entrance.x, entrance.z, 0);
    for (truck.spots) |spot| {
        const pos = bay.spot(spot);
        s.owner.x = pos.x;
        s.owner.y = pos.y;
        s.owner.z = pos.z;
        s.owner.sync();
        try s.submit(.{ .survival = .use });
    }
    if (st.card != null) try s.submit(.{ .survival = .notes });
    s.owner.x = at.x;
    s.owner.y = at.y;
    s.owner.z = at.z;
    s.owner.sync();
    try s.submit(.{ .survival = .use });
    if (!st.fixed) return error.MissingTruckParts;
    try s.submit(.{ .survival = .use });
    if (s.owner.mode != .drive) return error.NoTruck;
    try owner.steer(&s, .{ .forward = 1, .yaw = s.owner.yaw, .ticks = 36 });
    for (0..36) |_| try s.step();
    try save(&s, io, dir, "old_truck");
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedOutputDirectory;
    const a = init.gpa;
    var data = try @import("src/integration/catalog.zig").Catalog.defaults(a);
    defer data.deinit();
    try station(a, init.io, &data, args[1]);
    try check(a, init.io, args[1], "old_truck");
    const bytes = try start(a, &data);
    defer a.free(bytes);
    for ([_]Role{ .maintenance, .ranger, .tour, .bus, .medic, .security, .helicopter }) |role| {
        try fleet(a, init.io, bytes, args[1], role);
        try check(a, init.io, args[1], @tagName(role));
    }
}
