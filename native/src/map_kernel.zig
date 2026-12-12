//! MapKernel: lookups on a map. A new kernel has a map of its own (a preview
//! island, a test). After `use_world()` it reads and writes the world's map,
//! the running park's, which every other kernel sees (world.zig). Takes the
//! script's arrays (shared, copy on write) and answers single and batch
//! queries. `Terrain.height_at_gd` is its reference in `--nativetest`.
const gd = @import("gdext.zig");
const world = @import("world.zig");
const Map = @import("map.zig").Map;

pub const MapKernel = struct {
    pub const VERSION: i64 = 2;

    own: Map,
    shared: bool,

    pub fn init(self: *MapKernel) void {
        self.shared = false;
        self.own.init();
    }
    pub fn deinit(self: *MapKernel) void {
        self.own.deinit();
    }
    inline fn map(self: *MapKernel) *Map {
        return if (self.shared) &world.get().map else &self.own;
    }

    /// From now on this kernel is the world's map: the park's terrain calls it.
    pub fn useWorld(self: *MapKernel) void {
        self.shared = true;
        self.own.deinit();
        self.own.init();
    }
    /// 1 if this kernel is the world's map.
    pub fn inWorld(self: *MapKernel) i64 {
        return @intFromBool(self.shared);
    }
    /// How many times heights were handed to this kernel's map.
    pub fn rev(self: *MapKernel) i64 {
        return self.map().rev;
    }
    /// Terrain's corner heights: (n + 1) * (n + 1) values, `cell` meters apart.
    pub fn setHeights(self: *MapKernel, heights: *const gd.PackedFloat32Array, n: i64, cell: f64) void {
        _ = self.map().setHeights(heights, n, cell);
    }
    /// Terrain.height_at.
    pub fn heightAt(self: *MapKernel, x: f64, z: f64) f64 {
        return self.map().heightAt(x, z);
    }
    /// Terrain.height_at for every point (x, z), as 32-bit floats.
    pub fn heightsAt(self: *MapKernel, points: *const gd.PackedVector2Array) gd.PackedFloat32Array {
        var out = gd.PackedFloat32Array.init();
        const m = self.map();
        if (!m.hasHeights()) return out;
        const src = points.items();
        out.resize(src.len);
        for (out.itemsMut(), src) |*o, p| o.* = @floatCast(m.field.heightAt(p.x, p.y));
        return out;
    }

    pub fn register() void {
        const n = "MapKernel";
        gd.registerClass(MapKernel, n);
        gd.registerMethod(MapKernel, n, "use_world", useWorld);
        gd.registerMethod(MapKernel, n, "in_world", inWorld);
        gd.registerMethod(MapKernel, n, "rev", rev);
        gd.registerMethod(MapKernel, n, "set_heights", setHeights);
        gd.registerMethod(MapKernel, n, "height_at", heightAt);
        gd.registerMethod(MapKernel, n, "heights_at", heightsAt);
    }
};
