//! Developer tools keep a readable brief and rules beside each optional
//! island checkpoint. Browsing or cloning a design never loads a second
//! world, enters a save slot, or alters the active game's map.
const std = @import("std");
const data = @import("designs_data.zig");
const levels = @import("../../game/missions/scenario.zig");
const custom = levels.custom;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Session = @import("../../presentation/platform/session.zig").Session;
const Dir = std.Io.Dir;
const Io = std.Io;
const Text = []const u8;
const print = std.fmt.bufPrint;
const Path = [64]u8;
const Ext = enum { island, json };

pub const Key = struct {
    id: levels.Id,
    variant: u32 = 0,

    // Only an existing template and a number can determine a path. Titles,
    // notes and file contents never supply path components.
    pub fn name(self: Key, extension: Ext, buf: *Path) !Text {
        if (self.id == .none) return error.UnknownScenario;
        if (self.variant == 0) return print(buf, "{s}.{s}", .{ @tagName(self.id), @tagName(extension) });
        return print(buf, "{s}.{d}.{s}", .{ @tagName(self.id), self.variant, @tagName(extension) });
    }

    fn parse(path: Text) ?Key {
        var parts = std.mem.splitScalar(u8, path, '.');
        const id = std.meta.stringToEnum(levels.Id, parts.first()) orelse return null;
        const n = std.fmt.parseInt(u32, parts.next() orelse return null, 10) catch return null;
        if (n == 0) return null;
        const result = Key{ .id = id, .variant = n };
        var buf: Path = undefined;
        return if (std.mem.eql(u8, path, result.name(.json, &buf) catch return null)) result else null;
    }

    fn exists(self: Key, folder: Dir, io: Io, ext: Ext) !bool {
        var buf: Path = undefined;
        folder.access(io, try self.name(ext, &buf), .{}) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        return true;
    }
};

// Notes belong to the author's document only. They never enter a player's
// pause screen, save, or simulation state.
pub const Draft = struct {
    spec: custom.Spec,
    notes: [400]u8 = @splat(0),
    // Set aside the last saved island without deleting it. Saving a
    // replacement map makes that the active island again.
    use_island: bool = true,

    pub fn init(id: levels.Id) Draft {
        return .{ .spec = custom.Spec.init(id) };
    }

    pub fn serialize(self: *const Draft, a: std.mem.Allocator, key: Key) !Text {
        try self.spec.validate(key.id);
        const doc = Document{
            .base = key.id,
            .variant = key.variant,
            .title = self.spec.text(.title),
            .goal = self.spec.text(.goal),
            .brief = self.spec.text(.brief),
            .notes = custom.read(&self.notes),
            .rules = self.spec.rules,
            .use_island = self.use_island,
            .data = try data.Sections.from(a, self, key.id),
        };
        const bytes = try std.json.Stringify.valueAlloc(a, doc, .{ .whitespace = .indent_2, .emit_null_optional_fields = false });
        if (bytes.len > data.file_limit) return error.DesignTooLarge;
        return bytes;
    }

    fn write(self: *const Draft, folder: Dir, io: Io, key: Key, replace: bool) !void {
        var arena = std.heap.ArenaAllocator.init(data.memory);
        defer arena.deinit();
        const bytes = try self.serialize(arena.allocator(), key);
        try atomic(folder, io, key, .json, bytes, replace);
    }
};

