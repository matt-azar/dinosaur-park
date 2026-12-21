//! Pack, dropped packs and cabin lockers use the same perishable stacks.
//! Mixing meat keeps the mean age of all its portions, including transfers.
const std = @import("std");
const tm = @import("park").timers;
pub const Item = enum { wood, fiber, raw, cooked, bandage };
pub const Transfer = struct { item: Item, count: u16 = 1 };

// HUD.PACK_STACK and Camp.move_store. Bulk moves leave medical supplies
// and crafting fiber in place. Raw and cooked meat share carrying space.
pub const materials = [_]Item{ .wood, .raw, .cooked };

pub fn stack(item: Item) u16 {
    return switch (item) {
        .wood => 10,
        .raw, .cooked => 5,
        .fiber, .bandage => 1,
    };
}

pub fn bulk(pack: Pack, locker: Pack, into: bool) [materials.len]Transfer {
    var from = if (into) pack else locker;
    var to = if (into) locker else pack;
    var moves: [materials.len]Transfer = undefined;
    for (materials, &moves) |item, *move| {
        const n = from.move(&to, !into, .{ .item = item, .count = from.count(item) });
        move.* = .{ .item = item, .count = n };
    }
    return moves;
}
pub const Build = enum {
    fence,
    gate,
    fire,
    cabin,
    tower,
    snare,

    pub fn wood(kind: Build) u16 {
        return switch (kind) {
            .fence => 2,
            .gate, .fire => 3,
            .cabin => 30,
            .tower => 40,
            .snare => 1,
        };
    }
    pub fn fiber(kind: Build) u16 {
        return if (kind == .snare) 3 else 0;
    }
    pub fn name(kind: Build) []const u8 {
        return switch (kind) {
            .fence => "Fence",
            .gate => "Gate",
            .fire => "Campfire",
            .cabin => "Cabin",
            .tower => "Lookout",
            .snare => "Snare",
        };
    }
};

pub const wood_max = 40;
pub const fiber_max = 20;
pub const meat_max = 10;
pub const water_max = 4;
pub const raw_keeps = 480;
pub const cooked_keeps = 1440;
// A day is 7,200 steps of 1/15 second. A tiny residual after the
// last step must not postpone expiry, recovery, or waking by a tick.
pub const second_tolerance = 1e-8;

pub const Pack = struct {
    wood: u16 = 0,
    fiber: u16 = 0,
    raw: u16 = 0,
    cooked: u16 = 0,
    bandage: u16 = 0,
    raw_age: f64 = 0,
    cooked_age: f64 = 0,

    pub fn carried() Pack {
        return .{ .bandage = 2 };
    }
    pub fn count(p: *const Pack, item: Item) u16 {
        return switch (item) {
            inline else => |kind| @field(p, @tagName(kind)),
        };
    }
    pub fn meat(p: *const Pack) u32 {
        return @as(u32, p.cooked) + p.raw;
    }
    pub fn empty(p: *const Pack) bool {
        return p.wood == 0 and p.fiber == 0 and p.meat() == 0 and p.bandage == 0;
    }
    pub fn room(p: *const Pack, item: Item) u16 {
        return switch (item) {
            .wood => wood_max -| p.wood,
            .fiber => fiber_max -| p.fiber,
            .raw, .cooked => @intCast(meat_max -| p.meat()),
            .bandage => std.math.maxInt(u16) - p.bandage,
        };
    }
    pub fn canBuild(p: *const Pack, kind: Build) bool {
        return p.wood >= kind.wood() and p.fiber >= kind.fiber();
    }
    pub fn validate(p: *const Pack, portable: bool) !void {
        if (p.raw_age < 0 or p.raw_age >= raw_keeps or p.cooked_age < 0 or p.cooked_age >= cooked_keeps or
            (p.raw == 0 and p.raw_age != 0) or (p.cooked == 0 and p.cooked_age != 0)) return error.InvalidPerishable;
        if (portable and (p.wood > wood_max or p.fiber > fiber_max or p.meat() > meat_max)) return error.OverloadedPack;
    }
    pub fn left(p: *const Pack, item: Item) f64 {
        return switch (item) {
            .raw => raw_keeps - p.raw_age,
            .cooked => cooked_keeps - p.cooked_age,
            else => 0,
        };
    }
    pub fn spoil(p: *Pack, dt: f64) u32 {
        var lost: u32 = 0;
        if (p.raw > 0) {
            p.raw_age = tm.add(p.raw_age, dt);
            if (p.raw_age >= raw_keeps - second_tolerance) {
                lost += p.raw;
                p.remove(.raw, p.raw);
            }
        }
        if (p.cooked > 0) {
            p.cooked_age = tm.add(p.cooked_age, dt);
            if (p.cooked_age >= cooked_keeps - second_tolerance) {
                lost += p.cooked;
                p.remove(.cooked, p.cooked);
            }
        }
        return lost;
    }
    pub fn remove(p: *Pack, item: Item, n: u16) void {
        switch (item) {
            inline else => |kind| @field(p, @tagName(kind)) -= n,
        }
        if (item == .raw and p.raw == 0) p.raw_age = 0;
        if (item == .cooked and p.cooked == 0) p.cooked_age = 0;
    }
    pub fn add(p: *Pack, item: Item, n: u16, age: f64) void {
        if (n == 0) return;
        const was: f64 = @floatFromInt(p.count(item));
        const amount: f64 = @floatFromInt(n);
        if (item == .raw) p.raw_age = (p.raw_age * was + age * amount) / (was + amount);
        if (item == .cooked) p.cooked_age = (p.cooked_age * was + age * amount) / (was + amount);
        switch (item) {
            inline else => |kind| @field(p, @tagName(kind)) += n,
        }
    }
    pub fn move(from: *Pack, to: *Pack, portable: bool, transfer: Transfer) u16 {
        const i = transfer.item;
        const space = if (portable) to.room(i) else std.math.maxInt(u16) - to.count(i);
        const n = @min(transfer.count, space, from.count(i));
        if (n == 0) return 0;
        to.add(i, n, switch (i) {
            .raw => from.raw_age,
            .cooked => from.cooked_age,
            else => 0,
        });
        from.remove(i, n);
        return n;
    }
    pub fn recover(from: *Pack, to: *Pack) u16 {
        var moved: u16 = 0;
        for ([_]Item{ .wood, .cooked, .raw }) |i| moved += from.move(to, true, .{ .item = i, .count = from.count(i) });
        return moved;
    }
};

