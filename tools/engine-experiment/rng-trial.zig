//! Test-only observer in an archived copy. Every value used by the park
//! comes from the original implementation. No shared counters or locks.
const old = @import("rng.zig");
const candidate = @import("geonomos").rng;

pub fn at(seed: u64, id: u64, tick: u64, salt: u64) Rng {
    const a = old.at(seed, id, tick, salt);
    const b = candidate.at(seed, id, tick, salt);
    if (a.s != b.s) @panic("RNG initial state differs");
    return .{ .s = a.s };
}

pub const Rng = struct {
    s: u64,

    fn compare(self: *Rng, comptime T: type, comptime op: []const u8, args: anytype) T {
        var a = old.Rng{ .s = self.s };
        var b = candidate.Rng{ .s = self.s };
        const value = @call(.auto, @field(old.Rng, op), .{&a} ++ args);
        const observed = @call(.auto, @field(candidate.Rng, op), .{&b} ++ args);
        if (a.s != b.s or @as(u64, @bitCast(value)) != @as(u64, @bitCast(observed)))
            @panic("RNG " ++ op ++ " differs");
        self.s = a.s;
        return value;
    }

    pub fn next(self: *Rng) u64 {
        return self.compare(u64, "next", .{});
    }

    pub fn below(self: *Rng, n: u64) u64 {
        return self.compare(u64, "below", .{n});
    }

    pub fn float(self: *Rng) f64 {
        return self.compare(f64, "float", .{});
    }

    pub fn range(self: *Rng, lo: f64, hi: f64) f64 {
        return self.compare(f64, "range", .{ lo, hi });
    }
};
