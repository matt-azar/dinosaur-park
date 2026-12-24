//! Where a hunter's jaws are when its bite lands. Run from the repository
//! root with the model tests.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const data = @import("../../core/assets/model_data.zig");
const dino = @import("dino_rig.zig");
const math = @import("dino_math.zig");
const geo = @import("../rendering/mesh.zig");
const Rig = dino.Rig;

const Species = struct { model: []const u8, walk_speed: f64, scale: f64 };
const Roster = struct { species: []const Species };

test "a hunter's jaws are on its prey when the bite lands" {
    const ecology = @import("../../game/dinosaurs/ecology.zig");
    const Plan = @import("../../game/dinosaurs/dinos.zig").Plan;
    const roster = try std.json.parseFromSlice(Roster, t.allocator, @import("../../integration/catalog.zig").source, .{ .ignore_unknown_fields = true });
    defer roster.deinit();
    for ([_]struct { []const u8, ecology.SpeciesId, f64, f64 }{
        .{ "raptor", .deinonychus, 1.47, 0.57 },
        .{ "theropod", .allosaurus, 4.33, 1.36 },
        .{ "tyrannosaur", .tyrannosaurus, 5.45, 2.15 },
        .{ "spinosaur", .spinosaurus, 6.99, 2.39 },
        .{ "pterosaur", .quetzalcoatlus, 4.5, 1.46 },
        .{ "crocodilian", .deinosuchus, 5.35, 2.54 },
    }) |case| {
        const sp = for (roster.value.species) |sp| {
            if (std.mem.eql(u8, sp.model, case[0])) break sp;
        } else unreachable;
        var arena = std.heap.ArenaAllocator.init(t.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const name = try std.fmt.allocPrint(a, "assets/models/{s}.glb", .{case[0]});
        const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, name, a, .limited(16 * 1024 * 1024));
        var model = try @import("../../core/assets/glb.zig").parse(a, bytes);
        const rig = try Rig.init(a, &model, case[0]);
        var scratch: [data.max_bones]data.Mat4 = undefined;
        const palette = scratch[0..model.bones.len];
        const hip = rig.hip * sp.scale;
        for ([_]f64{ 0.35, 0.9 }) |height| for ([_]f64{ -0.5, 0, 0.7 }) |yaw| for ([_]f64{ 0.8, 1.08 }) |out| {
            var row = park.animals.defaultDino();
            row.number = 7;
            row.walk = sp.walk_speed;
            row.flags = park.spatial.CARNIVORE;
            row.state = @backingInt(@import("../../game/dinosaurs/behavior.zig").State.hunt);
            row.head_front = case[2];
            var plan: Plan = .{};
            plan.wild.kind = case[1];
            row.neck_at = case[3];
            const reach = out * (case[2] - case[3]);
            const at = data.Vec{ @floatCast(@sin(yaw) * reach), @floatCast(height * hip), @floatCast(case[3] + @cos(yaw) * reach) };
            var input = dino.Input{ .dino = &row, .plan = &plan, .size = sp.scale, .scale = sp.scale, .dt = 1.0 / 60.0, .bite = at, .focus = at };
            var state: dino.State = .{};
            const period = ecology.Bite.period(case[1]);
            for (0..40) |_| rig.sample(&state, input, palette);
            var gap: f32 = 0;
            var open: f64 = 0;
            var time: f64 = 0;
            while (time < 0.4 * period) : (time += input.dt) {
                plan.wild.manual = .{ .action = .strike, .remaining = period - time, .dz = 1 };
                try t.expectEqual(dino.Action.bite, input.activity(&state, period));
                rig.sample(&state, input, palette);
                open = @max(open, state.clock.jaw_open);
                gap = math.length(geo.sub(state.jaw, at));
            }
            // A crocodilian's snout is far ahead of the middle of its jaws.
            try t.expect(gap < @as(f64, if (case[1] == .deinosuchus) 0.6 else 0.12) * hip);
            // A Quetzalcoatlus stabs with its beak shut.
            if (rig.profile.stabs) try t.expect(state.clock.jaw_open < 0.12) else try t.expect(open > 0.6 * rig.profile.hunt[1]);
        };
    }
}
