//! Small, single-stroke capitals for the prototype's in-mesh labels.
//! Coordinates are pen centres on an 8 by 12 grid. A two-pixel pen gives a
//! 14-pixel cap height, with fixed advances for rapidly changing figures.
pub const Point = [2]u8;
pub const lift: Point = .{ 255, 255 };
fn p(x: u8, y: u8) Point {
    return .{ x, y };
}

pub fn advance(c: u8) f32 {
    return switch (c) {
        ' ' => 8,
        'I', '.', ',' => 5,
        'L', 'F' => 12,
        else => 13,
    };
}

pub fn width(s: []const u8) f32 {
    var w: f32 = 0;
    for (s) |c| w += advance(c);
    return @max(0, w - 3);
}

pub fn glyph(c: u8) []const Point {
    // zig fmt: off
    return switch (c) {
        'A' => comptime &.{ p(0,12), p(4,0), p(8,12), lift, p(2,8), p(6,8) },
        'B' => comptime &.{ p(0,0), p(6,0), p(8,2), p(8,4), p(6,6), p(0,6), lift, p(6,6), p(8,8), p(8,10), p(6,12), p(0,12), p(0,0) },
        'C' => comptime &.{ p(8,1), p(6,0), p(2,0), p(0,2), p(0,10), p(2,12), p(6,12), p(8,11) },
        'D' => comptime &.{ p(0,0), p(5,0), p(8,3), p(8,9), p(5,12), p(0,12), p(0,0) },
        'E' => comptime &.{ p(8,0), p(0,0), p(0,12), p(8,12), lift, p(0,6), p(6,6) },
        'F' => comptime &.{ p(7,0), p(0,0), p(0,12), lift, p(0,6), p(6,6) },
        'G' => comptime &.{ p(8,1), p(6,0), p(2,0), p(0,2), p(0,10), p(2,12), p(8,12), p(8,7), p(5,7) },
        'H' => comptime &.{ p(0,0), p(0,12), lift, p(8,0), p(8,12), lift, p(0,6), p(8,6) },
        'I' => comptime &.{ p(0,0), p(0,12) },
        'J' => comptime &.{ p(8,0), p(8,10), p(6,12), p(2,12), p(0,10) },
        'K' => comptime &.{ p(0,0), p(0,12), lift, p(8,0), p(0,8), lift, p(3,5), p(8,12) },
        'L' => comptime &.{ p(0,0), p(0,12), p(7,12) },
        'M' => comptime &.{ p(0,12), p(0,0), p(4,7), p(8,0), p(8,12) },
        'N' => comptime &.{ p(0,12), p(0,0), p(8,12), p(8,0) },
        'O', '0' => comptime &.{ p(2,0), p(6,0), p(8,2), p(8,10), p(6,12), p(2,12), p(0,10), p(0,2), p(2,0) },
        'P' => comptime &.{ p(0,12), p(0,0), p(6,0), p(8,2), p(8,5), p(6,7), p(0,7) },
        'Q' => comptime &.{ p(2,0), p(6,0), p(8,2), p(8,10), p(6,12), p(2,12), p(0,10), p(0,2), p(2,0), lift, p(5,9), p(8,12) },
        'R' => comptime &.{ p(0,12), p(0,0), p(6,0), p(8,2), p(8,4), p(6,6), p(0,6), lift, p(4,6), p(8,12) },
        'S' => comptime &.{ p(8,1), p(6,0), p(2,0), p(0,2), p(0,4), p(2,6), p(6,6), p(8,8), p(8,10), p(6,12), p(2,12), p(0,11) },
        'T' => comptime &.{ p(0,0), p(8,0), lift, p(4,0), p(4,12) },
        'U' => comptime &.{ p(0,0), p(0,10), p(2,12), p(6,12), p(8,10), p(8,0) },
        'V' => comptime &.{ p(0,0), p(4,12), p(8,0) },
        'W' => comptime &.{ p(0,0), p(2,12), p(4,6), p(6,12), p(8,0) },
        'X' => comptime &.{ p(0,0), p(8,12), lift, p(0,12), p(8,0) },
        'Y' => comptime &.{ p(0,0), p(4,6), p(8,0), lift, p(4,6), p(4,12) },
        'Z' => comptime &.{ p(0,0), p(8,0), p(0,12), p(8,12) },
        '1' => comptime &.{ p(1,3), p(4,0), p(4,12), lift, p(1,12), p(7,12) },
        '2' => comptime &.{ p(0,2), p(2,0), p(6,0), p(8,2), p(8,4), p(0,12), p(8,12) },
        '3' => comptime &.{ p(0,0), p(6,0), p(8,2), p(8,4), p(6,6), p(3,6), lift, p(6,6), p(8,8), p(8,10), p(6,12), p(0,12) },
        '4' => comptime &.{ p(6,12), p(6,0), p(0,8), p(8,8) },
        '5' => comptime &.{ p(8,0), p(0,0), p(0,6), p(6,6), p(8,8), p(8,10), p(6,12), p(0,12) },
        '6' => comptime &.{ p(7,0), p(4,0), p(0,4), p(0,10), p(2,12), p(6,12), p(8,10), p(8,8), p(6,6), p(0,6) },
        '7' => comptime &.{ p(0,0), p(8,0), p(3,12) },
        '8' => comptime &.{ p(2,6), p(0,4), p(0,2), p(2,0), p(6,0), p(8,2), p(8,4), p(6,6), p(2,6), p(0,8), p(0,10), p(2,12), p(6,12), p(8,10), p(8,8), p(6,6) },
        '9' => comptime &.{ p(1,12), p(4,12), p(8,8), p(8,2), p(6,0), p(2,0), p(0,2), p(0,4), p(2,6), p(8,6) },
        '%' => comptime &.{ p(0,12), p(8,0), lift, p(0,1), p(1,1), p(1,2), p(0,2), p(0,1), lift, p(7,10), p(8,10), p(8,11), p(7,11), p(7,10) },
        '#' => comptime &.{ p(2,0), p(2,12), lift, p(6,0), p(6,12), lift, p(0,4), p(8,4), lift, p(0,8), p(8,8) },
        '$' => comptime &.{ p(7,2), p(6,1), p(2,1), p(0,3), p(1,5), p(7,7), p(8,9), p(6,11), p(2,11), p(1,10), lift, p(4,0), p(4,12) },
        '+' => comptime &.{ p(0,6), p(8,6), lift, p(4,2), p(4,10) },
        '-' => comptime &.{ p(0,6), p(8,6) },
        ',' => comptime &.{ p(1,10), p(1,11), p(0,12) },
        '.' => comptime &.{ p(0,11), p(0,12) },
        ' ' => &.{},
        else => unreachable,
    };
    // zig fmt: on
}
