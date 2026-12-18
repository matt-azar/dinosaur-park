//! Local weather presentation. Keep the quick flash on the display clock
//! so pausing or playing at 4x cannot pin it on or skip it between ticks.
const std = @import("std");
const Camera = @import("rendering/types.zig").Camera;
const Sun = @import("sun.zig");

pub const Sky = struct {
    cloud: f32 = 0,
    rain: f32 = 0,
    flash: f32 = 0,

    pub fn valid(self: Sky) bool {
        for ([_]f32{ self.cloud, self.rain, self.flash }) |x| {
            if (!(x >= 0 and x <= 1)) return false;
        }
        return true;
    }

    pub fn pose(self: Sky, camera: *Camera) void {
        Sun.weather(camera, .{ .wet = true, .day = 1, .rate = 1, .dryness = 0, .cloud = self.cloud, .rain = self.rain });
        camera.environment[2] = wind(self.cloud, self.rain);
        camera.environment[3] = self.flash;
    }
};

fn wind(cloud: f32, rain: f32) f32 {
    return 0.7 + 0.8 * cloud + 2.2 * rain;
}

pub const Weather = struct {
    flash: f32 = 0,
    breeze: ?f32 = null,
    elapsed: f32 = 0,

    pub fn advance(self: *Weather, dt: f32) void {
        self.flash = @max(0, self.flash - 4 * dt);
        self.elapsed = @min(2, self.elapsed + dt);
    }

    pub fn outdoor(self: *Weather, camera: *Camera) void {
        const target = wind(camera.weather[0], camera.weather[1]);
        const speed = std.math.lerp(self.breeze orelse target, target, 0.5 * self.elapsed);
        self.breeze = speed;
        self.elapsed = 0;
        camera.environment[2] = speed;
        camera.environment[3] = self.flash;
    }
};

test "storm lighting rises at a strike and clears after a quarter second without advancing the simulation" {
    var weather = Weather{};
    var camera: Camera = undefined;
    camera.weather = @splat(0);
    camera.environment = .{ 2, 1, 0, 0 };
    weather.outdoor(&camera);
    const t = std.testing;
    try t.expectEqual(@as(f32, 0.7), camera.environment[2]);
    camera.weather[0] = 1;
    weather.advance(2);
    weather.outdoor(&camera);
    try t.expectEqual(@as(f32, 1.5), camera.environment[2]);
    camera.weather[1] = 1;
    weather.flash = 1;
    weather.outdoor(&camera);
    weather.advance(0.125);
    try t.expectEqual(@as(f32, 1), camera.environment[3]);
    weather.outdoor(&camera);
    try t.expectApproxEqAbs(@as(f32, 0.5), camera.environment[3], 0.00001);
    const w = camera.environment[2];
    try t.expect(w > 1.5 and w < 3.7);
    weather.advance(0.125);
    weather.outdoor(&camera);
    try t.expectEqual(@as(f32, 0), camera.environment[3]);
    weather.advance(4);
    weather.outdoor(&camera);
    try t.expectApproxEqAbs(@as(f32, 3.7), camera.environment[2], 0.00001);
    try t.expectEqual(@as(f32, 2), camera.environment[0]);
    try t.expectEqual(@as(f32, 1), camera.environment[1]);
}
