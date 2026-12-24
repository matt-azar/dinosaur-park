//! When a goat or pig lies down to sleep, by the dinosaurs' rules and figures
//! (`dinosaurs/rest.zig`, `kernels/tiredness.zig`; Matt, 2026-12-24). It beds
//! down among its herd, so it needs no walk to a bed of its own. Nights, the
//! midday nap and the way back to grazing are in `stock_day.zig`.
const park = @import("park");
const an = park.animals;
const tiredness = park.tiredness;
const SF = an.SF;
const ST = an.ST;
const Herd = @import("../dinosaurs/hunting.zig").Herd;
const parched = @import("../dinosaurs/risk.zig").parched;
const control = @import("../dinosaurs/animal_control.zig");

/// Ordinary hunger and thirst can wait for a sleep. It grazes for much of
/// the day and is often hungrier than a dinosaur, so it waits longer to eat.
fn waits(a: *const an.Stock) bool {
    return a.hunger < 0.9 and a.thirst < 0.7;
}

/// Lies down where it stands for as long as it takes to be rested.
pub fn lieDown(self: *Herd, i: usize, a: *an.Stock) void {
    const k = self.batch.kernel;
    k.giveUp(i, a);
    a.state = ST.ST_REST;
    a.put(SF.SF_HEAD_DOWN, false);
    self.batch.stock.social[i].rest = tiredness.nap(k.stock_tired.items[i]);
}

/// A tired one sleeps before it sees to ordinary hunger or thirst, and a
/// spent one drops where it stands. Flight and a fight come first. Returns
/// whether the rest settles this decision.
pub fn first(self: *Herd, i: usize, a: *an.Stock) bool {
    const tired = self.batch.kernel.stock_tired.items[i];
    // It would die of thirst before it had slept enough.
    if (a.thirst >= parched) return false;
    const down = switch (@as(u8, @intFromFloat(a.state))) {
        // One sound sleep, however hungry it is. Roused as soon as it could
        // run again, it would soon drop once more.
        ST.ST_REST => tired >= tiredness.winded or (tired > tiredness.light and a.thirst < 0.7),
        ST.ST_GRAZE, ST.ST_MOVE, ST.ST_FORAGE, ST.ST_REJOIN, ST.ST_WATCH, ST.ST_SHELTER, ST.ST_CURIOUS => tired >= 1 or (tired >= tiredness.winded and waits(a)),
        ST.ST_FOLLOW, ST.ST_WATER => tired >= 1,
        else => false,
    };
    if (!down or control.swimming(a)) return false;
    lieDown(self, i, a);
    return true;
}
