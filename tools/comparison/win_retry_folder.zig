//! Run the native form's Open folder action on a disposable profile.
//! Capture the URL at the SDL boundary so no file manager is opened.
const std = @import("std");
const Form = @import("src/ui/management/designs_form.zig").Form;
const Index = @import("src/ui/management/designs.zig").Index;
var count: u32 = 0;
var expected: []const u8 = "";
var matches = true;

export fn SDL_OpenURL(url: [*:0]const u8) bool {
    count += 1;
    matches = matches and std.mem.eql(u8, expected, std.mem.span(url));
    return count == 1;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return error.PassTemporaryProfileAndExpectedUri;
    const profile = try std.Io.Dir.cwd().openDir(init.io, args[1], .{});
    defer profile.close(init.io);
    expected = args[2];
    var designs = Index{};
    designs.refresh(profile, init.io);
    var form = Form{};
    _ = try form.action(&designs, profile, init.io, .{ .select = .{ .id = .transit } });
    _ = try form.action(&designs, profile, init.io, .files);
    const folder = try profile.openDir(init.io, "designs", .{});
    defer folder.close(init.io);
    if (form.action(&designs, profile, init.io, .files)) |_| return error.FailedLaunchReportedAsSuccess else |err| {
        if (err != error.CannotOpenFolder) return err;
    }
    if (count != 2 or !matches) return error.UnexpectedTarget;
    std.debug.print("DESIGNS FOLDER PASS {s}\n", .{expected});
}
