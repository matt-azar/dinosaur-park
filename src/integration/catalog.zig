//! Standalone catalog. The same validated tables back new parks, tools and
//! content packs. Keep identifiers stable across exports and save versions.
const std = @import("std");
const resources = @import("resources.zig");
const research = @import("content").research;
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub const source = @import("content").file("game.json");
pub const asset_name = "data/game.json";
pub const max_bytes = 1024 * 1024;
pub const Settings = @import("settings.zig").Settings;
pub const Species = @import("content").species.Species;
pub const Building = @import("content").building.Building;
pub const Service = @import("content").building.Service;
pub const Mode = enum(u8) { park = 1, reserve = 4, mission = 8 };
pub const Table = enum { species, building, site, paleo, tech, objective, rule };

pub const Data = struct {
    version: u16,
    species: []const Species,
    buildings: []const Building,
    dig_sites: []const research.Site,
    paleo: []const research.Paleo,
    tech: []const research.Tech,
    objectives: []const research.Objective,
    rules: []const research.Rule,
    settings: Settings,

    fn validate(self: *const Data) !void {
        if (self.version != 1) return error.UnknownCatalogVersion;
        try self.settings.validate();
        var species_ids: [256]Text = undefined;
        var building_ids: [512]Text = undefined;
        const sp = try validateRows(self.species, &species_ids);
        const bd = try validateRows(self.buildings, &building_ids);
        for (self.buildings) |*building| try building.validateCell(self.settings.cell);
        try research.validate(self.dig_sites, self.paleo, self.tech, self.objectives, self.rules, sp, bd);
    }

    fn validateRows(rows: anytype, ids: []Text) ![]const Text {
        if (rows.len == 0 or rows.len > ids.len) return error.InvalidTableSize;
        for (rows, 0..) |*row, i| {
            if (!research.validId(row.id)) return error.InvalidCatalogId;
            for (ids[0..i]) |previous| if (std.mem.eql(u8, previous, row.id)) return error.DuplicateCatalogId;
            ids[i] = row.id;
            try row.validate();
        }
        return ids[0..rows.len];
    }

    pub fn speciesById(self: *const Data, id: Text) ?*const Species {
        return find(Species, self.species, id);
    }

    pub fn buildingById(self: *const Data, id: Text) ?*const Building {
        return find(Building, self.buildings, id);
    }

    pub fn has(self: *const Data, mode: Mode, rule: Text) bool {
        const row = find(research.Rule, self.rules, rule) orelse return false;
        return row.modes & @backingInt(mode) != 0;
    }

    pub fn describe(self: *const Data, table: Table, id: Text, out: *std.Io.Writer) !void {
        switch (table) {
            .species => try show(Species, self.species, id, out),
            .building => try show(Building, self.buildings, id, out),
            .site => try show(research.Site, self.dig_sites, id, out),
            .paleo => try show(research.Paleo, self.paleo, id, out),
            .tech => try show(research.Tech, self.tech, id, out),
            .objective => try show(research.Objective, self.objectives, id, out),
            .rule => try show(research.Rule, self.rules, id, out),
        }
    }
};

fn find(comptime T: type, rows: []const T, id: Text) ?*const T {
    for (rows) |*row| if (std.mem.eql(u8, row.id, id)) return row;
    return null;
}

fn show(comptime T: type, rows: []const T, id: Text, out: *std.Io.Writer) !void {
    const row = find(T, rows, id) orelse return error.UnknownCatalogId;
    try std.json.Stringify.value(row, .{ .emit_null_optional_fields = false }, out);
    try out.writeByte('\n');
}

pub const Catalog = struct {
    parsed: std.json.Parsed(Data),
    digest: [32]u8,
    document: Text,

    /// All strings and arrays belong to this catalog, even if the input pack
    /// or JSON file is released immediately after this call.
    pub fn parse(allocator: Allocator, bytes: Text) !Catalog {
        if (bytes.len == 0 or bytes.len > max_bytes) return error.InvalidCatalogSize;
        const parsed = try std.json.parseFromSlice(Data, allocator, bytes, .{ .allocate = .alloc_always, .max_value_len = 8192 });
        errdefer parsed.deinit();
        try parsed.value.validate();
        // Older saves carry their own catalog. The billboards Matt removed on
        // 2026-12-21 stand there as props that cost and do nothing.
        for (parsed.value.buildings) |*b| if (b.kind == .billboard) {
            const old = @constCast(b); // the arena above owns every row
            old.upkeep = 0;
            old.desc = "An old billboard. It no longer brings guests.";
        };
        var sha: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(bytes, &sha, .{});
        return .{ .parsed = parsed, .digest = sha, .document = try parsed.arena.allocator().dupe(u8, bytes) };
    }

    pub fn defaults(allocator: Allocator) !Catalog {
        return parse(allocator, source);
    }

    pub fn open(allocator: Allocator, io: std.Io, path: Text) !Catalog {
        if (std.mem.eql(u8, path, "default")) return defaults(allocator);
        if (std.ascii.endsWithIgnoreCase(path, ".json")) {
            const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_bytes));
            defer allocator.free(bytes);
            return parse(allocator, bytes);
        }
        var store = try resources.Store.open(allocator, io, path);
        defer store.deinit();
        return fromPack(allocator, &store);
    }

    pub fn fromPack(allocator: Allocator, store: *const resources.Store) !Catalog {
        var result = try parse(allocator, try store.get(asset_name, .data));
        errdefer result.deinit();
        for (result.data().species) |sp| {
            var name: [resources.max_name]u8 = undefined;
            _ = try store.get(try std.fmt.bufPrint(&name, "assets/models/{s}.glb", .{sp.model}), .model);
            inline for (.{ "albedo", "normal", "orm" }) |texture| {
                _ = try store.get(try std.fmt.bufPrint(&name, "assets/models/{s}_{s}.png", .{ sp.model, texture }), .image);
            }
        }
        return result;
    }

    pub fn data(self: *const Catalog) *const Data {
        return &self.parsed.value;
    }

    pub fn deinit(self: *Catalog) void {
        self.parsed.deinit();
        self.* = undefined;
    }
};

test {
    _ = @import("catalog_test.zig");
}
