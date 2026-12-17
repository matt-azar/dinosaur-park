//! Player.work_boost gives a crew thirty percent more work per game
//! second. Only the crew's own clock runs faster. Dispatch deadlines,
//! shifts, traffic holds, the owner at the wheel and other crews keep
//! their ordinary game time.
const clock = @import("../../integration/clock.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const records = @import("operation_records.zig");

pub const bonus = 1.3;

pub fn tick(s: *const Sim, h: records.Handle) f64 {
    return if (s.owner.boosted(h, s.time.tick)) clock.TICK * bonus else clock.TICK;
}

/// Three extra work ticks every ten ticks. Deriving the fraction from the
/// game clock keeps the same completion tick through a checkpoint.
pub fn work(s: *const Sim, d: *records.Duty) void {
    const now = s.time.tick;
    if (d.phase == .idle or d.until <= now or now % 10 * 3 % 10 >= 3) return;
    if (s.owner.boosted(d.person, now)) d.until -= 1;
}

pub fn remaining(s: *const Sim, h: records.Handle) u64 {
    for (&s.owner.buffs) |*slot| {
        if (slot.expires > s.time.tick and slot.person != null and slot.person.?.eql(h))
            return (slot.expires - s.time.tick + clock.HZ - 1) / clock.HZ;
    }
    return 0;
}
