//! The shipping missions, in title-screen order. Values and wording are from
//! Missions.LIST.
const Text = []const u8;
const format = @import("std").fmt.comptimePrint;
pub const Id = enum {
    none,
    summit,
    stray,
    cull,
    rex,
    pig,

    pub fn definition(id: Id) *const Definition {
        return &all[@backingInt(id) - 1];
    }
};
pub const Herd = struct { species: Text, count: u8 };
pub const Definition = struct {
    id: Id,
    title: Text,
    goal: Text,
    brief: Text,
    size: u32,
    seed: u64,
    spawn: ?[2]u16 = null,
    goal_cell: ?[2]u16 = null,
    herd: []const Herd = &.{},
    stock: bool = false,
};
// Keep the editor's defaults readable. The viewer fills in bindings, wait
// times and the actual herd once an edited island is available.
pub const stray_brief = "Jessica, a hand-reared Quetzalcoatlus from your park, has strayed onto the reserve island. Her collar gives a bearing and a rough distance. You have four tranquilizer darts (key {s}), your rifle, an axe, and a full canteen. Once she is down, the rangers need {s} to reach her. Carnivores will go for an animal that is asleep.";
pub const cull_brief = "The clock shows how many carnivores remain. The compass and map mark the nearest one. Your rifle starts with five rounds loaded and 55 in reserve.";
pub const pig_brief = "You can swim, but so can Spinosaurus and Deinosuchus.";

// Id.definition indexes this list directly, skipping the .none sentinel.
comptime {
    if (@backingInt(Id.none) != 0 or all.len + 1 != @typeInfo(Id).@"enum".field_names.len)
        @compileError("Every scenario except .none needs one definition");
    for (all, 1..) |def, i| {
        if (@backingInt(def.id) != i) @compileError("Wrong scenario index for " ++ @tagName(def.id));
    }
}

pub const all = [_]Definition{
    .{
        .id = .summit,
        .title = "Summit Run",
        .goal = "Reach the flag on the far mountaintop without dying.",
        .brief = "A flag stands on a mountaintop on the other side of the island. You have a rifle, an axe, and a full canteen.",
        .seed = 24,
        .size = 192,
        .stock = true,
        .spawn = .{ 132, 38 },
        .goal_cell = .{ 44, 146 },
    },
    .{
        .id = .stray,
        .title = "Bring Home the Stray",
        .goal = "Find the stray by its collar, dart it and keep her alive until the rangers come.",
        .brief = format(stray_brief, .{ "4", "two minutes" }),
        .seed = 24,
        .size = 192,
        .stock = true,
    },
    .{
        .id = .cull,
        .title = "Last Patrol",
        .goal = "Clear the island of carnivores and stay alive.",
        .brief = "Twelve carnivores roam this island. " ++ cull_brief,
        .seed = 8,
        .size = 128,
        .herd = &.{ .{ .species = "deinosuchus", .count = 2 }, .{ .species = "spinosaurus", .count = 1 }, .{ .species = "quetzalcoatlus", .count = 2 }, .{ .species = "deinonychus", .count = 4 }, .{ .species = "allosaurus", .count = 2 }, .{ .species = "tyrannosaurus", .count = 1 } },
    },
    .{
        .id = .rex,
        .title = "The Tables Turn",
        .goal = "Catch the owner before he brings you down.",
        .brief = "You are a Tyrannosaurus. The owner has a rifle and knows where to hide. Look for his ring on the map.",
        .seed = 8,
        .size = 128,
        .spawn = .{ 64, 32 },
        .herd = &.{.{ .species = "thescelosaurus", .count = 3 }},
    },
    .{
        .id = .pig,
        .title = "A Day in the Reeds",
        .goal = "Survive one full day as a feral pig.",
        .brief = "Thirty-two carnivores share your island. " ++ pig_brief,
        .seed = 8,
        .size = 128,
        .spawn = .{ 62, 24 },
        .herd = &.{ .{ .species = "deinosuchus", .count = 5 }, .{ .species = "spinosaurus", .count = 4 }, .{ .species = "deinonychus", .count = 13 }, .{ .species = "allosaurus", .count = 7 }, .{ .species = "tyrannosaurus", .count = 3 } },
    },
};
