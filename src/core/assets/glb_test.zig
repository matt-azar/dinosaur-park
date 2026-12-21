//! Two tiny GLBs exercise packed, unaligned input and both park exporters.
//! The skin deliberately lists its joints in a different order from nodes.
const std = @import("std");
const t = std.testing;
const parse = @import("glb.zig").parse;
const data = @import("model_data.zig");

const common =
    \\{"asset":{"version":"2.0"},"buffers":[{"byteLength":368}],
    \\"bufferViews":[{"buffer":0,"byteLength":368}],
    \\"accessors":[
    \\{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},
    \\{"bufferView":0,"byteOffset":36,"componentType":5126,"count":3,"type":"VEC3"},
    \\{"bufferView":0,"byteOffset":72,"componentType":5126,"count":3,"type":"VEC2"},
    \\{"bufferView":0,"byteOffset":96,"componentType":5126,"count":3,"type":"VEC4"},
    \\{"bufferView":0,"byteOffset":144,"componentType":5121,"count":3,"type":"VEC4"},
    \\{"bufferView":0,"byteOffset":156,"componentType":5123,"count":3,"type":"SCALAR"},
    \\{"bufferView":0,"byteOffset":164,"componentType":5125,"count":3,"type":"SCALAR"},
    \\{"bufferView":0,"byteOffset":176,"componentType":5126,"count":2,"type":"MAT4"},
    \\{"bufferView":0,"byteOffset":304,"componentType":5126,"count":2,"type":"SCALAR"},
    \\{"bufferView":0,"byteOffset":312,"componentType":5126,"count":2,"type":"VEC4"},
    \\{"bufferView":0,"byteOffset":344,"componentType":5126,"count":2,"type":"VEC3"}],
    \\"images":[{"uri":"paint.png"},{"uri":"normal.png"},{"uri":"orm.png"}],
    \\"textures":[{"source":0,"sampler":0},{"source":2,"sampler":0},{"source":1,"sampler":0}],
    \\"samplers":[{"wrapS":33071,"wrapT":33071}],
    \\"materials":[{"pbrMetallicRoughness":{"baseColorTexture":{"index":0},"metallicRoughnessTexture":{"index":1}},
    \\"normalTexture":{"index":2},"alphaMode":"MASK","alphaCutoff":0.42,"extras":{"finish":1.0,"index":2,"unset":null,"author":"test"}},
    \\{"pbrMetallicRoughness":{"baseColorFactor":[0.4,0.55,0.57,0.1]},"alphaMode":"BLEND"}],
;

const scenery = common ++
    \\"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],"meshes":[{"primitives":[
    \\{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2,"TEXCOORD_1":2,"COLOR_0":3},"indices":6,"material":0},
    \\{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2},"indices":5,"material":1}]}]}
;

const rig = common ++
    \\"scenes":[{"nodes":[2,1]}],"nodes":[{"name":"foot","translation":[0,2,0]},{"mesh":0,"skin":0},{"name":"hip","children":[0]}],
    \\"skins":[{"skeleton":2,"joints":[2,0],"inverseBindMatrices":7}],
    \\"animations":[{"name":"walk","samplers":[{"input":8,"output":9},{"input":8,"output":10,"interpolation":"LINEAR"}],
    \\"channels":[{"sampler":0,"target":{"node":2,"path":"rotation"}},{"sampler":1,"target":{"node":0,"path":"translation"}}]}],
    \\"meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2,"JOINTS_0":4,"WEIGHTS_0":3},"indices":5}]}]}
;

fn floats(out: *std.Io.Writer, values: []const f32) !void {
    for (values) |v| try out.writeInt(u32, @bitCast(v), .little);
}

fn fixture(storage: []u8, json: []const u8) ![]u8 {
    var out = std.Io.Writer.fixed(storage[1..]);
    const size: u32 = @intCast(std.mem.alignForward(usize, json.len, 4));
    try out.writeAll("glTF");
    try out.writeSliceEndian(u32, &.{ 2, size + 28 + 368, size }, .little);
    try out.writeAll("JSON");
    try out.writeAll(json);
    try out.writeAll("   "[0 .. size - json.len]);
    try out.writeInt(u32, 368, .little);
    try out.writeAll("BIN\x00");
    try floats(&out, &.{ -1, 0, 0, 1, 0, 0, 0, 1, 0 });
    for (0..3) |_| try floats(&out, &.{ 0, 0, 1 });
    try floats(&out, &.{ 0, 0, 1, 0, 0, 1 });
    for (0..3) |_| try floats(&out, &.{ 0.25, 0, 0, 0.75 });
    for (0..3) |_| try out.writeAll(&.{ 0, 0, 0, 1 });
    try out.writeSliceEndian(u16, &.{ 0, 1, 2, 0 }, .little);
    try out.writeSliceEndian(u32, &.{ 0, 2, 1 }, .little);
    try floats(&out, &data.identity);
    var bind = data.identity;
    bind[13] = -2;
    try floats(&out, &bind);
    try floats(&out, &.{ 0, 0.5 });
    try floats(&out, &.{ 0, 0, 0, 1, 0.6, 0, 0, 0.8 });
    try floats(&out, &.{ 0, 2, 0, 1, 3, 4 });
    try t.expectEqual(size + 28 + 368, out.buffered().len);
    return out.buffered();
}

