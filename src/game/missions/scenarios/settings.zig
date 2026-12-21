//! Optional changes to a built-in mission. Runtime rows contain only
//! validated values.
const std = @import("std");
const list = @import("list.zig");
const Id = list.Id;
const mission = @import("expedition.zig");

pub const Extras = struct {
    cells: ?u16 = null,
    seed: ?u64 = null,
    options: ?mission.Options = null,
    herd: ?mission.Herd = null,

    pub fn validate(self: *const Extras, id: Id) !void {
        if (self.cells) |n| switch (n) {
            128, 192, 256, 384, 768 => {},
            else => return error.UnsupportedIslandSize,
        };
        if (self.options) |*cfg| try cfg.validate(id, self.cells orelse id.definition().size);
        if (self.herd) |*groups| {
            if (id != .rex and id != .pig and id != .cull) return error.InvalidScenario;
            try groups.validate();
        }
    }

    pub fn apply(self: *const Extras, def: *list.Definition) void {
        if (self.cells) |n| def.size = n;
        if (self.seed) |seed| def.seed = seed;
    }
};
