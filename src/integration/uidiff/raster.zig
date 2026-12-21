//! Headless CPU rasterizer for the Zig HUD triangle stream, used when
//! `.zig-cache/uidiff/want-shots` exists during `zig build test-uidiff` so
//! `tools/uidiff/sheet.py` can render 0.3.1 vs Zig contact sheets over flat gray (#808080).
const std = @import("std");
const park = @import("park");
const font = @import("../../ui/font.zig");
const atlas_meta = @import("../../viewer/atlas.zig");
const png = @import("../../core/assets/png.zig");
const minimap = @import("../../ui/hud/minimap.zig");
const Vertex = @import("../../presentation/rendering/types.zig").Vertex;

const Allocator = std.mem.Allocator;

pub const Atlas = struct {
    width: usize,
    height: usize,
    pixels: []u8,

    pub fn init(a: Allocator) !Atlas {
        var ui = try png.decode(a, @embedFile("../../viewer/atlas.rgba"));
        defer ui.deinit(a);
        var office = try png.decode(a, @embedFile("../../viewer/office.rgba"));
        defer office.deinit(a);
        if (ui.width != atlas_meta.width or ui.height != atlas_meta.height or office.width != 1024 or office.height != font.office_h) {
            return error.InvalidAtlas;
        }
        const total_w: usize = ui.width;
        const total_h: usize = font.texture_height;
        const pixels = try a.alloc(u8, total_w * total_h * 4);
        @memset(pixels, 0);
        const ui_bytes = @as(usize, ui.width) * ui.height * 4;
        @memcpy(pixels[0..ui_bytes], ui.pixels[0..ui_bytes]);
        const office_row_bytes: usize = 1024 * 4;
        for (0..office.height) |row| {
            const dst_off = (@as(usize, font.office_y) + row) * total_w * 4 + @as(usize, font.office_x) * 4;
            const src_off = row * office_row_bytes;
            @memcpy(pixels[dst_off .. dst_off + office_row_bytes], office.pixels[src_off .. src_off + office_row_bytes]);
        }
        return .{ .width = total_w, .height = total_h, .pixels = pixels };
    }

    pub fn deinit(self: *Atlas, a: Allocator) void {
        a.free(self.pixels);
    }

    pub fn uploadMap(self: *Atlas, a: Allocator, m: *const park.map.Map) !void {
        if (m.n <= 0 or m.n > font.max_cells) return;
        const img = try minimap.Texture.prepare(a, m);
        defer a.free(img.storage);
        const side: usize = img.side;
        const row_bytes = side * 4;
        for (0..side) |row| {
            const dst_off = (@as(usize, font.map_y) + row) * self.width * 4;
            const src_off = row * row_bytes;
            @memcpy(self.pixels[dst_off .. dst_off + row_bytes], img.detail[src_off .. src_off + row_bytes]);
        }
    }

    fn sampleBilinear(self: *const Atlas, u: f32, v: f32) [4]f32 {
        const fw = @as(f32, @floatFromInt(self.width));
        const fh = @as(f32, @floatFromInt(self.height));
        const fx = std.math.clamp(u * fw - 0.5, 0, fw - 1);
        const fy = std.math.clamp(v * fh - 0.5, 0, fh - 1);
        const x0: usize = @intFromFloat(@floor(fx));
        const y0: usize = @intFromFloat(@floor(fy));
        const x1: usize = @min(self.width - 1, x0 + 1);
        const y1: usize = @min(self.height - 1, y0 + 1);
        const tx = fx - @as(f32, @floatFromInt(x0));
        const ty = fy - @as(f32, @floatFromInt(y0));
        const c00 = self.texel(x0, y0);
        const c10 = self.texel(x1, y0);
        const c01 = self.texel(x0, y1);
        const c11 = self.texel(x1, y1);
        var out: [4]f32 = undefined;
        inline for (0..4) |k| {
            const top = c00[k] + (c10[k] - c00[k]) * tx;
            const bot = c01[k] + (c11[k] - c01[k]) * tx;
            out[k] = top + (bot - top) * ty;
        }
        return out;
    }

    fn texel(self: *const Atlas, x: usize, y: usize) [4]f32 {
        const i = (y * self.width + x) * 4;
        return .{
            @as(f32, @floatFromInt(self.pixels[i])) / 255.0,
            @as(f32, @floatFromInt(self.pixels[i + 1])) / 255.0,
            @as(f32, @floatFromInt(self.pixels[i + 2])) / 255.0,
            @as(f32, @floatFromInt(self.pixels[i + 3])) / 255.0,
        };
    }
};

