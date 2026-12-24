//! Supply the game's pose kernel with the viewer's clips and current row.
//! One rig per loaded model. Only the clock and foot contacts are per animal.
const std = @import("std");
const park = @import("park");
const pose = park.pose;
const shared = park.pose_apply;
const Dino = park.animals.Dino;
const Behavior = @import("../../game/dinosaurs/behavior.zig").State;
const Bite = @import("../../game/dinosaurs/ecology.zig").Bite;
const strike = @import("../../game/dinosaurs/strike.zig");
const condition = @import("../../game/dinosaurs/condition.zig");
const bounds = @import("../rendering/bounds.zig");
const data = @import("../../core/assets/model_data.zig");
const geo = @import("../rendering/mesh.zig");
const math = @import("dino_math.zig");
const motion = @import("dino_motion.zig");
const Lie = @import("dino_rest.zig").Lie;
const riding = @import("../../game/dinosaurs/riding.zig");
const grapple = @import("dino_grapple.zig");
const hocks = @import("dino_hock.zig");
const Vec = data.Vec;
const Joint = math.Joint;
const Quat = shared.Quat;
const tau = 2.0 * std.math.pi;

/// Keep these rows with DinoModel.GRAZE_PITCH, GAITS and HUNT_STYLE.
/// Gaits give planted stride, extra stance per side and lateral sway.
/// Hunters add seconds per snap, gape, sideways pull and neck curl.
const Profile = struct {
    crest: bool = false, // plates or a sail along the back
    name: []const u8,
    graze: f64,
    gait: Vec,
    hunt: [4]f32 = @splat(0),
    grip: f64 = 0,
    /// How far the mesh's own mouth stands open, in radians. The jaw rests
    /// closed by turning up this much, and every gape counts from there.
    ajar: f64 = 0,
    /// It stabs with a shut beak instead of biting (`pose.stab`).
    stabs: bool = false,
    /// The front of the mouth from the jaw joint, in the mesh's meters. A
    /// fish hangs here and drinking splashes here.
    bill: Vec = .{ 0, -0.08, 0.35 },
    aquatic: bool = false,
    feet: enum { standard, broad, rear_toes, splayed_toes } = .standard,
    walk: Step = .{ .reach = 0.36, .stance = 0.63 },
    run: Step = .{ .reach = 0.63, .stance = 0.44 },
};

/// A clip's half stride, as the leg's swing from the hip in radians, and the
/// share of the cycle each foot stands. Keep them with GAITS in
/// tools/rigging/rig.py.
const Step = struct {
    reach: f64,
    stance: f64,

    /// Ground covered in one cycle, in hip heights.
    pub fn stride(self: Step) f64 {
        return 2 * @sin(self.reach) / self.stance;
    }
};

const models = @import("content").model_index;
const rig_index = models.order(profiles, "name", &.{});
const profiles = [_]Profile{
    .{ .name = "hadrosaur", .feet = .broad, .graze = 0.6, .gait = .{ 0.88, 0.012, 0.014 }, .bill = .{ 0, -0.1, 1.0 } },
    .{ .name = "raptor", .feet = .splayed_toes, .graze = 0.75, .gait = .{ 1.01, 0, 0.012 }, .hunt = .{ Bite.raptor, 0.55, 0.18, 0.22 }, .grip = 0.10, .ajar = 0.38, .bill = .{ 0, -0.33, 0.7 } },
    .{ .name = "thescelosaur", .graze = 0.65, .gait = .{ 0.98, 0.005, 0.016 } },
    .{ .name = "crocodilian", .aquatic = true, .graze = 0.12, .gait = .{ 0.84, 0.025, 0.025 }, .hunt = .{ Bite.crocodilian, 0.45, 0.28, 0.035 }, .bill = .{ 0, -0.52, 0.63 } },
    .{ .name = "stegosaur", .crest = true, .graze = 0.25, .gait = .{ 0.78, 0.018, 0.016 }, .bill = .{ 0, -0.05, 0.5 } },
    .{ .name = "theropod", .graze = 0.75, .gait = .{ 0.99, 0.010, 0.018 }, .hunt = .{ Bite.theropod, 0.60, 0.15, 0.19 }, .grip = 0.10, .ajar = 0.50, .bill = .{ 0, -0.5, 0.8 } },
    .{ .name = "ankylosaur", .graze = 0.2, .gait = .{ 0.86, 0.022, 0.018 } },
    .{ .name = "ceratopsian", .graze = 0.3, .gait = .{ 0.90, 0.016, 0.013 }, .bill = .{ 0, -0.15, 0.95 } },
    .{ .name = "pterosaur", .feet = .rear_toes, .graze = 0.7, .gait = .{ 0.92, 0.008, 0.014 }, .hunt = .{ Bite.pterosaur, 0.24, 0.07, 0.26 }, .stabs = true, .bill = .{ 0, -1.31, 2.69 } },
    .{
        .name = "sauropod",
        .graze = 0.25,
        .gait = .{ 1, 0.014, 0.012 },
        .bill = .{ 0, -0.2, 1.0 },
        // Too heavy to leave the ground: like an elephant it only walks
        // faster, with two or three feet down at any time.
        .walk = .{ .reach = 0.39, .stance = 0.70 },
        .run = .{ .reach = 0.47, .stance = 0.58 },
    },
    .{ .name = "spinosaur", .crest = true, .aquatic = true, .graze = 0.6, .gait = .{ 0.98, 0.012, 0.021 }, .hunt = .{ Bite.spinosaur, 0.50, 0.15, 0.14 }, .grip = 0.06, .ajar = 0.68, .bill = .{ 0, -0.85, 1.24 } },
    .{ .name = "tyrannosaur", .graze = 0.7, .gait = .{ 1, 0.015, 0.023 }, .hunt = .{ Bite.tyrannosaur, 0.62, 0.12, 0.17 }, .grip = 0.10, .ajar = 0.52, .bill = .{ 0, -0.48, 1.05 } },
};

pub fn sizeOf(d: *const Dino, growth: @import("../../game/dinosaurs/dinos.zig").Growth) f64 {
    return growth.scale * (0.4 + 0.6 * d.growth) * growth.build;
}

// First six values in DinoModel.Hunt order, as required by pose.Input.
// The last three are the herbivores' strikes (Weapon), drawn by pose.layer.
pub const Action = enum(u8) { idle, stalk, rush, bite, kill, feed, eat, drink, watch, investigate, sleep, swim, dead, kick, gore, tail_swing, sniff, lunge, grip, held, snap, gulp, ride };

pub const Input = struct {
    dt: f64 = 0, // game seconds since the previous drawn pose
    position: Vec = @splat(0), // interpolated world meters
    heading: f64 = 0, // radians from +Z toward +X
    size: f64 = 1, // scale on the world matrix, including growth and build
    scale: f64 = 1, // species scale from the catalog
    dino: ?*const Dino = null,
    plan: ?*const @import("../../game/dinosaurs/dinos.zig").Plan = null,
    tick: u64 = 0,
    map: ?*const park.map.Map = null,
    near: bool = false,
    distant: bool = false, // beyond the full pose range (160 m)
    afloat: bool = false,
    /// How far it lies hidden in the water, 0 to 1 (`lurker.sunk`).
    sunk: f64 = 0,
    /// On the back of its prey, or on the way up or down (`riding.zig`).
    ride: ?riding.Stance = null,
    swim_seconds: ?f64 = null, // interpolated frame or fixed-step end for the shot mesh
    focus: ?Vec = null, // world-space point of interest, never kept across frames
    /// The part of its prey a snap closes on, in the world (`wild_pose.bitten`).
    bite: ?Vec = null,
    sniff: bool = false, // a played animal inspecting `focus` (animal_sniff.zig)
    // For model inspection without a simulation row. Travel is signed m/s.
    speed: f64 = 0,
    walk: f64 = 1,
    action: Action = .idle,
    /// The frame's place between the previous tick and the latest one,
    /// as positions are interpolated. A strike is drawn on the same
    /// clock, so contact shows when the simulation lands it.
    alpha: f64 = 1,

    /// Both the viewer and headless interaction poses can first see a hit
    /// halfway through. Seed from the row before pose.animate subtracts dt,
    /// including the artificial settling second on a newly visible animal.
    fn react(self: Input, clock: *pose.State, dt: f64) [2]f64 {
        const d = self.dino orelse return .{ 0, 0 };
        const p = self.plan orelse return .{ 0, 0 };
        if (d.has(park.spatial.DEAD)) return .{ 0, 0 };
        const a = &p.impact;
        clock.flinch = if (a.flinch > 0) a.flinch + 2 * dt else 0;
        if (p.wild.called != 0 and self.tick >= p.wild.called and d.state != park.animals.DS.DS_SLEEP) {
            const elapsed = @as(f64, @floatFromInt(self.tick - p.wild.called)) * @import("../../integration/clock.zig").TICK;
            if (d.has(park.spatial.CARNIVORE) and d.growth >= 0.4 and d.state != park.animals.DS.DS_GREET) {
                if (elapsed < 1.8) clock.roar = 1.8 - elapsed + dt;
            } else {
                // The head stays up for as long as the call sounds.
                const greeting = d.state == park.animals.DS.DS_GREET;
                const lasts = if (greeting) 1 else @import("../audio/scene.zig").callTime(p.wild.kind);
                clock.bellow = if (greeting) 0 else 1;
                if (elapsed < lasts) clock.contact = 1 - elapsed / lasts + dt;
            }
        }
        return .{ a.power, a.side };
    }

    pub fn floor(self: Input, x: f64, z: f64) f32 {
        return if (self.map) |m| @floatCast(m.roadY(x, z)) else self.position[1];
    }

    fn gaze(self: Input, head_height: f64) [2]f64 {
        const aim = self.focus orelse return @splat(0);
        const dx: f64 = aim[0] - self.position[0];
        const dz: f64 = aim[2] - self.position[2];
        const yaw = park.map.wrapPi(std.math.atan2(dx, dz) - self.heading);
        const flat = @max(2, std.math.hypot(dx, dz));
        const above = self.position[1] + head_height * self.size * 0.9 - aim[1];
        // The pose kernel reserves |yaw| < .01 for random scanning.
        return .{
            if (@abs(yaw) < 0.01) 0.01 else yaw,
            if (@abs(yaw) < 1.3) std.math.clamp(std.math.atan2(above, flat) * 0.8, -0.55, 0.4) else 0,
        };
    }

    /// How low it goes is part of the way its species hunts.
    /// Two animals sizing each other up share the stalk's head but not
    /// its low body.
    fn creep(self: Input) f64 {
        const d = self.dino orelse return 1;
        if (!d.has(park.spatial.STALKING)) return 0;
        const plan = self.plan orelse return 1;
        return @import("../../game/dinosaurs/stalking.zig").of(plan.wild.kind).low;
    }

    fn wary(self: Input) f64 {
        const d = self.dino orelse return 1;
        return if (d.has(park.spatial.CARNIVORE)) 0 else 1;
    }

    fn travel(self: Input) f64 {
        const d = self.dino orelse return self.speed;
        // Dinosaur._pose_speed distinguishes backing up from sidestepping,
        // even on the final step after the route has been cleared.
        const dx = d.x - d.px;
        const dz = d.z - d.pz;
        const along = dx * @sin(d.pheading) + dz * @cos(d.pheading);
        return if (along < -0.5 * @sqrt(dx * dx + dz * dz)) -d.speed else d.speed;
    }

    pub fn activity(self: Input, state: *const State, bite_s: f64) Action {
        const d = self.dino orelse return self.action;
        if (d.has(park.spatial.DEAD)) return .dead;
        if (d.has(park.spatial.CARRIED)) return .sleep;
        const action: Behavior = @fromBackingInt(@intFromFloat(d.state));
        // The ambush from the water, the hunter's side and the prey's.
        if (self.plan) |p| if (grapple.of(p, d, self.afloat)) |move| return move;
        // Swimming across deep water on its way, whatever it is about.
        if (self.afloat) switch (action) {
            .fish, .swim, .return_bank, .ambush, .sleep, .doze, .bask, .wallow => {},
            else => return .swim,
        };
        // Every animal's attack, the played animal's and the AI's alike
        // (Matt, 2026-12-20). Bites keep the hunters' jaw cycle.
        // The move is the simulation's own (`strike.weaponOf`).
        if (self.plan) |p| if (p.wild.manual.action == .strike) return switch (strike.weaponOf(d.has(park.spatial.CARNIVORE), p.wild.kind)) {
            .bite => .bite,
            .kick => .kick,
            .gore => .gore,
            .tail => .tail_swing,
            .rear, .tusk => .idle,
        };
        // The player stalks with it. The AI's stalks are part of its hunt.
        if (park.animals.creeping(d)) return .stalk;
        if (self.sniff and action == .idle) return .sniff;
        return switch (action) {
            .sleep, .doze, .bask, .wallow => .sleep,
            .drink => .drink,
            .fish => if (self.afloat) .swim else .drink,
            // The route and the lunge both include a stretch on the bank.
            .swim, .return_bank => if (self.afloat) .swim else .idle,
            .ambush => .lunge,
            .spar => .stalk,
            .watch => .watch,
            .investigate => .investigate,
            .hunt => blk: {
                // A played animal commits to the whole motion even when
                // it misses and has no AI target.
                if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0) break :blk .bite;
                // The snap itself is a strike, above.
                break :blk if (d.has(park.spatial.STALKING)) .stalk else .rush;
            },
            .to_food, .eat => blk: {
                if (d.has(park.spatial.CARNIVORE)) {
                    if (state.hunt == .bite or state.hunt == .rush or (state.hunt == .kill and state.hunt_s < bite_s)) break :blk .kill;
                    if (action == .eat) break :blk .feed;
                }
                break :blk if (action == .eat) .eat else .idle;
            },
            else => .idle,
        };
    }
};

