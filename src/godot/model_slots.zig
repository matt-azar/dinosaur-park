//! Which model draw slots changed this frame (item-212, optimization sweep
//! item 13).
//!
//! A slot is one Godot MultiMesh and its instance: one mesh part drawn with
//! one surface, shadow mode and material style. godot/scripts/host.gd owns
//! the RIDs and materials. This table owns the decision the script used to
//! make for every slot every frame: is the slot new, did its instance count,
//! rows or first row move, should it show or hide. Only slots with a change
//! reach the script (`update`'s ops), so a camera at rest over a built park
//! costs the script nothing for its fixed scenery.
//!
//! The rules are the ones `_draw_models` had: a count change reallocates and
//! sends the rows again, rows are compared value for value (here as bytes:
//! the same floats, so the same uploads), a slot not drawn this frame hides.
//! Several draws with the same key in one frame are taken in order, as before.
const std = @import("std");

/// Op bits (host.gd's SLOT_* constants).
pub const op_new = 1;
pub const op_alloc = 2;
pub const op_rows = 4;
pub const op_start = 8;
pub const op_show = 16;
pub const op_hide = 32;

/// Draw lanes (src/godot/gpu.zig `Draw`).
const lane_mesh = 0;
const lane_first = 1;
const lane_count = 2;
const lane_start = 3;
const lane_instances = 4;
const lane_surface = 5;
const lane_flags = 9;
const flag_glass = 2;
const flag_shadow_only = 4;
const flag_no_shadow = 8;
const flag_cutout = 16;
const flag_has_albedo = 32;
const style_mask: u32 = flag_glass | flag_cutout | flag_has_albedo | (3 << 8) | (3 << 10);

/// Floats per instance row (MultiMesh's 3D transform).
pub const row_floats = 12;

/// What makes a slot: host.gd's slot key, "mesh:first:count:surface:shadow:style".
pub const Key = struct {
    mesh: u32,
    first: u32,
    count: u32,
    surface: u32,
    /// 0 casts, 1 casts none (or glass), 2 shadow only.
    shadow: u32,
    style: u32,

    pub fn of(d: [10]u32) Key {
        const flags = d[lane_flags];
        const shadow: u32 = if (flags & flag_shadow_only != 0) 2 else if (flags & (flag_no_shadow | flag_glass) != 0) 1 else 0;
        return .{
            .mesh = d[lane_mesh],
            .first = d[lane_first],
            .count = d[lane_count],
            .surface = d[lane_surface],
            .shadow = shadow,
            .style = flags & style_mask,
        };
    }
};

const Slot = struct {
    key: Key,
    live: bool = true,
    /// Instances allocated, -1 before the first.
    n: i64 = -1,
    /// The first row the shader was told, -1 to tell it again.
    start: i64 = -1,
    shown: bool = false,
    used: bool = false,
    has_rows: bool = false,
    rows: std.ArrayList(f32) = .empty,
};

pub const Slots = struct {
    gpa: std.mem.Allocator,
    slots: std.ArrayList(Slot) = .empty,
    free: std.ArrayList(u32) = .empty,
    index: std.AutoHashMapUnmanaged(Key, u32) = .empty,
    ops: std.ArrayList(i32) = .empty,

    pub fn init(gpa: std.mem.Allocator) Slots {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Slots) void {
        for (self.slots.items) |*s| s.rows.deinit(self.gpa);
        self.slots.deinit(self.gpa);
        self.free.deinit(self.gpa);
        self.index.deinit(self.gpa);
        self.ops.deinit(self.gpa);
    }

    /// This frame's changes, three lanes each: slot id, op bits, and the
    /// draw's index in `draws` (-1 for a hide). `rows` holds every visible
    /// instance's transform, `row_floats` apiece, as host.instances() gives
    /// it. Good until the next call.
    pub fn update(self: *Slots, draws: []const [10]u32, rows: []const f32) ![]const i32 {
        self.ops.clearRetainingCapacity();
        for (self.slots.items) |*s| s.used = false;
        for (draws, 0..) |d, at| {
            const count: i32 = @bitCast(d[lane_instances]);
            if (count <= 0) continue;
            const key = Key.of(d);
            var bits: i32 = 0;
            const got = try self.index.getOrPut(self.gpa, key);
            if (!got.found_existing) {
                got.value_ptr.* = try self.add(key);
                bits |= op_new;
            }
            const id = got.value_ptr.*;
            const s = &self.slots.items[id];
            if (s.n != count) {
                s.n = count;
                s.has_rows = false;
                bits |= op_alloc;
            }
            const start: usize = d[lane_start];
            const from = @min(start * row_floats, rows.len);
            const to = @min((start + @as(usize, @intCast(count))) * row_floats, rows.len);
            const now = rows[from..to];
            if (!s.has_rows or !std.mem.eql(u8, std.mem.sliceAsBytes(s.rows.items), std.mem.sliceAsBytes(now))) {
                s.rows.clearRetainingCapacity();
                try s.rows.appendSlice(self.gpa, now);
                s.has_rows = true;
                bits |= op_rows;
            }
            if (s.start != @as(i64, @intCast(start))) {
                s.start = @intCast(start);
                bits |= op_start;
            }
            if (!s.shown) {
                s.shown = true;
                bits |= op_show;
            }
            s.used = true;
            if (bits != 0) try self.ops.appendSlice(self.gpa, &.{ @intCast(id), bits, @intCast(at) });
        }
        for (self.slots.items, 0..) |*s, id| {
            if (s.live and s.shown and !s.used) {
                s.shown = false;
                try self.ops.appendSlice(self.gpa, &.{ @intCast(id), op_hide, -1 });
            }
        }
        return self.ops.items;
    }

    fn add(self: *Slots, key: Key) !u32 {
        if (self.free.pop()) |id| {
            var rows = self.slots.items[id].rows;
            rows.clearRetainingCapacity();
            self.slots.items[id] = .{ .key = key, .rows = rows };
            return id;
        }
        try self.slots.append(self.gpa, .{ .key = key });
        return @intCast(self.slots.items.len - 1);
    }

    /// Hides everything (models off): the ids that were shown.
    pub fn hideAll(self: *Slots) ![]const i32 {
        self.ops.clearRetainingCapacity();
        for (self.slots.items, 0..) |*s, id| {
            if (s.live and s.shown) {
                s.shown = false;
                try self.ops.append(self.gpa, @intCast(id));
            }
        }
        return self.ops.items;
    }

    /// The script hid this slot itself (gpu_cost.gd): show it again when next drawn.
    pub fn unshown(self: *Slots, id: usize) void {
        if (id < self.slots.items.len) self.slots.items[id].shown = false;
    }

    /// The script dropped its materials (a preset change in --shots): every
    /// slot gets its first row, and so its material, again when next drawn.
    pub fn dirty(self: *Slots) void {
        for (self.slots.items) |*s| s.start = -1;
    }

    /// The script freed this slot (its mesh was released): the id is free.
    pub fn drop(self: *Slots, id: usize) !void {
        if (id >= self.slots.items.len or !self.slots.items[id].live) return;
        const s = &self.slots.items[id];
        _ = self.index.remove(s.key);
        s.live = false;
        s.shown = false;
        s.rows.clearRetainingCapacity();
        try self.free.append(self.gpa, @intCast(id));
    }
};

