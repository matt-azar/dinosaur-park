//! Reproducible camera and capture options for rendering the same tick on
//! different hosts. Camera yaw and pitch are radians. Vertical field of
//! view is in degrees. Positions and distances are in meters.
const std = @import("std");
const Orbit = @import("rendering/camera.zig").Orbit;
const Text = []const u8;
const Sky = @import("storm_light.zig").Sky;

pub fn qualityIndex(name: Text) !u8 {
    for (@import("../ui/management/preferences.zig").presets, 0..) |preset, index| {
        if (std.ascii.eqlIgnoreCase(preset, name)) return @intCast(index);
    }
    return error.InvalidArguments;
}

fn checkCamera(fields: [6]f32) !void {
    for (fields) |v| if (!(v >= -8192 and v <= 8192)) return error.InvalidArguments;
    if (fields[3] < 0.2 or @abs(fields[5]) > std.math.pi / 2.0) return error.InvalidArguments;
}

pub const Shot = struct {
    output: ?[]const u8 = null,
    camera: ?[6]f32 = null,
    fov: ?f32 = null,
    light_time: ?f32 = null, // Outdoor light at this fraction of a trading day.
    weather: ?Sky = null,
    width: u32 = 1440,
    height: u32 = 810,
    ticks: u32 = 0,
    frames: u32 = 1,
    hud: bool = false,

    pub fn option(self: *Shot, name: []const u8, value: []const u8) !void {
        const eq = std.mem.eql;
        if (eq(u8, name, "--output") and self.output == null and value.len != 0) {
            self.output = value;
        } else if (eq(u8, name, "--ticks")) {
            self.ticks = try number(value, 0, 1000000);
        } else if (eq(u8, name, "--frames")) {
            self.frames = try number(value, 1, 120);
        } else if (eq(u8, name, "--size")) {
            var it = std.mem.splitScalar(u8, value, 'x');
            self.width = try number(it.next() orelse return error.InvalidArguments, 64, 4096);
            self.height = try number(it.next() orelse return error.InvalidArguments, 64, 4096);
            if (it.next() != null) return error.InvalidArguments;
        } else if (eq(u8, name, "--fov") and self.fov == null) {
            self.fov = try decimal(value, 5, 120);
        } else if (eq(u8, name, "--light-time") and self.light_time == null) {
            self.light_time = try decimal(value, 0, 1);
        } else if (eq(u8, name, "--camera") and self.camera == null) {
            var it = std.mem.splitScalar(u8, value, ',');
            var fields: [6]f32 = undefined;
            for (&fields) |*field| {
                field.* = try decimal(it.next() orelse return error.InvalidArguments, -8192, 8192);
            }
            if (it.next() != null) return error.InvalidArguments;
            try checkCamera(fields);
            self.camera = fields;
        } else return error.InvalidArguments;
    }

    pub fn apply(self: Shot, orbit: *Orbit) void {
        if (self.fov) |degrees| orbit.vertical_fov = degrees;
        const pos = self.camera orelse return;
        orbit.target = pos[0..3].*;
        orbit.distance = pos[3];
        orbit.yaw = pos[4];
        orbit.pitch = pos[5];
        orbit.follow = null;
    }

    fn decimal(value: []const u8, min: f32, max: f32) !f32 {
        const v = std.fmt.parseFloat(f32, value) catch return error.InvalidArguments;
        return if (v >= min and v <= max) v else error.InvalidArguments;
    }

    fn number(value: []const u8, min: u32, max: u32) !u32 {
        const v = std.fmt.parseInt(u32, value, 10) catch return error.InvalidArguments;
        return if (v >= min and v <= max) v else error.InvalidArguments;
    }
};

pub const View = struct {
    shot: Shot,
    quality: u8,
    water: ?u8 = null,
    surface: ?u8 = null,
    effects: ?bool = null,
    /// Advance the simulation, carrying pose history from the prior frame.
    advance_ticks: u8,
};