const Leg = struct {
    thigh: u16,
    shin: u16,
    foot: u16,
    rest: Vec,
    sole: f32,
    clearance: f32 = 0, // height of the mesh above the model origin at rest
    offset: f64,
    /// How far the toes extend ahead of the foot's joint, and the share of
    /// a toe walker's droop that this foot shows while lifted.
    toes: f32 = 0,
    droop: f64 = 0,
    /// The ankle of an animal that walks on its toes.
    hock: ?hocks.Hock = null,

    /// The old clips add positive X rotation to every shin. Where the
    /// rest bend is negative this straightens the joint and shortens
    /// both bones to lift the foot. Recover the intended lengths by
    /// folding the same amount into the rest bend at the same reach.
    fn extension(self: Leg, joints: []const Joint, p: *const pose.Pose) f32 {
        var hinge = joints[self.shin];
        const lower = joints[self.foot].position;
        if (p.striding == 0 or hinge.rotation[0] <= 0 or geo.cross(hinge.position, lower)[0] >= 0) return 1;
        const reach = math.length(hinge.point(lower));
        hinge.rotation[0] *= -1;
        const folded = math.length(hinge.point(lower));
        if (folded < 1e-6) return 1;
        return 1 + (reach / folded - 1) * @as(f32, @floatCast(p.striding * (1 - p.crouch)));
    }
};

const Contact = struct {
    step: ?f64 = null,
    anchor: Vec = @splat(0),
    release: Vec = @splat(0),
};

pub const State = struct {
    clock: pose.State = .{},
    heading: ?f64 = null,
    turn_rate: f64 = 0,
    hunt: Action = .idle,
    hunt_s: f64 = 0,
    fall: f64 = 0,
    rng: park.rng.Rng = .{ .s = 0 },
    glance: [2]f32 = @splat(0),
    glance_s: f64 = 0,
    fence: [5]f32 = @splat(0), // the neck's turn, then each tail joint's, to keep clear of fences
    planted: f64 = 0,
    /// World-space prop socket after slope, head and jaw animation.
    jaw: Vec = @splat(0),
    bank: f32 = 0,
    /// How far it has gone into a stalk, 0 to 1 (`motion.prowl`).
    prowl: f64 = 0,
    slope: Vec = @splat(0), // local grades across and ahead (X, Z), blend weight (Y)
    contacts: [4]Contact = @splat(.{}),
    /// The strike being drawn, its phase (0 to 1) and fade, and +1 when
    /// its target is toward the model's +X.
    strike: Action = .idle,
    strike_t: f64 = 0,
    strike_w: f64 = 0,
    strike_side: f64 = 1,
};

fn moveOf(action: Action) ?pose.Move {
    return switch (action) {
        .kick => .kick,
        .gore => .gore,
        .tail_swing => .tail,
        else => null,
    };
}

fn boneId(bones: []const data.Bone, name: []const u8) !u16 {
    for (bones, 0..) |b, i| if (std.mem.eql(u8, name, b.name)) return @intCast(i);
    return error.MissingDinosaurBone;
}

fn clipByName(model: *const data.Model, name: []const u8, legs: usize) !*const data.Clip {
    for (model.clips) |*clip| {
        if (!std.mem.eql(u8, clip.name, name)) continue;
        if (clip.channels.len != 5 * legs) return error.InvalidDinosaurClip;
        const times = clip.channels[0].times;
        if (times.len < 2 or times[0] != 0 or times[times.len - 1] != clip.duration) return error.InvalidDinosaurClip;
        for (clip.channels) |track| {
            if (track.values.len != times.len or !std.mem.eql(f32, times, track.times)) return error.InvalidDinosaurClip;
        }
        return clip;
    }
    return error.MissingDinosaurClip;
}

fn trackIndex(clip: *const data.Clip, bone: u16, path: @FieldType(data.Channel, "path")) !f64 {
    for (clip.channels, 0..) |ch, i| if (ch.bone == bone and ch.path == path) return @floatFromInt(i);
    return error.MissingDinosaurTrack;
}

