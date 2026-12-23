//! The pack trainer's library, called from Python (tools/training/arena.py).
//! Not part of the game. One arena a process, because the simulation has one
//! world a process.
const std = @import("std");
const park = @import("park");
const arena = @import("training/arena.zig");
const brain = @import("training/brain.zig");
const pilot = @import("training/pilot.zig");
const strings = std.mem.span;

var the: ?arena.Arena = null;
var problem: [128:0]u8 = @splat(0);

fn fail(err: anyerror) i32 {
    _ = std.fmt.bufPrintSentinel(&problem, "{s}", .{@errorName(err)}, 0) catch {};
    return -1;
}

/// The last error's name.
export fn arena_error() [*:0]const u8 {
    return &problem;
}

/// The sizes Python checks its own against.
export fn arena_shape(out: *[8]u32) void {
    out.* = .{ pilot.senses, pilot.directions, pilot.paces, brain.hidden, brain.count, @sizeOf(arena.Event) / 4, @sizeOf(arena.Hunt) / 4, @sizeOf(arena.Setup) };
}

/// The catalog's index of a species, or -1.
export fn arena_species(name: [*:0]const u8) i32 {
    var catalog = @import("integration/catalog.zig").Catalog.defaults(std.heap.c_allocator) catch |err| return fail(err);
    defer catalog.deinit();
    const i = @import("game/dinosaurs/hatch.zig").speciesIndex(catalog.data(), strings(name)) catch |err| return fail(err);
    return @intCast(i);
}

export fn arena_open(setup: *const arena.Setup) i32 {
    if (the) |*a| a.deinit();
    the = null;
    the = arena.Arena.init(setup.*) catch |err| return fail(err);
    return 0;
}

export fn arena_close() void {
    if (the) |*a| a.deinit();
    the = null;
}

/// `steps` decisions of the whole pack. Returns how many hunts ended, or -1.
export fn arena_roll(weights: ?*const brain.Weights, best: bool, steps: usize, seen: [*][pilot.senses]f32, orders: [*]pilot.Order, events: [*]arena.Event, hunts: [*]arena.Hunt, hunts_most: usize, frames: ?[*]arena.Frame, frames_most: usize) i32 {
    const a = if (the) |*a| a else return fail(error.ArenaClosed);
    const count = steps * a.setup.pack;
    const done = a.roll(weights, best, .{
        .seen = seen[0..count],
        .orders = orders[0..count],
        .events = events[0..count],
        .hunts = hunts[0..hunts_most],
        .frames = if (frames) |f| f[0..frames_most] else &.{},
    }) catch |err| return fail(err);
    return @intCast(done);
}

/// Four numbers a cell for drawing: height, water, trees, walkable. Returns the cells a side.
export fn arena_ground(out: ?[*][4]f32) i32 {
    const m = &park.world.get().map;
    const n: usize = @intCast(m.n);
    if (out) |cells| for (0..n * n) |i| {
        const x: i64 = @intCast(i % n);
        const z: i64 = @intCast(i / n);
        const at = m.cellCenter(x, z);
        cells[i] = .{
            @floatCast(at.y),
            if (m.isWater(x, z)) 1 else 0,
            if (m.treeAt(x, z) != 0) 1 else 0,
            if (m.isWalkable(x, z)) 1 else 0,
        };
    };
    return @intCast(n);
}