fn edge(ax: f32, ay: f32, bx: f32, by: f32, px: f32, py: f32) f32 {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

fn toByte(v: f32) u8 {
    return @intFromFloat(std.math.clamp(v * 255.0 + 0.5, 0.0, 255.0));
}

pub fn renderRgba(a: Allocator, atlas: *const Atlas, verts: []const Vertex, width: usize, height: usize) ![]u8 {
    const out = try a.alloc(u8, width * height * 4);
    var i: usize = 0;
    while (i < out.len) : (i += 4) {
        out[i] = 128;
        out[i + 1] = 128;
        out[i + 2] = 128;
        out[i + 3] = 255;
    }
    const fw: f32 = @floatFromInt(width);
    const fh: f32 = @floatFromInt(height);
    var tri: usize = 0;
    while (tri + 2 < verts.len) : (tri += 3) {
        const v0 = verts[tri];
        const v1 = verts[tri + 1];
        const v2 = verts[tri + 2];
        const x0 = (v0.pos[0] * 0.5 + 0.5) * fw;
        const y0 = (0.5 - v0.pos[1] * 0.5) * fh;
        const x1 = (v1.pos[0] * 0.5 + 0.5) * fw;
        const y1 = (0.5 - v1.pos[1] * 0.5) * fh;
        const x2 = (v2.pos[0] * 0.5 + 0.5) * fw;
        const y2 = (0.5 - v2.pos[1] * 0.5) * fh;
        var area = edge(x0, y0, x1, y1, x2, y2);
        if (@abs(area) < 1e-6) continue;
        const flip = area < 0;
        if (flip) area = -area;
        const inv = 1.0 / area;

        const min_x_f = @max(0.0, @floor(@min(x0, @min(x1, x2))));
        const min_y_f = @max(0.0, @floor(@min(y0, @min(y1, y2))));
        const max_x_f = @min(fw - 1.0, @ceil(@max(x0, @max(x1, x2))));
        const max_y_f = @min(fh - 1.0, @ceil(@max(y0, @max(y1, y2))));
        if (max_x_f < min_x_f or max_y_f < min_y_f) continue;

        const min_x: usize = @intFromFloat(min_x_f);
        const min_y: usize = @intFromFloat(min_y_f);
        const max_x: usize = @intFromFloat(max_x_f);
        const max_y: usize = @intFromFloat(max_y_f);
        const mode = v0.normal[2];

        for (min_y..max_y + 1) |py_i| {
            const py = @as(f32, @floatFromInt(py_i)) + 0.5;
            for (min_x..max_x + 1) |px_i| {
                const px = @as(f32, @floatFromInt(px_i)) + 0.5;
                var w0 = edge(x1, y1, x2, y2, px, py);
                var w1 = edge(x2, y2, x0, y0, px, py);
                var w2 = edge(x0, y0, x1, y1, px, py);
                if (flip) {
                    w0 = -w0;
                    w1 = -w1;
                    w2 = -w2;
                }
                if (w0 < 0 or w1 < 0 or w2 < 0) continue;
                w0 *= inv;
                w1 *= inv;
                w2 *= inv;

                const cr = w0 * v0.color[0] + w1 * v1.color[0] + w2 * v2.color[0];
                const cg = w0 * v0.color[1] + w1 * v1.color[1] + w2 * v2.color[1];
                const cb = w0 * v0.color[2] + w1 * v1.color[2] + w2 * v2.color[2];

                var sr: f32 = cr;
                var sg: f32 = cg;
                var sb: f32 = cb;
                var sa: f32 = 1.0;

                if (mode == -1.0) {
                    const a_val = std.math.clamp(w0 * v0.normal[0] + w1 * v1.normal[0] + w2 * v2.normal[0], 0.0, 1.0);
                    sr = cr * a_val;
                    sg = cg * a_val;
                    sb = cb * a_val;
                    sa = a_val;
                } else if (mode == 1.0 or mode == 2.0) {
                    const u = w0 * v0.normal[0] + w1 * v1.normal[0] + w2 * v2.normal[0];
                    const v = w0 * v0.normal[1] + w1 * v1.normal[1] + w2 * v2.normal[1];
                    const tex = atlas.sampleBilinear(u, v);
                    if (mode == 2.0) {
                        const cov = std.math.clamp(1.16 * tex[3] - 0.055, 0.0, 1.0);
                        sr = cr * cov;
                        sg = cg * cov;
                        sb = cb * cov;
                        sa = cov;
                    } else {
                        sr = tex[0] * cr;
                        sg = tex[1] * cg;
                        sb = tex[2] * cb;
                        sa = tex[3];
                    }
                }
                const off = (py_i * width + px_i) * 4;
                const inv_a = 1.0 - sa;
                const dr = @as(f32, @floatFromInt(out[off])) / 255.0;
                const dg = @as(f32, @floatFromInt(out[off + 1])) / 255.0;
                const db = @as(f32, @floatFromInt(out[off + 2])) / 255.0;
                out[off] = toByte(sr + dr * inv_a);
                out[off + 1] = toByte(sg + dg * inv_a);
                out[off + 2] = toByte(sb + db * inv_a);
                out[off + 3] = 255;
            }
        }
    }
    return out;
}

pub fn writeShot(a: Allocator, io: std.Io, dir: []const u8, view: []const u8, atlas: *const Atlas, verts: []const Vertex, width: usize, height: usize) !void {
    const pixels = try renderRgba(a, atlas, verts, width, height);
    defer a.free(pixels);
    const cwd = std.Io.Dir.cwd();
    cwd.createDirPath(io, dir) catch {};
    const path = try std.fmt.allocPrint(a, "{s}/{s}.rgba", .{ dir, view });
    defer a.free(path);
    try cwd.writeFile(io, .{ .sub_path = path, .data = pixels });
}
