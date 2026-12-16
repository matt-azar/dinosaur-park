//! One owned corner grid, streamed queries and the same kernel the game uses.
const std = @import("std");
const Io = std.Io;
const HeightField = @import("height_field").HeightField;

// DPTERR01 is little endian. Check sizes before allocating the height grid.
const Header = extern struct {
    magic: [8]u8,
    n: u32,
    seed: u32,
    cell: f64,
    samples: u32,
    edge_brush: u32,

    fn validate(h: Header, length: u64) !usize {
        if (!std.mem.eql(u8, &h.magic, "DPTERR01") or h.edge_brush > 1) return error.InvalidHeader;
        if (h.n == 0 or h.n > 4096) return error.InvalidDimensions;
        if (h.samples == 0 or h.samples > 16 * 1024 * 1024) return error.InvalidSampleCount;
        if (h.cell <= 0 or !std.math.isFinite(h.cell * @as(f64, @floatFromInt(h.n)))) return error.InvalidCellSize;
        const corners = (h.n + 1) * (h.n + 1);
        const bytes = @sizeOf(Header) + corners * @sizeOf(f32) + h.samples * @sizeOf(Sample);
        if (length != bytes) return error.WrongFixtureLength;
        return corners;
    }
};

const Sample = extern struct { x: f64, z: f64, expected: f64 };

comptime {
    std.debug.assert(@sizeOf(Header) == 32 and @sizeOf(Sample) == 24);
}

fn bits(value: f64) u64 {
    return @bitCast(value);
}

fn replay(io: Io, allocator: std.mem.Allocator, path: []const u8, out: *Io.Writer) !void {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var buffer: [16 * 1024]u8 = undefined;
    var reader = file.reader(io, &buffer);
    const in = &reader.interface;
    const header = try in.takeStruct(Header, .little);
    const corners = try header.validate(try file.length(io));
    const heights = try in.readSliceEndianAlloc(allocator, f32, corners, .little);
    defer allocator.free(heights);
    for (heights) |v| if (!std.math.isFinite(v)) return error.InvalidCorner;

    const field: HeightField = .{ .heights = heights, .n = header.n, .cell = header.cell };
    for (0..header.samples) |i| {
        const s = try in.takeStruct(Sample, .little);
        if (!std.math.isFinite(s.x) or !std.math.isFinite(s.z) or !std.math.isFinite(s.expected))
            return error.InvalidSample;
        const actual = field.heightAt(s.x, s.z);
        if (bits(actual) != bits(s.expected)) {
            std.debug.print("mismatch sample={d} x={d} z={d} expected={d} (0x{x:0>16}) actual={d} (0x{x:0>16})\n", .{
                i, s.x, s.z, s.expected, bits(s.expected), actual, bits(actual),
            });
            return error.HeightMismatch;
        }
    }
    try out.print("PASS seed={d} cells={d} cell_m={d} edge_brush={d} corners={d} exact={d}\n", .{
        header.seed, header.n, header.cell, header.edge_brush, corners, header.samples,
    });
}

fn run(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) {
        std.debug.print("usage: terrain-replay FILE\n", .{});
        return error.InvalidArguments;
    }
    var buffer: [512]u8 = undefined;
    var writer = Io.File.stdout().writerStreaming(init.io, &buffer);
    try replay(init.io, init.gpa, args[1], &writer.interface);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) u8 {
    run(init) catch |err| {
        if (err != error.HeightMismatch and err != error.InvalidArguments)
            std.debug.print("terrain-replay: {s}\n", .{@errorName(err)});
        return 1;
    };
    return 0;
}
