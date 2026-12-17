//! Guest inspector. Keep stable identities across ticks. Party indices and
//! member slots can change whenever another guest leaves the park.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const records = @import("../visitor_records.zig");
const HZ = @import("../clock.zig").HZ;
const Party = records.Party;
const Handle = records.Handle;
const Orbit = @import("camera.zig").Orbit;
const geo = @import("mesh.zig");
const Text = []const u8;

pub const Report = struct {
    stats: records.Summary,
    open: bool,
    guest: ?Guest = null,
};

pub const Guest = struct {
    party: u32,
    party_index: usize = 0,
    handle: ?Handle = null,
    group: Text,
    tourist: bool,
    member: usize,
    size: u8,
    age: Text,
    taste: Text,
    purse: u32,
    ticket: u32,
    spent: u32,
    phase: records.Phase,
    destination: Text,
    seconds: u64,
    species: u16,
    hunger: f32,
    thirst: f32,
    bladder: f32,
    energy: f32,
    rating: f32,
    thought: Text,
    visible: bool,
    position: geo.Vec,

    /// Draw a small amber ring at the selected guest's feet. Riders and
    /// people inside venues keep the camera but have no marker outside.
    pub fn mark(guest: Guest, mesh: *geo.Mesh) !void {
        if (!guest.visible) return;
        const center = geo.add(guest.position, .{ 0, 0.085, 0 });
        const pieces = 16;
        const angle = std.math.tau / @as(f32, pieces);
        var last = geo.add(center, .{ 0.54, 0, 0 });
        for (1..pieces + 1) |i| {
            const yaw = angle * @as(f32, @floatFromInt(i));
            const next = geo.local(center, yaw, .{ 0.54, 0, 0 });
            try mesh.tube(last, next, 0.036, 0.036, 4, if (i % 4 == 0) 0xfff0d0 else 0xffb936);
            last = next;
        }
    }
};

fn destination(world: anytype, party: *const Party) Text {
    if (party.exiting()) return "PARK EXIT";
    if (party.goal.lot != 0) {
        const row = world.buildings.get(party.goal.lot) orelse return "VENUE REMOVED";
        return row.definition(world.catalog.?.data()).name;
    }
    if (party.goal.cell < 0) return "NEXT STOP";
    return if (party.goal.service == .view) "DINOSAUR VIEW" else @tagName(party.goal.service);
}

fn seconds(party: *const Party, now: u64) u64 {
    return switch (party.phase) {
        .queuing => (now -| party.queued) / HZ,
        .serving, .riding => (party.due -| now + (HZ - 1)) / HZ,
        else => (now -| party.joined) / HZ,
    };
}

const Focus = struct { index: usize, member: usize };

