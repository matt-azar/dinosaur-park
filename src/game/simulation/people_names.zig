//! Names come from saved identities. Looking at someone never consumes
//! the park random stream or changes the guest list.
const std = @import("std");
const park = @import("park");
const records = @import("../visitors/visitor_records.zig");
const Sim = @import("simulation.zig").Simulation;
const entities = @import("entities.zig");
const Text = []const u8;

const boys = [_]Text{ "James", "John", "Robert", "Michael", "David", "William", "Richard", "Joseph", "Thomas", "Charles", "Daniel", "Anthony", "Paul", "Mark", "Kenneth", "Edward", "Brian", "Kevin", "George", "Frank", "Samuel", "Louis", "Arthur", "Raymond", "Henry", "Alan", "Victor", "Peter", "José", "Antonio", "Juan", "Manuel", "Carlos", "Luis", "Jorge", "Miguel", "Raúl", "Rafael" };
const girls = [_]Text{ "Mary", "Patricia", "Linda", "Barbara", "Elizabeth", "Jennifer", "Susan", "Margaret", "Dorothy", "Nancy", "Carol", "Deborah", "Helen", "Sandra", "Sharon", "Donna", "Cynthia", "Laura", "Ruth", "Alice", "Diane", "Jean", "Irene", "Teresa", "Grace", "Anna", "Rosa", "Julie", "María", "Carmen", "Ana", "Elena", "Isabel", "Luisa", "Gloria", "Yolanda", "Alicia", "Marta" };
const families = [_]Text{ "Smith", "Johnson", "Williams", "Brown", "Jones", "Miller", "Davis", "Wilson", "Anderson", "Taylor", "Martin", "Lee", "Harris", "Clark", "Lewis", "Walker", "Hall", "Young", "Moore", "Allen", "Scott", "Ward", "Green", "Hill", "Murphy", "O'Brien", "Walsh", "Schmidt", "Fischer", "Larson", "Jensen", "Rossi", "Romano", "Moreau", "Dubois", "Kowalski", "Novak", "Levine", "Cohen", "Byrne", "Wong", "Chen", "Kim", "Park", "Tanaka", "Yamamoto", "Ito", "Santos", "Reyes", "Nguyen", "Tran", "Patel", "Shah", "Kealoha", "Lau", "Garcia", "Rodriguez", "Martinez", "Hernandez", "Lopez", "Gonzalez", "Perez", "Sanchez", "Ramirez", "Cruz", "Torres", "Rivera", "Flores", "Ortiz", "Morales" };

pub const Name = struct {
    first: Text,
    last: Text,
    pub fn full(n: Name, buf: []u8) !Text {
        return std.fmt.bufPrint(buf, "{s} {s}", .{ n.first, n.last });
    }
};

// A party is admitted with consecutive visitor numbers. A name must not
// depend on who is still in the park after a companion leaves.
const friend_limit = blk: {
    var largest: usize = 0;
    for (@import("../visitors/visitor_arrivals.zig").kinds) |kind| {
        if (kind.kind == .friends) largest = @max(largest, kind.ages.len);
    }
    if (largest == 0 or families.len / largest <= 2 * (largest - 1)) @compileError("Too few surnames for a party of friends");
    break :blk largest;
};

fn familyIndex(seed: u64, id: u64) usize {
    var rng = park.rng.at(seed, id, 0, 0x66616d);
    return @intCast(rng.below(families.len));
}

fn friendSurname(seed: u64, id: u64, original: usize) usize {
    var used: [families.len]bool = @splat(false);
    // Only the small window offsets are array indices. Keep admission
    // numbers wide when the host uses 32-bit indices (including Wasm).
    for (1..friend_limit) |offset| {
        if (offset > id) break;
        used[familyIndex(seed, id - offset)] = true;
    }
    if (!used[original]) return original;
    // Keep every neighbor's original choice available. Assign replacements to
    // separate subsets so colliding friends cannot pick alike.
    for (1..friend_limit) |offset| used[familyIndex(seed, id +| offset)] = true;
    const lane: usize = @intCast(id % friend_limit);
    const count = (families.len - lane + friend_limit - 1) / friend_limit;
    for (0..count) |i| {
        const candidate = lane + ((original + i) % count) * friend_limit;
        if (!used[candidate]) return candidate;
    }
    unreachable;
}

