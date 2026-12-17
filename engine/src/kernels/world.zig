//! The one native world: what the kernels share. The map, and the animals'
//! rows with the spatial index (animals.zig). The guests' rows are not here:
//! they are the guest kernel's own (guest_kernel.zig), because guests outlive
//! a park's world by a frame. Kernels are plain functions over it and call
//! each other in Zig, never through the script. The script hands arrays over
//! when they change and tells the world the tick; kernels never call the
//! engine.
//!
//! One instance, the running park's (`get()`). A part is a struct in its
//! owner's file with `init(self)` and `deinit(self)`, and one line here in
//! `World`, `init` and `deinit`, added by its owner.
const check = @import("check.zig");
const jobs = @import("jobs.zig");
const rng = @import("rng.zig");
pub const Map = @import("map.zig").Map;
pub const Animals = @import("animals.zig").Animals;

pub const World = struct {
    /// Ticks since the park started and the run's seed (Sim sets both).
    tick: u64 = 0,
    seed: u64 = 0,
    map: Map,
    /// Goats, pigs and dinosaurs as rows, the spatial index over them and the
    /// ground they walk on (animals.zig, workstream D).
    animals: Animals,

    fn init(self: *World) void {
        self.tick = 0;
        self.seed = 0;
        self.map.init();
        self.animals.init();
    }
    fn deinit(self: *World) void {
        self.animals.deinit();
        self.map.deinit();
    }

    /// The generator of entity `id` this tick for purpose `salt` (rng.zig).
    pub inline fn random(self: *const World, id: u64, salt: u64) rng.Rng {
        return rng.at(self.seed, id, self.tick, salt);
    }
};

var the: World = undefined;
var up = false;

/// The world. Made at first use: by then the engine can be asked for arrays.
pub fn get() *World {
    if (!up) {
        the.init();
        up = true;
    }
    return &the;
}

/// A new park: everything let go, the tick back to 0.
pub fn reset() void {
    jobs.quiet();
    shutdown();
    jobs.threads = @max(1, jobs.threads);
    // A new park must not keep the previous world's rows.
    check.holds(!up, "reset let the world go");
    check.holds(jobs.threads >= 1, "a job has at least one thread");
}

/// The library is being unloaded: nothing of the engine's may be held after this.
pub fn shutdown() void {
    jobs.halt();
    if (up) {
        the.deinit();
        up = false;
    }
}
