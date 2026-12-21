//! Guests near the owner on foot sometimes talk with each other: a short
//! recorded exchange from the `talks` of assets/speech/index.json
//! (tools/speech/conversations.json). Most are between members of one
//! party, a few between strangers standing together. The topic follows
//! what the pair is doing, so a hungry family talks about food and a
//! couple caught in the rain talks about the rain. Nothing here changes
//! the simulation: the choice is the listener's, like a remark.
const std = @import("std");
const speech = @import("speech.zig");
const entities = @import("../simulation/entities.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("../visitors/visitor_records.zig");
const mood = @import("../visitors/visitor_mood.zig");
const g = @import("park").guests;
const HZ = @import("../../integration/clock.zig").HZ;
const Handle = entities.Handle;
const Text = []const u8;

pub const Turn = struct { who: Text, line: Text };
pub const Talk = struct { id: Text, topic: Text, roles: []const Text, strangers: bool = false, turns: []const Turn };

/// How close two guests stand to talk, in meters.
pub const near: f32 = 3.5;
/// A specific topic (the rain, a hungry child) wins over small talk this
/// often when both fit.
const specific_share = 3;

pub const Speaker = struct { handle: Handle, voice: Text, pitch: f32 };

pub const Chat = struct {
    talk: *const Talk,
    speakers: [2]Speaker,
    next: usize = 0,

    pub fn done(self: *const Chat) bool {
        return self.next >= self.talk.turns.len;
    }

    /// The next turn's words and who says them. Advances the chat.
    pub fn step(self: *Chat, index: *const speech.Index) ?struct { phrase: speech.Phrase, speaker: Speaker } {
        if (self.done()) return null;
        const turn = self.talk.turns[self.next];
        self.next += 1;
        const who = self.speakers[part(turn.who)];
        var phrase = index.exact(who.voice, turn.line) orelse return null;
        phrase.pitch = who.pitch;
        return .{ .phrase = phrase, .speaker = who };
    }
};

fn part(who: Text) usize {
    return @intFromBool(std.mem.eql(u8, who, "b"));
}

pub fn hash(id: Text) u64 {
    return std.hash.Wyhash.hash(0x7461_6c6b, id);
}

const Guest = struct {
    party: *records.Party,
    member: usize,
    handle: Handle,
    child: bool,
    voice: speech.Voice,
};

fn guest(s: *Simulation, party: *records.Party, member: usize) Guest {
    return .{
        .party = party,
        .member = member,
        .handle = party.members[member].handle,
        .child = party.members[member].age == .child,
        .voice = speech.guestVoice(s, party, member),
    };
}

fn close(s: *Simulation, a: Handle, b: Handle) bool {
    const pop = &s.population.?;
    const x = pop.registry.get(a) orelse return false;
    const y = pop.registry.get(b) orelse return false;
    if (!x.visible or !y.visible) return false;
    const dx = x.x - y.x;
    const dz = x.z - y.z;
    return dx * dx + dz * dz < near * near;
}

/// What the pair has on their minds, read once when a talk is chosen.
const Context = struct {
    s: *Simulation,
    a: Guest,
    b: Guest,
    strangers: bool,
    reasons: u64,

    fn rows(self: *const Context) [2]*[g.ROW]f64 {
        return .{
            self.a.party.members[self.a.member].row(&self.s.visitors),
            self.b.party.members[self.b.member].row(&self.s.visitors),
        };
    }

    fn felt(self: *const Context, thoughts: []const mood.Thought) bool {
        for (thoughts) |t| if (self.reasons & mood.flag(t) != 0) return true;
        return false;
    }

    fn used(self: *const Context, service: @import("../../integration/catalog.zig").Service) bool {
        return self.a.party.members[self.a.member].mood.used(service) or self.b.party.members[self.b.member].mood.used(service);
    }

    fn fits(self: *const Context, topic: Text) bool {
        const s = self.s;
        const party = self.a.party;
        const person = &party.members[self.a.member];
        const r = self.rows();
        const eq = std.mem.eql;
        if (eq(u8, topic, "general")) return true;
        if (std.mem.startsWith(u8, topic, "saw_")) {
            const types = s.catalog.?.data().species;
            for (types, 0..) |kind, i| if (eq(u8, kind.id, topic[4..])) return s.visits.glances.seen(party, self.a.member, @intCast(i));
            return false;
        }
        if (eq(u8, topic, "family")) {
            if (self.strangers) return false;
            var child = false;
            var grown = false;
            for (party.members[0..party.size]) |m| {
                if (m.age == .child) child = true else grown = true;
            }
            return child and grown or (self.a.child and self.b.child);
        }
        if (eq(u8, topic, "dinos")) return s.visits.glances.count(party, self.a.member) > 0;
        if (eq(u8, topic, "want_more")) return s.visits.glances.count(party, self.a.member) > 0 and !party.exiting() and speech.unseenSpecies(s, party, self.a.member);
        if (eq(u8, topic, "hungry")) return @max(r[0][g.HUNGER], r[1][g.HUNGER]) > 0.6;
        if (eq(u8, topic, "thirsty")) return @max(r[0][g.THIRST], r[1][g.THIRST]) > 0.6;
        if (eq(u8, topic, "restroom")) return @max(r[0][g.BLADDER], r[1][g.BLADDER]) > 0.7;
        if (eq(u8, topic, "tired")) return @min(r[0][g.ENERGY], r[1][g.ENERGY]) < 0.35;
        if (eq(u8, topic, "rain")) return if (s.forecast) |weather| weather.rain > 0.5 else false;
        if (eq(u8, topic, "scared")) return s.visits.feedback.note(self.a.handle.index).fear > 0.5 or self.felt(&.{ .unsafe, .escape });
        if (eq(u8, topic, "arrived")) return (s.time.tick -| party.joined) / HZ < 120 and party.phase != .leaving;
        if (eq(u8, topic, "leaving")) return party.phase == .leaving;
        if (eq(u8, topic, "evening")) {
            const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
            return s.time.tick % day > day * 86 / 100 and party.phase != .leaving;
        }
        if (eq(u8, topic, "staying")) return party.lodging != 0;
        if (eq(u8, topic, "expensive")) return self.felt(&.{ .expensive, .too_dear, .pricey_food, .pricey_drink, .pricey_souvenir, .pricey_tour });
        if (eq(u8, topic, "crowded")) return self.felt(&.{ .crowded, .queue });
        if (eq(u8, topic, "dirty")) return self.felt(&.{.dirty});
        if (eq(u8, topic, "hunt")) return self.felt(&.{ .saw_hunt, .saw_kill, .kill_upset });
        if (eq(u8, topic, "newborn")) return self.felt(&.{.saw_newborn});
        if (eq(u8, topic, "souvenir")) return self.used(.souvenir);
        if (eq(u8, topic, "food")) return self.used(.hunger) or self.used(.meal);
        if (eq(u8, topic, "let_down")) return person.rating < 0.4;
        if (eq(u8, topic, "loving")) return person.mood.excitement > 0.6;
        return false;
    }
};

/// Whether `who` can speak every line of the part `role` in `talk`.
fn voiced(index: *const speech.Index, talk: *const Talk, role: usize, who: Guest) bool {
    if (talk.roles.len != 2) return false;
    if (std.mem.eql(u8, talk.roles[role], "child") != who.child) return false;
    for (talk.turns) |turn| {
        if (part(turn.who) == role and index.exact(who.voice.voice, turn.line) == null) return false;
    }
    return true;
}

/// Start a conversation that `h` takes part in, or null when nobody is
/// close enough or nothing fits. `roll` is the listener's random number.
/// Talks whose id hashes are in `recent` are not repeated.
pub fn start(index: *const speech.Index, s: *Simulation, h: Handle, roll: u64, recent: []const u64) ?Chat {
    const talks = index.parsed.value.talks;
    if (talks.len == 0 or s.population == null) return null;
    var found: ?Guest = null;
    for (s.visits.parties.items) |*party| {
        const i = party.idAt(h) orelse continue;
        found = guest(s, party, i);
        break;
    }
    const a = found orelse return null;
    // A partner from the same party first. Strangers only when the guest
    // stands alone, or now and then.
    var partner: ?Guest = null;
    var strangers = false;
    var seen: u32 = 0;
    for (a.party.members[0..a.party.size], 0..) |m, i| {
        if (i == a.member or !close(s, h, m.handle)) continue;
        seen += 1;
        if ((roll >> 8) % seen == 0) partner = guest(s, a.party, i);
    }
    if (partner == null or roll % 8 == 0) {
        seen = 0;
        for (s.visits.parties.items) |*party| {
            if (party == a.party) continue;
            for (party.members[0..party.size], 0..) |m, i| {
                if (m.age == .child or !close(s, h, m.handle)) continue;
                seen += 1;
                if ((roll >> 16) % seen == 0) {
                    partner = guest(s, party, i);
                    strangers = true;
                }
            }
        }
    }
    var b = partner orelse return null;
    const ctx = Context{
        .s = s,
        .a = a,
        .b = b,
        .strangers = strangers,
        .reasons = @import("../visitors/visitor_people.zig").opinion(s, a.party, &a.party.members[a.member]).parts.reasons,
    };
    // Every talk that fits, by its two parts in either order.
    var general: [64]struct { *const Talk, bool } = undefined;
    var specific: [64]struct { *const Talk, bool } = undefined;
    var n_general: usize = 0;
    var n_specific: usize = 0;
    for (talks) |*talk| {
        if (talk.strangers != strangers) continue;
        if (std.mem.findScalar(u64, recent, hash(talk.id)) != null) continue;
        const swap = if (voiced(index, talk, 0, a) and voiced(index, talk, 1, b)) false else if (voiced(index, talk, 0, b) and voiced(index, talk, 1, a)) true else continue;
        if (!ctx.fits(talk.topic)) continue;
        if (std.mem.eql(u8, talk.topic, "general")) {
            if (n_general < general.len) general[n_general] = .{ talk, swap };
            n_general = @min(general.len, n_general + 1);
        } else {
            if (n_specific < specific.len) specific[n_specific] = .{ talk, swap };
            n_specific = @min(specific.len, n_specific + 1);
        }
    }
    const pick_specific = n_specific != 0 and (n_general == 0 or (roll >> 24) % 4 < specific_share);
    const list = if (pick_specific) specific[0..n_specific] else general[0..n_general];
    if (list.len == 0) return null;
    const chosen = list[@intCast((roll >> 32) % list.len)];
    // Two guests who share a recorded voice still sound like two people.
    if (std.mem.eql(u8, a.voice.voice, b.voice.voice) and @abs(a.voice.pitch - b.voice.pitch) < 0.03)
        b.voice.pitch = a.voice.pitch * (if (a.voice.pitch < 1) @as(f32, 1.06) else 0.94);
    const first = Speaker{ .handle = a.handle, .voice = a.voice.voice, .pitch = a.voice.pitch };
    const second = Speaker{ .handle = b.handle, .voice = b.voice.voice, .pitch = b.voice.pitch };
    return .{ .talk = chosen[0], .speakers = if (chosen[1]) .{ second, first } else .{ first, second } };
}