pub const Rig = struct {
    profile: *const Profile,
    bones: []const data.Bone,
    local: []const Joint,
    legs: []const Leg,
    hip: f64,
    head_height: f64,
    neck: Vec,
    muzzle: Vec, // in head coordinates
    tail_tip: Vec, // in the last tail bone's coordinates
    walk_stride: f64,
    walk: *const data.Clip,
    run: *const data.Clip,
    tracks: shared.Rig,
    fallen: @import("dino_fall.zig").Rest,
    /// Null for the pterosaur, which rests on its folded wings.
    lie: ?Lie,
    /// A flyer's gliding pose (the GLB's "fly" clip), on the same mesh that
    /// walks (Matt, 2026-12-20: one Quetzalcoatlus model for both).
    glide: ?Glide = null,

    pub const Glide = struct {
        rotations: []const Quat, // local, per bone
        middle: []const Quat, // halfway open: the fingers' way round
        shoulders: [2]u16, // right, left: the wingbeat turns these
        fingers: [2]u16,
        tips: [2]u16,
        arms: [4]u16, // forearms and hands
        legs: [6]u16, // hind thighs, shins and feet

        fn isFinger(g: Glide, i: usize) bool {
            return std.mem.indexOfScalar(u16, &(g.fingers ++ g.tips), @intCast(i)) != null;
        }
        fn isArm(g: Glide, i: usize) bool {
            return std.mem.indexOfScalar(u16, &(g.shoulders ++ g.arms), @intCast(i)) != null;
        }
        fn isLeg(g: Glide, i: usize) bool {
            return std.mem.indexOfScalar(u16, &g.legs, @intCast(i)) != null;
        }
    };

    /// As in DinoModel.build, bind by name and pair tracks by path. All
    /// references are to arena storage, never to the caller's Model variable.
    pub fn init(arena: std.mem.Allocator, model: *const data.Model, name: []const u8) !Rig {
        const model_id = models.get(name) orelse return error.UnknownDinosaurRig;
        const profile = &profiles[rig_index[model_id].?];
        const bones = model.bones;
        if (bones.len == 0 or bones.len > data.max_bones) return error.InvalidDinosaurRig;
        var tracks: shared.Rig = .{};
        for (&tracks.bones, [_][]const u8{ "body", "neck1", "neck2", "head", "jaw", "tail1", "tail2", "tail3", "tail4" }) |*id, tag|
            id.* = try boneId(bones, tag);
        if (tracks.bones[0] != 0) return error.InvalidDinosaurRig;

        const local = try arena.alloc(Joint, bones.len);
        var global: [data.max_bones]Joint = undefined;
        const rest = try arena.alloc([8]f64, bones.len);
        const kids = try arena.alloc([1]f64, bones.len);
        const arms = try arena.alloc([2]f64, bones.len);
        var child_count: usize = 0;
        var arm_count: usize = 0;
        var biped = true;
        for (bones, 0..) |bone, i| {
            if (bone.parent) |parent| {
                if (parent >= i) return error.InvalidDinosaurRig;
            } else if (i != 0) return error.InvalidDinosaurRig;
            if (bone.scale[0] != 1 or bone.scale[1] != 1 or bone.scale[2] != 1) return error.InvalidDinosaurRig;
            local[i] = .{ .position = bone.translation, .rotation = bone.rotation };
            global[i] = if (bone.parent) |parent| global[parent].child(local[i]) else local[i];
            // An inverse bind for a different skeleton would distort even a
            // completely still dinosaur. Reject it before uploading the mesh.
            for (global[i].skin(bone.inverse_bind), data.identity) |x, y| {
                if (!(@abs(x - y) < 0.001)) return error.InvalidDinosaurBind;
            }
            for (0..4) |k| {
                rest[i][k] = local[i].rotation[k];
                rest[i][k + 4] = global[i].rotation[k];
            }
            if (bone.parent == 0) {
                kids[child_count] = .{@floatFromInt(i)};
                child_count += 1;
            }
            if (std.mem.startsWith(u8, bone.name, "thigh_front")) biped = false;
            if (std.mem.startsWith(u8, bone.name, "arm_") or std.mem.startsWith(u8, bone.name, "forearm_")) {
                arms[arm_count] = .{ @floatFromInt(i), if (std.mem.endsWith(u8, bone.name, "_L")) 1 else -1 };
                arm_count += 1;
            }
        }
        tracks.body_rest = .{ .x = local[0].position[0], .y = local[0].position[1], .z = local[0].position[2] };
        tracks.kids = kids[0..child_count];
        tracks.arms = arms[0..arm_count];
        tracks.rest = rest;
        const hip = global[try boneId(bones, if (biped) "thigh_L" else "thigh_hind_L")].position[1];
        if (!(hip > 0.01)) return error.InvalidDinosaurRig;

        const legs = try arena.alloc(Leg, if (biped) 2 else 4);
        const walk = try clipByName(model, "walk", legs.len);
        const run = try clipByName(model, "run", legs.len);
        const rotations = try arena.alloc([5]f64, legs.len * 3);
        const slides = try arena.alloc([6]f64, legs.len * 2);
        inline for (.{ "R", "L", "hind_R", "hind_L", "front_R", "front_L" }, 0..) |tag, index| {
            if (biped == (index < 2)) {
                const k = if (index < 2) index else index - 2;
                const thigh = try boneId(bones, "thigh_" ++ tag);
                const shin = try boneId(bones, "shin_" ++ tag);
                const foot = try boneId(bones, "foot_" ++ tag);
                if (bones[thigh].parent != 0 or bones[shin].parent != thigh or bones[foot].parent != shin) return error.InvalidDinosaurRig;
                const left = k % 2 == 1;
                legs[k] = .{
                    .thigh = thigh,
                    .shin = shin,
                    .foot = foot,
                    .rest = global[foot].position,
                    .sole = global[foot].position[1],
                    // Each front foot lands a quarter cycle after the hind foot
                    // on its own side, as in elephants and sauropod trackways.
                    .offset = (if (left) 0.0 else 0.5) + (if (k < 2) 0.0 else 0.75),
                };
                if (!std.mem.startsWith(u8, tag, "front"))
                    legs[k].hock = .find(bones, global[0..bones.len], "hock_" ++ tag, thigh, shin, foot);
                local[thigh].position[0] += hip * profile.gait[1] * (if (left) 1.0 else -1.0);
                for ([_]u16{ thigh, shin, foot }, [_]f64{ -0.7, 1.5, -0.8 }, 0..) |id, tuck, j| {
                    rotations[3 * k + j] = .{
                        @floatFromInt(id),
                        try trackIndex(walk, id, .rotation),
                        try trackIndex(run, id, .rotation),
                        if (k < 2) tuck else -tuck,
                        if (j == 0) 1 else 0,
                    };
                    if (j != 0) {
                        const v = local[id].position;
                        slides[2 * k + j - 1] = .{
                            @floatFromInt(id),
                            try trackIndex(walk, id, .translation),
                            try trackIndex(run, id, .translation),
                            v[0],
                            v[1],
                            v[2],
                        };
                    }
                }
            }
        }

        if (legs[0].hock) |*right| if (legs[1].hock) |*left| right.pair(left);
        for (legs) |*leg| {
            // The pterosaur's fingers lie along the ground as they are.
            if (profile.feet == .rear_toes) break;
            leg.toes = hocks.toesOf(leg.foot, leg.rest, model.vertices);
            leg.droop = if (leg.hock != null) 1 else 0.75;
        }

        // The sauropod's soles rest at slightly different heights.
        // Measure each pad below its own ankle.
        if (std.mem.eql(u8, name, "sauropod")) {
            for (legs) |*leg| {
                var bottom: f32 = leg.sole;
                for (model.vertices) |v| {
                    if (v.position[1] >= bottom) continue;
                    for (v.joints, v.weights) |id, weight| if (id == leg.foot and weight > 0.5) {
                        bottom = v.position[1];
                    };
                }
                if (bottom > 0 and bottom < hip * 0.06) {
                    leg.clearance = bottom;
                    leg.sole -= bottom;
                }
            }
        }
        tracks.legs = rotations;
        tracks.slides = slides;
        tracks.lengths = .{ walk.duration, run.duration };
        const root = global[0].position;
        var forward = geo.sub(global[@intCast(tracks.bones[1])].position, root);
        forward[1] = 0;
        forward = geo.unit(forward);
        var neck: Vec = undefined;
        for (&neck, tracks.bones[1..4]) |*x, id| x.* = geo.dot(geo.sub(global[@intCast(id)].position, root), forward);
        // Every park dinosaur faces +Z. The tail can extend over a meter
        // beyond its last joint, so sample the end of the mesh itself.
        const end: usize = @intCast(tracks.bones[8]);
        var tip = global[end].position;
        // A snout can turn far to one side in the source mesh. Look
        // forward and down from the skull for the lower edge of the jaw.
        const head: usize = @intCast(tracks.bones[3]);
        var nose = global[head].position;
        const axis = geo.unit(.{ nose[0], 0, nose[2] });
        const forward_down: Vec = .{ axis[0], -1, axis[2] };
        for (model.vertices) |v| {
            if (v.position[2] < tip[2]) tip = v.position;
            if (geo.dot(v.position, forward_down) <= geo.dot(nose, forward_down)) continue;
            var influence: f32 = 0;
            for (v.joints, v.weights) |id, weight| if (id == head or id == tracks.bones[4]) {
                influence += weight;
            };
            if (influence >= 0.5) nose = v.position;
        }
        var rig = Rig{
            .fallen = undefined,
            .lie = if (profile.feet == .rear_toes) null else .init(tracks.bones, tracks.arms, global[0..bones.len], hip, model.vertices),
            .profile = profile,
            .head_height = global[head].position[1],
            .muzzle = bounds.point(bones[head].inverse_bind, nose),
            .tail_tip = bounds.point(bones[end].inverse_bind, tip),
            .bones = bones,
            .local = local,
            .legs = legs,
            .hip = hip,
            .neck = neck,
            .walk_stride = hip * profile.walk.stride(),
            .walk = walk,
            .run = run,
            .tracks = tracks,
        };
        rig.fallen = try .init(arena, &rig, model.vertices);
        for (model.clips) |*clip| if (std.mem.eql(u8, clip.name, "fly")) {
            const turns = try arena.alloc(Quat, bones.len);
            const middle = try arena.alloc(Quat, bones.len);
            @memset(turns, math.identity);
            @memset(middle, math.identity);
            for (clip.channels) |track| {
                if (track.path != .rotation or track.bone >= bones.len or track.values.len != 2) return error.InvalidDinosaurClip;
                middle[track.bone] = track.values[0];
                turns[track.bone] = track.values[1];
            }
            rig.glide = .{
                .rotations = turns,
                .middle = middle,
                .shoulders = .{ try boneId(bones, "thigh_front_R"), try boneId(bones, "thigh_front_L") },
                .fingers = .{ try boneId(bones, "wing1_R"), try boneId(bones, "wing1_L") },
                .tips = .{ try boneId(bones, "wing2_R"), try boneId(bones, "wing2_L") },
                .arms = .{ try boneId(bones, "shin_front_R"), try boneId(bones, "shin_front_L"), try boneId(bones, "foot_front_R"), try boneId(bones, "foot_front_L") },
                .legs = .{ try boneId(bones, "thigh_hind_R"), try boneId(bones, "thigh_hind_L"), try boneId(bones, "shin_hind_R"), try boneId(bones, "shin_hind_L"), try boneId(bones, "foot_hind_R"), try boneId(bones, "foot_hind_L") },
            };
        };
        return rig;
    }

    /// Slide the feet of a lying animal until its knees and elbows clear
    /// the ground, along the slope it lies on.
    fn foldLegs(self: *const Rig, state: *const State, in: Input, joints: []const Joint, goals: *[4]Vec, tuck: f32) void {
        const size: f32 = @floatCast(in.size);
        const yaw: f32 = @floatCast(in.heading);
        const ground = struct {
            fn at(input: Input, turn: f32, scale: f32, v: Vec) f32 {
                const p = geo.local(input.position, turn, geo.mul(v, scale));
                return input.floor(p[0], p[2]) / scale;
            }
        }.at;
        const near: f32 = @floatCast(state.planted);
        for (self.legs, goals[0..self.legs.len], 0..) |leg, *goal, k| {
            const from = joints[leg.thigh].position;
            const lengths = [2]f32{
                math.length(geo.sub(joints[leg.shin].position, from)),
                math.length(geo.sub(joints[leg.foot].position, joints[leg.shin].position)),
            };
            const way: f32 = if (k >= 2) -1 else 1;
            const here = ground(in, yaw, size, goal.*);
            const step = lengths[0];
            const grade = near * (ground(in, yaw, size, geo.add(goal.*, .{ 0, 0, way * step })) - here) / step;
            const clear = goal[1] - leg.sole + 0.18 * self.hip32();
            const shift = way * tuck * Lie.slide(from, goal.*, lengths, way, grade, clear);
            goal[2] += shift;
            goal[1] += near * (ground(in, yaw, size, goal.*) - here);
        }
    }
    fn hip32(self: *const Rig) f32 {
        return @floatCast(self.hip);
    }

    /// The gliding pose, blended from the folded rest pose by `open` (0 on
    /// the ground, 1 in the air). `stroke` lifts the wing tips as the old
    /// separate flight mesh did: meters at the tip of a 5 m half span.
    pub fn fly(self: *const Rig, stroke: f32, open: f32, out: []data.Mat4) void {
        const glide = self.glide.?;
        var scratch: [data.max_bones]Joint = undefined;
        const joints = scratch[0..self.bones.len];
        const angle = std.math.asin(std.math.clamp(stroke / 4.3, -1, 1)) * open;
        // The arms lift first and the fingers swing out after them, so the
        // long wing tips never sweep through the ground.
        const lift = smooth(0, 0.6, open);
        const swing = smooth(0.35, 1, open);
        // The hind legs trail back early, as the body leaves the ground,
        // so they never hang below the half-risen hips.
        const trail = smooth(0, 0.5, open);
        for (self.bones, self.local, glide.rotations, glide.middle, 0..) |bone, rest, turn, half, i| {
            var local = rest;
            const share: f64 = if (glide.isFinger(i)) swing else if (glide.isArm(i)) lift else if (glide.isLeg(i)) trail else open;
            // Through the halfway key, so a finger turning half a circle
            // goes the way the rig builder chose.
            const way = if (share < 0.5) math.slerp(math.identity, half, 2 * share) else math.slerp(half, turn, 2 * share - 1);
            local.rotation = math.mul(rest.rotation, way);
            for (glide.shoulders, glide.fingers, [_]f32{ -1, 1 }) |shoulder, finger, side| {
                // Beat about the body's long axis, the finger trailing a little.
                const beat: f32 = if (i == shoulder) side * angle else if (i == finger) side * angle * 0.3 else 0;
                if (beat != 0) local.rotation = math.mul(.{ 0, 0, @sin(beat * 0.5), @cos(beat * 0.5) }, local.rotation);
            }
            joints[i] = if (bone.parent) |parent| joints[parent].child(local) else local;
        }
        for (self.bones, joints, out[0..self.bones.len]) |bone, j, *m| m.* = j.skin(bone.inverse_bind);
    }

    /// The model-space point a flyer turns about: at hip height, `lead`
    /// meters ahead of the hips, between the wings of the gliding pose.
    pub fn flightPivot(self: *const Rig, lead: f32) Vec {
        const hip = self.local[0].position;
        return .{ hip[0], hip[1], hip[2] + lead };
    }

    /// The world matrix of a flyer drawn by `fly`, where `transform` places
    /// and turns the pivot (as the old flight mesh's center was placed).
    pub fn flightWorld(self: *const Rig, transform: data.Mat4, lead: f32) data.Mat4 {
        const p = self.flightPivot(lead);
        var m = transform;
        for (0..3) |r| m[12 + r] -= m[r] * p[0] + m[4 + r] * p[1] + m[8 + r] * p[2];
        return m;
    }

    /// The pterosaur's second tail joint sits among its toes. In the
    /// temporary upload copy, let each hind toe follow its own foot.
    /// Keep all original weights at and above the ankle.
    /// The other models' thighs also pull on the back and rump, which a
    /// deep crouch folds in behind the hips.
    pub fn fitSkin(self: *const Rig, upload: std.mem.Allocator, model: *data.Model) !void {
        if (self.lie != null) return self.freeRump(upload, model);
        if (self.profile.feet != .rear_toes or self.legs.len != 4) return;
        const vertices = try upload.dupe(data.Vertex, model.vertices);
        for (vertices) |*v| {
            const leg = self.legs[@intFromBool(v.position[0] > 0)];
            if (v.position[1] >= leg.sole or v.position[2] > leg.sole) continue;
            const toe = for (v.joints, v.weights, 0..) |id, w, i| {
                if (id == leg.foot and w > 0) break i;
            } else continue;
            // During a doze the last tail joint drops between the feet.
            // Keep the heel with the toes, tapering only at the ankle.
            const blend: f32 = @floatCast(1 - smooth(0.84 * leg.sole, leg.sole, v.position[1]));
            for (&v.weights, 0..) |*weight, i| {
                if (i == toe) continue;
                const shift = weight.* * blend;
                weight.* -= shift;
                v.weights[toe] += shift;
            }
        }
        model.vertices = vertices;
    }

    /// Give the body back the skin that lies well away from the thigh.
    fn freeRump(self: *const Rig, upload: std.mem.Allocator, model: *data.Model) !void {
        const vertices = try upload.dupe(data.Vertex, model.vertices);
        for (vertices) |*v| v.* = self.freed(v.*);
        model.vertices = vertices;
    }
    pub fn freed(self: *const Rig, given: data.Vertex) data.Vertex {
        var v = given;
        if (self.lie == null) return v;
        for (self.legs[0..2]) |leg| {
            const thigh = for (v.joints, v.weights, 0..) |id, w, i| {
                if (id == leg.thigh and w > 0) break i;
            } else continue;
            const body = for (v.joints, v.weights, 0..) |id, w, i| {
                if (id == 0 or w == 0) break i;
            } else continue;
            const top = self.jointAt(leg.thigh);
            const bone = geo.sub(self.jointAt(leg.shin), top);
            const from = geo.sub(v.position, top);
            const along = std.math.clamp(geo.dot(from, bone) / geo.dot(bone, bone), 0, 1);
            const away = math.length(geo.sub(from, geo.mul(bone, along)));
            const shift = v.weights[thigh] * @as(f32, @floatCast(smooth(0.24, 0.42, away / self.hip)));
            v.joints[body] = 0;
            v.weights[body] += shift;
            v.weights[thigh] -= shift;
        }
        return v;
    }
    /// A joint's place at rest, from its rigid inverse bind.
    fn jointAt(self: *const Rig, bone: usize) Vec {
        const bind = self.bones[bone].inverse_bind;
        var at: Vec = undefined;
        for (&at, 0..) |*x, i| x.* = -geo.dot(bind[i * 4 ..][0..3].*, bind[12..15].*);
        return at;
    }

    pub fn sample(self: *const Rig, state: *State, in: Input, out: []data.Mat4) void {
        std.debug.assert(out.len >= self.bones.len and in.size > 0 and in.scale > 0 and in.dt >= 0);
        const style = self.profile.hunt;
        const action = in.activity(state, style[0]);
        const sleep = action == .sleep;
        const fishing = if (in.dino) |d| d.state == @backingInt(Behavior.fish) else false;
        const carried = if (in.dino) |d| d.has(park.spatial.CARRIED) else false;
        const floor = in.near and action != .dead and !carried and in.ride == null;
        const dt = if (action == .dead) 0 else in.dt;
        const speed = if (sleep or action == .dead) 0 else in.travel();
        const walk = if (in.dino) |d| d.walk else in.walk;
        const factor = if (action == .dead) state.clock.pace else speed * in.scale / (walk * in.size);

        // A row first seen in a paused park can already be in mid-stride,
        // drinking or asleep. Settle the pose once before the first draw.
        const settle: f64 = if (state.heading == null and in.dino != null and action != .dead) 1 else 0;
        if (state.heading) |yaw| {
            if (dt > 0) state.turn_rate += (park.map.wrapPi(in.heading - yaw) / dt - state.turn_rate) * @min(1, dt * 6);
        } else if (in.dino) |d| {
            // Keep randomness drawing-only and preserve the seeded time.
            state.rng = park.rng.at(42, @intFromFloat(d.number), 0, 0x706f7365);
            state.clock.time = state.rng.float() * 10 - settle;
            state.clock.phase = state.rng.float() * tau;
            state.glance_s = state.rng.float() * 3;
            if (sleep) state.clock.lie = 1;
            // Only play a fall when we saw the live animal. Decay age
            // slows in a crowded reserve and cannot time the animation.
            if (action == .dead) state.fall = 1;
        }
        state.heading = in.heading;
        var scratch: [data.max_bones]Joint = undefined;
        const joints = scratch[0..self.bones.len];
        if (action == .dead) {
            state.fall = @min(1, state.fall + in.dt * 1.2);
            state.contacts = @splat(.{});
            state.planted = 0;
            if (state.fall == 1) {
                @memcpy(joints, self.fallen.local);
                self.fallen.collapse(self, in, joints, 1);
                return self.finish(state, in, joints, out);
            }
        }
        state.glance_s -= dt;
        if (in.dino != null and state.glance_s <= 0) {
            state.glance_s = state.rng.range(1.5, 5);
            state.glance = if (state.rng.float() < 0.75)
                .{ @floatCast(state.rng.range(-0.7, 0.7)), @floatCast(state.rng.range(-0.12, 0.2)) }
            else
                @splat(0);
        }
        const hunt: Action = if (style[0] > 0 and @backingInt(action) <= @backingInt(Action.feed)) action else .idle;
        if (hunt != state.hunt) state.hunt_s = 0;
        state.hunt = hunt;
        state.hunt_s += dt;
        // The jaws close when the simulation lands the bite.
        const snap = self.snapPhase(in, action);
        if (snap) |at| state.hunt_s = at * style[0];
        // The clock's pose is too slow for a stab. It only aims the head.
        const stab = if (self.profile.stabs) snap else null;
        const posed: Action = if (stab != null) .rush else hunt;

        // Fractions of the nose swing due to neck2 and head. The mapped
        // body provides DinoModel.BODY's nose and pivot at the current size.
        var weights: [2]f32 = .{ 0.75, 0.5 };
        if (in.dino) |d| {
            if (self.neck[0] > 0 and d.neck_at > 0 and d.head_front > d.neck_at) {
                const nose = self.neck[0] * d.head_front / d.neck_at;
                for (&weights, self.neck[1..]) |*w, at| w.* = @floatCast(std.math.clamp((nose - at) / (nose - self.neck[0]), 0, 1));
            }
        }
        const flinch = in.react(&state.clock, dt + settle);
        const look = in.gaze(self.head_height);
        const browse = action == .eat and in.plan != null and in.plan.?.wild.food == .tree;
        const locked = if (in.dino) |d| d.state == @backingInt(Behavior.spar) and d.route_n == 0 else false;
        var p = pose.animate(&state.clock, .{
            .dt = dt + settle,
            .speed_factor = factor,
            .grazing = if (fishing or locked or (action == .eat and !browse) or action == .drink or action == .feed) 1 else 0,
            .look_yaw = look[0],
            .sleeping = if (sleep) 1 else 0,
            .attention = if (in.afloat and grapple.covers(action)) 4 else switch (action) {
                .watch, .stalk => 1,
                .investigate => 2,
                .eat => if (browse) 3 else 0,
                .swim => 4,
                .sniff => 5,
                else => 0,
            },
            .look_pitch = look[1],
            .floor_valid = if (floor) 1 else 0,
            .turn_rate = state.turn_rate,
            .limp = if (in.dino) |d| d.lame * (1 - state.prowl) else 0, // a stalk is low and soft already
            .size = in.size,
            .walk_cadence = walk / (in.scale * self.walk_stride),
            .flinch_k = flinch[0],
            .flinch_side = flinch[1],
            .glance_x = state.glance[0],
            .glance_y = state.glance[1],
            .hunt = @floatFromInt(@backingInt(posed)),
            .hunt_s = state.hunt_s,
            .biped = if (self.legs.len == 2) 1 else 0,
            .hip = self.hip,
            .gait_x = self.profile.gait[0],
            .run_stride = self.profile.run.stride() / self.profile.walk.stride(),
            .gait_z = self.profile.gait[2],
            .graze_pitch = self.profile.graze,
            .style_x = style[0],
            .style_y = style[1],
            .style_z = style[2],
            .style_w = style[3],
            .grip = self.profile.grip,
            .neck_w_y = weights[0],
            .neck_w_z = weights[1],
            .drop = if (self.lie) |lie| lie.drop else 0.45 * self.hip,
            .lie_pitch = if (self.lie == null) 0.8 * self.profile.graze else 0,
            // The pterosaur's wrists stay where they are.
            .kneel = if (self.lie == null) 0 else if (self.legs.len == 2) 0.09 else 0.17,
            .creep = if (action == .stalk) in.creep() else 0,
            .wary = if (action == .watch) in.wary() else 0,
            .bite_low = if (snap != null) self.lowered(in) else 1,
        });
        var swim: motion.Swim = .{};
        if (action == .swim or (in.afloat and grapple.covers(action))) {
            const depth = if (in.map) |m| (m.waterY(in.position[0], in.position[2]) - in.position[1]) / (in.size * self.hip) else 1;
            // The distance clock continues through the shallows. Its
            // filtered pace smooths the last short step at each waypoint.
            const pace = state.clock.pace * walk * in.size / in.scale;
            const number = if (in.dino) |d| d.number else 0;
            swim = .init(depth, pace, in.swim_seconds orelse p.time, number, self.legs.len == 2, self.profile.aquatic);
        }
        if (action != .dead and swim.weight < 1) motion.articulate(self, &state.clock, &p, factor, weights);
        // Down into it over about a second, and out of it at a bound.
        const stalks = action == .stalk and (in.dino == null or in.dino.?.has(park.spatial.STALKING));
        const pace: f64 = if (stalks) 2.2 else 6;
        state.prowl += ((if (stalks) @as(f64, 1) else 0) - state.prowl) * @min(1, (dt + settle) * pace);
        const prowl = state.prowl * (1 - swim.weight);
        if (action != .dead) motion.prowl(self, &state.clock, &p, prowl, weights);
        if (swim.weight > 0) swim.apply(self, &state.clock, &p, weights);
        if (in.dino) |d| {
            // Shift the animal's weight over its folded legs. Roll the
            // shoulder first, then rub the cheek against the ground.
            if (d.state == @backingInt(Behavior.wallow) and !carried) {
                const phase = 2.4 * p.time;
                const amount = p.crouch * (if (in.plan) |plan| @min(1, @max(0, plan.timer * 1.5)) else 1);
                const roll = amount * (0.26 * @sin(phase) + 0.053 * @sin(phase * 2));
                p.body[2] += roll;
                p.sway += self.hip * 0.24 * roll;
                p.body_y += self.hip * 0.22 * @abs(roll);
                p.neck1[2] += amount * 0.095 * @sin(phase - 0.3);
                p.head[2] += amount * 0.14 * @sin(phase - 0.6);
                p.head[0] -= amount * 0.065 * @cos(phase * 2);
            }
        }
        if (self.lie) |lie| if (!carried and p.crouch > 0) {
            // The tail follows the hips down. The head goes last.
            const settled = smooth(0.6, 1, state.clock.lie);
            for ([_]*[3]f64{ &p.neck1, &p.neck2, &p.head }, lie.neck) |bone, pitch| bone[0] += pitch * settled;
            for (&p.tail, lie.tail) |*bone, pitch| bone[0] += pitch * p.crouch;
        };
        if (self.profile.feet == .rear_toes and !carried and p.crouch > 0) {
            // The long forward bill needs a counter-rotation as the neck
            // folds. Let the chest settle before bringing the beak down.
            const rest = smooth(0.10, 1, p.crouch);
            p.neck1[0] += 0.46 * rest;
            p.neck2[0] += 0.13 * rest;
            p.head[0] -= 0.95 * rest;
        }
        p.jaw_open -= self.profile.ajar;
        const reach = self.strikePose(state, in, action, &p, dt);
        const stretch = if (stab != null) self.stretched(in) else 0;
        const thrust: f64 = if (stab) |at| pose.stab(&p, at, stretch) else 0;
        const held: f64 = if (stab != null) @max(0, thrust) else if (snap) |at| pose.hold(at) else if (in.dino != null) pose.tear(hunt == .kill, hunt == .feed, state.hunt_s / @max(style[0], 1e-6)) else 0;
        // It tips over its feet to bite low.
        if (held > 0 and in.bite != null and stab == null) p.body[0] += 0.3 * self.lowered(in) * held;
        grapple.apply(state, in, action, &p, self.hip, dt + settle);
        bend(state, in, &p, dt + settle);

        @memcpy(joints, self.local);
        const walk_frame = math.Frame.at(self.walk, p.cycle);
        const run_frame = math.Frame.at(self.run, p.cycle);
        self.tracks.apply(math, joints, walk_frame, run_frame, &p, state.fence[0], state.fence[1..5].*);
        joints[0].position[2] += @floatCast(reach.surge * self.hip);
        if (swim.weight > 0) {
            // Fold the forearms toward the ribs, with a short alternating
            // steering stroke rather than letting them follow the walk.
            for (self.tracks.arms) |arm| {
                const id: usize = @intFromFloat(arm[0]);
                const beat = arm[1] * @sin(swim.phase + 0.5) * (0.045 + 0.12 * swim.drive);
                const pitch = if (self.bones[id].parent == 0) 0.56 + beat else -0.21 - 0.5 * beat;
                joints[id].rotation = math.slerp(joints[id].rotation, math.pitch(pitch), swim.weight);
            }
        }
        if (prowl > 0.001 and self.legs.len == 2) for (self.tracks.arms) |arm| {
            const id: usize = @intFromFloat(arm[0]);
            const pitch = motion.fold(self) * prowl * p.awake * @as(f64, if (self.bones[id].parent == 0) 1 else -1.6);
            joints[id].rotation = math.mul(joints[id].rotation, math.pitch(pitch));
        };
        if (self.lie) |lie| if (self.legs.len == 2 and p.crouch > 0 and !carried) {
            // Fold the arms back along the ribs, clear of the ground.
            for (self.tracks.arms) |arm| {
                const id: usize = @intFromFloat(arm[0]);
                const pitch: f64 = lie.arm[if (self.bones[id].parent == 0) 0 else 1];
                joints[id].rotation = math.slerp(joints[id].rotation, math.pitch(pitch), p.crouch);
            }
        };
        if (action == .dead) {
            self.fallen.collapse(self, in, joints, state.fall);
            for (self.legs, 0..) |leg, k| {
                var goal = joints[leg.foot].position;
                const weight: f32 = @floatCast(1 - smooth(0.38, 0.82, state.fall));
                goal[1] += @max(0, leg.sole - goal[1]) * weight;
                self.stepLeg(state, &p, joints, k, goal, 1, 1 - smooth(0, 0.4, state.fall));
            }
            return self.finish(state, in, joints, out);
        }
        var extension: [4]f32 = undefined;
        for (self.legs, 0..) |leg, k| extension[k] = leg.extension(joints, &p);
        for (self.bones, joints) |bone, *j| if (bone.parent) |parent| {
            j.* = joints[parent].child(j.*);
        };
        // The whole body goes back and then in behind a stab.
        if (stab != null) self.leanOn(joints, .{ 0, 0, @floatCast(self.hip * thrust * @as(f64, if (thrust < 0) 0.22 else 0.34 * stretch)) });
        if (held > 0) self.seize(in, joints, held);

        // The same bend plane applies to planted, swinging and distant
        // limbs. During a tuck the torso lowers by 45% of hip height, so
        // settle each pad on its sole instead of burying the folded leg.
        var goals: [4]Vec = undefined;
        const tuck: f32 = if (carried) 0 else @floatCast(smooth(0, 0.25, p.crouch));
        for (self.legs, 0..) |leg, k| {
            goals[k] = joints[leg.foot].position;
            goals[k][1] += (leg.sole - goals[k][1]) * tuck;
            // Creeping lowers the body onto bent legs, not the feet.
            goals[k][1] += @floatCast(pose.creep_drop * self.hip * state.clock.creep);
        }

        // Fade through the near-range boundary, retaining the terrain
        // query during release. No scene or map pointer survives a frame.
        const contact: f64 = if (floor) 1 - swim.weight else 0;
        const fade = (dt + settle) / 0.4;
        state.planted += std.math.clamp(contact - state.planted, -fade, fade);
        if (state.planted > 0) {
            self.plant(state, in, &p, joints, &goals, dt + settle);
        } else {
            state.contacts = @splat(.{});
            state.slope = @splat(0);
            state.bank = 0;
        }
        if (tuck > 0 and self.lie != null) self.foldLegs(state, in, joints, &goals, tuck);
        if (reach.ahead != 0 or reach.up != 0) {
            // The striking leg is the one on the target's side, a front
            // leg on four feet.
            const k: usize = @as(usize, if (self.legs.len == 4) 2 else 0) + @intFromBool(state.strike_side > 0);
            goals[k][1] += @floatCast(reach.up * self.hip);
            goals[k][2] += @floatCast(reach.ahead * self.hip);
        }
        if (prowl > 0.001) for (self.legs, 0..) |leg, k| {
            const phase = @mod(state.clock.phase / tau + leg.offset, 1);
            const by = motion.tread(self, phase, self.standing(p.running));
            const amount = prowl * p.striding * p.awake * self.hip;
            goals[k][2] += @floatCast(by[0] * amount);
            goals[k][1] += @floatCast(by[1] * amount);
        };
        if (grapple.crouch(state)) |low| for (self.legs, goals[0..self.legs.len]) |leg, *goal| {
            // The feet stay on the hide, apart, under the lowered body.
            goal[1] += @floatCast(low * self.hip);
            goal[0] += std.math.copysign(@as(f32, @floatCast(0.4 * low * self.hip)), leg.rest[0]);
        };
        for (0..self.legs.len) |k| {
            if (swim.weight > 0) self.paddle(swim, joints, k, &goals[k]);
            self.stepLeg(state, &p, joints, k, goals[k], extension[k], p.awake * (1 - swim.weight));
        }
        self.finish(state, in, joints, out);
    }

    /// How far through a strike of this length the frame is, 0 to 1.
    fn strikeAt(in: Input, period: f64) f64 {
        const tick = @import("../../integration/clock.zig").TICK;
        const behind = (1 - std.math.clamp(in.alpha, 0, 1)) * tick;
        return std.math.clamp(1 - (in.plan.?.wild.manual.remaining + behind) / period, 0, 1);
    }

    /// The phase of a bite the simulation is making, null for any other move.
    fn snapPhase(self: *const Rig, in: Input, action: Action) ?f64 {
        const plan = in.plan orelse return null;
        if (action != .bite or self.profile.hunt[0] <= 0 or plan.wild.manual.action != .strike) return null;
        return strikeAt(in, strike.periodOf(true, plan.wild.kind));
    }

    /// The place its jaws close on, in the model's own space.
    fn aimAt(in: Input) ?Vec {
        const at = in.bite orelse return null;
        const d = geo.sub(at, in.position);
        const s: f32 = @floatCast(@sin(in.heading));
        const c: f32 = @floatCast(@cos(in.heading));
        const k: f32 = @floatCast(1 / in.size);
        return .{ (d[0] * c - d[2] * s) * k, d[1] * k, (d[0] * s + d[2] * c) * k };
    }

    /// The same place, kept clear of the chest where the neck cannot fold.
    fn goalOf(self: *const Rig, in: Input) ?Vec {
        var at = aimAt(in) orelse return null;
        const root = self.neck[0];
        const least = 0.5 * (self.profile.bill[2] + self.neck[2] - root);
        const ahead = at[2] - root;
        const away = @sqrt(at[0] * at[0] + ahead * ahead);
        if (away < least) {
            const k = if (away > 1e-4 and ahead > 0) least / away else 0;
            at[0] *= k;
            at[2] = root + (if (k > 0) ahead * k else least);
        }
        return at;
    }

    /// How far a stab reaches: 0 at its own feet, 1 as far out as its bill
    /// hangs at rest.
    fn stretched(self: *const Rig, in: Input) f64 {
        const at = aimAt(in) orelse return 1;
        const out = std.math.hypot(at[0], at[2] - self.neck[0]);
        return smooth(0.4, 0.95, out / (self.neck[2] - self.neck[0] + self.profile.bill[2]));
    }

    /// 1 for a bite at the ground, 0 for one level with the head.
    fn lowered(self: *const Rig, in: Input) f64 {
        const at = aimAt(in) orelse return 1;
        return std.math.clamp(1 - at[1] / self.head_height, 0, 1);
    }

    /// Bring the jaws to the bite: the neck and the head turn, joint by
    /// joint, and the body lunges over its planted feet for the rest.
    fn seize(self: *const Rig, in: Input, joints: []Joint, weight: f64) void {
        // A stab at nothing goes ahead and down.
        const goal = self.goalOf(in) orelse if (self.profile.stabs) Vec{ 0, @floatCast(0.6 * self.hip), @floatCast(self.neck[0] + 2.3 * self.hip) } else return;
        const jaw: usize = @intCast(self.tracks.bones[4]);
        const from = joints[jaw].point(self.profile.bill);
        const target = geo.add(from, geo.mul(geo.sub(goal, from), @floatCast(weight)));
        self.crane(joints, target);
        const hip: f32 = @floatCast(self.hip);
        var lunge = geo.sub(target, joints[jaw].point(self.profile.bill));
        lunge[1] = std.math.clamp(lunge[1], -0.15 * hip, 0.1 * hip);
        const far = math.length(lunge);
        if (far > 0.5 * hip) lunge = geo.mul(lunge, 0.5 * hip / far);
        self.leanOn(joints, lunge);
        self.crane(joints, target);
    }

    /// Moves the body over its planted feet.
    fn leanOn(self: *const Rig, joints: []Joint, by: Vec) void {
        for (joints, 0..) |*j, i| {
            for (self.legs) |leg| {
                if (i == leg.foot) break;
            } else j.position = geo.add(j.position, by);
        }
    }

    fn crane(self: *const Rig, joints: []Joint, target: Vec) void {
        const jaw: usize = @intCast(self.tracks.bones[4]);
        for (0..4) |_| for ([_]usize{ 1, 2, 3 }) |tag| {
            const bone: usize = @intCast(self.tracks.bones[tag]);
            const pivot = joints[bone].position;
            const turn = math.fromTo(geo.sub(joints[jaw].point(self.profile.bill), pivot), geo.sub(target, pivot));
            const angle = 2 * std.math.acos(std.math.clamp(@abs(turn[3]), 0, 1));
            const most: f32 = 0.15;
            const q = if (angle > most) math.slerp(math.identity, turn, most / angle) else turn;
            for (joints, 0..) |*j, i| if (self.under(i, bone)) j.turn(pivot, q);
        };
    }

    fn under(self: *const Rig, bone: usize, root: usize) bool {
        var at: usize = bone;
        while (at != root) at = self.bones[at].parent orelse return false;
        return true;
    }

    /// Place a foot, hang its toes while it is lifted and bend the hock.
    /// `live` fades both out, for an animal that rests, swims or falls.
    fn stepLeg(self: *const Rig, state: *const State, p: *const pose.Pose, joints: []Joint, k: usize, goal: Vec, extension: f32, live: f64) void {
        const leg = &self.legs[k];
        const body = joints[0].rotation;
        const step: hocks.Step = .{
            .phase = @mod(state.clock.phase / tau + leg.offset, 1),
            .duty = self.standing(p.running),
            .striding = p.striding * live,
            .running = p.running,
            .backing = state.clock.backing,
        };
        // Raise the foot as the toes hang, so their tips clear the ground.
        const droop = leg.droop * step.droop();
        const at = geo.add(goal, .{ 0, leg.toes * @as(f32, @floatCast(@max(0, @sin(droop)))), 0 });
        const foot = &joints[leg.foot];
        foot.rotation = math.mul(math.mul(body, math.pitch(droop)), math.mul(inverse(body), foot.rotation));
        math.reachLimb(&joints[leg.thigh], &joints[leg.shin], foot, at, body, k >= 2, extension);
        if (leg.hock) |*hock| hock.bend(joints, leg.thigh, leg.shin, leg.foot, step, live, body);
    }

    /// Follow the simulation's strike (`Manual.action == .strike`): its
    /// phase comes from the time left, interpolated with the frame's
    /// `alpha` between the previous tick and the latest like a position
    /// (the goat's rear in `models.zig` does the same), so contact draws
    /// at the tick the simulation lands it. An interrupted strike fades
    /// out.
    fn strikePose(self: *const Rig, state: *State, in: Input, action: Action, p: *pose.Pose, dt: f64) pose.Reach {
        if (moveOf(action) != null and in.plan == null) {
            // A model inspected without a simulation row strikes again
            // every 1.2 seconds.
            if (state.strike != action) state.strike_t = 0;
            state.strike = action;
            state.strike_t = @mod(state.strike_t + dt / 1.2, 1.0);
            state.strike_w = 1;
        } else if (moveOf(action) != null) {
            const plan = in.plan.?;
            const carnivore = if (in.dino) |d| d.has(park.spatial.CARNIVORE) else false;
            const period = strike.periodOf(carnivore, plan.wild.kind);
            const a = &plan.wild.manual;
            const at = strikeAt(in, period);
            if (state.strike != action or state.strike_w < 1 or at + 0.25 < state.strike_t) {
                state.strike = action;
                const yaw = if (a.dx != 0 or a.dz != 0) std.math.atan2(a.dx, a.dz) else in.heading;
                state.strike_side = if (@sin(yaw - in.heading) >= 0) 1 else -1;
            }
            state.strike_t = at;
            state.strike_w = 1;
        } else if (!grapple.covers(state.strike)) state.strike_w = @max(0, state.strike_w - dt * 6);
        if (state.strike_w <= 0) return .{};
        const move = moveOf(state.strike) orelse return .{};
        return pose.layer(p, move, state.strike_t, state.strike_w, state.strike_side, self.hip, self.legs.len == 2);
    }

    /// Sweep back and down on the power stroke, then fold up and
    /// feather the toes on recovery. A crocodilian trails its hind legs
    /// alongside the tail, using the shorter front strokes to steer.
    fn paddle(self: *const Rig, swim: motion.Swim, joints: []Joint, k: usize, goal: *Vec) void {
        const leg = self.legs[k];
        const socket = joints[leg.thigh].position;
        const foot = &joints[leg.foot];
        const side: f64 = if (k % 2 == 0) -1 else 1;
        const front = k >= 2;
        const croc = self.profile.aquatic and self.legs.len == 4;
        const beat = swim.phase + tau * leg.offset;
        const push = @sin(beat);
        const reach = (0.075 + 0.17 * swim.drive) * (if (croc and front) @as(f64, 0.5) else 1);
        const trail: f64 = if (!self.profile.aquatic) 0.16 else if (front) 0.18 else 0.52;
        const outward: f64 = if (croc) 0.18 else 0.055;
        const drop: f64 = if (!self.profile.aquatic) 0.47 else if (croc and front) 0.41 else 0.32;
        const target = Vec{
            @floatCast(socket[0] + side * self.hip * (outward + 0.22 * reach * push)),
            @floatCast(@max(leg.sole, socket[1] - self.hip * (drop + 0.55 * reach * push))),
            @floatCast(socket[2] + self.hip * (reach * @cos(beat) - trail)),
        };
        goal.* = geo.add(goal.*, geo.mul(geo.sub(target, goal.*), @floatCast(swim.weight)));
        const pitch = 0.85 + (0.15 + 0.21 * swim.drive) * @sin(beat - 0.5);
        const rotation = math.mul(joints[0].rotation, math.pitch(pitch));
        foot.rotation = math.slerp(foot.rotation, rotation, swim.weight);
    }

    /// What hunger over days takes off a part of the body at most, and how
    /// far from its joint the side that keeps its place lies.
    const Flesh = struct {
        bone: usize, // in `tracks.bones`
        width: f32,
        depth: f32,
        back: f32, // in hip heights above the joint
        flank: f32, // the share of the trunk's half width, for a carcass
    };
    const flesh = [_]Flesh{
        .{ .bone = 0, .width = 0.45, .depth = 0.32, .back = 0.4, .flank = 1 },
        .{ .bone = 1, .width = 0.38, .depth = 0.16, .back = 0.12, .flank = 0.7 },
        .{ .bone = 2, .width = 0.24, .depth = 0.08, .back = 0.12, .flank = 0.2 },
        .{ .bone = 5, .width = 0.42, .depth = 0.24, .back = 0.12, .flank = 0.7 },
        .{ .bone = 6, .width = 0.36, .depth = 0.18, .back = 0.12, .flank = 0.4 },
        .{ .bone = 7, .width = 0.26, .depth = 0.14, .back = 0.12, .flank = 0.1 },
    };

    /// Narrower flanks and a belly drawn up toward the back. The hips, legs
    /// and skull keep their size, so they stand out. Each bone's skin is
    /// squeezed where it was bound, which leaves the skeleton and the feet
    /// alone. A lying animal rests on its belly, so there the back comes
    /// down instead, and a carcass sinks toward the flank it lies on.
    fn waste(self: *const Rig, state: *const State, gaunt: f32, out: []data.Mat4) void {
        if (gaunt <= 0) return;
        const fallen: f32 = @floatCast(smooth(0.13, 0.86, state.fall));
        const lying: f32 = if (self.lie != null) (1 - fallen) * @as(f32, @floatCast(smooth(0, 1, state.clock.lie))) else 0;
        for (flesh) |part| {
            const bone: usize = @intCast(self.tracks.bones[part.bone]);
            const m = &out[bone];
            const joint = self.jointAt(bone);
            const back = joint[1] + part.back * self.hip32();
            const belly = if (part.bone == 0) @as(f32, @floatCast(if (self.lie) |lie| lie.drop else 0)) else joint[1] - part.back * self.hip32();
            const at = [2]f32{ joint[0] - fallen * part.flank * self.fallen.flank, back + (belly - back) * lying };
            // Plates and a sail are not flesh.
            const by = [2]f32{ part.width, part.depth * @as(f32, if (self.profile.crest) 0.3 else 1) };
            inline for (0..2) |axis| {
                const lost = gaunt * by[axis];
                for (0..3) |r| {
                    m[12 + r] += m[4 * axis + r] * at[axis] * lost;
                    m[4 * axis + r] *= 1 - lost;
                }
            }
        }
    }

    fn finish(self: *const Rig, state: *State, in: Input, joints: []const Joint, out: []data.Mat4) void {
        const jaw = joints[@intCast(self.tracks.bones[4])].point(self.profile.bill);
        state.jaw = geo.local(in.position, @floatCast(in.heading), geo.mul(jaw, @floatCast(in.size)));
        const angle: f32 = @floatCast(grapple.roll(state, in, self.hip));
        defer if (in.plan) |p| self.waste(state, @floatCast(condition.gaunt(p)), out);
        if (in.ride) |r| if (r.up > 0) {
            // Square to the back it stands on, about its feet.
            const up = Vec{ @floatCast(@sin(r.lean * r.up)), 1, @floatCast(-@sin(r.pitch * r.up)) };
            const whole = Joint{ .position = @splat(0), .rotation = math.fromTo(.{ 0, 1, 0 }, up) };
            for (self.bones, joints, out[0..self.bones.len]) |bone, j, *m| m.* = whole.child(j).skin(bone.inverse_bind);
            return;
        };
        if (angle == 0) {
            for (self.bones, joints, out[0..self.bones.len]) |bone, j, *m| m.* = j.skin(bone.inverse_bind);
            return;
        }
        // Turned over whole, about the line of its back.
        const axis = joints[0].position;
        const pivot = Joint{ .position = axis, .rotation = .{ 0, 0, @sin(angle * 0.5), @cos(angle * 0.5) } };
        for (self.bones, joints, out[0..self.bones.len]) |bone, j, *m|
            m.* = pivot.child(.{ .position = geo.sub(j.position, axis), .rotation = j.rotation }).skin(bone.inverse_bind);
    }

    fn bend(state: *State, in: Input, p: *const pose.Pose, dt: f64) void {
        var want: [1 + tail_bones]f32 = @splat(0);
        if (in.dino) |d| {
            if (d.fence_seen != 1 and d.trunk_front > 0) {
                var buf: [3]park.map.Shape = undefined;
                const shapes = park.animals.Animals.bodyOf(d, &buf);
                // As in Dinosaur._drawn_bend, the route already supplies a
                // safe neck bend for the distant silhouette.
                const clear = if (in.distant and d.fence_seen > 1)
                    shapes[1].angle
                else if (in.map) |m|
                    m.bodyBend(in.position[0], in.position[2], in.heading, shapes, 1, p.neck_at, park.map.BODY_ALL)
                else
                    shapes[1].angle;
                want[0] = @floatCast(clear - p.neck_at);
                if (!in.distant) {
                    if (in.map) |m| curl(m, d, in, p.tail_at, want[1..]);
                }
            }
        }
        var distance: f32 = 0;
        for (want, state.fence) |w, f| distance += (w - f) * (w - f);
        distance = @sqrt(distance);
        const step: f32 = @floatCast(dt * 12);
        if (distance <= step) {
            state.fence = want;
        } else {
            for (&state.fence, want) |*f, w| f.* += (w - f.*) * step / distance;
        }
    }

    const tail_bones = 4;
    /// The tail is flexible (Matt, 2026-12-19). The simulation lets an
    /// animal turn wherever its trunk and neck fit, so here the tail finds
    /// room for itself, piece by piece from the hips: each of its four
    /// pieces carries on the line of the one before, turning at its joint
    /// only as far as it must to stay clear of the fences. The per-joint
    /// turns, relative to the animated tail (`aim`), go in `out`.
    fn curl(m: *const park.map.Map, d: *const Dino, in: Input, aim: f64, out: []f32) void {
        const length = d.tail_back - d.tail_at;
        if (length <= 0) return;
        const piece = length / tail_bones;
        const fx = @sin(in.heading);
        const fz = @cos(in.heading);
        var x = in.position[0] - fx * d.tail_at;
        var z = in.position[2] - fz * d.tail_at;
        var fences: park.map.Fences = .{};
        m.gatherFences(x, z, x, z, length + d.tail_half, park.map.BODY_ALL, &fences);
        if (fences.n == 0 or fences.full) return;
        var angle = aim;
        for (out, 0..) |*turn, k| {
            // Thinner toward the tip.
            const half = d.tail_half * (1.0 - 0.5 * @as(f64, @floatFromInt(k)) / tail_bones);
            var best = angle;
            var least = std.math.inf(f64);
            // Straight on first, then up to 0.6 rad either way, the way
            // the tail already curls first.
            const way: f64 = if (angle - aim < 0) -1 else 1;
            for ([_]f64{ 0, 0.15, -0.15, 0.3, -0.3, 0.45, -0.45, 0.6, -0.6 }) |by| {
                const a = angle + way * by;
                const shape = [1]park.map.Shape{.{ .front = 0, .back = piece, .half = half, .round = 0, .pivot = 0, .angle = a, .most = 0 }};
                const depth = m.depthAmong(&fences, x, z, fx, fz, &shape);
                if (depth < least) {
                    least = depth;
                    best = a;
                }
                if (depth <= 0) break;
            }
            turn.* = @floatCast(best - angle);
            angle = best;
            // The next joint: back along this piece (in the body's frame,
            // u ahead and v to its right, a piece at angle a points to -(cos a, sin a)).
            const u = -@cos(angle) * piece;
            const v = -@sin(angle) * piece;
            x += u * fx + v * fz;
            z += u * fz - v * fx;
        }
    }

    /// On a steep hill the shoulders may be much higher or lower than
    /// the pelvis. Measure along the torso at rest so stepping a front
    /// foot across a ridge doesn't pitch the whole animal back and forth.
    fn followSlope(self: *const Rig, state: *State, in: Input, grade: Vec, dt: f64) void {
        const yaw: f32 = @floatCast(in.heading);
        const pos = in.position;
        const size: f32 = @floatCast(in.size);
        var slope = geo.local(@splat(0), -yaw, grade);
        if (self.legs.len > 2) {
            const span = self.local[self.legs[2].thigh].position[2] * size;
            const front = geo.local(pos, yaw, .{ 0, 0, span });
            if (span > 0.01) slope[2] = (in.floor(front[0], front[2]) - in.floor(pos[0], pos[2])) / span;
        }
        // On a steep bank a quadruped must lower its shoulders toward
        // the next foothold. Limit roll across the bank independently.
        if (self.legs.len > 2) {
            slope[0] = std.math.clamp(slope[0], -0.72, 0.72);
            slope = limit(slope, 1.25);
        } else slope = limit(slope, 0.42);
        // Keep the authored gait on normal grades. Ease onto a steeper
        // slope as the animal crosses a ridge or turns across the hill.
        const follow: f32 = @floatCast(smooth(0.11, 0.22, math.length(slope)));
        slope = geo.mul(.{ slope[0], 1, slope[2] }, follow);
        const blend: f32 = @floatCast(1 - @exp(-10 * dt));
        state.slope = geo.add(state.slope, geo.mul(geo.sub(slope, state.slope), blend));
        if (self.profile.feet == .splayed_toes) {
            const bank: f32 = @floatCast(smooth(0.4, 0.6, math.length(grade)));
            state.bank += (bank - state.bank) * blend;
        }
    }

    /// A ridge under the snout or tail can be higher than the slope under
    /// the feet. Lift that chain at its base, keeping its animated bends.
    fn clearGround(self: *const Rig, in: Input, joints: []Joint, amount: f32, chain: []const i64, end: i64, probe: Vec) void {
        const base = joints[@intCast(chain[0])].position;
        const tip = joints[@intCast(end)].point(probe);
        const size: f32 = @floatCast(in.size);
        const at = geo.local(in.position, @floatCast(in.heading), geo.mul(tip, size));
        const clearance: f32 = @floatCast(0.06 * self.hip);
        const rise = (in.floor(at[0], at[2]) - at[1]) / size + clearance;
        if (rise <= 0) return;
        const delta = geo.sub(tip, base);
        const lift = @min(math.length(delta) * 0.35, rise) * amount;
        const counter = math.fromTo(delta, geo.add(delta, .{ 0, lift, 0 }));
        for (chain) |id| joints[@intCast(id)].turn(base, counter);
    }

    /// The share of the cycle a foot stands, between the walk and the run.
    pub fn standing(self: *const Rig, running: f64) f64 {
        return std.math.lerp(self.profile.walk.stance, self.profile.run.stance, running);
    }

    /// DinoFeet.plant after the base pose. A contact belongs to one cycle
    /// in world space. A skipped swing or a reverse step can never reuse it.
    fn plant(self: *const Rig, state: *State, in: Input, p: *const pose.Pose, joints: []Joint, goals: *[4]Vec, dt: f64) void {
        const fade = smooth(0, 1, state.planted);
        const size: f32 = @floatCast(in.size);
        const yaw: f32 = @floatCast(in.heading);
        const height: f32 = @floatCast(self.hip * in.size);
        const e = std.math.clamp(0.5 * height, 0.2, 1.5);
        const pos = in.position;
        const dx = in.floor(pos[0] + e, pos[2]) - in.floor(pos[0] - e, pos[2]);
        const dz = in.floor(pos[0], pos[2] + e) - in.floor(pos[0], pos[2] - e);
        const measured = geo.mul(.{ dx, 0, dz }, 0.5 / e);
        const grade = limit(measured, 0.3);
        const normal = geo.local(@splat(0), -yaw, .{ -grade[0], 1, -grade[2] });
        const tilt = math.fromTo(.{ 0, 1, 0 }, normal);
        self.followSlope(state, in, measured, dt);
        const amount = state.slope[1];
        // On very steep cross-slopes the raptor's outstretched toes
        // land well uphill of the ankle. Keep room under the raised knee.
        const bank = state.bank;
        // Lower into a descent before a foot reaches over the edge.
        // Follow the filtered torso slope so individual footfalls cannot
        // jerk the hips down. Four-footed animals can settle farther.
        const descent = smooth(0.14, 0.66, -state.slope[2]);
        const ease: f32 = if (self.legs.len == 4) 0.1 else 0.4;
        // A crocodilian already walks with its elbows bent. Lower would fold them.
        const settle: f64 = if (self.profile.aquatic and self.legs.len == 4) 0 else 0.13;
        const lower = @min(0.12, math.length(grade) * 0.9) * (1 - amount * ease) + settle * descent;
        const drop: f32 = @floatCast(lower * self.hip * fade * (1 - bank) * (1 - p.crouch));
        // Keep the clip's ankle targets in place while turning the body
        // about the hips. Each leg then solves from its new socket.
        var rotations: [4]shared.Quat = undefined;
        var thigh_y: [4]f32 = undefined;
        const origin = joints[0].position;
        const rotation = math.slerp(math.identity, math.fromTo(.{ 0, 1, 0 }, .{ -state.slope[0], 1, -state.slope[2] }), fade);
        for (self.legs, 0..) |leg, k| {
            rotations[k] = joints[leg.foot].rotation;
            goals[k][1] -= drop;
            thigh_y[k] = joints[leg.thigh].position[1];
        }
        for (joints) |*j| {
            if (amount > 0) j.turn(origin, rotation);
            j.position[1] -= drop;
        }

        const b = &self.tracks.bones;
        if (amount > 0) self.clearGround(in, joints, amount * @as(f32, @floatCast(fade)), b[5..], b[8], self.tail_tip);
        const rest: f32 = if (self.profile.feet == .rear_toes) @floatCast(p.crouch) else 0;
        const head_weight = @max(amount, rest) * @as(f32, @floatCast(fade));
        if (head_weight > 0) self.clearGround(in, joints, head_weight, b[1..5], b[3], self.muzzle);

        // On a steep descent the footprint on the horizontal plane is
        // shorter. Project the ankle before anchoring so a planted foot
        // stays where it landed while the shoulders move over it.
        const grade_len = math.length(measured);
        const project: f32 = if (self.legs.len > 2 and grade_len > 0.45)
            @as(f32, @floatCast(smooth(0.45, 1.05, grade_len))) * (1 - 1 / @sqrt(1 + grade_len * grade_len)) / (grade_len * grade_len)
        else
            0;
        const duty = self.standing(p.running);
        for (self.legs, state.contacts[0..self.legs.len], 0..) |leg, *c, k| {
            const ankle = &joints[leg.foot];
            var at = geo.local(pos, yaw, geo.mul(goals[k], size));
            if (project > 0) at = geo.sub(at, geo.mul(measured, project * geo.dot(geo.sub(at, pos), measured)));
            const cycles = state.clock.phase / tau + leg.offset;
            const step = @floor(cycles);
            const phase = cycles - step;
            const contact = 1.0 - smooth(duty, duty + 0.15, phase) + smooth(0.85, 1, phase);
            if (p.striding <= 0) {
                c.* = .{};
            } else if (phase <= duty) {
                if (c.step != step) {
                    c.step = step;
                    c.anchor = at;
                }
                const gap = geo.sub(c.anchor, at);
                c.release = limit(.{ gap[0], 0, gap[2] }, 0.38 * height);
            }
            var goal = at;
            var pivot_lift: f32 = 0;
            // Settle onto the widened rest stance. Breathing and shifting
            // weight move the body over the feet while the pads stay put.
            if (p.striding < 1) {
                const side: f32 = if (k % 2 == 1) 1 else -1;
                const offset = @as(f32, @floatCast(self.hip)) * self.profile.gait[1] * side;
                const hold: f32 = @floatCast((1 - p.striding) * p.awake);
                // At zero forward speed the distance clock stands still.
                // Counter the body's turn through stance, then pick the
                // foot up and reach into the turn. Equal angular velocity
                // at both ends of the swing avoids a jerk at touchdown.
                var twist: f32 = 0;
                if (@abs(state.turn_rate) > 0.001 and hold > 0) {
                    const cadence = std.math.clamp(2.2 - 0.3 * height, 1.6, 2.2);
                    const beat = @mod(p.time * cadence + leg.offset, 1);
                    const strength = smooth(0.02, 0.5, @abs(state.turn_rate));
                    const turn = std.math.clamp(state.turn_rate / cadence, -0.6, 0.6);
                    twist = @floatCast(turn * strength * (0.31 - beat + smooth(0.62, 1, beat)));
                    const wave = @sin(std.math.pi * @max(0, beat - 0.62) / 0.38);
                    pivot_lift = @floatCast(height * 0.085 * strength * wave * wave * hold);
                    rotations[k] = math.mul(math.euler(@splat(0), twist * hold * fade), rotations[k]);
                }
                const ahead: f32 = if (state.prowl > 0.001) @floatCast(state.prowl * self.hip * motion.caught(self, phase, duty)) else 0;
                var planted = geo.local(pos, yaw + twist, geo.mul(.{ leg.rest[0] + offset, 0, leg.rest[2] + ahead }, size));
                if (project > 0) planted = geo.sub(planted, geo.mul(measured, project * geo.dot(geo.sub(planted, pos), measured)));
                goal[0] += hold * (planted[0] - goal[0]);
                goal[2] += hold * (planted[2] - goal[2]);
            }
            if (c.step) |stance| {
                const progress = cycles - stance;
                const beyond = @max(-progress, progress - duty);
                const weight = p.striding * (1 - smooth(0, 0.25, beyond));
                if (beyond >= 0.25) c.step = null;
                goal = geo.add(goal, geo.mul(c.release, @floatCast(weight)));
            }
            // The reach limit is relative to this leg's share of the
            // climb. A single limit above the pelvis buries the uphill toes.
            const incline = if (amount > 0) (joints[leg.thigh].position[1] + drop - thigh_y[k]) * size else 0;
            const rise = std.math.clamp(in.floor(goal[0], goal[2]) - pos[1], incline - 0.39 * height, incline + 0.39 * height * (1 + bank));

            // A steep bank can rise under the long hind toes. Tilt to
            // the local ground and keep the pad's thickness perpendicular
            // to the surface, easing in with the torso correction.
            var foot_tilt = tilt;
            var extra: f32 = 0;
            const broad = self.profile.feet == .broad;
            // A grounded pterosaur walks on its folded wrists. Both the
            // forefeet and hind feet have to match the local bank angle.
            const pad = broad or self.profile.feet == .standard or self.profile.feet == .rear_toes;
            var fit = switch (self.profile.feet) {
                .broad, .rear_toes, .standard => amount,
                .splayed_toes => amount * bank,
            };
            // Avoid adding clearance when the leg already falls short.
            if (broad and fit > 0) {
                const hip = joints[leg.thigh].position;
                const knee = joints[leg.shin].position;
                const reach = math.length(geo.sub(hip, knee)) + math.length(geo.sub(knee, ankle.position));
                const sole_point = Vec{ goal[0], pos[1] + rise + leg.sole * size, goal[2] };
                const socket = geo.local(pos, yaw, geo.mul(hip, size));
                fit *= @floatCast(1 - smooth(1.06, 1.12, math.length(geo.sub(sole_point, socket)) / @max(0.01, size * reach)));
            }
            if (fit > 0 and (k < 2 or pad)) {
                const long_toes = self.legs.len == 2 and pad;
                const radius = std.math.clamp(leg.sole * size * (if (long_toes) 1.3 else 1 + bank), 0.10, 0.65);
                // The hadrosaur's hind pads and theropod toes extend
                // ahead of the ankle. Sample the grade over the sole.
                const center = if ((broad and k < 2) or long_toes) geo.local(goal, yaw, .{ 0, 0, 0.5 * leg.sole * size }) else goal;
                const x = in.floor(center[0] + radius, center[2]) - in.floor(center[0] - radius, center[2]);
                const z = in.floor(center[0], center[2] + radius) - in.floor(center[0], center[2] - radius);
                const local_grade = limit(geo.mul(.{ x, 0, z }, 0.5 / radius), if (long_toes) 1.35 else if (pad) 1.1 else 0.55 + 0.7 * bank);
                const pad_limit: f32 = switch (self.profile.feet) {
                    .broad => 0.035,
                    .rear_toes => 0.055,
                    .splayed_toes => 0.075,
                    .standard => 0.10,
                };
                extra = fit * @min(pad_limit * height, leg.sole * size * (@sqrt(1 + geo.dot(local_grade, local_grade)) - 1));
                const up = geo.local(@splat(0), -yaw, .{ -local_grade[0], 1, -local_grade[2] });
                foot_tilt = math.slerp(tilt, math.fromTo(.{ 0, 1, 0 }, up), fit);
            }
            const sole = pos[1] + leg.sole * size;
            const lift = @max(0, at[1] + drop * size - sole - leg.clearance * size) * p.striding * (1 - p.striding * contact);
            goal[1] = @floatCast(sole + rise + lift + pivot_lift + extra);
            goal = geo.add(at, geo.mul(geo.sub(goal, at), @floatCast(fade)));
            goals[k] = geo.local(@splat(0), -yaw, geo.mul(geo.sub(goal, pos), 1 / size));
            // Keep the uphill toes clear through the swing, too.
            const carry = if (pad) fit * 0.5 else bank;
            const angle = (1 + (contact - 1) * p.striding * (1 - carry)) * fade;
            ankle.rotation = math.mul(math.slerp(math.identity, foot_tilt, angle), rotations[k]);
        }
    }
};

