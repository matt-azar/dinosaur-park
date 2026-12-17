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
pub fn guest(s: *const Sim, p: *const records.Party, m: *const records.Person) Name {
    const row = s.visitors.kernel.d[m.handle.index * park.guests.ROW ..][0..park.guests.ROW];
    const variant = park.guests.int(row[park.guests.VARIANT]);
    const male = variant < 4 or variant == 8 or variant == 10;
    const choices: []const Text = if (male) &boys else &girls;
    const id = if (s.population.?.registry.read(m.handle)) |e| e.number else m.handle.index;
    const surname = if (p.kind == .friends or p.kind == .alone) id else p.id;
    var rng = park.rng.at(s.input.seed, surname, 0, 0x66616d);
    const last = families[@intCast(rng.below(families.len))];
    // Adjacent admission numbers cannot give siblings duplicate names.
    const first = choices[@intCast((rng.below(choices.len) + id) % choices.len)];
    return .{ .first = first, .last = last };
}

pub fn employee(seed: u64, identity: u64, male: bool) Name {
    const choices: []const Text = if (male) &boys else &girls;
    var rng = park.rng.at(seed, identity, 0, 0x7374616666);
    return .{ .first = choices[@intCast(rng.below(choices.len))], .last = families[@intCast(rng.below(families.len))] };
}

// A shift keeps its roster number when the person leaves a vehicle or
// walks home. Use the same voice assignment as the speech index.
pub fn staff(s: *const Sim, h: entities.Handle) ?Name {
    if (h.kind != .staff and h.kind != .vehicle) return null;
    const e = s.population.?.registry.read(h) orelse return null;
    if (@import("../staff/staff_adviser.zig").role(e.role) != null) return null;
    return employee(s.input.seed, e.number, e.number % 2 == 0);
}

pub fn visitor(s: *const Sim, h: entities.Handle) ?Name {
    if (h.kind != .guest or s.population.?.registry.read(h) == null) return null;
    for (s.visits.parties.items) |*party| {
        const slot = party.idAt(h) orelse continue;
        return guest(s, party, &party.members[slot]);
    }
    return null;
}
