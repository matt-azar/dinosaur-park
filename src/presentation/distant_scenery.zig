//! Secondary triangle lists from tools/standalone/art/scenery_lods.py.
//! The original vertices and material slots stay in the model batch.
const std = @import("std");
const data = @import("../core/assets/model_data.zig");
const bounds = @import("rendering/bounds.zig");
const geo = @import("rendering/mesh.zig");

pub const Level = struct {
    error_m: f32,
    counts: []const u32,
    indices: []const u32,
};

/// The buffer is embedded, but the model can come from any pack. A local
/// replacement or different vertex order must keep the full mesh.
pub fn decode(arena: std.mem.Allocator, blob: []const u8, model: *const data.Model, payload: []const u8) !?Level {
    var in = std.Io.Reader.fixed(payload);
    var hash: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(blob, &hash, .{});
    if (!std.mem.eql(u8, &hash, try in.take(32))) return null;
    const error_m: f32 = @bitCast(try in.takeInt(u32, .little));
    if (!(error_m > 0 and error_m < 1)) return error.InvalidSceneryLevel;
    const counts = try arena.alloc(u32, model.surfaces.len);
    var total: usize = 0;
    for (counts, model.surfaces) |*count, surface| {
        count.* = try in.takeInt(u32, .little);
        if (count.* == 0 or count.* > surface.count or count.* % 3 != 0) return error.InvalidSceneryLevel;
        total += count.*;
    }
    if (total >= model.indices.len or total * 2 != in.bufferedLen()) return error.InvalidSceneryLevel;
    const indices = try arena.alloc(u32, total);
    for (indices) |*index| {
        index.* = try in.takeInt(u16, .little);
        if (index.* >= model.vertices.len) return error.InvalidSceneryLevel;
    }
    return .{ .error_m = error_m, .counts = counts, .indices = indices };
}

/// Project the simplifier's error at the nearest edge of the sphere. Zoom
/// and wide windows use the same depth convention as View.coverage. Keep
/// the far level a little longer on approach to prevent flicker.
pub fn distant(view: *const bounds.View, sphere: bounds.Sphere, error_m: f32, was_far: bool) bool {
    if (view.quality >= 2) return false;
    const depth = geo.dot(geo.sub(sphere.center, view.eye), view.forward) - sphere.radius;
    const fraction: f32 = if (view.quality < 1) 0.0016 else 0.001;
    const limit = if (was_far) fraction * 1.1 else fraction;
    return error_m * view.focal < 2 * depth * limit;
}

test "scenery detail follows projected error, approach, zoom and preset changes" {
    var view: bounds.View = .{
        .eye = @splat(0),
        .forward = .{ 0, 0, 1 },
        .focal = 2,
        .quality = 0,
        .planes = undefined,
        .fog_end = 300,
    };
    var s = bounds.Sphere{ .center = .{ 0, 0, 55 }, .radius = 6 };
    try std.testing.expect(!distant(&view, s, 0.08, false));
    try std.testing.expect(distant(&view, s, 0.08, true));
    s.center[2] = 70;
    try std.testing.expect(distant(&view, s, 0.08, false));
    view.quality = 1;
    try std.testing.expect(!distant(&view, s, 0.08, true));
    s.center[2] = 100;
    try std.testing.expect(distant(&view, s, 0.08, false));
    view.focal = 4;
    try std.testing.expect(!distant(&view, s, 0.08, true));
    view.quality = 2;
    try std.testing.expect(!distant(&view, s, 0.04, true));
}

test "scenery level checks the source, material counts and index bounds" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const mesh: data.Model = .{
        .vertices = &@as([4]data.Vertex, undefined),
        .indices = &.{ 0, 1, 2, 0, 2, 3, 1, 2, 3 },
        .surfaces = &.{ .{ .first = 0, .count = 6 }, .{ .first = 6, .count = 3 } },
        .min = @splat(0),
        .max = @splat(1),
    };
    var bytes: [56]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("model", bytes[0..32], .{});
    var out = std.Io.Writer.fixed(bytes[32..]);
    try out.writeInt(u32, @bitCast(@as(f32, 0.08)), .little);
    try out.writeInt(u32, 3, .little);
    try out.writeInt(u32, 3, .little);
    for ([_]u16{ 0, 1, 3, 1, 2, 3 }) |v| try out.writeInt(u16, v, .little);
    try t.expect(try decode(a, "new", &mesh, &bytes) == null);
    const level = (try decode(a, "model", &mesh, &bytes)).?;
    try t.expectEqualSlices(u32, &.{ 3, 3 }, level.counts);
    try t.expectEqualSlices(u32, &.{ 0, 1, 3, 1, 2, 3 }, level.indices);
    try t.expectError(error.InvalidSceneryLevel, decode(a, "model", &mesh, bytes[0..54]));
    bytes[54] = 4;
    try t.expectError(error.InvalidSceneryLevel, decode(a, "model", &mesh, &bytes));
    bytes[36] = 2;
    try t.expectError(error.InvalidSceneryLevel, decode(a, "model", &mesh, &bytes));
}

/// Low can drop pieces below roughly 1.6 scene pixels at 773 lines.
/// Use a conservative stretch for scaled landmarks and sloping panels.
pub fn stretch(m: data.Mat4) f32 {
    // The largest absolute row sum of MᵀM bounds its largest eigenvalue.
    var limit: f32 = 0;
    inline for (0..3) |i| {
        var row: f32 = 0;
        inline for (0..3) |j| row += @abs(geo.dot(m[i * 4 ..][0..3].*, m[j * 4 ..][0..3].*));
        limit = @max(limit, row);
    }
    return @sqrt(limit);
}

pub fn smallest(view: *const bounds.View, sphere: bounds.Sphere, error_m: f32, active: bool) bool {
    if (view.quality >= 1 or error_m <= 0) return false;
    const depth = geo.dot(geo.sub(sphere.center, view.eye), view.forward) - sphere.radius;
    const fraction: f32 = if (active) 0.0022 else 0.002;
    return error_m * view.focal < 2 * depth * fraction;
}

test "Low rigid meshes protect nearby panels, scaled lots and higher presets" {
    var view = bounds.View{ .planes = undefined, .eye = @splat(0), .forward = .{ 0, 0, 1 }, .quality = 0, .focal = 2, .fog_end = 500 };
    const s = bounds.Sphere{ .center = .{ 0, 0, 125 }, .radius = 10 };
    try std.testing.expect(!smallest(&view, s, 0.24, false));
    try std.testing.expect(smallest(&view, s, 0.24, true));
    try std.testing.expect(smallest(&view, s, 0.11, false));
    try std.testing.expect(!smallest(&view, s, 0, true));
    var m = bounds.world(@splat(0), 0.47, .{ 3, 1, 1 });
    try std.testing.expectApproxEqAbs(@as(f32, 3), stretch(m), 0.0001);
    m[1] = 1;
    try std.testing.expect(stretch(m) >= @sqrt(@as(f32, 10)));
    try std.testing.expect(!smallest(&view, s, 0.11 * stretch(m), true));
    view.quality = 1;
    try std.testing.expect(!smallest(&view, s, 0.11, true));
}
