//! The pact is a promise the player can break. A tool warning is advice.
//! The real transaction estimate, including any error, stays authoritative.
const pact = @import("../game/missions/plot_line.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Tools = @import("../ui/management/build_tools.zig").Tools;
const Info = @import("../ui/hud/hud.zig").Info;
const Text = []const u8;

pub fn warning(s: *const Sim, info: Info, tools: ?*const Tools) ?Text {
    if (s.story.stage != 6 or s.story.flags.line_down) return null;
    if (info.building) |p| {
        const offering = p.id != 0 and pact.offering(s, p.id);
        if (p.mode == .demolish) return if (offering) "Removing Moby’s last feeder breaks the peace." else null;
        if (p.mode == .hatch and p.cost != 0) return null;
        const across = pact.beyond(s, p.site.x, p.site.z, p.size[0], p.size[1]);
        if (offering and !across) return "Moving Moby’s last feeder here breaks the peace.";
        if (p.mode != .hatch) {
            const t = tools orelse return null;
            const kind = if (t.selected) |e| e.kind else t.choices[t.index];
            if (s.catalog.?.data().buildings[kind].diet == .carnivore) return null;
        }
        if (across) return "Beyond the line. This breaks the peace with Moby.";
        if (p.door) |d| {
            if (pact.beyond(s, d.x, d.z, p.door_size[0], p.door_size[1])) return "The dome entrance breaks the peace with Moby.";
        }
        return null;
    }
    const selection = info.editing orelse return null;
    if (selection.removal) |target| switch (target) {
        .building => |lot| if (pact.offering(s, lot.id)) return "Removing Moby’s last feeder breaks the peace.",
        .fence => |edge| if (pact.boundary(s, edge)) return "Opening this fence breaks the peace with Moby.",
    };
    const action = selection.action();
    switch (action.tool) {
        .remove_fence => for (0..action.length) |i| {
            const x = action.x + if (action.axis == .x) i else 0;
            const z = action.z + if (action.axis == .z) i else 0;
            if (pact.boundary(s, .{ .x = x, .z = z, .axis = action.axis })) return "Opening this fence breaks the peace with Moby.";
        },
        .path, .bridge_foot => if (pact.beyond(s, action.x, action.z, action.width, action.depth)) return "A public path beyond this line breaks the peace.",
        else => {},
    }
    return null;
}
