//! Standalone pacing for scripts/sim.gd. A simulation step always takes TICK
//! game seconds, regardless of the speed or how many steps fit in one frame.
const std = @import("std");

pub const HZ = 15;
pub const TICK: f64 = 1.0 / @as(f64, HZ);
pub const MAX_TICKS = 8;
const scale = std.time.ns_per_s;

/// Save these four fields between frames. The run's seed belongs to the world.
pub const Clock = struct {
    tick: u64 = 0,
    /// Fraction of a tick in billionths. Keeping the numerator avoids rounding
    /// one tick to 66,666,667 ns or losing time at each change of speed.
    phase: u32 = 0,
    speed: u8 = 1,
    paused: bool = false,

    pub fn validate(self: Clock) !void {
        if (self.phase >= scale) return error.InvalidPhase;
        try checkSpeed(self.speed);
    }

    fn checkSpeed(speed: u8) !void {
        if (speed != 1 and speed != 2 and speed != 4) return error.InvalidSpeed;
    }

    /// Speed zero pauses, preserving the last running speed for resume.
    pub fn setSpeed(self: *Clock, speed: u8) !void {
        if (speed == 0) return self.pause();
        try checkSpeed(speed);
        self.speed = speed;
        self.unpause();
    }

    pub fn pause(self: *Clock) void {
        self.paused = true;
    }

    pub fn unpause(self: *Clock) void {
        self.paused = false;
    }

    /// Supply the difference between successive real timestamps. Run step()
    /// once for each tick returned, before drawing or saving. Like Sim, drop
    /// excess whole ticks after a stall and retain the fractional remainder.
    pub fn frame(self: *Clock, elapsed_ns: u64) !u8 {
        try self.validate();
        if (self.paused) return 0;
        const total = self.phase + @as(u128, elapsed_ns) * HZ * self.speed;
        const due: u8 = @intCast(@min(total / scale, MAX_TICKS));
        if (due > std.math.maxInt(u64) - self.tick) return error.TickOverflow;
        self.phase = @intCast(total % scale);
        return due;
    }

    /// Begin one exact tick. The caller can also drive a replay or single-step
    /// a paused simulation this way, with no change to the frame accumulator.
    pub fn step(self: *Clock) !u64 {
        self.tick = std.math.add(u64, self.tick, 1) catch return error.TickOverflow;
        return self.tick;
    }

    /// Fraction for drawing between the previous and current simulated poses.
    pub fn alpha(self: Clock) f64 {
        return @as(f64, @floatFromInt(self.phase)) / scale;
    }
};