fn draw(mesh: u32, start: u32, count: u32, flags: u32) [10]u32 {
    return .{ mesh, 0, 6, start, count, 3, 0, 0, 0, flags };
}

test "a resting slot sends nothing, a moved one only its rows" {
    var t = Slots.init(std.testing.allocator);
    defer t.deinit();
    var rows: [24]f32 = @splat(1);
    const d = [_][10]u32{draw(1, 0, 2, 0)};
    try std.testing.expectEqualSlices(i32, &.{ 0, op_new | op_alloc | op_rows | op_start | op_show, 0 }, try t.update(&d, &rows));
    try std.testing.expectEqual(0, (try t.update(&d, &rows)).len);
    rows[13] = 2;
    try std.testing.expectEqualSlices(i32, &.{ 0, op_rows, 0 }, try t.update(&d, &rows));
}

test "count and first row changes, hiding and showing again" {
    var t = Slots.init(std.testing.allocator);
    defer t.deinit();
    const rows: [48]f32 = @splat(0);
    _ = try t.update(&.{draw(1, 0, 2, 0)}, &rows);
    // Same rows, one more instance: reallocate, so send them again.
    try std.testing.expectEqualSlices(i32, &.{ 0, op_alloc | op_rows, 0 }, try t.update(&.{draw(1, 0, 3, 0)}, &rows));
    try std.testing.expectEqualSlices(i32, &.{ 0, op_start, 0 }, try t.update(&.{draw(1, 1, 3, 0)}, &rows));
    try std.testing.expectEqualSlices(i32, &.{ 0, op_hide, -1 }, try t.update(&.{}, &rows));
    try std.testing.expectEqual(0, (try t.update(&.{}, &rows)).len);
    try std.testing.expectEqualSlices(i32, &.{ 0, op_show, 0 }, try t.update(&.{draw(1, 1, 3, 0)}, &rows));
    try std.testing.expectEqualSlices(i32, &.{0}, try t.hideAll());
    t.dirty();
    try std.testing.expectEqualSlices(i32, &.{ 0, op_start | op_show, 0 }, try t.update(&.{draw(1, 1, 3, 0)}, &rows));
}

test "shadow mode and style make separate slots, zero counts none, dropped ids come back" {
    var t = Slots.init(std.testing.allocator);
    defer t.deinit();
    const rows: [24]f32 = @splat(0);
    // Glass draws as no shadow: its own slot, as is shadow only. Clamp (bit 0) is not part of the key.
    const d = [_][10]u32{ draw(1, 0, 1, 0), draw(1, 0, 1, 1), draw(1, 0, 1, flag_shadow_only), draw(1, 0, 1, flag_glass), draw(2, 0, 0, 0) };
    const ops = try t.update(&d, &rows);
    // The clamp draw reuses the first slot with nothing changed: no op.
    try std.testing.expectEqual(9, ops.len);
    try std.testing.expectEqual(3, t.slots.items.len);
    try t.drop(1);
    _ = try t.update(&.{draw(1, 0, 1, flag_shadow_only)}, &rows);
    try std.testing.expectEqual(1, t.index.get(Key.of(draw(1, 0, 1, flag_shadow_only))).?);
}