test "open-operate friends never share a surname, including colliding admission numbers" {
    const t = std.testing;
    const seed = 12345;
    var previous: [friend_limit]usize = @splat(families.len);
    var collisions: u32 = 0;
    for (1..4097) |id| {
        const original = familyIndex(seed, id);
        const actual = friendSurname(seed, id, original);
        if (original != actual) collisions += 1;
        for (1..friend_limit) |i| try t.expect(actual != previous[(id + i) % friend_limit]);
        previous[id % friend_limit] = actual;
    }
    try t.expect(collisions > 0 and collisions < 300);
    for ([_]u64{ 0, std.math.maxInt(u32) - 1, std.math.maxInt(u64) - friend_limit + 1 }) |start| {
        var taken: [families.len]bool = @splat(false);
        for (0..friend_limit) |offset| {
            const id = start + offset;
            const index = friendSurname(seed, id, familyIndex(seed, id));
            try t.expect(!taken[index]);
            taken[index] = true;
        }
    }
}

pub fn guest(s: *const Sim, p: *const records.Party, m: *const records.Person) Name {
    const row = s.visitors.kernel.d[m.handle.index * park.guests.ROW ..][0..park.guests.ROW];
    const variant = park.guests.int(row[park.guests.VARIANT]);
    const male = variant < 4 or variant == 8 or variant == 10;
    const choices: []const Text = if (male) &boys else &girls;
    const id = if (s.population.?.registry.read(m.handle)) |e| e.number else m.handle.index;
    const surname = if (p.kind == .friends or p.kind == .alone) id else p.id;
    var rng = park.rng.at(s.input.seed, surname, 0, 0x66616d);
    const original: usize = @intCast(rng.below(families.len));
    const last = families[if (p.kind == .friends) friendSurname(s.input.seed, id, original) else original];
    // Adjacent admission numbers cannot give siblings duplicate names.
    const first = choices[@intCast((rng.below(choices.len) + id) % choices.len)];
    return .{ .first = first, .last = last };
}

pub fn employee(seed: u64, identity: u64, male: bool) Name {
    const choices: []const Text = if (male) &boys else &girls;
    var rng = park.rng.at(seed, identity, 0, 0x7374616666);
    return .{ .first = choices[@intCast(rng.below(choices.len))], .last = families[@intCast(rng.below(families.len))] };
}

/// Keep the uniform selection in one place for drawing, naming and speech.
/// The first draw for a medic or pilot decides which of the two bodies to use.
pub fn uniform(role: entities.Role, rng: *park.rng.Rng) u8 {
    return switch (role) {
        .cleaner => 12,
        .gardener, .ranger => 13,
        .maintenance => 14,
        .surveyor, .bus, .tour, .old_truck => 15,
        .guard, .security => 16,
        .medic, .helicopter => if (rng.below(2) == 0) 12 else 15,
        .commuter => @intCast(12 + rng.below(5)),
        .none, .manager, .paleontologist => unreachable,
    };
}

pub fn staffFemale(s: *const Sim, e: *const entities.Entity) bool {
    const role = @import("../staff/staff_roster.zig").uniformRole(s, e);
    if (role == .none or role == .manager or role == .paleontologist) return role == .paleontologist;
    var rng = park.rng.at(0, e.number, 0, 0);
    return @import("content").rooms.uniformFemale(uniform(role, &rng));
}

pub fn staff(s: *const Sim, h: entities.Handle) ?Name {
    if (h.kind != .staff and h.kind != .vehicle) return null;
    const e = s.population.?.registry.read(h) orelse return null;
    if (@import("../staff/staff_adviser.zig").role(e.role) != null) return null;
    return employee(s.input.seed, e.number, !staffFemale(s, e));
}

pub fn visitor(s: *const Sim, h: entities.Handle) ?Name {
    if (h.kind != .guest or s.population.?.registry.read(h) == null) return null;
    for (s.visits.parties.items) |*party| {
        const slot = party.idAt(h) orelse continue;
        return guest(s, party, &party.members[slot]);
    }
    return null;
}
