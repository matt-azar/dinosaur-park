//! Single-threaded smoke test on two trusted, build-time snapshots. See README.
//! No extension, vehicle index, worker pool or live park state at run time.
const std = @import("std");
const guests = @import("kernels/guests.zig");
const map = @import("kernels/map.zig");

const Header = extern struct {
    magic: [8]u8,
    n: u32,
    rows: u32,
    width: u32,
    points: u32,
    dt: f64,
    version: f64,
    cell: f64,
    water: f64,
};

const Walk = extern struct { id: u32, count: u32, code: u32, left: u32 };
const Row = [guests.ROW]f64;

fn mapEnd(n: u32) usize {
    return @sizeOf(Header) + 4 * (n + 1) * (n + 1) + 6 * n * n;
}

fn replay(allocator: std.mem.Allocator, label: []const u8, bytes: []const u8, out: *std.Io.Writer) !void {
    var in = std.Io.Reader.fixed(bytes);
    const h = try in.takeStruct(Header, .little);
    if (!std.mem.eql(u8, &h.magic, "DPWALK01") or h.width != guests.ROW or
        h.n == 0 or h.n > 1024 or h.rows == 0 or !(h.cell > 0 and h.dt > 0)) return error.InvalidSnapshot;
    const corners = (h.n + 1) * (h.n + 1);
    const cells = h.n * h.n;
    const size = mapEnd(h.n) +
        @as(u64, h.rows) * (@sizeOf(Walk) + 2 * @sizeOf(Row)) + @as(u64, h.points) * 8;
    if (size != bytes.len) return error.WrongSnapshotLength;

    // The walk fixture predates full map captures. Fill missing layers with
    // empty cells, while keeping ownership and walking queries identical.
    var ground: map.Map = undefined;
    ground.init();
    defer ground.deinit();
    var heights = @import("kernels/storage.zig").host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(corners);
    try in.readSliceEndian(f32, heights.itemsMut(), .little);
    if (!ground.setHeights(&heights, h.n, h.cell)) return error.InvalidSnapshot;
    ground.water_level = h.water;
    const bridge = try in.readSliceEndianAlloc(allocator, u8, cells, .little);
    const road = try in.readSliceEndianAlloc(allocator, u8, cells, .little);
    const deck = try in.readSliceEndianAlloc(allocator, f32, cells, .little);
    const empty = try allocator.alloc(u8, cells);
    @memset(empty, 0);
    if (!ground.setCells(h.n, empty, empty, road, empty, empty, bridge, empty, empty, empty, deck))
        return error.InvalidSnapshot;

    const traffic = guests.Traffic{};
    const tick = guests.Tick.of(h.dt, h.version, &traffic);
    var moved: usize = 0;
    var advanced: usize = 0;
    var changed_bits: usize = 0;
    var points_left = h.points;
    for (0..h.rows) |_| {
        const walk = try in.takeStruct(Walk, .little);
        if (walk.count > points_left or walk.left > walk.count) return error.InvalidRoute;
        points_left -= walk.count;
        var route = guests.Route{
            .pts = try in.readSliceEndianAlloc(allocator, f32, @as(usize, walk.count) * 2, .little),
            .n = walk.count,
        };
        var row: Row = undefined;
        var expected: Row = undefined;
        try in.readSliceEndian(f64, &row, .little);
        try in.readSliceEndian(f64, &expected, .little);

        // The same inputs and calls as GuestKernel.walkOne. Routes start
        // at the first remaining point, so compare the number left.
        @memcpy(row[guests.PX..][0..3], row[guests.SX..][0..3]);
        const code = guests.move(&row, &ground, &route, &tick);
        guests.turnHead(&row, &tick);
        if (code != walk.code or route.left() != walk.left) {
            try out.print("{s} guest={d} expected code={d} left={d}, got code={d} left={d}\n", .{
                label, walk.id, walk.code, walk.left, code, route.left(),
            });
            return error.WalkMismatch;
        }
        if (row[guests.SX] != row[guests.PX] or row[guests.SZ] != row[guests.PZ]) moved += 1;
        if (route.at > 0) advanced += 1;

        // Report bit differences and use the game's guesttest tolerance.
        for (row, expected, 0..) |got, want, col| {
            if (@as(u64, @bitCast(got)) == @as(u64, @bitCast(want))) continue;
            changed_bits += 1;
            if (std.math.isNan(got) and std.math.isNan(want)) continue; // unset FACE
            if (@abs(got - want) / @max(1, @abs(want)) < 1e-9) continue;
            try out.print("{s} guest={d} field={s} expected={d} actual={d}\n", .{
                label, walk.id, std.meta.fieldNames(guests.F)[col], want, got,
            });
            return error.RowMismatch;
        }
    }
    if (points_left != 0 or moved == 0) return error.IncompleteWalks;
    try out.print("PASS {s} rows={d} fields={d} moved={d} advanced={d} bit_differences={d}\n", .{
        label, h.rows, guests.ROW, moved, advanced, changed_bits,
    });
}

pub fn main(init: std.process.Init) !void {
    inline for (.{ "demo", "showcase" }) |name| {
        var buffer: [512]u8 = undefined;
        var report = std.Io.Writer.fixed(&buffer);
        replay(init.arena.allocator(), name, @embedFile(name ++ ".bin"), &report) catch |err| {
            std.debug.print("{s}", .{report.buffered()});
            return err;
        };
        try std.Io.File.stdout().writeStreamingAll(init.io, report.buffered());
    }
}

test "reject a short snapshot, incorrect route progress and a changed position" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const data = try alloc.dupe(u8, @embedFile("demo.bin"));
    var buffer: [512]u8 = undefined;
    var report = std.Io.Writer.fixed(&buffer);
    try std.testing.expectError(error.WrongSnapshotLength, replay(alloc, "short", data[0 .. data.len - 1], &report));

    // Find the first nonempty route, skipping rows with no point data.
    var in = std.Io.Reader.fixed(data);
    const h = try in.takeStruct(Header, .little);
    var start = mapEnd(h.n);
    while (start < data.len) : (start += @sizeOf(Walk) + 2 * @sizeOf(Row)) {
        var records = std.Io.Reader.fixed(data[start..]);
        const walk = try records.takeStruct(Walk, .little);
        if (walk.count == 0) continue;
        const left = data[start + @offsetOf(Walk, "left") ..][0..4];
        std.mem.writeInt(u32, left, if (walk.left == 0) 1 else 0, .little);
        try std.testing.expectError(error.WalkMismatch, replay(alloc, "cursor", data, &report));
        std.mem.writeInt(u32, left, walk.left, .little);

        const expected = start + @sizeOf(Walk) + 8 * walk.count + @sizeOf(Row);
        std.mem.writeInt(u64, data[expected + 8 * guests.SX ..][0..8], @bitCast(@as(f64, -1e6)), .little);
        try std.testing.expectError(error.RowMismatch, replay(alloc, "position", data, &report));
        try std.testing.expect(std.mem.indexOf(u8, report.buffered(), "field=SX") != null);
        return;
    }
    return error.NoActiveRoute;
}
