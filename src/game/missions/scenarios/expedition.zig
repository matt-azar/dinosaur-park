//! Editable mission placements and populations. Authored settings are
//! independent of player controls, saved terrain and live wildlife rows.
const std = @import("std");
const list = @import("list.zig");
const read = @import("read.zig");
const Species = read.Species;
const Id = list.Id;
const Text = []const u8;
const Json = std.json.Value;
const Cell = [2]u16;

pub const dart_limit = 32;
pub const herd_limit = @import("content").rules.ceiling;

pub const Group = struct {
    species: Species = .other,
    count: u16 = 0,
};

pub const Herd = struct {
    groups: [std.enums.values(Species).len - 1]Group = @splat(.{}),
    n: u8 = 0,

    pub fn init(id: Id) Herd {
        var result = Herd{};
        for (id.definition().herd) |row| {
            result.groups[result.n] = .{ .species = Species.of(row.species), .count = row.count };
            result.n += 1;
        }
        return result;
    }

    pub fn items(self: *const Herd) []const Group {
        return self.groups[0..self.n];
    }

    pub fn validate(self: *const Herd) !void {
        if (self.n > self.groups.len) return error.BadHerd;
        var total: usize = 0;
        for (self.items(), 0..) |g, i| {
            if (g.species == .other) return error.UnknownSpecies;
            for (self.groups[0..i]) |prior| if (prior.species == g.species) return error.DuplicateSpecies;
            total += g.count;
        }
        if (total > herd_limit) return error.AnimalLimit;
    }

    pub fn parse(v: Json) !Herd {
        if (v != .object) return error.ExpectedObject;
        var it = v.object.iterator();
        var result = Herd{};
        while (it.next()) |p| {
            const sp = Species.of(p.key_ptr.*);
            if (sp == .other) return error.UnknownSpecies;
            if (result.n == result.groups.len) return error.BadHerd;
            result.groups[result.n] = .{ .species = sp, .count = try read.integer(u16, p.value_ptr.*) };
            result.n += 1;
        }
        try result.validate();
        return result;
    }

    pub fn jsonStringify(self: *const Herd, js: anytype) !void {
        try js.beginObject();
        for (self.items()) |row| {
            try js.objectField(@tagName(row.species));
            try js.write(row.count);
        }
        try js.endObject();
    }
};