/// Resolve every view against the command line, never the previous view.
/// The caller owns an arena for the file, parsed names and output paths.
pub fn parseList(arena: std.mem.Allocator, json: Text, defaults: Shot, quality: u8) ![]const View {
    const Entry = struct {
        name: Text,
        camera: ?[6]f32 = null,
        fov: ?f32 = null,
        light_time: ?f32 = null,
        weather: ?Sky = null,
        hud: ?bool = null,
        quality: ?Text = null,
        water: ?Text = null,
        surface: ?Text = null,
        effects: ?bool = null,
        advance_ticks: u8 = 0,
    };
    const directory = defaults.output orelse return error.InvalidArguments;
    const entries = try std.json.parseFromSliceLeaky([]const Entry, arena, json, .{});
    if (entries.len == 0 or entries.len > 128) return error.InvalidArguments;
    const views = try arena.alloc(View, entries.len);
    var names: std.StringHashMapUnmanaged(void) = .empty;
    for (entries, views) |entry, *view| {
        if (entry.name.len == 0 or entry.name.len > 64) return error.InvalidArguments;
        for (entry.name) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '-' and c != '_') return error.InvalidArguments;
        }
        // Reject collisions on case-insensitive filesystems before drawing.
        if ((try names.getOrPut(arena, try std.ascii.allocLowerString(arena, entry.name))).found_existing)
            return error.InvalidArguments;
        if (entry.advance_ticks > 15) return error.InvalidArguments;
        var shot = defaults;
        if (entry.camera) |camera| {
            try checkCamera(camera);
            shot.camera = camera;
        }
        if (entry.fov) |fov| {
            if (!(fov >= 5 and fov <= 120)) return error.InvalidArguments;
            shot.fov = fov;
        }
        if (entry.light_time) |light| {
            if (!(light >= 0 and light <= 1)) return error.InvalidArguments;
            shot.light_time = light;
        }
        if (entry.weather) |weather| {
            if (shot.light_time == null or !weather.valid()) return error.InvalidArguments;
            shot.weather = weather;
        }
        if (entry.hud) |hud| shot.hud = hud;
        const file = try std.fmt.allocPrint(arena, "{s}.png", .{entry.name});
        shot.output = try std.fs.path.join(arena, &.{ directory, file });
        view.* = .{
            .shot = shot,
            .quality = if (entry.quality) |q| try qualityIndex(q) else quality,
            .water = if (entry.water) |q| try qualityIndex(q) else null,
            .surface = if (entry.surface) |q| try qualityIndex(q) else null,
            .effects = entry.effects,
            .advance_ticks = entry.advance_ticks,
        };
    }
    return views;
}

test "shot list resets lens, light and quality between cameras" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const defaults = Shot{ .output = "shots", .fov = 60, .hud = true };
    const views = try parseList(arena.allocator(),
        \\[{"name":"dusk-1","camera":[1,2,3,4,-1,0.4],"fov":35,"light_time":0.91,"quality":"ultra","hud":false,"water":"low","surface":"medium","effects":false},
        \\ {"name":"park_2","advance_ticks":1}]
    , defaults, 2);
    try t.expectEqual(3, views[0].quality);
    try t.expectEqual(0, views[0].water.?);
    try t.expectEqual(1, views[0].surface.?);
    try t.expect(!views[0].effects.?);
    try t.expect(views[1].water == null and views[1].surface == null and views[1].effects == null);
    try t.expectEqual(35, views[0].shot.fov.?);
    try t.expect(!views[0].shot.hud);
    try t.expectEqual(2, views[1].quality);
    try t.expectEqual(0, views[0].advance_ticks);
    try t.expectEqual(1, views[1].advance_ticks);
    try t.expectEqual(defaults.fov, views[1].shot.fov);
    try t.expect(views[1].shot.hud and views[1].shot.light_time == null and views[1].shot.camera == null);
    try t.expectEqualStrings("park_2.png", std.fs.path.basename(views[1].shot.output.?));
}