pub const Inspector = struct {
    return_to: Orbit,
    party_id: u32 = 0,
    handle: ?Handle = null,
    following: bool = false,

    pub fn init(orbit: *Orbit) Inspector {
        const previous = orbit.*;
        orbit.follow = null;
        return .{ .return_to = previous };
    }

    /// Admission order is increasing by ID. If the selected party left,
    /// pick its successor. Never reinterpret a reused slot as the old guest.
    fn sync(self: *Inspector, parties: []const Party) ?Focus {
        if (parties.len == 0) {
            self.party_id = 0;
            self.handle = null;
            self.following = false;
            return null;
        }
        var lo: usize = 0;
        var hi = parties.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (parties[mid].id < self.party_id) lo = mid + 1 else hi = mid;
        }
        const i = if (lo == parties.len) 0 else lo;
        const p = &parties[i];
        const member = if (p.id == self.party_id and self.handle != null) p.idAt(self.handle.?) orelse 0 else 0;
        self.party_id = p.id;
        self.handle = p.members[member].handle;
        return .{ .index = i, .member = member };
    }

    pub fn cycle(self: *Inspector, parties: []const Party, backwards: bool) void {
        const focus = self.sync(parties) orelse return;
        const i = (focus.index + if (backwards) parties.len - 1 else 1) % parties.len;
        self.party_id = parties[i].id;
        self.handle = parties[i].leader();
    }

    pub fn nextGuest(self: *Inspector, parties: []const Party) void {
        const focus = self.sync(parties) orelse return;
        const p = &parties[focus.index];
        self.handle = p.members[(focus.member + 1) % p.size].handle;
    }

    pub fn report(self: *Inspector, world: anytype) Report {
        var result = Report{ .stats = world.visits.stats, .open = world.buildings.open };
        const parties = world.visits.parties.items;
        const focus = self.sync(parties) orelse return result;
        const p = &parties[focus.index];
        const person = &p.members[focus.member];
        const i = person.handle.index;
        const row = world.visitors.kernel.d[i * g.ROW ..][0..g.ROW];
        const position = @import("residents.zig").guestPosition(row, world.time.alpha());
        result.guest = .{
            .party = p.id,
            .party_index = focus.index,
            .handle = person.handle,
            .group = @tagName(p.kind),
            .tourist = p.tourist,
            .member = focus.member,
            .size = p.size,
            .age = @tagName(person.age),
            .taste = @tagName(person.taste),
            .purse = p.purse,
            .ticket = person.ticket,
            .spent = person.spent,
            .phase = p.phase,
            .destination = destination(world, p),
            .seconds = seconds(p, world.time.tick),
            .species = p.observed(),
            .hunger = @floatCast(row[g.HUNGER]),
            .thirst = @floatCast(row[g.THIRST]),
            .bladder = @floatCast(row[g.BLADDER]),
            .energy = @floatCast(row[g.ENERGY]),
            .rating = @floatCast(person.rating),
            .thought = person.mood.primary(),
            .visible = position != null,
            .position = position orelse .{ @floatCast(row[g.SX]), @floatCast(row[g.SY]), @floatCast(row[g.SZ]) },
        };
        return result;
    }

    pub fn track(self: *Inspector, orbit: *Orbit, guest: Guest) void {
        if (!self.following) {
            orbit.distance = 10;
            orbit.pitch = 0.65;
            self.following = true;
        }
        orbit.target = geo.add(guest.position, .{ 0, 0.95, 0 });
    }
};

fn exampleParty(id: u32) Party {
    var p = Party{
        .id = id,
        .kind = .couple,
        .tourist = false,
        .size = 2,
        .purse = 100,
        .budget = 150,
        .joined = 150,
        .through = 600,
        .entrance = 10,
    };
    for (p.members[0..p.size], 0..) |*person, i| person.handle = .{ .kind = .guest, .index = @intCast(i), .generation = id };
    return p;
}

test "guest inspector preserves identities across departures and selects new arrivals after an empty park" {
    const t = std.testing;
    var orbit = Orbit{ .target = .{ 0, 0, 0 }, .distance = 46, .extent = 256, .follow = 1 };
    const before = orbit;
    var panel = Inspector.init(&orbit);
    try t.expectEqual(null, orbit.follow);
    try t.expectEqual(before, panel.return_to);
    var parties = [_]Party{ exampleParty(4), exampleParty(6), exampleParty(13) };
    panel.cycle(&parties, false);
    try t.expectEqual(6, panel.party_id);
    panel.nextGuest(&parties);
    const second = parties[1].members[1].handle;
    try t.expectEqual(second, panel.handle.?);
    try t.expectEqual(0, panel.sync(parties[1..]).?.index);
    parties[1].members[0] = parties[1].members[1];
    parties[1].size = 1;
    try t.expectEqual(0, panel.sync(parties[1..]).?.member);
    try t.expectEqual(second, panel.handle.?);
    try t.expectEqual(0, panel.sync(parties[2..]).?.index);
    try t.expectEqual(13, panel.handle.?.generation);
    panel.cycle(&parties, false);
    try t.expectEqual(4, panel.party_id);
    panel.cycle(&parties, true);
    try t.expectEqual(13, panel.party_id);
    try t.expectEqual(null, panel.sync(&.{}));
    try t.expectEqual(null, panel.handle);
    panel.nextGuest(&.{});
    panel.cycle(&.{}, true);
    try t.expectEqual(0, panel.sync(&parties).?.index);
    try t.expectEqual(4, panel.party_id);
}

test "guest inspector shows elapsed queue time and rounds remaining service time up" {
    const t = std.testing;
    var p = exampleParty(42);
    try t.expectEqual(20, seconds(&p, 450));
    p.phase = .queuing;
    p.queued = 400;
    try t.expectEqual(3, seconds(&p, 450));
    p.phase = .serving;
    p.due = 467;
    try t.expectEqual(2, seconds(&p, 450));
    try t.expectEqual(0, seconds(&p, 480));
}