const Document = struct {
    version: u8 = 1,
    base: levels.Id,
    variant: u32,
    title: Text,
    goal: Text,
    brief: Text,
    notes: Text = "",
    rules: custom.Rules,
    use_island: bool = true,
    data: data.Sections = .{},

    fn read(folder: Dir, io: Io, key: Key) !Draft {
        var name: Path = undefined;
        var arena = std.heap.ArenaAllocator.init(data.memory);
        defer arena.deinit();
        const a = arena.allocator();
        const source = try folder.readFileAlloc(io, try key.name(.json, &name), a, .limited(data.file_limit));
        // Zig's generic reader also accepts arrays as strings, and strings
        // as numbers. External design files follow the same strict types
        // as the form so those coercions never become scenario data.
        var json = try std.json.parseFromSliceLeaky(std.json.Value, a, source, .{});
        if (json != .object) return error.WrongDesign;
        for ([_]Text{ "base", "title", "goal", "brief", "lesson", "notes" }) |field| {
            if (json.object.get(field)) |v| if (v != .string) return error.ExpectedString;
        }
        for ([_]Text{ "version", "variant" }) |field| {
            if (json.object.get(field)) |v| if (v != .integer) return error.ExpectedInteger;
        }
        const rules_node = json.object.get("rules") orelse return error.MissingField;
        if (rules_node != .object) return error.ExpectedObject;
        var it = rules_node.object.iterator();
        while (it.next()) |row| if (row.value_ptr.* != .integer) return error.ExpectedInteger;
        legacy(&json);
        const doc = try std.json.parseFromValueLeaky(Document, a, json, .{});
        if (doc.version != 1 or doc.base != key.id or doc.variant != key.variant) return error.WrongDesign;
        var draft = Draft{ .spec = .{ .rules = doc.rules }, .use_island = doc.use_island };
        inline for (std.enums.values(custom.Field)) |f| try custom.assign(draft.spec.bytes(f), @field(doc, @tagName(f)));
        try custom.assign(&draft.notes, doc.notes);
        try doc.data.read(&draft, key.id);
        try draft.spec.validate(key.id);
        return draft;
    }
};

// Mission designs written before the exercises were removed (2026-12-20)
// carry an empty lesson and zero exercise rules. Drop exactly those so the
// document still reads. Any other value is still an unknown field.
fn legacy(json: *std.json.Value) void {
    if (json.object.get("lesson")) |v| if (v.string.len == 0) {
        _ = json.object.orderedRemove("lesson");
    };
    const rules = json.object.getPtr("rules") orelse return;
    for ([_]Text{ "money", "fee", "days", "profit", "riders", "hold", "stars", "reviews", "debt", "deaths", "loose" }) |key| {
        if (rules.object.get(key)) |v| if (v.integer == 0) {
            _ = rules.object.orderedRemove(key);
        };
    }
}

fn atomic(folder: Dir, io: Io, key: Key, ext: Ext, bytes: Text, replace: bool) !void {
    var buf: Path = undefined;
    var f = try folder.createFileAtomic(io, try key.name(ext, &buf), .{ .replace = replace });
    defer f.deinit(io);
    try f.file.writeStreamingAll(io, bytes);
    try f.file.sync(io);
    if (replace) try f.replace(io) else try f.link(io);
}

pub fn store(dir: Dir, io: Io, w: *Sim) !void {
    const st = &w.scenario;
    if (st.status != .editing) return error.ScenarioEditorRequired;
    const key = Key{ .id = st.id, .variant = st.variant };
    const folder = try dir.createDirPathOpen(io, "designs", .{});
    defer folder.close(io);
    const file = try key.exists(folder, io, .json);
    if (key.variant != 0 and !file) return error.WrongDesign;
    var draft = if (file) try Document.read(folder, io, key) else Draft.init(key.id);
    draft.use_island = true;
    // Mirror the map markers in the readable design. Clearing either cell
    // in Data later asks the mission to choose it on the same terrain.
    const n: i32 = @intCast(st.definition().size);
    var cfg = st.options();
    cfg.start_cell = .{ @intCast(@rem(st.spawn, n)), @intCast(@divTrunc(st.spawn, n)) };
    if (st.goal >= 0) cfg.goal_cell = .{ @intCast(@rem(st.goal, n)), @intCast(@divTrunc(st.goal, n)) };
    draft.spec.extra.options = cfg;
    try draft.spec.validate(key.id);
    st.spec = draft.spec;
    const bytes = try w.checkpoint(w.allocator);
    defer w.allocator.free(bytes);
    try atomic(folder, io, key, .island, bytes, true);
    try draft.write(folder, io, key, true);
}

