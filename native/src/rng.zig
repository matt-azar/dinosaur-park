//! Random numbers for kernels. A kernel that may run on several threads never
//! draws from a shared generator: each entity gets its own, made from the
//! run's seed, the entity's id, the tick and a number of the caller's choice
//! (one a purpose, so two draws in a tick differ). The same four numbers give
//! the same sequence on any thread, in any order.
pub const Rng = struct {
    s: u64,

    /// splitmix64.
    pub inline fn next(self: *Rng) u64 {
        self.s +%= 0x9E3779B97F4A7C15;
        var z = self.s;
        z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
        return z ^ (z >> 31);
    }
    /// In [0, 1), 53 bits.
    pub inline fn float(self: *Rng) f64 {
        return @as(f64, @floatFromInt(self.next() >> 11)) * (1.0 / 9007199254740992.0);
    }
    /// In [lo, hi).
    pub inline fn range(self: *Rng, lo: f64, hi: f64) f64 {
        return lo + (hi - lo) * self.float();
    }
    /// A whole number in [0, n), n > 0.
    pub inline fn below(self: *Rng, n: u64) u64 {
        return self.next() % n;
    }
};

inline fn mix(x: u64) u64 {
    var z = x +% 0x9E3779B97F4A7C15;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return z ^ (z >> 31);
}

/// The generator of entity `id` at `tick` for purpose `salt`.
pub inline fn at(seed: u64, id: u64, tick: u64, salt: u64) Rng {
    return .{ .s = mix(mix(mix(seed ^ 0x51AFD7ED558CCD) +% id) +% tick) +% (salt *% 0xD6E8FEB86659FD93) };
}
