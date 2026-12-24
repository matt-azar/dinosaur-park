//! The need for sleep, the same for every animal: dinosaurs
//! (`Plan.fatigue`, `game/dinosaurs/rest.zig`) and goats and pigs
//! (`Animals.stock_tired`, `game/wildlife/stock_rest.zig`). It runs from 0,
//! rested, to 1, spent. It builds with time and effort and only falls while
//! the animal lies down. Stamina (`breath.zig`) is a separate figure.
const std = @import("std");

/// From here on it is too tired to run. The owner cannot run below 15%
/// energy either (`survival.canRun`).
pub const winded = 0.85;
/// A nap ends here, or at the end of its usual time if that is later.
pub const rested = 0.24;
/// Below this, ordinary hunger and thirst can wake a sleeper.
pub const light = 0.5;
/// Game seconds asleep from spent to fully rested.
pub const recovery_s = 85.0;
/// A played animal is steered at a run most of the time, so it tires at a
/// third of the AI's rate: about 5 minutes of running, 10 of walking.
const played_share = 1.0 / 3.0;
/// 0.3.1's tiring rate had no consequences. Now that rest is compulsory it
/// builds a little slower, so big grazers keep the hours they need to eat.
const wild_share = 0.75;

/// `dt` seconds on its feet at `pace`, 1 for a walk.
pub fn tire(fatigue: *f64, pace: f64, played: bool, dt: f64, day_s: f64) void {
    const effort = (1 + pace) * @as(f64, if (played) played_share else wild_share);
    fatigue.* = @min(1, fatigue.* + dt * effort / day_s);
}
/// `dt` seconds lying down.
pub fn sleep(fatigue: *f64, dt: f64) void {
    fatigue.* = @max(0, fatigue.* - dt / recovery_s);
}
/// Too tired to run. Fear and a fight carry an animal at a run until it is
/// spent (`desperate`). Without that a tired herd is run down far too easily.
pub fn isWinded(fatigue: f64, desperate: bool) bool {
    return fatigue >= @as(f64, if (desperate) 1 else winded);
}
/// How long a nap must last to leave the animal rested.
pub fn nap(fatigue: f64) f64 {
    return @max(0, fatigue - rested) * recovery_s;
}

test "an animal tires with effort, a played one slower, and sleeps it off" {
    const t = std.testing;
    var standing: f64 = 0;
    var running: f64 = 0;
    var played: f64 = 0;
    tire(&standing, 0, false, 60, 300);
    tire(&running, 4, false, 60, 300);
    tire(&played, 4, true, 60, 300);
    try t.expect(standing > 0 and played > standing and running > 2 * played);
    try t.expect(isWinded(0.9, false) and !isWinded(0.9, true) and isWinded(1, true));
    var fatigue: f64 = 1;
    sleep(&fatigue, nap(1));
    try t.expectApproxEqAbs(rested, fatigue, 1e-9);
}