test "shot list rejects unsafe names, duplicates, degenerate cameras and invalid presets" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    for ([_]Text{
        "[]",
        \\[{"name":"../escape"}]
        ,
        \\[{"name":"x"},{"name":"X"}]
        ,
        \\[{"name":"x","camera":[1,2,3,0,0,0]}]
        ,
        \\[{"name":"x","fov":0}]
        ,
        \\[{"name":"x","light_time":1.1}]
        ,
        \\[{"name":"x","advance_ticks":16}]
        ,
        \\[{"name":"x","quality":"very-high"}]
        ,
    }) |json| {
        try t.expectError(error.InvalidArguments, parseList(arena.allocator(), json, .{ .output = "shots" }, 1));
    }
}

test "shot options reject a degenerate camera or unbounded framebuffer" {
    const t = std.testing;
    var shot = Shot{};
    try t.expectError(error.InvalidArguments, shot.option("--size", "8192x4096"));
    try t.expectError(error.InvalidArguments, shot.option("--size", "1280x720x8"));
    try t.expectError(error.InvalidArguments, shot.option("--camera", "1,2,3,0,0,0"));
    try t.expectError(error.InvalidArguments, shot.option("--camera", "1,nan,3,1,0,0"));
    try t.expectError(error.InvalidArguments, shot.option("--frames", "0"));
    try shot.option("--camera", "1.3,-2,3,1,-0.68,0.5");
    var orbit: Orbit = .{ .target = @splat(0), .extent = 512, .distance = 25 };
    shot.apply(&orbit);
    try t.expectEqual(@as([3]f32, .{ 1.3, -2, 3 }), orbit.target);
    try t.expectEqual(@as(f32, 1), orbit.distance);
}

test "shot options hold the lens and outdoor light independently" {
    const t = std.testing;
    var shot = Shot{};
    for ([_][]const u8{ "", "nan", "inf", "-1", "121" }) |bad| {
        try t.expectError(error.InvalidArguments, shot.option("--fov", bad));
        try t.expectError(error.InvalidArguments, shot.option("--light-time", bad));
    }
    try t.expectError(error.InvalidArguments, shot.option("--fov", "0"));
    try t.expectError(error.InvalidArguments, shot.option("--light-time", "1.01"));
    try shot.option("--fov", "70");
    try shot.option("--light-time", "0.79");
    try t.expectError(error.InvalidArguments, shot.option("--fov", "50"));
    try t.expectError(error.InvalidArguments, shot.option("--light-time", "0.3"));
    var orbit: Orbit = .{ .target = @splat(1), .extent = 512, .distance = 50 };
    shot.apply(&orbit);
    try t.expectEqual(@as(f32, 70), orbit.vertical_fov);
    try t.expectEqual(@as(f32, 0.79), shot.light_time.?);
    try t.expectEqual(@as(f32, 50), orbit.distance);
}

test "shot list isolates weather and rejects invalid storm controls" {
    const t = std.testing;
    var a = std.heap.ArenaAllocator.init(t.allocator);
    defer a.deinit();
    const shot = Shot{ .output = "photos" };
    const views = try parseList(a.allocator(),
        \\[{"name":"wet","light_time":0.5,"weather":{"cloud":1,"rain":0.8,"flash":0.6}},
        \\ {"name":"clear","light_time":0.5}]
    , shot, 2);
    try t.expectEqual(@as(f32, 0.6), views[0].shot.weather.?.flash);
    try t.expect(views[1].shot.weather == null);
    try t.expectError(error.InvalidArguments, parseList(a.allocator(),
        \\[{"name":"wet","weather":{"rain":1}}]
    , shot, 2));
    try t.expectError(error.InvalidArguments, parseList(a.allocator(),
        \\[{"name":"wet","light_time":0.3,"weather":{"flash":1.1}}]
    , shot, 2));
}
