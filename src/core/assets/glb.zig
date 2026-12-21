//! Loader for the GLBs produced by rig.py and export_models.gd. One mesh,
//! an optional parent-first skin and tightly packed, indexed triangles.
//! The caller owns the model arena and can release the file after parse.
const std = @import("std");
const data = @import("model_data.zig");
const Allocator = std.mem.Allocator;
const Text = []const u8;
const Vec = data.Vec;
const Vec4 = data.Vec4;
const Mat4 = data.Mat4;
const max_bones = data.max_bones;

// Limit the expanded model too. Several primitives or channels can point
// at the same small region of the binary chunk.
const max_vertices = 262144;
const max_indices = 6 * max_vertices;
const max_keys = 131072;
const max_primitives = 128;

const Texture = struct { index: u32, texCoord: u32 = 0 };
const Material = struct {
    pbrMetallicRoughness: struct {
        baseColorTexture: ?Texture = null,
        metallicRoughnessTexture: ?Texture = null,
        baseColorFactor: Vec4 = @splat(1),
    } = .{},
    normalTexture: ?Texture = null,
    alphaMode: Text = "OPAQUE",
    alphaCutoff: f32 = 0.5,
    extras: ?std.json.Value = null,
};
const Primitive = struct {
    mode: u32 = 4,
    attributes: struct {
        POSITION: u32,
        NORMAL: u32,
        TEXCOORD_0: u32,
        TEXCOORD_1: ?u32 = null,
        COLOR_0: ?u32 = null,
        JOINTS_0: ?u32 = null,
        WEIGHTS_0: ?u32 = null,
    },
    indices: u32,
    material: ?u32 = null,
};
const Accessor = struct {
    bufferView: u32,
    byteOffset: u32 = 0,
    componentType: u32,
    count: u32,
    type: Text,
    normalized: bool = false,
    sparse: ?struct {} = null,
};
const Node = struct {
    mesh: ?u32 = null,
    skin: ?u32 = null,
    children: []const u32 = &.{},
    name: Text = "",
    translation: Vec = @splat(0),
    rotation: Vec4 = .{ 0, 0, 0, 1 },
    scale: Vec = @splat(1),
    matrix: ?Mat4 = null,
};
const Animation = struct {
    name: Text,
    samplers: []const struct { input: u32, output: u32, interpolation: Text = "LINEAR" },
    channels: []const struct { sampler: u32, target: struct { node: u32, path: Text } },
};
const Document = struct {
    asset: struct { version: Text },
    extensionsRequired: []const Text = &.{},
    scene: u32 = 0,
    scenes: [1]struct { nodes: []const u32 },
    nodes: []const Node,
    meshes: [1]struct { primitives: []const Primitive },
    buffers: [1]struct { byteLength: u32, uri: ?Text = null },
    bufferViews: []const struct { buffer: u32, byteOffset: u32 = 0, byteLength: u32, byteStride: ?u32 = null },
    accessors: []const Accessor,
    images: []const struct { uri: Text, bufferView: ?u32 = null } = &.{},
    textures: []const struct { source: u32, sampler: ?u32 = null } = &.{},
    samplers: []const struct { wrapS: u32 = 10497, wrapT: u32 = 10497 } = &.{},
    materials: []const Material = &.{},
    skins: []const struct { joints: []const u32, skeleton: ?u32 = null, inverseBindMatrices: u32 } = &.{},
    animations: []const Animation = &.{},
};

fn chunk(in: *std.Io.Reader, tag: *const [4]u8) !Text {
    if (in.bufferedLen() < 8) return error.InvalidGlbChunk;
    const len = try in.takeInt(u32, .little);
    if (!std.mem.eql(u8, try in.take(4), tag) or len == 0 or len % 4 != 0 or len > in.bufferedLen())
        return error.InvalidGlbChunk;
    return in.take(len);
}

pub fn parse(arena: Allocator, bytes: Text) !data.Model {
    return parseForUpload(arena, arena, bytes);
}