fn inverse(q: Quat) Quat {
    return .{ -q[0], -q[1], -q[2], q[3] };
}

fn smooth(lo: f64, hi: f64, x: f64) f64 {
    const t = std.math.clamp((x - lo) / (hi - lo), 0, 1);
    return t * t * (3 - 2 * t);
}

fn limit(v: Vec, maximum: f32) Vec {
    const n = math.length(v);
    return if (n > maximum) geo.mul(v, maximum / n) else v;
}

test "dinosaur rigs take signed speed and hunting stages from the live row" {
    const t = std.testing;
    var d = park.animals.defaultDino();
    const input: Input = .{ .dino = &d };
    d.speed = 1.25;
    d.pheading = std.math.pi * 0.5;
    d.x = -0.05;
    d.z = 0.02;
    try t.expectEqual(-d.speed, input.travel());
    d.x = 0;
    try t.expectEqual(d.speed, input.travel());
    d.x = 0.05;
    try t.expectEqual(d.speed, input.travel());
    d.growth = 0.25;
    try t.expectApproxEqAbs(0.231, sizeOf(&d, .{ .scale = 0.42 }), 1e-10);

    var state: State = .{};
    d.state = @backingInt(Behavior.hunt);
    d.flags = park.spatial.CARNIVORE | park.spatial.STALKING;
    d.target = 1;
    d.route_n = 2;
    try t.expectEqual(Action.stalk, input.activity(&state, 1));
    d.flags = park.spatial.CARNIVORE;
    try t.expectEqual(Action.rush, input.activity(&state, 1));
    // Beside its prey it still only runs, until the simulation snaps.
    d.route_n = 0;
    try t.expectEqual(Action.rush, input.activity(&state, 1));
    var plan: @import("../../game/dinosaurs/dinos.zig").Plan = .{};
    plan.wild.manual = .{ .action = .strike, .remaining = 0.5 };
    var biting = input;
    biting.plan = &plan;
    try t.expectEqual(Action.bite, biting.activity(&state, 1));
    state.hunt = .bite;
    d.dflags = park.animals.DF.DF_CONTROLLED;
    d.target = -1;
    try t.expectEqual(Action.bite, input.activity(&state, Bite.tyrannosaur));
    d.dflags = 0;
    d.state = @backingInt(Behavior.to_food);
    try t.expectEqual(Action.kill, input.activity(&state, 1));
    d.state = @backingInt(Behavior.eat);
    state.hunt = .kill;
    try t.expectEqual(Action.kill, input.activity(&state, 1));
    state.hunt_s = 1;
    try t.expectEqual(Action.feed, input.activity(&state, 1));
    d.flags = 0;
    try t.expectEqual(Action.eat, input.activity(&state, 1));
    d.state = @backingInt(Behavior.drink);
    try t.expectEqual(Action.drink, input.activity(&state, 1));

    var wet = input;
    wet.afloat = true;
    d.state = @backingInt(Behavior.swim);
    try t.expectEqual(Action.idle, input.activity(&state, 1));
    try t.expectEqual(Action.swim, wet.activity(&state, 1));
    d.state = @backingInt(Behavior.ambush);
    try t.expectEqual(Action.lunge, input.activity(&state, 1));
    try t.expectEqual(Action.lunge, wet.activity(&state, 1));
}

