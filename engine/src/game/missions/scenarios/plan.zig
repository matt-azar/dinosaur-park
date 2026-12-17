//! The developer tab uses the same array language as Exercises.LIST.
//! Parse and check coordinates before opening a new world. A layout is
//! consumed once, then the saved island owns its actual terrain and lots.
const std = @import("std");
const list = @import("list.zig");
const read = @import("criteria.zig");
const Step = list.Step;
const Json = std.json.Value;
const Text = []const u8;
const eq = std.mem.eql;
const names = @import("../../../../data/research.zig");

pub fn parse(a: std.mem.Allocator, value: Json, size: u32) ![]const Step {
    const rows = try read.array(value);
    if (rows.len > 512) return error.ExerciseTooLarge;
    const steps = try a.alloc(Step, rows.len);
    errdefer a.free(steps);
    for (rows, steps) |entry, *slot| slot.* = try decode(try read.array(entry));
    try validate(steps, size);
    return steps;
}

fn decode(row: []const Json) !Step {
    if (row.len == 0) return error.BadLayoutStep;
    const key = try read.text(row[0]);
    if (eq(u8, key, "entrance")) {
        if (row.len != 1) return error.BadLayoutStep;
        return .entrance;
    }
    if (eq(u8, key, "kit")) {
        if (row.len != 2 or !eq(u8, try read.text(row[1]), "street")) return error.UnknownKit;
        return .street;
    }
    if (row.len < 4) return error.BadLayoutStep;
    if (eq(u8, key, "b")) {
        if (row.len > 5) return error.BadLayoutStep;
        return .{ .lot = .{
            .kind = try read.text(row[1]),
            .x = try read.integer(i16, row[2]),
            .z = try read.integer(u16, row[3]),
            .near_path = if (row.len > 4) try read.boolean(row[4]) else true,
        } };
    }
    if (eq(u8, key, "dino")) {
        if (row.len > 7) return error.BadLayoutStep;
        return .{ .group = .{
            .species = @tagName(try read.animal(row[1])),
            .x = try read.integer(i16, row[2]),
            .z = try read.integer(u16, row[3]),
            .n = if (row.len > 4) try read.integer(u8, row[4]) else 1,
            .growth = if (row.len > 5) try read.number(row[5]) else 1,
            .hunger = if (row.len > 6) try read.number(row[6]) else null,
        } };
    }
    const x = try read.integer(i16, row[1]);
    const z = try read.integer(u16, row[2]);
    if (eq(u8, key, "pond") and row.len == 4) {
        const radius = try read.number(row[3]);
        if (radius <= 0 or radius > 192) return error.BadPond;
        return .{ .pond = .{ .x = x, .z = z, .radius = @floatCast(radius) } };
    }
    if (eq(u8, key, "gap") and row.len == 4) return .{ .gap = .{ .x = x, .z = z, .end = try read.integer(u16, row[3]) } };
    if (row.len != 5) return error.BadLayoutStep;
    const r = list.Rectangle{ .x = x, .z = z, .east = try read.integer(i16, row[3]), .north = try read.integer(u16, row[4]) };
    inline for (.{ "flat", "fence", "path", "road" }) |tag| {
        if (eq(u8, key, tag)) return @unionInit(Step, tag, r);
    }
    return error.BadLayoutStep;
}

pub fn validate(steps: []const Step, size: u32) !void {
    if (size < 48 or size > 1024) return error.UnsupportedIslandSize;
    const n: i32 = @intCast(size);
    const mid = @divTrunc(n, 2);
    var guests_gate = false;
    var residents: usize = 0;
    for (steps) |step| {
        switch (step) {
            .street, .entrance => {
                if (guests_gate) return error.MultipleEntrances;
                guests_gate = true;
            },
            .path, .road, .flat, .fence => |r| {
                const x = mid + r.x;
                const east = mid + r.east;
                const points = step == .path or step == .road;
                const limit = if (points) n - 1 else n;
                if (@min(x, east) < 0 or @max(x, east, r.z, r.north) > limit) return error.LayoutOutsideIsland;
                if (!points and (x >= east or r.z >= r.north)) return error.BadLayoutRectangle;
            },
            .pond => |r| {
                if (!(r.radius > 0 and r.radius <= 192)) return error.BadPond;
                const radius: i32 = @intFromFloat(@ceil(r.radius));
                if (@min(mid + r.x, r.z) < radius or @max(mid + r.x, r.z) + radius > n) return error.LayoutOutsideIsland;
            },
            .gap => |r| {
                if (mid + r.x < 0 or mid + r.x > n or r.z >= r.end or r.end > n) return error.LayoutOutsideIsland;
            },
            .lot => |r| {
                if (mid + r.x < 0 or mid + r.x >= n or r.z >= n) return error.LayoutOutsideIsland;
                if (!names.validId(r.kind)) return error.UnknownBuilding;
            },
            .group => |r| {
                if (mid + r.x < 0 or mid + r.x >= n or r.z >= n) return error.LayoutOutsideIsland;
                if (r.n == 0 or !(r.growth >= 0 and r.growth <= 1)) return error.BadExerciseHerd;
                if (r.hunger) |v| if (!(v >= 0 and v <= 1)) return error.BadExerciseHerd;
                residents += r.n;
                if (residents > @import("../../../../data/rules.zig").ceiling) return error.ExerciseTooLarge;
            },
        }
    }
}

pub const Layout = struct {
    rows: []const Step,

    pub fn jsonStringify(self: Layout, js: anytype) !void {
        try js.beginArray();
        for (self.rows) |row| switch (row) {
            .street => try js.write(.{ "kit", "street" }),
            .entrance => try js.write(.{"entrance"}),
            .flat, .fence, .road, .path => |v| try js.write(.{ @tagName(row), v.x, v.z, v.east, v.north }),
            .pond => |v| try js.write(.{ "pond", v.x, v.z, v.radius }),
            .gap => |v| try js.write(.{ "gap", v.x, v.z, v.end }),
            .lot => |v| try js.write(.{ "b", v.kind, v.x, v.z, v.near_path }),
            .group => |v| {
                if (v.hunger) |h| {
                    try js.write(.{ "dino", v.species, v.x, v.z, v.n, v.growth, h });
                } else if (v.growth != 1) {
                    try js.write(.{ "dino", v.species, v.x, v.z, v.n, v.growth });
                } else try js.write(.{ "dino", v.species, v.x, v.z, v.n });
            },
        };
        try js.endArray();
    }
};

test "developer layout arrays round trip all six parks, roads and young groups" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (list.all) |def| {
        if (def.id.mission()) continue;
        const rows = try std.json.Stringify.valueAlloc(a, Layout{ .rows = def.layout }, .{});
        const copy = try parse(a, try std.json.parseFromSliceLeaky(Json, a, rows, .{}), def.size);
        try t.expectEqualDeep(def.layout, copy);
    }
    const more = try parse(a, try std.json.parseFromSliceLeaky(Json, a,
        \\[["road",0,18,20,18],["dino","triceratops",6,10,2,0.65,0.3]]
    , .{}), 128);
    try t.expect(more[0] == .road);
    try t.expectEqual(0.65, more[1].group.growth);
    try t.expectError(error.LayoutOutsideIsland, validate(&.{.{ .pond = .{ .x = 1, .z = 0, .radius = 3 } }}, 128));
    try t.expectError(error.LayoutOutsideIsland, validate(&.{.{ .gap = .{ .x = -65, .z = 4, .end = 12 } }}, 128));
}
