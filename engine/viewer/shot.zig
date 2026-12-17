//! Reproducible camera and capture options for rendering the same tick on
//! different hosts. Angles are radians, coordinates and distance are meters.
const std = @import("std");
const Orbit = @import("camera.zig").Orbit;

pub const Shot = struct {
    output: ?[]const u8 = null,
    camera: ?[6]f32 = null,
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
        } else if (eq(u8, name, "--camera") and self.camera == null) {
            var it = std.mem.splitScalar(u8, value, ',');
            var fields: [6]f32 = undefined;
            for (&fields) |*field| {
                field.* = std.fmt.parseFloat(f32, it.next() orelse return error.InvalidArguments) catch return error.InvalidArguments;
                if (!(@abs(field.*) <= 8192)) return error.InvalidArguments;
            }
            if (it.next() != null or fields[3] < 0.2 or @abs(fields[5]) > std.math.pi / 2.0) return error.InvalidArguments;
            self.camera = fields;
        } else return error.InvalidArguments;
    }

    pub fn apply(self: Shot, orbit: *Orbit) void {
        const pos = self.camera orelse return;
        orbit.target = pos[0..3].*;
        orbit.distance = pos[3];
        orbit.yaw = pos[4];
        orbit.pitch = pos[5];
        orbit.follow = null;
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
