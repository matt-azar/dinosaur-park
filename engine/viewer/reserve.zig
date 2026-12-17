//! Reserve window and the familiar two-tab animal census. The map tools
//! receive an ordinary release request only after the player picks a site.
const std = @import("std");
const park = @import("park");
const hud = @import("hud.zig");
const dev = @import("development.zig");
const wildlife = @import("../wildlife.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Text = []const u8;
pub const Creature = union(enum) {
    dinosaur: u8,
    goat,
    pig,

    pub fn name(self: Creature, s: *const Simulation) Text {
        return switch (self) {
            .dinosaur => |index| s.catalog.?.data().species[index].name,
            .goat => "Goat",
            .pig => "Pig",
        };
    }
    pub fn release(self: Creature, s: *const Simulation, x: u16, z: u16) wildlife.Action {
        return switch (self) {
            .dinosaur => |index| .{ .release = .{ .species = s.catalog.?.data().species[index].id, .x = x, .z = z } },
            .goat, .pig => .{ .livestock = .{ .kind = if (self == .goat) .goat else .pig, .x = x, .z = z } },
        };
    }
    fn indexOf(self: Creature) usize {
        return switch (self) {
            .dinosaur => |i| i,
            .goat => 256,
            .pig => 257,
        };
    }
    fn sameStock(self: Creature, a: *const park.animals.Stock) bool {
        return !a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE) and a.kind == @as(f64, if (self == .goat) park.spatial.GOAT else park.spatial.PIG);
    }
};

pub const Tab = enum { animals, ecosystem };
pub const Ui = struct {
    tab: Tab = .animals,
    shown: [262]bool = [_]bool{ true, true } ++ @as([260]bool, @splat(false)),
    cursor: [258]u32 = @splat(0),
    offset: usize = 0,
};
pub const Action = union(enum) {
    tab: Tab,
    toggle: u16,
    next: Creature,
    follow: u32,
    place: Creature,
    stock,
    back,
    more,
};
pub const Effect = union(enum) { none, follow: usize, stock: u32, place: Creature, command: wildlife.Action };

pub fn click(ui: *Ui, s: *const Simulation, action: Action) !Effect {
    if (!s.isReserve() or s.catalog == null or s.population == null) return error.ReserveRequired;
    const b = &s.population.?.herd;
    switch (action) {
        .tab => |tab| {
            ui.tab = tab;
            ui.offset = 0;
        },
        .toggle => |idx| {
            if (idx >= ui.shown.len) return error.UnknownSpecies;
            ui.shown[idx] = !ui.shown[idx];
        },
        .back => ui.offset -|= 1,
        .more => ui.offset +|= 1,
        .stock => return .{ .command = .{ .stock_island = 0 } },
        .place => |creature| {
            if (creature == .dinosaur and creature.dinosaur >= s.catalog.?.data().species.len) return error.UnknownSpecies;
            return .{ .place = creature };
        },
        .follow => |number| {
            for (b.kernel.d_live, 0..) |live, i| {
                if (live == 0) continue;
                const d = b.kernel.dinoRow(i);
                if (!d.has(park.spatial.DEAD | park.spatial.GONE) and d.number == @as(f64, @floatFromInt(number))) return .{ .follow = i };
            }
            return error.AnimalUnavailable;
        },
        .next => |kind| {
            const cursor = &ui.cursor[kind.indexOf()];
            const list = if (kind == .dinosaur) b.kernel.d_live else b.kernel.s_live;
            var selected: ?usize = null;
            var lowest: u32 = std.math.maxInt(u32);
            for (list, 0..) |live, i| {
                if (live == 0) continue;
                const n: u32 = if (kind == .dinosaur) blk: {
                    const d = b.kernel.dinoRow(i);
                    if (d.has(park.spatial.DEAD | park.spatial.GONE) or b.plans[i].wild.species != kind.dinosaur) continue;
                    break :blk @intFromFloat(d.number);
                } else blk: {
                    const a = b.kernel.stockRow(i);
                    if (!kind.sameStock(a)) continue;
                    break :blk @intFromFloat(a.number);
                };
                const rank = n -% (cursor.* +% 1);
                if (selected == null or rank < lowest) {
                    selected = i;
                    lowest = rank;
                }
            }
            const index = selected orelse return error.AnimalUnavailable;
            if (kind == .dinosaur) {
                cursor.* = @intFromFloat(b.kernel.dinoRow(index).number);
                return .{ .follow = index };
            }
            cursor.* = @intFromFloat(b.kernel.stockRow(index).number);
            return .{ .stock = cursor.* };
        },
    }
    return .none;
}

pub fn draw(c: hud.Canvas, s: *const Simulation) !void {
    if (!s.isReserve() or s.population == null or s.catalog == null) return;
    try dev.frame(c, "Nature Reserve", 500, 170);
    const census = @import("../stock_birth.zig").census(&s.population.?.herd);
    var buf: [128]u8 = undefined;
    try c.label(27, 115, try std.fmt.bufPrint(&buf, "{d} dinosaurs, {d} goats and pigs, {d} eggs", .{ census.dinosaurs, census.stock, census.eggs }), dev.ink);
    try c.button(27, 162, 148, 31, "Stock the island", .{ .reserve = .stock }, false);
}