pub const Drop = struct { x: f64, z: f64, bag: Pack };
pub const Locker = struct { lot: u32, store: Pack = .{} };
pub const Site = struct {
    cell: i32,
    /// A fire burns down to zero, then its ashes are visible for 240s.
    /// For a snare positive seconds mean waiting and nonpositive
    /// seconds are the negated age of its catch until theft or collection.
    kind: enum { fire, snare },
    remaining: f64,
    pub fn lit(site: Site) bool {
        return site.kind == .fire and site.remaining > 0;
    }
    pub fn full(site: Site) bool {
        return site.kind == .snare and site.remaining <= 0;
    }
};
pub const Work = struct {
    kind: enum { tree, fence_h, fence_v, building, snare },
    cell: i32,
    id: u32,
    steps: u8 = 0,
};

test "survival stacks preserve ages, bag capacity and expiry across a cabin stay" {
    const t = std.testing;
    var bag: Pack = .{ .raw = 4, .cooked = 6, .raw_age = 240 };
    var locker: Pack = .{ .raw = 2 };
    try t.expectEqual(2, bag.move(&locker, false, .{ .item = .raw, .count = 2 }));
    try t.expectEqual(120, locker.raw_age);
    try t.expectEqual(2, locker.move(&bag, true, .{ .item = .raw, .count = 4 }));
    try t.expectEqual(180, bag.raw_age);
    try t.expectEqual(4, bag.spoil(300));
    try t.expectEqual(0, bag.raw_age);
    try t.expectEqual(6, bag.meat());
    try bag.validate(true);
}

test "locker shortcuts respect stack limits, shared meat space and ages" {
    const t = std.testing;
    var bag: Pack = .{ .wood = 37, .fiber = 3, .raw = 2, .raw_age = 90, .cooked = 6, .bandage = 1 };
    var locker: Pack = .{ .wood = 16, .raw = 4, .raw_age = 10, .cooked = 7, .cooked_age = 120 };
    for (bulk(bag, locker, false)) |x| try t.expectEqual(x.count, locker.move(&bag, true, x));
    try t.expectEqualDeep(Pack{ .wood = 40, .fiber = 3, .raw = 4, .raw_age = 50, .cooked = 6, .bandage = 1 }, bag);
    for (bulk(bag, locker, false)) |x| try t.expectEqual(0, x.count);
    for (bulk(bag, locker, true)) |x| try t.expectEqual(x.count, bag.move(&locker, false, x));
    try t.expectEqualDeep(Pack{ .fiber = 3, .bandage = 1 }, bag);
    try t.expectEqual(53, locker.wood);
    try t.expectEqual(6, locker.raw);
    try t.expectEqual(13, locker.cooked);
    try t.expectEqual(10, locker.move(&bag, true, .{ .item = .wood, .count = stack(.wood) }));
    try t.expectEqual(5, locker.move(&bag, true, .{ .item = .raw, .count = stack(.raw) }));
    try t.expectEqual(5, locker.move(&bag, true, .{ .item = .cooked, .count = stack(.cooked) }));
    try bag.validate(true);
    try locker.validate(false);
}

test "every camp project requires exactly its listed materials" {
    for (std.enums.values(Build), [_]u16{ 2, 3, 3, 30, 40, 1 }) |kind, wood| {
        var pack: Pack = .{ .wood = wood, .fiber = if (kind == .snare) 3 else 0 };
        try std.testing.expect(pack.canBuild(kind));
        pack.wood -= 1;
        try std.testing.expect(!pack.canBuild(kind));
        if (pack.fiber > 0) {
            pack.wood += 1;
            pack.fiber -= 1;
            try std.testing.expect(!pack.canBuild(kind));
        }
    }
}
