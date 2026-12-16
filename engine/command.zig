//! Host commands take effect at completed tick boundaries. Structural
//! errors reject a submission. World-dependent refusals are reported in
//! order and leave later scheduled commands free to run.
const std = @import("std");
const edit = @import("edit.zig");
const entities = @import("entities.zig");
const events = @import("events.zig");
const construction = @import("construction.zig");
const Simulation = @import("simulation.zig").Simulation;

pub const Action = union(enum) {
    edit: []const edit.Action,
    remove: entities.Handle,
    marker: i64,
    build: construction.Build,
    relocate: construction.Move,
    demolish: u32,
    hatch: @import("hatch.zig").Request,
    open: bool,

    pub fn validate(self: Action) !void {
        switch (self) {
            .edit => |batch| {
                if (batch.len == 0 or batch.len > edit.max_actions) return error.InvalidEditCount;
                for (batch) |action| if (!std.math.isFinite(action.amount)) return error.InvalidTerrainAmount;
            },
            .remove => |handle| if (handle.generation == 0) return error.InvalidHandle,
            .build => |r| {
                if (r.type.len == 0 or r.type.len > 128 or r.rotation > 3 or (r.door != null and r.door.?.rotation > 3)) return error.InvalidBuildingSite;
            },
            .relocate => |r| if (r.rotation > 3 or r.id == 0) return error.InvalidBuildingSite,
            .demolish => |id| if (id == 0) return error.NoSuchBuilding,
            .hatch => |r| if (r.species.len == 0 or r.species.len > 128) return error.UnknownSpecies,
            .marker, .open => {},
        }
    }
};

pub const Queue = @import("command_queue.zig").Queue(Action);
pub const Request = Queue.Request;
pub const max_document_bytes = 4 * 1024 * 1024;

pub fn load(s: *Simulation, bytes: []const u8) !void {
    if (bytes.len > max_document_bytes) return error.CommandPayloadTooLarge;
    const doc = try std.json.parseFromSlice([]const Request, s.allocator, bytes, .{});
    defer doc.deinit();
    try s.commands.schedule(s.allocator, s.time.tick, doc.value);
}

pub fn execute(s: *Simulation, record: Queue.Record) anyerror!void {
    apply(s, record) catch |err| {
        s.events.emit(.{
            .tick = s.time.tick,
            .kind = .rejected,
            .id = record.id,
            .subject = if (record.action == .remove) record.action.remove else null,
            .detail = @errorName(err),
        });
        return err;
    };
}

fn apply(s: *Simulation, record: Queue.Record) !void {
    const action = record.action;
    var event: events.Event = .{ .tick = s.time.tick, .kind = undefined, .id = record.id };
    switch (action) {
        .edit => |batch| {
            try edit.apply(s, batch);
            event.kind = .landscape;
            event.value = @intCast(s.input.graph_version);
        },
        .remove => |handle| {
            event.subject = handle;
            const p = if (s.population) |*p| p else return error.CaptureRequired;
            if (!try p.remove(&s.visitors, handle)) return error.StaleHandle;
            if (handle.kind == .dinosaur) construction.refreshStock(s);
            event.kind = .removed;
        },
        .build => |r| {
            const id = try construction.build(s, r);
            event.kind = .building_started;
            event.value = id;
            event.detail = s.buildings.get(id).?.definition(s.catalog.?.data()).id;
        },
        .relocate => |r| {
            try construction.relocate(s, r);
            event.kind = .relocated;
            event.value = r.id;
        },
        .demolish => |id| {
            try construction.demolish(s, id);
            event.kind = .demolished;
            event.value = id;
        },
        .hatch => |r| {
            event.kind = .incubating;
            event.value = try construction.incubate(s, r);
            event.detail = s.catalog.?.data().speciesById(r.species).?.id;
        },
        .open => |yes| {
            try construction.setOpen(s, yes);
            event.kind = if (yes) .park_opened else .park_closed;
        },
        .marker => |value| {
            event.kind = .marker;
            event.value = value;
        },
    }
    s.events.emit(.{ .tick = s.time.tick, .kind = .applied, .id = record.id, .detail = @tagName(action) });
    s.events.emit(event);
}

/// Counters for a single completed step, emitted in a fixed order. The
/// cumulative profiling counters are never an input to the simulation.
pub fn activity(s: *Simulation, walks: u64, stats: @import("behavior.zig").Stats) void {
    const tick = s.time.tick;
    if (walks != 0) s.events.emit(.{ .tick = tick, .kind = .guest_routes, .value = @intCast(walks) });
    inline for (
        .{ "meals", "meat_meals", "hunts", "kills", "releases", "drinks", "rests", "blocked", "deaths" },
        .{ .meal, .meat_meal, .hunt, .kill, .release, .drink, .rest, .blocked, .death },
    ) |field, kind| {
        const count = @field(stats, field);
        if (count != 0) s.events.emit(.{ .tick = tick, .kind = kind, .value = @intCast(count) });
    }
    const length = if (s.catalog) |*catalog| catalog.data().settings.day_length else 480.0;
    const day_ticks: u64 = @intFromFloat(length * @import("clock.zig").HZ);
    if (tick % day_ticks == 0) s.events.emit(.{ .tick = tick, .kind = .day, .value = @intCast(1 + tick / day_ticks) });
}

test {
    _ = @import("command_test.zig");
}
