//! Diagnostic entry for the built-in definitions. These checkpoints never
//! enter the player's profile or submit scores.
const std = @import("std");
const park = @import("park");
const scenario = @import("scenario.zig");

pub fn create(init: std.process.Init, args: []const [:0]const u8, out: *std.Io.Writer) !void {
    const edit = args.len == 6 and std.mem.eql(u8, args[3], "--edit");
    if ((!edit and args.len != 5) or !std.mem.eql(u8, args[args.len - 2], "--save")) return error.InvalidArguments;
    const id = std.meta.stringToEnum(scenario.Id, args[2]) orelse return error.UnknownScenario;
    var cat = try @import("../../integration/catalog.zig").Catalog.open(init.gpa, init.io, "default");
    defer cat.deinit();
    defer park.world.shutdown();
    const island = try scenario.start(init.gpa, &cat, id, edit);
    defer init.gpa.free(island.bytes);
    try @import("../../saves/save.zig").create(.cwd(), init.io, args[args.len - 1], island.bytes);
    try out.print("CHALLENGE id={s} title={s} edit={}\n", .{ @tagName(id), id.definition().title, edit });
}

pub fn inspect(s: *const @import("../simulation/simulation.zig").Simulation, w: *std.Io.Writer) !void {
    const st = &s.scenario;
    try w.print("SCENARIO id={s} status={s} elapsed={d} practice={} reason={s} spawn={d} goal={d} riders={d} remaining={d} attempts={d}\n", .{ @tagName(st.id), @tagName(st.status), st.elapsed, st.practice, @tagName(st.reason), st.spawn, st.goal, st.riders, st.remaining, st.attempts });
    if (st.spec != null) try w.print("PRACTICE variant={d} title={s}\n", .{ st.variant, st.definition().title });
    if (st.id != .none) try w.print("GOAL {s}\n", .{st.definition().goal});
}