test "multiple surfaces own their textures, UVs and colors after the source goes away" {
    var memory = std.heap.ArenaAllocator.init(t.allocator);
    defer memory.deinit();
    var storage: [4096]u8 align(4) = undefined;
    const model = try parse(memory.allocator(), try fixture(&storage, scenery));
    @memset(&storage, 0);
    try t.expectEqualSlices(u32, &.{ 0, 2, 1, 3, 4, 5 }, model.indices);
    try t.expectEqual(data.Vec{ -1, 0, 0 }, model.min);
    try t.expectEqual(data.Vec{ 1, 1, 0 }, model.max);
    try t.expectEqual([2]f32{ 1, 0 }, model.vertices[1].uv2);
    try t.expectEqual(data.Vec4{ 0.25, 0, 0, 0.75 }, model.vertices[2].color);
    try t.expectEqual(data.Vec4{ 1, 1, 1, 1 }, model.vertices[3].color);
    const masked = model.surfaces[0];
    try t.expectEqualStrings("paint.png", masked.albedo.?);
    try t.expectEqualStrings("normal.png", masked.normal.?);
    try t.expectEqualStrings("orm.png", masked.orm.?);
    try t.expect(!masked.repeat and masked.alpha_mode == .MASK and masked.cutoff == 0.42);
    const glass = model.surfaces[1];
    try t.expectEqual(1, masked.property("finish").?);
    try t.expectEqual(2, masked.property("index").?);
    try t.expectEqual(2, masked.properties.len);
    try t.expectEqual(null, glass.property("finish"));
    try t.expectEqual(3, glass.first);
    try t.expectEqual(3, glass.count);
    try t.expect(glass.albedo == null and glass.alpha_mode == .BLEND);
    try t.expectEqual(data.Vec4{ 0.4, 0.55, 0.57, 0.1 }, glass.factor);
}

test "skin indices, inverse binds and position and rotation tracks use joint order" {
    var memory = std.heap.ArenaAllocator.init(t.allocator);
    defer memory.deinit();
    var storage: [4096]u8 align(4) = undefined;
    const model = try parse(memory.allocator(), try fixture(&storage, rig));
    @memset(&storage, 0);
    try t.expectEqualStrings("hip", model.bones[0].name);
    try t.expectEqualStrings("foot", model.bones[1].name);
    try t.expectEqual(0, model.bones[1].parent.?);
    try t.expectEqual(2, model.bones[1].translation[1]);
    try t.expectEqual(-2, model.bones[1].inverse_bind[13]);
    try t.expectEqual(1, model.vertices[2].joints[3]);
    try t.expectEqual(0.75, model.vertices[2].weights[3]);
    const clip = model.clips[0];
    try t.expectEqualStrings("walk", clip.name);
    try t.expectEqual(0.5, clip.duration);
    try t.expectEqualSlices(f32, &.{ 0, 0.5 }, clip.channels[0].times);
    try t.expectEqual(0, clip.channels[0].bone);
    try t.expectEqual(data.Vec4{ 0.6, 0, 0, 0.8 }, clip.channels[0].values[1]);
    try t.expectEqual(1, clip.channels[1].bone);
    try t.expectEqual(data.Vec4{ 1, 3, 4, 0 }, clip.channels[1].values[1]);
}

fn reject(json: []const u8, old: []const u8, new: []const u8, expected: anyerror) !void {
    const changed = try std.mem.replaceOwned(u8, t.allocator, json, old, new);
    defer t.allocator.free(changed);
    var storage: [4096]u8 = undefined;
    var scratch: [2048]u8 = undefined;
    var memory = std.heap.FixedBufferAllocator.init(&scratch);
    try t.expectError(expected, parse(memory.allocator(), try fixture(&storage, changed)));
}

test "reject unsafe sibling texture names, bad materials and unsupported sampler modes" {
    for ([_][]const u8{ "", ".png", "../paint.png", "C:/paint.png", "maps/paint.png", "a%2fb.png", "a\\\\b.png", "a\\u0000.png", "paint.jpg", "https://a.png" }) |bad|
        try reject(scenery, "paint.png", bad, error.InvalidTextureUri);
    try reject(scenery, "\"source\":2", "\"source\":3", error.InvalidTexture);
    try reject(scenery, "\"index\":0", "\"index\":3", error.InvalidTexture);
    try reject(scenery, "\"material\":1", "\"material\":2", error.InvalidMaterial);
    try reject(scenery, "0.42", "1e99", error.InvalidMaterial);
    try reject(scenery, "33071", "33648", error.InvalidSampler);
}