pub fn draftFor(dir: Dir, io: Io, key: Key) !Draft {
    if (key.id == .none) return error.UnknownScenario;
    const folder = dir.openDir(io, "designs", .{}) catch |err| {
        if (err == error.FileNotFound and key.variant == 0) return Draft.init(key.id);
        return err;
    };
    defer folder.close(io);
    return Document.read(folder, io, key) catch |err| {
        if (err == error.FileNotFound and key.variant == 0) return Draft.init(key.id);
        return err;
    };
}

pub fn save(dir: Dir, io: Io, key: Key, draft: *const Draft) !void {
    const folder = try dir.createDirPathOpen(io, "designs", .{});
    defer folder.close(io);
    try draft.write(folder, io, key, true);
}

pub fn copy(dir: Dir, io: Io, source: Key, draft: *const Draft) !Key {
    const folder = try dir.createDirPathOpen(io, "designs", .{});
    defer folder.close(io);
    var target = Key{ .id = source.id, .variant = 1 };
    while (try target.exists(folder, io, .json) or try target.exists(folder, io, .island)) {
        target.variant = try std.math.add(u32, target.variant, 1);
    }
    // Publish the JSON last so a partially copied island is never listed.
    var from: Path = undefined;
    var to: Path = undefined;
    const dest = try target.name(.island, &to);
    const layout = try source.exists(folder, io, .island);
    if (layout) try folder.copyFile(try source.name(.island, &from), folder, dest, io, .{ .replace = false });
    errdefer if (layout) folder.deleteFile(io, dest) catch {};
    try draft.write(folder, io, target, false);
    return target;
}

pub fn revert(dir: Dir, io: Io, key: Key) !void {
    const folder = try dir.openDir(io, "designs", .{});
    defer folder.close(io);
    var buf: Path = undefined;
    for ([_]Ext{ .island, .json }) |ext| {
        folder.deleteFile(io, try key.name(ext, &buf)) catch |err| switch (err) {
            error.FileNotFound => {},
            else => return err,
        };
    }
}

// The chooser keeps only the lines and values it can show. An author
// can keep dozens of missions here without copying their data buffers.
const Summary = struct {
    title: @FieldType(custom.Spec, "title"),
    goal: @FieldType(custom.Spec, "goal"),
    brief: @FieldType(custom.Spec, "brief"),
    rules: custom.Rules,
    size: u32,
    options: ?@import("../../game/missions/scenarios/expedition.zig").Options,
    custom_herd: bool,

    fn of(id: levels.Id, source: *const custom.Spec) Summary {
        return .{ .title = source.title, .goal = source.goal, .brief = source.brief, .rules = source.rules, .size = source.definition(id).size, .options = source.extra.options, .custom_herd = source.extra.herd != null };
    }
    fn init(id: levels.Id) Summary {
        return of(id, &custom.Spec.init(id));
    }
    pub fn text(self: *const Summary, f: custom.Field) Text {
        return switch (f) {
            inline else => |tag| custom.read(&@field(self, @tagName(tag))),
        };
    }
    pub fn definition(self: *const Summary, id: levels.Id) levels.Definition {
        var def = id.definition().*;
        inline for (std.enums.values(custom.Field)) |tag| @field(def, @tagName(tag)) = self.text(tag);
        def.size = self.size;
        return def;
    }
};

pub const Entry = struct {
    key: Key,
    spec: Summary,
    saved: bool,
    island: bool,
    broken: bool = false,

    fn read(folder: Dir, io: Io, key: Key) Entry {
        const map = key.exists(folder, io, .island) catch false;
        const doc = Document.read(folder, io, key) catch |err| {
            const bad = err != error.FileNotFound or key.variant != 0;
            return .{ .key = key, .spec = Summary.init(key.id), .saved = map or bad, .island = map, .broken = bad };
        };
        return .{ .key = key, .spec = Summary.of(key.id, &doc.spec), .saved = true, .island = map };
    }

    fn less(_: void, a: Entry, b: Entry) bool {
        const order = std.ascii.orderIgnoreCase(a.spec.text(.title), b.spec.text(.title));
        if (order != .eq) return order == .lt;
        if (a.key.id != b.key.id) return @backingInt(a.key.id) < @backingInt(b.key.id);
        return a.key.variant < b.key.variant;
    }
};

