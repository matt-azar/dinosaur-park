//! The simulation borrows sections from the checkpoint for its whole lifetime.
//! Stage another park between frames, while all synchronous jobs are idle.
//! A rejected candidate leaves even the original guest routes and queues live.
const std = @import("std");
const park = @import("park");
const sim = @import("../../game/simulation/simulation.zig");
const format = @import("../../saves/format.zig");
const slots = @import("../../saves/slots.zig");
const Allocator = std.mem.Allocator;

pub const Session = struct {
    source: []u8,
    world: sim.Simulation,

    /// On success take ownership of bytes. The caller owns the native world's
    /// lifetime and starts the worker pool only once, even across reloads.
    pub fn init(alloc: Allocator, bytes: []u8) !Session {
        const capture = try format.Capture.parse(bytes);
        if (capture.kind == .legacy) return error.CaptureRequired;
        if (@import("../../web/edition.zig").browser) {
            var map = std.Io.Reader.fixed(capture.map);
            const header = try map.takeStruct(@import("../../world/world.zig").Header, .little);
            try header.check(capture.map.len);
            if (!@import("../../web/edition.zig").playable(header.n)) return error.DesktopIsland;
        }
        try sim.loadMap(capture, alloc);
        return .{ .source = bytes, .world = try sim.Simulation.init(capture, alloc) };
    }

    pub fn deinit(self: *Session) void {
        const alloc = self.world.allocator;
        self.world.deinit();
        alloc.free(self.source);
    }

    pub fn summary(self: *const Session) slots.Summary {
        return .{
            .cells = @intCast(park.world.get().map.n),
            .guests = @intCast(self.world.visitors.kernel.table.used),
            .animals = @intCast(self.world.population.?.registry.count(.dinosaur)),
        };
    }

    pub fn load(self: *Session, store: slots.Store, row: slots.Info) !void {
        const bytes = try store.read(row);
        errdefer store.alloc.free(bytes);
        const held = try suspendWorld(store.alloc);
        defer restoreWorld(store.alloc, held);
        const next = try Session.init(store.alloc, bytes);
        // Both herds point at the same native address. Dispose of the old
        // simulation with its own rows installed before publishing the new one.
        std.mem.swap(park.world.World, park.world.get(), held);
        self.deinit();
        self.* = next;
    }

    /// Import validates every section with the real simulation loader. The
    /// original file stays untouched and the live park stays selected.
    pub fn importSave(store: slots.Store, path: []const u8) !slots.Info {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(store.io, path, store.alloc, .limited(format.max_bytes));
        defer store.alloc.free(bytes);
        if (!std.mem.startsWith(u8, bytes, "DPSAVE")) return error.NotASave;
        const held = try suspendWorld(store.alloc);
        defer restoreWorld(store.alloc, held);
        var candidate = try Session.init(store.alloc, bytes);
        defer candidate.world.deinit();
        if (candidate.world.scenario.mission() or candidate.world.scenario.status == .editing) return error.ScenarioSaveDisabled;
        var name: [slots.name_limit]u8 = undefined;
        return store.put(store.newId(), 0, .manual, null, importTitle(path, &name), candidate.summary(), bytes);
    }

    pub fn exportSave(store: slots.Store, row: slots.Info, path: []u8) ![]const u8 {
        const bytes = try store.read(row);
        defer store.alloc.free(bytes);
        var directory = try store.dir.createDirPathOpen(store.io, "exports", .{});
        defer directory.close(store.io);
        var buf: [32]u8 = undefined;
        const base = exportStem(row, &buf);
        var index: usize = if (row.kind == .manual and reserved(base)) 2 else 1;
        while (true) : (index += 1) {
            const file = if (index == 1) try std.fmt.bufPrint(path, "{s}.dinopark.save", .{base}) else try std.fmt.bufPrint(path, "{s}-{d}.dinopark.save", .{ base, index });
            @import("../../saves/save.zig").create(directory, store.io, file, bytes) catch |err| switch (err) {
                error.PathAlreadyExists => continue,
                else => return err,
            };
            return file;
        }
    }

    fn suspendWorld(alloc: Allocator) !*park.world.World {
        const held = try alloc.create(park.world.World);
        const current = park.world.get();
        held.* = current.*;
        current.map.init();
        current.animals.init();
        return held;
    }

    fn restoreWorld(alloc: Allocator, held: *park.world.World) void {
        const current = park.world.get();
        current.animals.deinit();
        current.map.deinit();
        current.* = held.*;
        alloc.destroy(held);
    }
};

// Export the portable checkpoint untouched. Only this suggested filename
// uses the old lowercase, hyphenated convention. The private slots retain
// their stable identities and their original manual titles.
fn exportStem(row: slots.Info, buf: *[32]u8) []const u8 {
    switch (row.kind) {
        .auto => return "autosave",
        .quick => return "quick",
        .exit => return "last-visit",
        .manual => {},
    }
    var n: usize = 0;
    for (row.name()) |ch| {
        if (std.ascii.isAlphanumeric(ch)) {
            buf[n] = std.ascii.toLower(ch);
        } else if (n > 0 and buf[n - 1] != '-') {
            buf[n] = '-';
        } else continue;
        n += 1;
        if (n == buf.len) break;
    }
    if (n > 0 and buf[n - 1] == '-') n -= 1;
    return if (n == 0) "save" else buf[0..n];
}

fn reserved(stem: []const u8) bool {
    for ([_][]const u8{ "quick", "autosave", "auto1", "auto2", "auto3", "last-visit", "con", "prn", "aux", "nul" }) |name| {
        if (std.mem.eql(u8, stem, name)) return true;
    }
    return stem.len == 4 and std.ascii.isDigit(stem[3]) and (std.mem.eql(u8, stem[0..3], "com") or std.mem.eql(u8, stem[0..3], "lpt"));
}

// A raw checkpoint has no directory record. Keep names of existing .save
// files and turn a .dinopark.save slug back into readable words.
fn importTitle(path: []const u8, buf: *[slots.name_limit]u8) []const u8 {
    const stem = std.fs.path.stem(path);
    const suffix = ".dinopark";
    if (!std.ascii.endsWithIgnoreCase(stem, suffix)) return stem;
    const base = stem[0 .. stem.len - suffix.len];
    if (std.mem.eql(u8, base, "quick")) return "Quick save";
    if (std.mem.eql(u8, base, "autosave") or std.mem.eql(u8, base, "last-visit")) return slots.default_name;
    if (base.len > buf.len) return base;
    var first = true;
    for (base, 0..) |c, i| {
        buf[i] = if (c == '-') ' ' else if (first) std.ascii.toUpper(c) else c;
        first = c == '-';
    }
    if (std.mem.startsWith(u8, base, "my-park") and (base.len == 7 or base[7] == '-')) buf[3] = 'p';
    return buf[0..base.len];
}
