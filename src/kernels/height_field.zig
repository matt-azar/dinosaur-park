//! Height queries over a square grid of corner samples.
pub const HeightField = struct {
    heights: []const f32 = &.{}, // (n + 1) * (n + 1) corners
    n: i64 = 0,
    cell: f64 = 2.0,

    inline fn vh(self: *const HeightField, x: i64, z: i64) f64 {
        const cx: usize = @intCast(@max(0, @min(self.n, x)));
        const cz: usize = @intCast(@max(0, @min(self.n, z)));
        return self.heights[cz * @as(usize, @intCast(self.n + 1)) + cx];
    }

    /// Terrain.height_at, step for step, in doubles as GDScript computes it.
    pub fn heightAt(self: *const HeightField, wx: f64, wz: f64) f64 {
        const top = @as(f64, @floatFromInt(self.n)) - 0.001;
        const fx = @max(0.0, @min(top, wx / self.cell));
        const fz = @max(0.0, @min(top, wz / self.cell));
        const ix: i64 = @intFromFloat(fx);
        const iz: i64 = @intFromFloat(fz);
        const tx = fx - @as(f64, @floatFromInt(ix));
        const tz = fz - @as(f64, @floatFromInt(iz));
        const h00 = self.vh(ix, iz);
        const h10 = self.vh(ix + 1, iz);
        const h01 = self.vh(ix, iz + 1);
        const h11 = self.vh(ix + 1, iz + 1);
        if (tx >= tz) return h00 + (h10 - h00) * tx + (h11 - h10) * tz;
        return h00 + (h11 - h01) * tx + (h01 - h00) * tz;
    }
};