// Read once on entry and after edits. A single invalid file cannot hide
// neighboring missions, disable the original cards or crash the title.
pub const Index = struct {
    pub const base = levels.list.len;
    rows: [base + 48]Entry = undefined,
    count: usize = 0,
    truncated: bool = false,

    pub fn reset(self: *Index) void {
        self.count = base;
        self.truncated = false;
        for (levels.list, self.rows[0..base]) |d, *entry| entry.* = .{ .key = .{ .id = d.id }, .spec = Summary.init(d.id), .saved = false, .island = false };
    }

    pub fn refresh(self: *Index, profile: ?Dir, io: Io) void {
        self.reset();
        const folder = (profile orelse return).openDir(io, "designs", .{ .iterate = true }) catch return;
        defer folder.close(io);
        for (levels.list, self.rows[0..base]) |d, *entry| entry.* = Entry.read(folder, io, .{ .id = d.id });
        var it = folder.iterate();
        while (it.next(io) catch null) |file| {
            if (file.kind != .file) continue;
            const key = Key.parse(file.name) orelse continue;
            if (self.count == self.rows.len) {
                self.truncated = true;
                break;
            }
            self.rows[self.count] = Entry.read(folder, io, key);
            self.count += 1;
        }
        std.mem.sort(Entry, self.rows[base..self.count], {}, Entry.less);
    }

    pub fn find(self: *const Index, key: Key) ?usize {
        for (self.rows[0..self.count], 0..) |*row, i| if (std.meta.eql(row.key, key)) return i;
        return null;
    }
};

pub fn available(dir: Dir, io: Io, id: levels.Id) bool {
    const folder = dir.openDir(io, "designs", .{}) catch return false;
    defer folder.close(io);
    if (id == .none) return false;
    const row = Entry.read(folder, io, .{ .id = id });
    return row.saved and !row.broken;
}

pub fn open(a: std.mem.Allocator, dir: Dir, io: Io, id: levels.Id, edit: bool) !Session {
    return openVariant(a, dir, io, id, edit, 0);
}

pub fn openVariant(a: std.mem.Allocator, dir: Dir, io: Io, id: levels.Id, edit: bool, variant: u32) !Session {
    const key = Key{ .id = id, .variant = variant };
    const folder = try dir.openDir(io, "designs", .{});
    defer folder.close(io);
    const draft = try draftFor(dir, io, key);
    if (!draft.use_island or !try key.exists(folder, io, .island)) {
        if (!try key.exists(folder, io, .json)) return error.FileNotFound;
        var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(a);
        defer catalog.deinit();
        const land = try levels.startVariant(a, &catalog, id, edit, variant, draft.spec);
        errdefer a.free(land.bytes);
        return .{ .source = land.bytes, .world = try Sim.init(try @import("../../saves/format.zig").Capture.parse(land.bytes), a) };
    }
    var buf: Path = undefined;
    const bytes = try folder.readFileAlloc(io, try key.name(.island, &buf), a, .limited(@import("../../saves/format.zig").max_bytes));
    var session = Session.init(a, bytes) catch |err| {
        a.free(bytes);
        return err;
    };
    errdefer session.deinit();
    const s = &session.world;
    if (s.scenario.id != key.id or s.scenario.status != .editing) return error.WrongDesign;
    // A copy's island can come from any other variant of this template.
    // Rules and text always come from the selected version's latest brief.
    if (s.scenario.definition().size != draft.spec.definition(id).size) return error.IslandSizeConflict;
    s.scenario.variant = variant;
    try @import("../../game/missions/mission_editor.zig").revise(s, draft.spec);
    s.scenario.practice = true;
    if (!edit) try s.submit(.{ .scenario = .playtest });
    return session;
}

