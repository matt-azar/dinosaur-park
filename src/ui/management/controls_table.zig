//! 0.3.1's Controls tab (menu.gd CONTROLS): a page per way of playing,
//! each a list of groups. A row is a rebindable action or a fixed key such
//! as the mouse. Actions the Zig game added after 0.3.1 follow in a last
//! "More" group so every binding stays reachable.
const std = @import("std");
const bindings = @import("../bindings.zig");
const Id = bindings.Id;
const Section = bindings.Section;
const Text = []const u8;

pub const Row = union(enum) {
    key: Id,
    fixed: struct { key: Text, what: Text },
};

pub const Group = struct { title: Text, rows: []const Row };

fn k(comptime name: []const u8) Row {
    return .{ .key = @field(Id, name) };
}

fn x(key: Text, what: Text) Row {
    return .{ .fixed = .{ .key = key, .what = what } };
}

fn keys(comptime names: []const []const u8) [names.len]Row {
    var out: [names.len]Row = undefined;
    for (names, &out) |n, *r| r.* = k(n);
    return out;
}

const park = [_]Group{
    .{ .title = "MOUSE", .rows = &.{
        x("Left click", "Inspect anything"),
        x("Double-click", "Follow it with the camera"),
        x("Right click", "Use the build tool (hold or drag)"),
        x("Left drag", "Pan"),
        x("Ctrl + left drag", "Turn and tilt"),
        x("Middle drag", "Turn and tilt"),
        x("Wheel", "Zoom, or size of the tool"),
        x("Ctrl + wheel", "Zoom while a tool is sized"),
        x("Shift + wheel", "Tilt"),
    } },
    .{ .title = "CAMERA", .rows = &keys(&.{ "forward", "back", "left", "right", "turn_left", "turn_right", "tilt_down", "tilt_up", "zoom_in", "zoom_out", "top_down", "reset_view" }) },
    .{ .title = "GAME", .rows = &(keys(&.{ "pause", "speed_1", "speed_2", "speed_3" }) ++ [_]Row{x("Esc", "Back, close, menu")} ++ keys(&.{ "walk_mode", "map", "advice", "quick_save", "quick_load", "stats", "hide_ui" })) },
    .{ .title = "BUILD TOOLS", .rows = &keys(&.{ "rotate", "tool_select", "tool_path", "tool_road", "tool_fence", "tool_high", "tool_track", "tool_tree", "tool_rock", "tool_raise", "tool_lower", "tool_flatten", "tool_pond", "tool_bulldoze", "tool_measure" }) },
};

const walking = [_]Group{
    .{ .title = "MOVE", .rows = &(keys(&.{ "forward", "back", "left", "right" }) ++ [_]Row{x("Mouse", "Look")} ++ keys(&.{ "jump", "run", "crouch_hold", "crouch", "prone" }) ++ [_]Row{x("Wheel", "Camera distance")} ++ keys(&.{ "view", "walk_mode" })) },
    .{ .title = "ACT", .rows = &([_]Row{k("use")} ++ [_]Row{x("1 to 9", "Pick an answer in a conversation")} ++ keys(&.{ "drive", "free_mouse" })) },
};

const driving = [_]Group{
    .{ .title = "VEHICLE", .rows = &keys(&.{ "drive", "forward", "back", "left", "right", "use" }) },
};

const helicopter = [_]Group{
    .{ .title = "FLY", .rows = &(keys(&.{ "use", "forward", "back", "left", "right", "climb", "descend" }) ++ [_]Row{x("Mouse", "Look")}) },
    .{ .title = "WORK", .rows = &(keys(&.{ "drive", "hand_call", "gun" }) ++ [_]Row{x("Left mouse (hold)", "Fire")}) },
};

const reserve = [_]Group{
    .{ .title = "MOVE", .rows = &keys(&.{ "forward", "back", "left", "right", "jump", "run", "crouch_hold", "crouch", "prone", "sleep" }) },
    .{ .title = "HANDS", .rows = &(keys(&.{ "slot_1", "slot_2", "slot_3" }) ++ [_]Row{x("Wheel", "Next in hand")} ++ keys(&.{"swap"})) },
    .{ .title = "RIFLE", .rows = &([_]Row{ x("Right mouse (hold)", "Aim"), x("Left mouse", "Fire") } ++ keys(&.{ "breath", "reload" })) },
    .{ .title = "AXE AND SPEAR", .rows = &.{ x("Left mouse", "Chop, or thrust the spear"), x("Right mouse", "Throw the spear") } },
    .{ .title = "ITEMS", .rows = &([_]Row{ k("inventory"), x("Right mouse", "Build what you picked") } ++ keys(&.{ "use", "eat", "sip", "bandage", "torch", "notes" })) },
};

const missions = [_]Group{
    .{ .title = "ANIMAL", .rows = &keys(&.{ "bite", "eat", "use", "run", "view" }) },
    .{ .title = "EXTRA", .rows = &.{ k("slot_4"), x("Esc", "Restart mission"), x("Tab", "Off: you stay on foot") } },
};

fn listed(comptime groups: []const Group, id: Id) bool {
    for (groups) |g| for (g.rows) |r| if (r == .key and r.key == id) return true;
    return false;
}

/// The 0.3.1 groups of a page, then any of the section's actions they
/// leave out.
fn withRest(comptime section: Section, comptime groups: []const Group) []const Group {
    @setEvalBranchQuota(100_000);
    var rest: [bindings.ids.len]Row = undefined;
    var n: usize = 0;
    for (section.actions()) |id| if (!listed(groups, id)) {
        rest[n] = .{ .key = id };
        n += 1;
    };
    if (n == 0) return groups;
    const more = rest[0..n].*;
    const all = groups[0..groups.len].* ++ [_]Group{.{ .title = "MORE", .rows = &more }};
    return &all;
}

pub fn page(section: Section) []const Group {
    return switch (section) {
        .park_view => comptime withRest(.park_view, &park),
        .walking => comptime withRest(.walking, &walking),
        .driving => comptime withRest(.driving, &driving),
        .helicopter => comptime withRest(.helicopter, &helicopter),
        .reserve => comptime withRest(.reserve, &reserve),
        .missions => comptime withRest(.missions, &missions),
    };
}

test "every action of a section appears on its page" {
    for (std.enums.values(Section)) |section| {
        const groups = page(section);
        for (section.actions()) |id| {
            var found = false;
            for (groups) |g| for (g.rows) |r| {
                if (r == .key and r.key == id) found = true;
            };
            try std.testing.expect(found);
        }
    }
}