test "dinosaur rigs match the catalog and hunter roster" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    try t.expectEqual(profiles.len, catalog.data().species.len);
    for (catalog.data().species) |s| {
        const profile = for (profiles) |p| {
            if (std.mem.eql(u8, p.name, s.model)) break p;
        } else return error.UnknownDinosaurRig;
        try t.expectEqual(s.diet == .carnivore, profile.hunt[0] > 0);
        try t.expect(profile.gait[0] > 0 and profile.graze > 0);
    }
}

test "dinosaur rigs keep safe neck and tail bends past the full pose range" {
    var m: park.map.Map = undefined;
    m.init();
    defer m.deinit();
    var row = park.animals.defaultDino();
    row.fence_seen = 2;
    row.trunk_front = 1;
    row.head_front = 3;
    row.tail_back = 4;
    row.neck_bend = -0.35;
    row.tail_bend = 0.26;
    var state: State = .{};
    var input: Input = .{ .map = &m, .dino = &row, .distant = true };
    var p: pose.Pose = undefined;
    p.neck_at = 0.24;
    p.tail_at = -0.17;
    Rig.bend(&state, input, &p, 1);
    try std.testing.expectApproxEqAbs(@as(f32, -0.59), state.fence[0], 1e-5);
    // A distant tail is not curled (the simulation leaves it no bend).
    try std.testing.expectEqual(@as(f32, 0), state.fence[1]);
    row.fence_seen = 1;
    Rig.bend(&state, input, &p, 0.01);
    try std.testing.expect(state.fence[0] < -0.4);
    Rig.bend(&state, input, &p, 1);
    try std.testing.expectEqual(@as([5]f32, @splat(0)), state.fence);
    input.distant = false;
    row.fence_seen = 2;
    Rig.bend(&state, input, &p, 1);
    try std.testing.expectEqual(@as([5]f32, @splat(0)), state.fence);
}