test "saved practice copies its island and keeps its edited rules" {
    const t = std.testing;
    const park = @import("park");
    const io = t.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var index = Index{};
    index.refresh(tmp.dir, io);
    try t.expectEqual(levels.list.len, index.count);
    const original = Key{ .id = .summit };
    var draft = try draftFor(tmp.dir, io, original);
    try custom.assign(&draft.spec.title, "Summit at dusk");
    try custom.assign(&draft.notes, "Check the ridge path.");
    try save(tmp.dir, io, original, &draft);
    try t.expect(available(tmp.dir, io, original.id));
    {
        defer park.world.shutdown();
        var editor = try open(t.allocator, tmp.dir, io, original.id, true);
        defer editor.deinit();
        try t.expectEqual(.editing, editor.world.scenario.status);
        try store(tmp.dir, io, &editor.world);
    }
    draft = try draftFor(tmp.dir, io, original);
    try custom.assign(&draft.spec.title, "Wide flag");
    draft.spec.rules.radius = 12;
    const key = try copy(tmp.dir, io, original, &draft);
    try t.expectEqual(1, key.variant);
    try revert(tmp.dir, io, original);
    try t.expect(!available(tmp.dir, io, original.id));
    index.refresh(tmp.dir, io);
    try t.expectEqual(levels.list.len + 1, index.count);
    try t.expect(index.rows[index.find(key).?].island);
    const read = try draftFor(tmp.dir, io, key);
    try t.expectEqualStrings(custom.read(&draft.notes), custom.read(&read.notes));
    defer park.world.shutdown();
    var session = try openVariant(t.allocator, tmp.dir, io, key.id, false, key.variant);
    defer session.deinit();
    const s = &session.world;
    try t.expectEqual(.ready, s.scenario.status);
    try t.expect(s.scenario.practice);
    try t.expectEqual(12, s.scenario.rules().radius);
    try t.expectEqualStrings("Wide flag", s.scenario.definition().title);
    try revert(tmp.dir, io, key);
    index.refresh(tmp.dir, io);
    try t.expectEqual(null, index.find(key));
}

test "a rules-only practice can expire and never changes official time trials" {
    const t = std.testing;
    const park = @import("park");
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var draft = Draft.init(.summit);
    draft.spec.rules.deadline = 1;
    try custom.assign(&draft.spec.title, "Summit sprint");
    const key = try copy(tmp.dir, t.io, .{ .id = .summit }, &draft);
    {
        defer park.world.shutdown();
        var session = try openVariant(t.allocator, tmp.dir, t.io, .summit, false, key.variant);
        defer session.deinit();
        const s = &session.world;
        try t.expect(s.scenario.practice);
        try t.expectEqualStrings("Summit sprint", s.scenario.definition().title);
        try s.submit(.{ .scenario = .begin });
        for (0..@import("../../integration/clock.zig").HZ) |_| try s.step();
        try t.expectEqual(.lost, s.scenario.status);
        try t.expectEqual(.time, s.scenario.reason);
    }
    const official = levels.State{ .id = .summit };
    try t.expect(!official.practice);
    try t.expectEqual(0, official.rules().deadline);
    draft.spec.rules.radius = 0;
    try t.expectError(error.InvalidScenarioRule, save(tmp.dir, t.io, key, &draft));
    const loaded = try draftFor(tmp.dir, t.io, key);
    try t.expectEqual(4, loaded.spec.rules.radius);
}

