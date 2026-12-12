//! The park's map as the library holds it: what every kernel asks about the
//! ground. Part of the one `World` (world.zig). The script hands its arrays
//! over whenever they change (they are shared, copy on write: nothing is
//! copied), and `rev` counts the handovers.
//!
//! Today: the terrain's corner heights. The cell grids (water, walkable,
//! regions, bridges, fence edges) join it here (workstream F).
const gd = @import("gdext.zig");
const HeightField = @import("height_field.zig").HeightField;

pub const Map = struct {
    heights: gd.PackedFloat32Array, // shares the script's array
    field: HeightField,
    /// Goes up each time the heights are handed over.
    rev: i64,

    pub fn init(self: *Map) void {
        self.* = .{ .heights = gd.PackedFloat32Array.init(), .field = .{}, .rev = 0 };
    }
    pub fn deinit(self: *Map) void {
        self.heights.deinit();
        self.field = .{};
    }

    /// Terrain's corner heights: (n + 1) * (n + 1) values, `cell` meters
    /// apart. Heights of any other size are ignored (false).
    pub fn setHeights(self: *Map, heights: *const gd.PackedFloat32Array, n: i64, cell: f64) bool {
        if (n < 0 or heights.len() != @as(usize, @intCast((n + 1) * (n + 1)))) return false;
        self.heights.deinit();
        self.heights = heights.share();
        self.field = .{ .heights = self.heights.items(), .n = n, .cell = cell };
        self.rev += 1;
        return true;
    }
    pub inline fn hasHeights(self: *const Map) bool {
        return self.field.heights.len != 0;
    }
    /// Terrain.height_at: 0 with no heights.
    pub inline fn heightAt(self: *const Map, x: f64, z: f64) f64 {
        if (self.field.heights.len == 0) return 0.0;
        return self.field.heightAt(x, z);
    }
};
