//! The simulation borrows sections from the checkpoint for its whole lifetime.
//! Stage another park between frames, while all synchronous jobs are idle.
//! A rejected candidate leaves even the original guest routes and queues live.
const std = @import("std");
const park = @import("park");
const sim = @import("../../game/simulation/simulation.zig");
const format = @import("../../saves/format.zig");
const slots = @import("../../saves/slots.zig");
const portable = @import("../../saves/portable.zig");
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
            .details = if (self.world.economy) |*books| .{
                .day = if (self.world.isReserve()) @import("../../game/survival/reserve.zig").day(&self.world) else books.day,
                .cash = books.cash,
                .reserve = self.world.isReserve(),
            } else null,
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
        return store.putImported(path, candidate.summary(), bytes);
    }

    /// The desktop file chooser has already asked about replacing the exact
    /// path it returned. Never overwrite a different, auto-suffixed path.
    /// Reading by generation here also rejects a stale selection.
    pub fn exportSelected(store: slots.Store, row: slots.Info, selected: []const u8) !void {
        if (selected.len == 0) return error.InvalidArguments;
        const bytes = try store.read(row);
        defer store.alloc.free(bytes);
        const dir = std.Io.Dir.cwd();
        if (!std.ascii.endsWithIgnoreCase(selected, ".save")) {
            const suffix = if (std.ascii.endsWithIgnoreCase(selected, ".dinopark")) @as([]const u8, ".save") else ".dinopark.save";
            const path = try std.mem.concat(store.alloc, u8, &.{ selected, suffix });
            defer store.alloc.free(path);
            return @import("../../saves/save.zig").create(dir, store.io, path, bytes);
        }
        var file = try dir.createFileAtomic(store.io, selected, .{ .replace = true });
        defer file.deinit(store.io);
        try file.file.writeStreamingAll(store.io, bytes);
        try file.file.sync(store.io);
        try file.replace(store.io);
    }

    pub fn exportSave(store: slots.Store, row: slots.Info, path: []u8) ![]const u8 {
        const bytes = try store.read(row);
        defer store.alloc.free(bytes);
        var directory = try store.dir.createDirPathOpen(store.io, "exports", .{});
        defer directory.close(store.io);
        var buf: [32]u8 = undefined;
        const base = portable.exportStem(row, &buf);
        var index: usize = if (row.kind == .manual and portable.reserved(base)) 2 else 1;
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