test "developer sections round trip typed arrays, large seeds and bad external inputs" {
    const t = std.testing;
    var original = Draft.init(.summit);
    var buffer: [data.raw_limit]u8 = undefined;
    for (levels.list) |d| {
        var draft = Draft.init(d.id);
        for (data.Section.listFor(d.id)) |sec| {
            const resolved = try data.source(&draft, d.id, sec, &buffer);
            try data.accept(&draft, d.id, sec, resolved);
        }
        try draft.spec.validate(d.id);
    }
    try data.accept(&original, .summit, .island,
        \\{"seed":18446744073709551615,"cells":192}
    );
    try t.expectEqual(std.math.maxInt(u64), original.spec.extra.seed.?);
    try t.expectError(error.UnsupportedIslandSize, data.accept(&original, .summit, .island,
        \\{"cells":214}
    ));
    try t.expectError(error.InvalidSeed, data.accept(&original, .summit, .island,
        \\{"seed":"42"}
    ));
    try t.expectError(error.InvalidSeed, data.accept(&original, .summit, .island,
        \\{"seed":18446744073709551616}
    ));
    try t.expectError(error.UnknownDesignField, data.accept(&original, .summit, .island,
        \\{"guests":3}
    ));
    try t.expectError(error.ScenarioTextTooLong, data.accept(&original, .summit, .mission, &@as([data.raw_limit + 1]u8, @splat(32))));
    try t.expectEqual(std.math.maxInt(u64), original.spec.extra.seed.?);
    const io = t.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const key = Key{ .id = .summit };
    try save(tmp.dir, io, key, &original);
    const loaded = try draftFor(tmp.dir, io, key);
    try t.expectEqual(std.math.maxInt(u64), loaded.spec.extra.seed.?);
    const folder = try tmp.dir.openDir(io, "designs", .{});
    defer folder.close(io);
    try atomic(folder, io, key, .json,
        \\{"base":"summit","variant":0,"rules":{"radius":"20"}}
    , true);
    try t.expectError(error.ExpectedInteger, draftFor(tmp.dir, io, key));
    // A design saved before the exercises were removed still reads.
    try atomic(folder, io, key, .json,
        \\{"version":1,"base":"summit","variant":0,"title":"Old summit","goal":"Climb.","brief":"Go.","lesson":"","notes":"",
        \\ "rules":{"money":0,"fee":0,"days":0,"profit":0,"riders":0,"hold":0,"stars":0,"reviews":0,"debt":0,"deaths":0,"loose":0,"deadline":0,"survive":0,"radius":6,"pickup":0}}
    , true);
    try t.expectEqual(6, (try draftFor(tmp.dir, io, key)).spec.rules.radius);
    try atomic(folder, io, key, .json,
        \\{"version":1,"base":"summit","variant":0,"title":"Old summit","goal":"Climb.","brief":"Go.",
        \\ "rules":{"money":5,"deadline":0,"survive":0,"radius":6,"pickup":0}}
    , true);
    try t.expectError(error.UnknownField, draftFor(tmp.dir, io, key));
    try atomic(folder, io, key, .json, &@as([data.file_limit + 1]u8, @splat(32)), true);
    try t.expectError(error.StreamTooLong, draftFor(tmp.dir, io, key));
}

test "developer mission copies apply new animals and a typed start to the saved terrain" {
    const t = std.testing;
    const park = @import("park");
    const io = t.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var d = Draft.init(.rex);
    try data.accept(&d, .rex, .mission,
        \\{"stock":false}
    );
    try data.accept(&d, .rex, .herd,
        \\{"thescelosaurus":2}
    );
    const key = try copy(tmp.dir, io, .{ .id = .rex }, &d);
    {
        defer park.world.shutdown();
        var editor = try openVariant(t.allocator, tmp.dir, io, key.id, true, key.variant);
        defer editor.deinit();
        try store(tmp.dir, io, &editor.world);
    }
    d = try draftFor(tmp.dir, io, key);
    try t.expectEqual([2]u16{ 64, 32 }, d.spec.extra.options.?.start_cell.?);
    try data.accept(&d, .rex, .mission,
        \\{"animal":"allosaurus","start_cell":[62,24],"stock":false}
    );
    try data.accept(&d, .rex, .herd,
        \\{"triceratops":4}
    );
    const next = try copy(tmp.dir, io, key, &d);
    {
        defer park.world.shutdown();
        var game = try openVariant(t.allocator, tmp.dir, io, key.id, false, next.variant);
        defer game.deinit();
        const s = &game.world;
        try t.expectEqual(5, @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd).dinosaurs);
        try t.expectEqual(62 + 24 * 128, s.scenario.spawn);
        try s.submit(.{ .scenario = .begin });
        try s.step();
        try levels.validate(s);
    }
    defer park.world.shutdown();
    var original = try openVariant(t.allocator, tmp.dir, io, key.id, false, key.variant);
    defer original.deinit();
    const s = &original.world;
    try t.expectEqual(3, @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd).dinosaurs);
    try t.expectEqual(64 + 32 * 128, s.scenario.spawn);
    try levels.validate(s);
}
