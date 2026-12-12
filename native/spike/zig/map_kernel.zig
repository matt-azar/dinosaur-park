const gd = @import("gdext.zig");
const HeightField = @import("kernel.zig").HeightField;

const MapKernelZig = struct {
    heights: gd.PackedFloat32Array, // shares the script's array (copy on write)
    field: HeightField,

    pub fn init(self: *MapKernelZig) void {
        self.* = .{ .heights = gd.PackedFloat32Array.init(), .field = .{} };
    }
    pub fn deinit(self: *MapKernelZig) void {
        self.heights.deinit();
    }

    pub fn setHeights(self: *MapKernelZig, heights: *const gd.PackedFloat32Array, n: i64, cell: f64) void {
        if (n < 0 or heights.len() != @as(usize, @intCast((n + 1) * (n + 1)))) return;
        self.heights.deinit();
        self.heights = heights.share();
        self.field = .{ .heights = self.heights.items(), .n = n, .cell = cell };
    }
    pub fn heightAt(self: *MapKernelZig, x: f64, z: f64) f64 {
        if (self.field.heights.len == 0) return 0.0;
        return self.field.heightAt(x, z);
    }
    pub fn heightsAt(self: *MapKernelZig, points: *const gd.PackedVector2Array) gd.PackedFloat32Array {
        var out = gd.PackedFloat32Array.init();
        if (self.field.heights.len == 0) return out;
        const src = points.items();
        out.resize(src.len);
        for (out.itemsMut(), src) |*o, p| o.* = @floatCast(self.field.heightAt(p.x, p.y));
        return out;
    }
};

fn register() void {
    gd.registerClass(MapKernelZig, "MapKernelZig");
    gd.registerMethod(MapKernelZig, "MapKernelZig", "set_heights", MapKernelZig.setHeights);
    gd.registerMethod(MapKernelZig, "MapKernelZig", "height_at", MapKernelZig.heightAt);
    gd.registerMethod(MapKernelZig, "MapKernelZig", "heights_at", MapKernelZig.heightsAt);
}

export fn kernel_zig_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register);
}
