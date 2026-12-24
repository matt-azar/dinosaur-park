//! Stamina, the same for every animal that sprints: dinosaurs
//! (`Plan.spent`, `game/dinosaurs/rest.zig`) and goats and pigs
//! (`Animals.stock_spent`). It runs from 0, fresh, to 1, spent. A sprint
//! uses it up and it comes back without sleep, whose need is `tiredness.zig`.
const std = @import("std");

/// Game seconds of sprinting from fresh to spent, for every animal.
/// Matt (2026-12-22) had all stamina run out twice as fast as at first.
pub const sprint_s = 12.5;
/// Game seconds standing still, or lying down, from spent to fresh.
/// Walking takes twice as long, a run four times.
pub const breath_s = 30.0;
/// This close to spent counts as out of stamina: a run gives a sliver back
/// between the step that spends the last of it and the check.
const empty = 0.98;
/// Out of stamina, it can sprint again from here down.
const recovered = 0.7;

/// Hard effort uses up stamina.
pub fn exert(spent: *f64, amount: f64) void {
    spent.* = @min(1, spent.* + amount);
}

/// `dt` seconds of getting its breath back at `pace`, 1 for a walk.
pub fn ease(spent: *f64, pace: f64, dt: f64) void {
    const rate: f64 = if (pace > 1.05) 0.25 else 1 - 0.5 * @min(1, pace);
    spent.* = @max(0, spent.* - dt * rate / breath_s);
}

/// Whether it is out of stamina, given whether it was a moment ago.
pub fn isOut(spent: f64, was: bool) bool {
    return spent >= @as(f64, if (was) recovered else empty);
}

test "a sprint spends stamina, and an animal out of it waits until enough is back" {
    const t = std.testing;
    var spent: f64 = 0;
    exert(&spent, 1);
    try t.expect(isOut(spent, false));
    ease(&spent, 0, 0.2 * breath_s);
    try t.expect(isOut(spent, true) and !isOut(spent, false));
    ease(&spent, 0, 0.2 * breath_s);
    try t.expect(!isOut(spent, true));
    var running: f64 = 1;
    var walking: f64 = 1;
    ease(&running, 3, 4);
    ease(&walking, 1, 4);
    try t.expect(walking < running and running < 1);
}