test "a tail curls clear of a fence piece by piece" {
    const world = park.world.get();
    defer park.world.shutdown();
    const m = &world.map;
    const width = 12;
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((width + 1) * (width + 1));
    try std.testing.expect(m.setHeights(&heights, width, 2));
    const empty: [width * width]u8 = @splat(0);
    const deck: [width * width]f32 = @splat(0);
    try std.testing.expect(m.setCells(width, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    // A fence along x = 10 m, from z = 0 to 24 m.
    for (0..width) |z| try std.testing.expect(m.setEdge(1, @intCast(z * (width + 1) + 5), park.map.FENCE_HIGH));
    var row = park.animals.defaultDino();
    row.fence_seen = 2;
    row.trunk_front = 1.5;
    row.trunk_back = 1.5;
    row.trunk_half = 0.5;
    row.head_front = 2.5;
    row.head_half = 0.2;
    row.tail_at = 1.4;
    row.tail_back = 6;
    row.tail_half = 0.25;
    // Standing 2 m from the fence, facing away from it at an angle: a
    // straight tail would reach 3 m through it.
    const heading: f64 = -2.2;
    const input: Input = .{ .map = m, .dino = &row, .position = .{ 8, 0, 12 }, .heading = heading };
    var p: pose.Pose = undefined;
    p.neck_at = 0;
    p.tail_at = 0;
    var straight: [3]park.map.Shape = undefined;
    const body = park.animals.Animals.bodyOf(&row, &straight);
    var whole = body[2];
    whole.back = row.tail_back - row.tail_at;
    whole.half = row.tail_half;
    try std.testing.expect(m.bodyFence(8, 12, heading, &.{whole}, park.map.BODY_ALL) > 0);
    var state: State = .{};
    Rig.bend(&state, input, &p, 1);
    // Every piece, at the angles the joints now take, is clear.
    var angle: f64 = 0;
    var x: f64 = 8 - @sin(heading) * row.tail_at;
    var z: f64 = 12 - @cos(heading) * row.tail_at;
    var turned = false;
    for (state.fence[1..]) |turn| {
        turned = turned or turn != 0;
        angle += turn;
        const piece = (row.tail_back - row.tail_at) / 4;
        const shape = park.map.Shape{ .front = 0, .back = piece, .half = 0.1, .round = 0, .pivot = 0, .angle = angle, .most = 0 };
        try std.testing.expect(m.bodyFence(x, z, heading, &.{shape}, park.map.BODY_ALL) <= 0);
        const u = -@cos(angle) * piece;
        const v = -@sin(angle) * piece;
        x += u * @sin(heading) + v * @cos(heading);
        z += u * @cos(heading) - v * @sin(heading);
    }
    try std.testing.expect(turned);
}
