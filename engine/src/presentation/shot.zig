//! Reproducible camera and capture options for rendering the same tick on
//! different hosts. Camera yaw and pitch are radians. Vertical field of
//! view is in degrees. Positions and distances are in meters.
const std = @import("std");
const Orbit = @import("rendering/camera.zig").Orbit;

pub const Shot = struct {
    output: ?[]const u8 = null,
    camera: ?[6]f32 = null,
    fov: ?f32 = null,
    light_time: ?f32 = null, // Clear outdoor light at this fraction of a trading day.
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
            if (it.next() != null or fields[3] < 0.2 or @abs(fields[5]) > std.math.pi / 2.0) return error.InvalidArguments;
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
