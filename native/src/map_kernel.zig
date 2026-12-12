//! MapKernel: lookups on the park's map. Takes the script's arrays (shared,
//! copy on write) and answers single and batch queries. The GDScript it stands
//! in for stays the reference and the fallback (scripts/util/native.gd).
const gd = @import("gdext.zig");
const HeightField = @import("height_field.zig").HeightField;

pub const MapKernel = struct {
    heights: gd.PackedFloat32Array, // shares the script's array (copy on write)
    field: HeightField,

    pub fn init(self: *MapKernel) void {
        self.* = .{ .heights = gd.PackedFloat32Array.init(), .field = .{} };
    }
    pub fn deinit(self: *MapKernel) void {
        self.heights.deinit();
    }

    /// Terrain's corner heights: (n + 1) * (n + 1) values, `cell` meters apart.
    pub fn setHeights(self: *MapKernel, heights: *const gd.PackedFloat32Array, n: i64, cell: f64) void {
        if (n < 0 or heights.len() != @as(usize, @intCast((n + 1) * (n + 1)))) return;
        self.heights.deinit();
        self.heights = heights.share();
        self.field = .{ .heights = self.heights.items(), .n = n, .cell = cell };
    }
    /// Terrain.height_at.
    pub fn heightAt(self: *MapKernel, x: f64, z: f64) f64 {
        if (self.field.heights.len == 0) return 0.0;
        return self.field.heightAt(x, z);
    }
    /// Terrain.height_at for every point (x, z), as 32-bit floats.
    pub fn heightsAt(self: *MapKernel, points: *const gd.PackedVector2Array) gd.PackedFloat32Array {
        var out = gd.PackedFloat32Array.init();
        if (self.field.heights.len == 0) return out;
        const src = points.items();
        out.resize(src.len);
        for (out.itemsMut(), src) |*o, p| o.* = @floatCast(self.field.heightAt(p.x, p.y));
        return out;
    }

    pub fn register() void {
        gd.registerClass(MapKernel, "MapKernel");
        gd.registerMethod(MapKernel, "MapKernel", "set_heights", setHeights);
        gd.registerMethod(MapKernel, "MapKernel", "height_at", heightAt);
        gd.registerMethod(MapKernel, "MapKernel", "heights_at", heightsAt);
    }
};
