//! Shader location is the array index. Floating attributes are passed
//! without normalization. Joint indices use an unsigned integer input.
const std = @import("std");

const Format = enum {
    float2,
    float3,
    float4,
    ushort4,

    fn Field(comptime format: Format) type {
        return switch (format) {
            .float2 => [2]f32,
            .float3 => [3]f32,
            .float4 => [4]f32,
            .ushort4 => [4]u16,
        };
    }
};

const Attribute = struct { name: []const u8, format: Format, offset: u32 };

pub const terrain = Layout{ .stride = 40, .attributes = &.{
    .{ .name = "pos", .format = .float3, .offset = 0 },
    .{ .name = "normal", .format = .float3, .offset = 12 },
    .{ .name = "color", .format = .float4, .offset = 24 },
} };

pub const model = Layout{ .stride = 80, .attributes = &.{
    .{ .name = "position", .format = .float3, .offset = 0 },
    .{ .name = "normal", .format = .float3, .offset = 12 },
    .{ .name = "uv", .format = .float2, .offset = 24 },
    .{ .name = "uv2", .format = .float2, .offset = 32 },
    .{ .name = "color", .format = .float4, .offset = 40 },
    .{ .name = "joints", .format = .ushort4, .offset = 56 },
    .{ .name = "weights", .format = .float4, .offset = 64 },
} };

const Layout = struct {
    stride: u32,
    attributes: []const Attribute,

    pub fn check(comptime self: Layout, comptime Vertex: type) void {
        const names = std.meta.fieldNames(Vertex);
        if (@sizeOf(Vertex) != self.stride or names.len != self.attributes.len)
            @compileError("Vertex stride or attribute count changed for " ++ @typeName(Vertex));
        for (self.attributes, names) |attr, name| {
            if (!std.mem.eql(u8, name, attr.name) or @FieldType(Vertex, name) != attr.format.Field() or @offsetOf(Vertex, name) != attr.offset)
                @compileError("Vertex layout changed at " ++ @typeName(Vertex) ++ "." ++ name);
        }
    }

    pub fn sdlAttributes(comptime self: Layout, comptime sdl: type) [self.attributes.len]sdl.SDL_GPUVertexAttribute {
        var result: [self.attributes.len]sdl.SDL_GPUVertexAttribute = undefined;
        for (self.attributes, 0..) |attr, location| {
            result[location] = .{
                .location = @intCast(location),
                .offset = attr.offset,
                .format = switch (attr.format) {
                    .float2 => sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2,
                    .float3 => sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3,
                    .float4 => sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4,
                    .ushort4 => sdl.SDL_GPU_VERTEXELEMENTFORMAT_USHORT4,
                },
            };
        }
        return result;
    }
};
