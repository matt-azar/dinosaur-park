//! The player as an egg in a nest (Matt, 2026-12-20: "let the player play
//! as an egg"). The egg is the clutch's first. WASD or a click rocks it
//! (drawn by the view, `presentation/animal_world.zig`), and once the clutch
//! is due the same input breaks it open: the whole clutch hatches through
//! the breeding mechanic's own hatching and the player becomes the first
//! hatchling. Until then the clutch waits for the player
//! (`breeding.incubate`). A clutch eaten, sold or lost hands the player back.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Nest = @import("../dinosaurs/ecology.zig").Nest;
const breeding = @import("../dinosaurs/breeding.zig");

fn nest(s: *const Simulation, id: u32) ?*const Nest {
    const p = &(s.population orelse return null);
    const i = p.herd.ecology.index(id) orelse return null;
    return &p.herd.ecology.nests.items[i];
}

pub fn exists(s: *const Simulation, id: u32) bool {
    return nest(s, id) != null;
}

/// Whether the clutch is due, so the next push hatches it.
pub fn due(s: *const Simulation, id: u32) bool {
    const n = nest(s, id) orelse return false;
    return n.days <= 1e-10;
}

/// Game days until the clutch is due (0 once it is).
pub fn days(s: *const Simulation, id: u32) f64 {
    const n = nest(s, id) orelse return 0;
    return @max(0, n.days);
}

/// The nest's center on the ground, where the player's egg lies.
pub fn at(s: *const Simulation, id: u32) ?park.map.Point {
    const n = nest(s, id) orelse return null;
    const m = &park.world.get().map;
    const cell: i64 = n.cell;
    return m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
}

/// A fixed facing for each nest, so the camera starts the same way.
pub fn heading(s: *const Simulation, id: u32) f64 {
    _ = s;
    const h = std.hash.int(id *% 0x9E3779B9);
    return @as(f64, @floatFromInt(h & 0xffff)) / 65535 * 2 * std.math.pi;
}

pub fn body(s: *const Simulation, id: u32) ?@import("played_animal.zig").Body {
    const n = nest(s, id) orelse return null;
    const p = at(s, id).?;
    const y = park.world.get().map.groundY(p.x, p.z);
    const size = @import("../dinosaurs/nest_site.zig").size(s.population.?.herd.ecology.species[n.species].bulk);
    return .{
        .x = p.x,
        .y = y,
        .z = p.z,
        .px = p.x,
        .py = y,
        .pz = p.z,
        .heading = heading(s, id),
        .health = 1,
        .hunger = 0,
        .thirst = 0,
        .size = 0.45 * size,
        .speed = 0,
    };
}

/// "Edmontosaurus egg".
pub fn title(s: *const Simulation, id: u32, buf: []u8) []const u8 {
    const n = nest(s, id) orelse return "Egg";
    const data = (s.catalog orelse return "Egg").data();
    if (n.species >= data.species.len) return "Egg";
    return std.fmt.bufPrint(buf, "{s} egg", .{data.species[n.species].name}) catch "Egg";
}

/// WASD or a click. Before the clutch is due the egg only rocks, which
/// the view draws. Once due the clutch hatches and the player is its
/// first hatchling, in the same view (first or third person).
pub fn push(s: *Simulation, id: u32) anyerror!void {
    const p = &(s.population orelse return error.AnimalUnavailable);
    // Sold or eaten earlier in the same frame: the next step hands back.
    const i = p.herd.ecology.index(id) orelse return error.AnimalUnavailable;
    if (p.herd.ecology.nests.items[i].days > 1e-10) return;
    const a = &s.owner.animal;
    const first = a.first;
    const yaw = a.input.yaw;
    const n = p.herd.ecology.nests.orderedRemove(i);
    a.* = .{};
    const born = breeding.hatchClutch(s, n) catch |err| {
        s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = "egg_lost" });
        return err;
    };
    @import("../buildings/construction.zig").refreshStock(s);
    const h = born orelse {
        // No room to hatch here: in a park the eggs wait at the hatchery.
        s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = if (s.isReserve()) "egg_failed" else "egg_hatchery" });
        return;
    };
    const played = @import("played_animal.zig");
    played.apply(s, .{ .take = .{ .dinosaur = h } }) catch {
        s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = "egg_released" });
        return;
    };
    a.first = first;
    a.input.yaw = yaw;
    s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = "egg_hatched" });
}

test {
    _ = @import("played_egg_test.zig");
}