pub const Options = struct {
    start_cell: ?Cell = null,
    goal_cell: ?Cell = null,
    island: enum { generated, summit } = .generated,
    stock: bool = false,
    summit_least: f64 = 30,
    stray: Species = .quetzalcoatlus,
    name: [96]u8 = @splat(0),
    stray_from: f64 = 170,
    stray_to: f64 = 260,
    darts: u8 = 4,
    spare_rounds: u8 = 55,
    animal: Species = .tyrannosaurus,
    livestock: enum { pig, goat } = .pig,
    hunger: f64 = 0,

    pub fn init(def: list.Definition) Options {
        const standard = def.seed == def.id.definition().seed and def.size == def.id.definition().size;
        const authored = (def.id == .summit or def.id == .ridge) and standard;
        var result = Options{
            // 0.3.1 placed the player at the waterline on the original
            // search island. Keep generated and edited starts independent.
            .start_cell = switch (def.id) {
                .summit => if (authored) def.spawn else null,
                .stray => if (standard) .{ 96, 10 } else null,
                else => def.spawn,
            },
            .goal_cell = if (authored) def.goal_cell else null,
            .island = if (authored) .summit else .generated,
            .stock = def.stock,
            .hunger = if (def.id == .pig) 0.25 else 0,
        };
        @memcpy(result.name[0..7], "Jessica");
        return result;
    }

    pub fn label(self: *const Options) Text {
        return std.mem.sliceTo(&self.name, 0);
    }

    pub fn validate(self: *const Options, id: Id, size: u32) !void {
        if (id == .none) return error.InvalidScenario;
        if (self.island == .summit and ((id != .summit and id != .ridge) or size != 192)) return error.SummitNeedsMediumIsland;
        if (self.goal_cell != null and id != .summit and id != .stray) return error.FlagMissionRequired;
        for ([_]?Cell{ self.start_cell, self.goal_cell }) |opt| if (opt) |c| {
            if (c[0] >= size or c[1] >= size) return error.InvalidScenarioCell;
        };
        if (!(self.summit_least >= 0 and self.summit_least <= 1800)) return error.BadSummitHeight;
        if (!(self.stray_from >= 0 and self.stray_to >= self.stray_from and self.stray_to <= 8192)) return error.BadStrayDistance;
        if (self.darts > dart_limit) return error.TooManyDarts;
        if (self.stray == .other or self.animal == .other) return error.UnknownSpecies;
        if (!@import("../../dinosaurs/ecology.zig").validName(self.label()) or std.mem.trim(u8, self.label(), " ").len == 0) return error.BadStrayName;
        if (!(self.hunger >= 0 and self.hunger <= 1)) return error.InvalidHunger;
    }

    fn cell(node: Json) !?Cell {
        const values = try read.array(node);
        if (values.len == 0) return null;
        if (values.len != 2) return error.InvalidScenarioCell;
        return .{ try read.integer(u16, values[0]), try read.integer(u16, values[1]) };
    }

    pub fn parse(node: Json, def: list.Definition) !Options {
        const id = def.id;
        var result = init(def);
        if (node != .object) return error.ExpectedObject;
        var it = node.object.iterator();
        while (it.next()) |item| {
            const v = item.value_ptr.*;
            const k = item.key_ptr.*;
            const is = std.mem.eql;
            if (is(u8, k, "start_cell")) {
                result.start_cell = try cell(v);
            } else if ((id == .summit or id == .stray) and is(u8, k, "goal_cell")) {
                result.goal_cell = try cell(v);
            } else if ((id == .summit or id == .stray or id == .rex) and is(u8, k, "stock")) {
                result.stock = try read.boolean(v);
            } else if (id == .summit and is(u8, k, "island")) {
                result.island = std.meta.stringToEnum(@TypeOf(result.island), try read.text(v)) orelse return error.InvalidIslandSource;
            } else if (id == .summit and is(u8, k, "summit_least")) {
                result.summit_least = try read.number(v);
            } else if (id == .stray and is(u8, k, "stray")) {
                result.stray = try read.animal(v);
            } else if (id == .stray and is(u8, k, "name")) {
                const name = try read.text(v);
                if (!@import("../../dinosaurs/ecology.zig").validName(name)) return error.BadStrayName;
                @memset(&result.name, 0);
                @memcpy(result.name[0..name.len], name);
            } else if (id == .stray and is(u8, k, "stray_from")) {
                result.stray_from = try read.number(v);
            } else if (id == .stray and is(u8, k, "stray_to")) {
                result.stray_to = try read.number(v);
            } else if (id == .stray and is(u8, k, "darts")) {
                result.darts = try read.integer(u8, v);
            } else if (id == .cull and is(u8, k, "spare_rounds")) {
                result.spare_rounds = try read.integer(u8, v);
            } else if (id == .rex and is(u8, k, "animal")) {
                result.animal = try read.animal(v);
            } else if (id == .pig and is(u8, k, "animal")) {
                result.livestock = std.meta.stringToEnum(@TypeOf(result.livestock), try read.text(v)) orelse return error.UnknownLivestock;
            } else if ((id == .rex or id == .pig or id == .cull) and is(u8, k, "hunger")) {
                result.hunger = try read.number(v);
            } else return error.UnknownMissionField;
        }
        try result.validate(id, def.size);
        return result;
    }

    pub fn fields(self: *const Options, id: Id) Fields {
        return .{ .v = self, .id = id };
    }

    const Fields = struct {
        v: *const Options,
        id: Id,

        pub fn jsonStringify(self: Fields, js: anytype) !void {
            const cfg = self.v;
            try js.beginObject();
            try js.objectField("start_cell");
            if (cfg.start_cell) |at| try js.write(at) else try js.write(&[_]u16{});
            if (self.id == .summit or self.id == .stray) {
                try js.objectField("goal_cell");
                if (cfg.goal_cell) |at| try js.write(at) else try js.write(&[_]u16{});
            }
            if (self.id == .summit or self.id == .stray or self.id == .rex) {
                try js.objectField("stock");
                try js.write(cfg.stock);
            }
            switch (self.id) {
                .summit => {
                    try js.objectField("island");
                    try js.write(@tagName(cfg.island));
                    try js.objectField("summit_least");
                    try js.write(cfg.summit_least);
                },
                .stray => {
                    try js.objectField("stray");
                    try js.write(@tagName(cfg.stray));
                    try js.objectField("name");
                    try js.write(cfg.label());
                    inline for (.{ "stray_from", "stray_to", "darts" }) |k| {
                        try js.objectField(k);
                        try js.write(@field(cfg, k));
                    }
                },
                .cull, .rex, .pig => {
                    if (self.id == .cull) {
                        try js.objectField("spare_rounds");
                        try js.write(cfg.spare_rounds);
                    } else {
                        try js.objectField("animal");
                        if (self.id == .pig) try js.write(@tagName(cfg.livestock)) else try js.write(@tagName(cfg.animal));
                    }
                    try js.objectField("hunger");
                    try js.write(cfg.hunger);
                },
                // Ridge Lift's course and wind are fixed: only the start moves.
                .ridge => {},
                else => unreachable,
            }
            try js.endObject();
        }
    };
};
