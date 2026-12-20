//! Guests' recorded conversations: who can talk, in which voices, about what.
const std = @import("std");
const t = std.testing;
const g = @import("park").guests;
const reference = @import("open_operate_test.zig");
const people = @import("../game/visitors/visitor_people.zig");
const arrival = @import("../game/visitors/visitor_arrivals.zig");
const speech = @import("../game/advisers/speech.zig");
const conversations = @import("../game/advisers/conversations.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const visitors = @import("../game/visitors/visitor_records.zig");

fn check(ok: bool, line: u32) !void {
    if (!ok) std.debug.print("guest conversation check failed at line {d}\n", .{line});
    try t.expect(ok);
}

fn admit(s: *Sim, composition: usize) !*visitors.Party {
    const id = s.visits.stats.sequence + 1;
    const roll = arrival.rollSelected(s.catalog.?.data(), &s.economy.?.prices, id, @intCast(composition), .{});
    try people.admit(s, &roll, id);
    s.visits.stats.sequence = id;
    return s.visits.party(id).?;
}

fn stand(s: *Sim, p: *visitors.Party, x: f32, z: f32) void {
    for (p.people(), 0..) |person, i| {
        const e = s.population.?.registry.get(person.handle).?;
        e.visible = true;
        e.x = x + @as(f32, @floatFromInt(i)) * 0.6;
        e.z = z;
    }
}

fn isChild(p: *const visitors.Party, h: @import("../game/simulation/entities.zig").Handle) bool {
    return p.members[p.idAt(h).?].age == .child;
}

test "guests talk in turns with their own voices and parts that fit them" {
    var p = try reference.operations();
    defer p.deinit();
    const s = &p.sim;
    var decoder = try @import("../presentation/audio/library.zig").Decoder.textOnly(t.allocator, t.io, "assets");
    defer decoder.deinit();
    var index = speech.Index.init(&decoder) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    defer index.deinit();
    const talks = index.parsed.value.talks;
    try check(talks.len >= 60, @src().line);
    // A family of two adults and two children, far from anyone else.
    const family = try admit(s, 1);
    stand(s, family, 40, 40);
    var child_parts: usize = 0;
    var found: usize = 0;
    for (0..400) |n| {
        const roll = std.hash.Wyhash.hash(n, "talk");
        var chat = conversations.start(&index, s, family.members[2].handle, roll, &.{}) orelse continue;
        found += 1;
        try check(!chat.talk.strangers, @src().line);
        try check(chat.speakers[0].handle.index != chat.speakers[1].handle.index, @src().line);
        for (chat.speakers, 0..) |who, role| {
            try check(family.idAt(who.handle) != null, @src().line);
            const child = std.mem.eql(u8, chat.talk.roles[role], "child");
            try t.expectEqual(child, isChild(family, who.handle));
            if (child) child_parts += 1;
        }
        var turns: usize = 0;
        while (chat.step(&index)) |line| {
            const own = speech.guestVoice(s, family, family.idAt(line.speaker.handle).?);
            try t.expectEqualStrings(own.voice, line.phrase.voice);
            try check(line.phrase.text.len > 0, @src().line);
            turns += 1;
        }
        try t.expectEqual(chat.talk.turns.len, turns);
        try check(chat.done(), @src().line);
    }
    try check(found > 300, @src().line);
    try check(child_parts > 0, @src().line);

    // A hungry pair talks about food far more often than by chance.
    var couple = try admit(s, 0);
    stand(s, couple, 80, 80);
    var hungry: usize = 0;
    var tries: usize = 0;
    for (0..200) |n| {
        const chat = conversations.start(&index, s, couple.members[0].handle, std.hash.Wyhash.hash(n, "calm"), &.{}) orelse continue;
        try check(!std.mem.eql(u8, chat.talk.topic, "hungry"), @src().line);
    }
    for (couple.people()) |person| person.row(&s.visitors)[g.HUNGER] = 0.9;
    for (0..200) |n| {
        const chat = conversations.start(&index, s, couple.members[0].handle, std.hash.Wyhash.hash(n, "food"), &.{}) orelse continue;
        tries += 1;
        if (std.mem.eql(u8, chat.talk.topic, "hungry")) hungry += 1;
    }
    try check(tries > 150 and hungry * 4 > tries, @src().line);

    // Talks heard lately are not repeated, and nobody talks across a path.
    var recent: [256]u64 = undefined;
    for (talks, 0..) |talk, i| recent[i] = conversations.hash(talk.id);
    try check(conversations.start(&index, s, couple.members[0].handle, 7, recent[0..talks.len]) == null, @src().line);
    s.population.?.registry.get(couple.members[1].handle).?.x += 10;
    for (0..50) |n| try check(conversations.start(&index, s, couple.members[0].handle, n, &.{}) == null, @src().line);

    // Strangers side by side can share a word about what they both see.
    const couple_id = couple.id;
    const other = try admit(s, 3);
    stand(s, other, 81, 80.5);
    // Admitting a party can move the others in memory.
    couple = s.visits.party(couple_id).?;
    var strangers: usize = 0;
    for (0..200) |n| {
        const chat = conversations.start(&index, s, couple.members[0].handle, std.hash.Wyhash.hash(n, "near"), &.{}) orelse continue;
        try check(chat.talk.strangers, @src().line);
        try check(other.idAt(chat.speakers[0].handle) != null or other.idAt(chat.speakers[1].handle) != null, @src().line);
        strangers += 1;
    }
    try check(strangers > 0, @src().line);
}

test "every recorded conversation has two parts and lines in each part's voices" {
    var decoder = try @import("../presentation/audio/library.zig").Decoder.textOnly(t.allocator, t.io, "assets");
    defer decoder.deinit();
    var index = speech.Index.init(&decoder) catch |err| switch (err) {
        error.FileNotFound => return error.SkipZigTest,
        else => return err,
    };
    defer index.deinit();
    for (index.parsed.value.talks) |talk| {
        try t.expectEqual(2, talk.roles.len);
        try check(talk.turns.len >= 2, @src().line);
        for (talk.turns, 0..) |turn, i| {
            try t.expectEqualStrings(if (i % 2 == 0) "a" else "b", turn.who);
            const role = talk.roles[i % 2];
            const voices: []const []const u8 = if (std.mem.eql(u8, role, "child")) &.{ "boy", "girl" } else &.{ "m1", "m2", "m3", "f1", "f2", "f3" };
            for (voices) |voice| try check(index.exact(voice, turn.line) != null, @src().line);
            try check(std.mem.indexOfScalar(u8, index.exact(voices[0], turn.line).?.text, ';') == null, @src().line);
        }
    }
}