/// Bones and clips live in the rig arena. The vertices, indices and surface
/// metadata may be released together as soon as the GPU upload is queued.
pub fn parseForUpload(rig: Allocator, mesh: Allocator, bytes: Text) !data.Model {
    if (bytes.len < 28 or bytes.len > 32 * 1024 * 1024) return error.InvalidGlbSize;
    var in = std.Io.Reader.fixed(bytes);
    if (!std.mem.eql(u8, try in.take(4), "glTF") or try in.takeInt(u32, .little) != 2 or
        try in.takeInt(u32, .little) != bytes.len) return error.InvalidGlbHeader;
    const json = try chunk(&in, "JSON");
    const binary = try chunk(&in, "BIN\x00");
    if (in.bufferedLen() != 0 or json.len > 512 * 1024) return error.InvalidGlbChunk;

    // A fixed workspace bounds malformed metadata and drops the document
    // immediately. Only referenced names and decoded arrays reach the arena.
    var storage: [128 * 1024]u8 = undefined;
    // The owner has a full set of motion clips. Keep large documents off
    // the stack and release the bounded scratch space with the mesh upload.
    const extended = if (json.len > 64 * 1024) try mesh.alloc(u8, 1024 * 1024) else null;
    defer if (extended) |buffer| mesh.free(buffer);
    var scratch = std.heap.FixedBufferAllocator.init(extended orelse &storage);
    const doc = std.json.parseFromSliceLeaky(Document, scratch.allocator(), json, .{
        .ignore_unknown_fields = true,
        .max_value_len = 2048,
    }) catch |err| switch (err) {
        error.OutOfMemory => return error.ModelTooLarge,
        else => return err,
    };
    if (!std.mem.eql(u8, doc.asset.version, "2.0") or doc.extensionsRequired.len != 0)
        return error.UnsupportedGltf;
    const buffer = doc.buffers[0];
    if (buffer.uri != null or buffer.byteLength > binary.len or binary.len - buffer.byteLength > 3)
        return error.InvalidBuffer;
    for (binary[buffer.byteLength..]) |b| if (b != 0) return error.InvalidBuffer;
    var source = Source{ .doc = &doc, .bin = binary[0..buffer.byteLength] };
    try source.validate();
    const bones = try source.skeleton(rig);
    const clips = try source.animations(rig);
    return source.mesh(mesh, bones, clips);
}

fn native(value: anytype) @TypeOf(value) {
    if (@import("builtin").cpu.arch.endian() == .little) return value;
    var result = value;
    std.mem.byteSwap(@TypeOf(value), &result);
    return result;
}

fn bounded(values: anytype) bool {
    for (values) |value| if (!(@abs(value) <= 65536)) return false;
    return true;
}

fn unit(values: anytype) bool {
    var sum: f32 = 0;
    for (values) |v| sum += v * v;
    return @abs(sum - 1) <= 0.002;
}

fn validColor(values: Vec4) bool {
    for (values) |v| if (!(v >= 0 and v <= 1)) return false;
    return true;
}

fn validName(name: Text) bool {
    return name.len != 0 and name.len <= 128 and std.mem.indexOfScalar(u8, name, 0) == null;
}

