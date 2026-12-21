//! Events._check_litter. The standalone path simulation keeps one
//! record per dirty tile. Give a cleaner a round to clear a fresh spill
//! before deciding that staffing is falling behind.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const economy = @import("../economy/economy.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const period = 10 * HZ;

pub fn advice(s: *const Sim) ?[]const u8 {
    if (s.catalog == null or s.isReserve()) return null;
    // The graph already has one node per path cell and one sentinel.
    const paths = s.visits.graph.nodes.len -| 1;
    const litter = s.visits.litter.items;
    if (paths == 0 or litter.len * 100 <= 12 * paths) return null;
    var dirty: usize = 0;
    for (litter) |item| {
        if (item.amount < 15 or s.time.tick -| item.tick < period or !s.visits.graph.accepts(item.cell, .staff)) continue;
        dirty += 1;
    }
    if (dirty * 100 <= 12 * paths) return null;
    const bill = economy.projected(s);
    const capacity = bill.capacity.get(.cleaning);
    const hired = bill.filled.get(.cleaning);
    if (capacity == 0) return "build_hut";
    if (hired != 0 and s.visits.count() <= 30 + 80 * hired) return null;
    return if (hired < capacity) "hire_cleaners" else "more_huts";
}

pub fn relevant(s: *const Sim, detail: []const u8) bool {
    return std.mem.eql(u8, advice(s) orelse return false, detail);
}

pub fn check(s: *Sim) void {
    if (s.time.tick % period != 0 or s.visits.litter.items.len == 0 or s.catalog == null or s.isReserve()) return;
    const day = economy.dayTicks(s.catalog.?.data());
    if (s.events.log.litter_tick) |last| if (last / day == s.time.tick / day) return;
    const tip = advice(s) orelse return;
    s.events.emit(.{ .kind = .litter, .tick = s.time.tick, .value = s.visits.count(), .detail = tip });
}