test "truncated files, overflowing offsets and impossible counts fail before large allocations" {
    var storage: [4096]u8 = undefined;
    const bytes = try fixture(&storage, scenery);
    var empty = std.heap.FixedBufferAllocator.init(&.{});
    for (0..bytes.len) |n| {
        try t.expectError(if (n < 28) error.InvalidGlbSize else error.InvalidGlbHeader, parse(empty.allocator(), bytes[0..n]));
    }
    try t.expectError(error.OutOfMemory, parse(empty.allocator(), bytes));
    std.mem.writeInt(u32, bytes[12..16], 0xfffffffc, .little);
    try t.expectError(error.InvalidGlbChunk, parse(empty.allocator(), bytes));
    var large: [8192]u8 = undefined;
    var json: [8192]u8 = undefined;
    var crowded = std.Io.Writer.fixed(&json);
    try crowded.writeAll("{\"nodes\":[");
    for (0..2048) |_| try crowded.writeAll("{},");
    try crowded.writeAll("{}]}");
    try t.expectError(error.ModelTooLarge, parse(empty.allocator(), try fixture(&large, crowded.buffered())));
    try reject(scenery, "\"buffer\":0", "\"buffer\":0,\"byteOffset\":4294967295", error.InvalidBufferView);
    try reject(scenery, "\"buffer\":0", "\"buffer\":0,\"byteStride\":24", error.InvalidAccessor);
    try reject(scenery, "\"byteOffset\":36", "\"byteOffset\":4294967292", error.InvalidAccessor);
    try reject(scenery, "\"byteOffset\":36", "\"byteOffset\":35", error.InvalidAccessor);
    try reject(scenery, "\"count\":3", "\"count\":4294967295", error.InvalidAccessor);
    try reject(scenery, "\"indices\":6", "\"indices\":4294967295", error.InvalidAccessor);
    try reject(scenery, "\"componentType\":5125", "\"componentType\":5121", error.InvalidAccessor);
    try reject(scenery, "\"byteOffset\":164", "\"byteOffset\":364", error.InvalidAccessor);
    try reject(scenery, "\"TEXCOORD_0\":2", "\"TEXCOORD_0\":3", error.InvalidAccessor);
    try reject(scenery, "\"mesh\":0", "\"mesh\":0,\"translation\":[1,0,0]", error.InvalidScene);
}

test "damaged vertices, skin trees, joint indices and key data fail cleanly" {
    try reject(rig, "\"children\":[0]", "\"children\":[2]", error.InvalidSkin);
    try reject(rig, "\"children\":[0]", "\"children\":[0,0]", error.InvalidSkin);
    try reject(rig, "\"joints\":[2,0]", "\"joints\":[2,2]", error.InvalidSkin);
    try reject(rig, "\"node\":2", "\"node\":1", error.InvalidSkin);
    try reject(rig, "LINEAR", "STEP", error.InvalidAnimation);
    try reject(rig, "\"output\":9", "\"output\":3", error.InvalidAccessor);
    try reject(rig, "\"input\":8", "\"input\":999", error.InvalidAccessor);
    const Corruption = struct { offset: usize, bits: u32, expected: anyerror };
    for ([_]Corruption{
        .{ .offset = 0, .bits = 0x7fc00000, .expected = error.InvalidVertex },
        .{ .offset = 36, .bits = 0x7f800000, .expected = error.InvalidVertex },
        .{ .offset = 96, .bits = 0, .expected = error.InvalidSkin },
        .{ .offset = 144, .bits = 2, .expected = error.InvalidSkin },
        .{ .offset = 156, .bits = 3, .expected = error.InvalidIndex },
        .{ .offset = 176, .bits = 0x7fc00000, .expected = error.InvalidSkin },
        .{ .offset = 308, .bits = 0, .expected = error.InvalidAnimation },
        .{ .offset = 324, .bits = 0, .expected = error.InvalidAnimation },
        .{ .offset = 344, .bits = 0x7fc00000, .expected = error.InvalidAnimation },
    }) |change| {
        var storage: [4096]u8 = undefined;
        const bytes = try fixture(&storage, rig);
        std.mem.writeInt(u32, bytes[bytes.len - 368 + change.offset ..][0..4], change.bits, .little);
        var memory = std.heap.ArenaAllocator.init(t.allocator);
        defer memory.deinit();
        try t.expectError(change.expected, parse(memory.allocator(), bytes));
    }
}