const Source = struct {
    doc: *const Document,
    bin: Text,
    bone_for_node: [max_bones + 1]?u16 = @splat(null),

    fn validate(self: *const Source) !void {
        const doc = self.doc;
        if (doc.scene != 0 or doc.nodes.len == 0 or doc.nodes.len > self.bone_for_node.len or doc.skins.len > 1)
            return error.InvalidScene;
        for (doc.bufferViews) |view| {
            if (view.buffer != 0 or view.byteLength == 0 or
                view.byteOffset > self.bin.len or view.byteLength > self.bin.len - view.byteOffset)
                return error.InvalidBufferView;
            if (view.byteStride) |stride| if (stride < 4 or stride > 252 or stride % 4 != 0)
                return error.InvalidBufferView;
        }
        for (doc.accessors) |a| {
            if (a.count == 0 or a.bufferView >= doc.bufferViews.len or a.normalized or a.sparse != null)
                return error.InvalidAccessor;
        }
        // Both exporters use sibling PNGs. Never resolve paths, escapes or
        // external schemes from a model, even for an unused image.
        for (doc.images) |image| {
            const name = image.uri;
            if (image.bufferView != null or name.len > 255 or !std.ascii.endsWithIgnoreCase(name, ".png") or
                name[0] == '.') return error.InvalidTextureUri;
            for (name) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '_' and ch != '-' and ch != '.')
                return error.InvalidTextureUri;
        }
        for (doc.textures) |texture| {
            if (texture.source >= doc.images.len) return error.InvalidTexture;
            if (texture.sampler) |id| if (id >= doc.samplers.len) return error.InvalidTexture;
        }
        for (doc.samplers) |sampler| {
            if (sampler.wrapS != sampler.wrapT or (sampler.wrapS != 10497 and sampler.wrapS != 33071))
                return error.InvalidSampler;
        }
    }

    fn accessor(self: *const Source, index: u32) !Accessor {
        if (index >= self.doc.accessors.len) return error.InvalidAccessor;
        return self.doc.accessors[index];
    }

    /// Return a borrowed unaligned view. A pack can put the entire GLB at
    /// an odd address, independently of the alignment within its BIN chunk.
    fn elements(self: *const Source, comptime T: type, index: u32, count: ?usize) ![]align(1) const T {
        const a = try self.accessor(index);
        const view = self.doc.bufferViews[a.bufferView];
        const Component = switch (@typeInfo(T)) {
            .array => |array| array.child,
            else => T,
        };
        const kind = switch (Component) {
            u8 => 5121,
            u16 => 5123,
            u32 => 5125,
            f32 => 5126,
            else => @compileError("unknown glTF component"),
        };
        const shape = switch (@sizeOf(T) / @sizeOf(Component)) {
            1 => "SCALAR",
            2 => "VEC2",
            3 => "VEC3",
            4 => "VEC4",
            16 => "MAT4",
            else => @compileError("unknown glTF shape"),
        };
        if (kind != a.componentType or !std.mem.eql(u8, a.type, shape) or
            (view.byteStride orelse @sizeOf(T)) != @sizeOf(T) or
            (count != null and a.count != count.?) or view.byteOffset % @sizeOf(Component) != 0 or
            a.byteOffset % @sizeOf(Component) != 0 or a.byteOffset > view.byteLength or
            a.count > (view.byteLength - a.byteOffset) / @sizeOf(T)) return error.InvalidAccessor;
        const start = view.byteOffset + a.byteOffset;
        return std.mem.bytesAsSlice(T, self.bin[start..][0 .. a.count * @sizeOf(T)]);
    }

    fn imageName(self: *const Source, arena: Allocator, ref: ?Texture, repeat: *?bool) !?Text {
        const texture = ref orelse return null;
        if (texture.texCoord != 0 or texture.index >= self.doc.textures.len) return error.InvalidTexture;
        const entry = self.doc.textures[texture.index];
        const wraps = if (entry.sampler) |i| self.doc.samplers[i].wrapS == 10497 else true;
        // All maps on a park surface share one texture sampler.
        if (repeat.* != null and repeat.* != wraps) return error.InvalidSampler;
        repeat.* = wraps;
        return try arena.dupe(u8, self.doc.images[entry.source].uri);
    }

    fn surface(self: *const Source, arena: Allocator, p: Primitive, first: usize, count: usize) !data.Surface {
        var result = data.Surface{ .first = @intCast(first), .count = @intCast(count) };
        const id = p.material orelse return result;
        if (id >= self.doc.materials.len) return error.InvalidMaterial;
        const material = self.doc.materials[id];
        const pbr = material.pbrMetallicRoughness;
        result.factor = pbr.baseColorFactor;
        result.alpha_mode = std.meta.stringToEnum(@TypeOf(result.alpha_mode), material.alphaMode) orelse return error.InvalidMaterial;
        result.cutoff = material.alphaCutoff;
        if (!validColor(result.factor) or !(result.cutoff >= 0 and result.cutoff <= 1)) return error.InvalidMaterial;
        var repeat: ?bool = null;
        result.albedo = try self.imageName(arena, pbr.baseColorTexture, &repeat);
        result.normal = try self.imageName(arena, material.normalTexture, &repeat);
        result.orm = try self.imageName(arena, pbr.metallicRoughnessTexture, &repeat);
        result.repeat = repeat orelse true;
        if (material.extras) |extras| {
            if (extras == .object) {
                var properties: std.ArrayList(data.Surface.Property) = .empty;
                var it = extras.object.iterator();
                while (it.next()) |item| {
                    const value: f32 = switch (item.value_ptr.*) {
                        .float => |x| @floatCast(x),
                        .integer => |x| @floatFromInt(x),
                        else => continue,
                    };
                    if (!std.math.isFinite(value)) continue;
                    try properties.append(arena, .{ .name = try arena.dupe(u8, item.key_ptr.*), .value = value });
                }
                result.properties = properties.items;
            }
        }
        return result;
    }

    fn mesh(self: *const Source, arena: Allocator, bones: []const data.Bone, clips: []const data.Clip) !data.Model {
        const primitives = self.doc.meshes[0].primitives;
        if (primitives.len == 0 or primitives.len > max_primitives) return error.InvalidMesh;
        var vertex_count: usize = 0;
        var index_count: usize = 0;
        for (primitives) |p| {
            const nv = (try self.elements(Vec, p.attributes.POSITION, null)).len;
            const ni = switch ((try self.accessor(p.indices)).componentType) {
                5123 => (try self.elements(u16, p.indices, null)).len,
                5125 => (try self.elements(u32, p.indices, null)).len,
                else => return error.InvalidAccessor,
            };
            if (p.mode != 4 or ni % 3 != 0) return error.InvalidPrimitive;
            if (nv > max_vertices - vertex_count or ni > max_indices - index_count) return error.ModelTooLarge;
            vertex_count += nv;
            index_count += ni;
        }
        const vertices = try arena.alloc(data.Vertex, vertex_count);
        const indices = try arena.alloc(u32, index_count);
        const surfaces = try arena.alloc(data.Surface, primitives.len);
        var model = data.Model{
            .vertices = vertices,
            .indices = indices,
            .surfaces = surfaces,
            .bones = bones,
            .clips = clips,
            .min = @splat(std.math.inf(f32)),
            .max = @splat(-std.math.inf(f32)),
        };
        var base: usize = 0;
        var first: usize = 0;
        for (primitives, surfaces) |p, *s| {
            const attrs = p.attributes;
            const positions = try self.elements(Vec, attrs.POSITION, null);
            const n = positions.len;
            const normals = try self.elements(Vec, attrs.NORMAL, n);
            const uv = try self.elements([2]f32, attrs.TEXCOORD_0, n);
            const uv2 = if (attrs.TEXCOORD_1) |id| try self.elements([2]f32, id, n) else null;
            const colors = if (attrs.COLOR_0) |id| try self.elements(Vec4, id, n) else null;
            const part = vertices[base..][0..n];
            for (part, 0..) |*v, i| {
                v.* = .{ .position = native(positions[i]), .normal = native(normals[i]), .uv = native(uv[i]) };
                if (uv2) |values| v.uv2 = native(values[i]);
                if (colors) |values| v.color = native(values[i]);
                if (!bounded(v.position) or !unit(v.normal) or !bounded(v.uv) or !bounded(v.uv2) or !validColor(v.color))
                    return error.InvalidVertex;
                inline for (0..3) |axis| {
                    model.min[axis] = @min(model.min[axis], v.position[axis]);
                    model.max[axis] = @max(model.max[axis], v.position[axis]);
                }
            }
            if (bones.len != 0) {
                try self.influences(part, attrs.JOINTS_0 orelse return error.InvalidSkin, attrs.WEIGHTS_0 orelse return error.InvalidSkin, bones.len);
            } else if (attrs.JOINTS_0 != null or attrs.WEIGHTS_0 != null) return error.InvalidSkin;

            const idx = try self.accessor(p.indices);
            s.* = try self.surface(arena, p, first, idx.count);
            switch (idx.componentType) {
                inline 5123, 5125 => |kind| {
                    const local = try self.elements(if (kind == 5123) u16 else u32, p.indices, null);
                    for (local, indices[first..][0..idx.count]) |raw, *out| {
                        const i = native(raw);
                        if (i >= n) return error.InvalidIndex;
                        out.* = @intCast(base + i);
                    }
                },
                else => return error.InvalidAccessor,
            }
            base += n;
            first += idx.count;
        }
        return model;
    }

    fn influences(self: *const Source, part: []data.Vertex, joints: u32, weights: u32, bone_count: usize) !void {
        const values = try self.elements(Vec4, weights, part.len);
        switch ((try self.accessor(joints)).componentType) {
            inline 5121, 5123 => |kind| {
                const ids = try self.elements([4]if (kind == 5121) u8 else u16, joints, part.len);
                for (part, ids, values) |*v, raw, row| {
                    v.weights = native(row);
                    var sum: f32 = 0;
                    inline for (native(raw), 0..) |joint, i| {
                        if (joint >= bone_count or v.weights[i] < 0) return error.InvalidSkin;
                        v.joints[i] = joint;
                        sum += v.weights[i];
                    }
                    if (!(@abs(sum - 1) <= 0.001)) return error.InvalidSkin;
                }
            },
            else => return error.InvalidAccessor,
        }
    }

    fn boneIndex(self: *const Source, node: u32) !u16 {
        if (node >= self.doc.nodes.len) return error.InvalidSkin;
        return self.bone_for_node[node] orelse error.InvalidSkin;
    }

    fn skeleton(self: *Source, arena: Allocator) ![]const data.Bone {
        const nodes = self.doc.nodes;
        const roots = self.doc.scenes[0].nodes;
        const skinned = self.doc.skins.len == 1;
        if (roots.len != 1 + self.doc.skins.len) return error.InvalidScene;
        var mesh_id: ?usize = null;
        for (nodes, 0..) |node, i| {
            if (node.mesh == null) continue;
            if (mesh_id != null or node.mesh.? != 0 or node.children.len != 0 or
                node.skin != (if (skinned) @as(?u32, 0) else null) or
                !std.meta.eql(node.translation, Vec{ 0, 0, 0 }) or
                !std.meta.eql(node.rotation, Vec4{ 0, 0, 0, 1 }) or
                !std.meta.eql(node.scale, Vec{ 1, 1, 1 }) or
                !std.meta.eql(node.matrix orelse data.identity, data.identity)) return error.InvalidScene;
            mesh_id = i;
        }
        const mesh_node = mesh_id orelse return error.InvalidScene;
        if (!skinned) {
            if (nodes.len != 1 or roots[0] != mesh_node or self.doc.animations.len != 0) return error.InvalidScene;
            return &.{};
        }
        const skin = self.doc.skins[0];
        const joints = skin.joints;
        if (joints.len == 0 or joints.len + 1 != nodes.len or
            (skin.skeleton orelse joints[0]) != joints[0] or
            !((roots[0] == joints[0] and roots[1] == mesh_node) or
                (roots[1] == joints[0] and roots[0] == mesh_node))) return error.InvalidSkin;
        const inverse = try self.elements(Mat4, skin.inverseBindMatrices, joints.len);
        const bones = try arena.alloc(data.Bone, joints.len);
        for (joints, bones, inverse, 0..) |id, *bone, matrix, i| {
            if (id >= nodes.len or id == mesh_node or self.bone_for_node[id] != null) return error.InvalidSkin;
            const node = nodes[id];
            if (node.skin != null or node.matrix != null or !validName(node.name) or
                !bounded(node.translation) or !unit(node.rotation) or !bounded(node.scale))
                return error.InvalidSkin;
            for (bones[0..i]) |other| if (std.mem.eql(u8, other.name, node.name)) return error.InvalidSkin;
            const bind = native(matrix);
            if (!bounded(bind) or bind[3] != 0 or bind[7] != 0 or bind[11] != 0 or bind[15] != 1)
                return error.InvalidSkin;
            self.bone_for_node[id] = @intCast(i);
            bone.* = .{
                .name = try arena.dupe(u8, node.name),
                .translation = node.translation,
                .rotation = node.rotation,
                .scale = node.scale,
                .inverse_bind = bind,
            };
        }
        // Joints index the skin, while child links and animation targets
        // index the scene. Require one tree that can be evaluated in order.
        for (joints, 0..) |id, i| {
            if (i != 0 and bones[i].parent == null) return error.InvalidSkin;
            for (nodes[id].children) |child| {
                const index = try self.boneIndex(child);
                if (index <= i or bones[index].parent != null) return error.InvalidSkin;
                bones[index].parent = @intCast(i);
            }
        }
        return bones;
    }

    fn animations(self: *const Source, arena: Allocator) ![]const data.Clip {
        if (self.doc.animations.len > 32) return error.ModelTooLarge;
        const clips = try arena.alloc(data.Clip, self.doc.animations.len);
        var remaining: usize = max_keys;
        for (self.doc.animations, clips, 0..) |anim, *clip, i| {
            if (!validName(anim.name) or anim.channels.len == 0 or anim.channels.len > 3 * max_bones)
                return error.InvalidAnimation;
            for (clips[0..i]) |other| if (std.mem.eql(u8, anim.name, other.name)) return error.InvalidAnimation;
            var seen: [max_bones][3]bool = @splat(@splat(false));
            const channels = try arena.alloc(data.Channel, anim.channels.len);
            clip.* = .{ .name = try arena.dupe(u8, anim.name), .channels = channels, .duration = 0 };
            for (anim.channels, channels) |link, *channel| {
                if (link.sampler >= anim.samplers.len) return error.InvalidAnimation;
                const sampler = anim.samplers[link.sampler];
                const bone = try self.boneIndex(link.target.node);
                const path = std.meta.stringToEnum(@TypeOf(channel.path), link.target.path) orelse return error.InvalidAnimation;
                if (!std.mem.eql(u8, sampler.interpolation, "LINEAR") or seen[bone][@backingInt(path)])
                    return error.InvalidAnimation;
                seen[bone][@backingInt(path)] = true;
                const input = try self.elements(f32, sampler.input, null);
                if (input.len > remaining) return error.ModelTooLarge;
                remaining -= input.len;
                const times = try arena.alloc(f32, input.len);
                const values = try arena.alloc(Vec4, input.len);
                for (input, times, 0..) |raw, *time, k| {
                    time.* = native(raw);
                    if (!(time.* >= 0 and time.* <= 3600) or (k != 0 and time.* <= times[k - 1]))
                        return error.InvalidAnimation;
                }
                if (path == .rotation) {
                    const rotations = try self.elements(Vec4, sampler.output, input.len);
                    for (rotations, values) |raw, *value| {
                        value.* = native(raw);
                        if (!unit(value.*)) return error.InvalidAnimation;
                    }
                } else {
                    const vectors = try self.elements(Vec, sampler.output, input.len);
                    for (vectors, values) |raw, *value| {
                        const v = native(raw);
                        if (!bounded(v)) return error.InvalidAnimation;
                        value.* = .{ v[0], v[1], v[2], 0 };
                    }
                }
                channel.* = .{ .bone = bone, .path = path, .times = times, .values = values };
                clip.duration = @max(clip.duration, times[times.len - 1]);
            }
            if (clip.duration <= 0) return error.InvalidAnimation;
        }
        return clips;
    }
};

test {
    _ = @import("glb_test.zig");
}
