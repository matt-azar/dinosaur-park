//! Read the shipped speech index once. A phrase refers to the exact same
//! wording for subtitles and playback. Missing recordings leave text intact.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const files = @import("../../presentation/audio/library.zig");
const Text = []const u8;
const Line = struct { text: Text, voices: []const Text };
const Script = struct { lines: std.json.ArrayHashMap(Line), talks: []const @import("conversations.zig").Talk = &.{} };
const names = @import("../simulation/people_names.zig");

/// The interaction prompt, voice and six-second caption refer to the
/// same registry handle, even when a shift changes during playback.
pub fn speakerName(s: *const Simulation, h: entities.Handle) ?names.Name {
    if (h.kind == .guest) return names.visitor(s, h);
    const e = s.population.?.registry.read(h) orelse return null;
    return switch (e.role) {
        .manager => .{ .first = "Dave", .last = "" },
        .paleontologist => .{ .first = "Paula", .last = "" },
        else => names.staff(s, h),
    };
}

const g = park.guests;
const HZ = @import("../../integration/clock.zig").HZ;

fn eq(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}
fn starts(a: Text, prefix: Text) bool {
    return std.mem.startsWith(u8, a, prefix);
}

fn component(key: Text) bool {
    if (key.len == 0 or key.len > 96) return false;
    for (key) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    return true;
}

pub const Phrase = struct {
    id: Text,
    voice: Text,
    text: Text,
    pitch: f32 = 1,

    pub fn base(self: Phrase) Text {
        const at = std.mem.lastIndexOf(u8, self.id, "_v") orelse return self.id;
        for (self.id[at + 2 ..]) |c| if (!std.ascii.isDigit(c)) return self.id;
        return self.id[0..at];
    }

    pub fn read(self: Phrase, decoder: *const files.Decoder) !files.Clip {
        if (!component(self.id) or !component(self.voice)) return error.BadSpeechKey;
        var buf: [256]u8 = undefined;
        const stem = try std.fmt.bufPrint(&buf, "speech/{s}/{s}", .{ self.voice, self.id });
        return decoder.read(stem);
    }
};

// Join a greeting and a reply before handing them to the callback. This
// keeps one speaker, one position and one pitch through both sentences.
pub const Reply = struct {
    first: Phrase,
    then: ?Phrase = null,

    pub fn subtitle(self: Reply, buf: []u8) Text {
        const more = self.then orelse return self.first.text;
        return std.fmt.bufPrint(buf, "{s} {s}", .{ self.first.text, more.text }) catch self.first.text;
    }

    pub fn read(self: Reply, decoder: *const files.Decoder) !files.Clip {
        const more = self.then orelse return self.first.read(decoder);
        const lead = self.first.read(decoder) catch return more.read(decoder);
        const tail = more.read(decoder) catch return lead;
        defer tail.free(decoder.allocator);
        if (lead.rate != tail.rate or lead.channels != tail.channels) return lead;
        defer lead.free(decoder.allocator);
        return .{
            .channels = lead.channels,
            .rate = lead.rate,
            .samples = try std.mem.concat(decoder.allocator, f32, &.{ lead.samples, tail.samples }),
        };
    }
};

pub const Index = struct {
    parsed: std.json.Parsed(Script),

    pub fn init(decoder: *const files.Decoder) !Index {
        const a = decoder.allocator;
        var buf: [4096]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}/speech/index.json", .{decoder.root});
        const raw = try std.Io.Dir.cwd().readFileAlloc(decoder.io, path, a, .limited(4 << 20));
        defer a.free(raw);
        return .{ .parsed = try std.json.parseFromSlice(Script, a, raw, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) };
    }

    pub fn deinit(self: *Index) void {
        self.parsed.deinit();
        self.* = undefined;
    }

    pub fn exact(self: *const Index, speaker: Text, id: Text) ?Phrase {
        const lines = &self.parsed.value.lines.map;
        const entry = lines.get(id) orelse return null;
        for (entry.voices) |voice| {
            if (eq(voice, speaker)) return .{ .voice = voice, .id = lines.getKey(id).?, .text = entry.text };
        }
        return null;
    }

    pub fn pick(self: *const Index, speaker: Text, id: Text, turn: u64) ?Phrase {
        const first = self.exact(speaker, id) orelse return null;
        if (turn == 0) return first;
        var variants: [16]Phrase = undefined;
        variants[0] = first;
        var count: usize = 1;
        while (count < variants.len) : (count += 1) {
            var buf: [128]u8 = undefined;
            const key = std.fmt.bufPrint(&buf, "{s}_v{d}", .{ id, count + 1 }) catch break;
            variants[count] = self.exact(speaker, key) orelse break;
        }
        return variants[@intCast(turn % count)];
    }

    pub fn advice(self: *const Index, key: Text, day: u64) ?Phrase {
        if (starts(key, "dave_") or starts(key, "paula_")) return self.pick(if (starts(key, "paula")) "paula" else "dave", key, day);
        if (starts(key, "paula:")) {
            const id = key[6..];
            const paleo: Text = if (starts(id, "study:embryo_")) "paula_embryo" else if (starts(id, "study:survey_")) "paula_survey" else if (starts(id, "study")) "paula_study" else if (starts(id, "dig") or eq(id, "expedition")) "paula_dig" else if (eq(id, "build:lab") or eq(id, "lab")) "paula_lab" else if (starts(id, "build") or eq(id, "hatchery")) "paula_hatchery" else if (starts(id, "hatch")) "paula_hatch" else if (starts(id, "release") or eq(id, "genome")) "paula_release" else if (eq(id, "welcome")) "paula_hello" else return null;
            return self.pick("paula", paleo, day);
        }
        var ids = std.mem.splitScalar(u8, key, ':');
        const id = ids.next() orelse return null;
        const sub = ids.next() orelse "";
        if (eq(id, "fee")) return self.pick("dave", if (eq(sub, "low")) "dave_fee_low" else "dave_fee_high", day);
        if (eq(id, "start")) {
            var buf: [80]u8 = undefined;
            return self.pick("dave", std.fmt.bufPrint(&buf, "dave_start_{s}", .{sub}) catch return null, day);
        }
        if (eq(id, "build")) {
            const line: Text = if (eq(sub, "hq")) "dave_start_hq" else if (eq(sub, "lab") or eq(sub, "hatchery")) "dave_dinos" else if (oneOf(sub, "cleaning landscaping guest_office bus_depot security_post")) "dave_staff" else "dave_build";
            return self.pick("dave", line, day);
        }
        return self.pick("dave", dave_lines.get(id) orelse return null, day);
    }

    pub fn card(self: *const Index, s: *const Simulation, c: *const @import("advisers.zig").Card) ?Phrase {
        const book = if (s.economy) |*e| e else return null;
        const day = book.day;
        if (c.role == .dave) {
            if (c.issue == .fee and c.action == .price) return self.advice(if (c.action.price.value < book.prices.fee) "fee:high" else "fee:low", day);
            if (c.issue == .hatch and !s.buildings.open) return self.advice("start:egg", day);
            return self.advice(@tagName(c.issue), day);
        }
        var buf: [160]u8 = undefined;
        if (c.action == .study) {
            const rows = s.catalog.?.data().paleo;
            if (c.action.study >= rows.len) return null;
            return self.advice(std.fmt.bufPrint(&buf, "paula:study:{s}", .{rows[c.action.study].id}) catch return null, day);
        }
        return self.advice(std.fmt.bufPrint(&buf, "paula:{s}", .{@tagName(c.issue)}) catch return null, day);
    }

    pub fn reply(self: *const Index, s: *Simulation, h: entities.Handle, turn: u32, detail: Text) ?Reply {
        const line = self.talk(s, h, turn, false) orelse return null;
        const e = s.population.?.registry.get(h) orelse return null;
        const single = Reply{ .first = line };
        if (h.kind == .guest) {
            if (!eq(detail, "guest_first")) return single;
            var intro = self.pick(line.voice, "meet_owner", e.number) orelse return single;
            intro.pitch = line.pitch;
            return .{ .first = intro, .then = line };
        }
        // Shipping walkers describe their actual task. The cleaner and
        // vehicle crews also promise to hurry after a fresh encouragement.
        if (e.role != .cleaner and h.kind != .vehicle) return single;
        const n = @as(u64, turn) + e.number % 5;
        if (eq(detail, "worker_fresh") or eq(detail, "crew_fresh"))
            return .{ .first = line, .then = self.pick(line.voice, "staff_thanks", n) };
        return .{ .first = self.pick(line.voice, "staff_still", n) orelse line };
    }

    pub fn talk(self: *const Index, s: *Simulation, h: entities.Handle, turn: u32, remark: bool) ?Phrase {
        const pop = if (s.population) |*p| p else return null;
        const e = pop.registry.get(h) orelse return null;
        if (h.kind == .dinosaur) return null;
        if (h.kind != .guest) {
            if (remark) return null;
            const voice: Text = switch (e.role) {
                .manager => "dave",
                .paleontologist => "paula",
                else => if (@import("../simulation/people_names.zig").staffFemale(s, e)) "f1" else "m2",
            };
            const hello = staff(s, h, e.role);
            const n = if (@import("../staff/staff_adviser.zig").role(e.role) != null) turn else @as(u64, turn) + e.number % 5;
            return self.pick(voice, hello, n);
        }
        // A registry number stays with the person through save/reload.
        const who: u64 = e.number;
        for (s.visits.parties.items) |*party| {
            const member_index = party.idAt(h) orelse continue;
            const member = &party.members[member_index];
            const row = member.row(&s.visitors);
            const own = guestVoice(s, party, member_index);
            const voice = own.voice;
            const age = (s.time.tick -| party.joined) / HZ;
            const n: u64 = if (remark) age / 20 else turn;
            const memory = s.visits.feedback.note(h.index);
            const urgent: ?Text = if (memory.fear > 0.5) "scared" else if (row[g.HUNGER] > 0.75) "hungry" else if (row[g.THIRST] > 0.75) "thirsty" else if (row[g.BLADDER] > 0.8) "restroom" else if (row[g.ENERGY] < 0.2) "tired" else null;
            var options = Topics{};
            var sighting: [128]u8 = undefined;
            var thought = thoughtFor(member.mood.primary());
            if (thought != null and eq(thought.?, "dinos")) {
                const types = s.catalog.?.data().species;
                var count: usize = 0;
                var first: usize = 0;
                const favorite = s.visits.glances.favorite(party, member_index);
                var seen: [256]usize = undefined;
                for (types[0..@min(types.len, seen.len)], 0..) |_, i| {
                    if (!s.visits.glances.seen(party, member_index, @intCast(i))) continue;
                    if (favorite != null and favorite.? == i) first = count;
                    seen[count] = i;
                    count += 1;
                }
                if (count > 0) {
                    const id = types[seen[@intCast((n + first) % count)]].id;
                    const key = std.fmt.bufPrint(&sighting, "saw_{s}", .{id}) catch "";
                    if (self.exact(voice, key) != null) thought = key;
                }
            }
            if (urgent) |id| {
                options.add(id);
            } else {
                if (thought) |id| options.add(id);
                if (party.phase == .leaving) options.add("leaving") else if (age < 60 and thought == null) options.add("arrived");
                if (s.forecast) |weather| if (weather.rain > 0.5) {
                    options.add("rain");
                };
                if (row[g.HUNGER] > 0.5) options.add("peckish");
                if (row[g.THIRST] > 0.5) options.add("parched");
                if (row[g.ENERGY] < 0.4) options.add("weary");
                if (member.age != .child) for (party.members[0..party.size]) |other| {
                    if (other.age == .child) options.add("family");
                };
                if (s.visits.glances.count(party, member_index) > 0 and !party.exiting() and unseenSpecies(s, party, member_index)) options.add("want_more");
                const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
                if (party.lodging != 0) options.add("staying") else if (s.time.tick % day > day * 86 / 100 and party.phase != .leaving) options.add("evening");
                options.add(if (s.visits.feedback.note(member.handle.index).tourist(party)) "tourist" else "local");
                options.add(if (member.mood.excitement > 0.6) "incredible" else if (member.rating < 0.4) "let_down" else "greet");
                const reasons = @import("../visitors/visitor_people.zig").opinion(s, party, member).parts.reasons;
                const mood = @import("../visitors/visitor_mood.zig");
                for (std.enums.values(mood.Thought)) |key| {
                    if (reasons & mood.flag(key) != 0) {
                        const topic = thoughtFor(@tagName(key)) orelse continue;
                        if (self.exact(voice, topic) != null) options.add(topic);
                    }
                }
                if (memory.saw_garden) options.add("garden");
                if (memory.saw(.saw_guard)) options.add("saw_guard");
                if (memory.saw(.treated)) options.add("treated");
                for ([_]@import("../../integration/catalog.zig").Service{ .tour, .museum, .souvenir, .meal, .thirst, .hunger, .rest }) |service| {
                    if (member.mood.used(service)) options.add(switch (service) {
                        .thirst => "drink",
                        .hunger => "food",
                        .rest => "rested",
                        else => @tagName(service),
                    });
                }
            }
            const i: usize = @intCast(n % options.count);
            var id = options.rows[i];
            if (remark and oneOf(id, "greet arrived tourist local")) id = thought orelse return null;
            var phrase = self.pick(voice, id, who + i + n / options.count) orelse self.pick(voice, "greet", who) orelse return null;
            phrase.pitch = own.pitch;
            return phrase;
        }
        return null;
    }
};

pub const Voice = struct { voice: Text, pitch: f32 };

/// The recorded voice and pitch of one guest. Remarks, replies and
/// conversations all use it, so a guest keeps one voice all day.
pub fn guestVoice(s: *Simulation, party: *const @import("../visitors/visitor_records.zig").Party, member_index: usize) Voice {
    const member = &party.members[member_index];
    const pop = &s.population.?;
    const who: u64 = (pop.registry.get(member.handle) orelse return .{ .voice = "m1", .pitch = 1 }).number;
    const variant = g.int(member.row(&s.visitors)[g.VARIANT]);
    const male = variant < 4 or variant == 8 or variant == 10;
    const voice: Text = switch (member.age) {
        .child => if (male) "boy" else "girl",
        .senior => if (who % 8 == 0) (if (male) "old_m" else "old_f") else adult(who, male),
        .adult => adult(who, male),
    };
    const wobble = @as(f32, @floatFromInt((who / 17) % 7)) - 3;
    return .{ .voice = voice, .pitch = @as(f32, if (member.age == .senior) 0.96 else 1) + wobble * 0.012 };
}

// One herd of ten is still one species. A request for more sightings
// needs a living species the guest has yet to see.
pub fn unseenSpecies(s: *const Simulation, party: *const @import("../visitors/visitor_records.zig").Party, member: usize) bool {
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const species = herd.plans[i].wild.species;
        if (species >= 256 or s.visits.glances.seen(party, member, species)) continue;
        const d = herd.kernel.dinoRow(i);
        if (!d.has(park.spatial.DEAD | park.spatial.GONE)) return true;
    }
    return false;
}

const dave_groups = [_][2]Text{
    .{ "welcome", "dave_hello" },
    .{ "headquarters", "dave_start_hq" },
    .{ "gate", "dave_start_entrance" },
    .{ "hatchery", "dave_start_hatchery" },
    .{ "viewing", "dave_start_path" },
    .{ "loose escape", "dave_loose" },
    .{ "sick illness", "dave_sick" },
    .{ "weakfence fence", "dave_fence" },
    .{ "repair repairs", "dave_repair" },
    .{ "contract contracts", "dave_broken" },
    .{ "water food comfort hunger thirst group feeder", "dave_care" },
    .{ "exhibit release hatch dig few_dinos dinosaur empty", "dave_dinos" },
    .{ "debt losing loss", "dave_money" },
    .{ "price", "dave_price" },
    .{ "staff staffing staff_housing cleaners grounds", "dave_staff" },
    .{ "research project", "dave_research" },
    .{ "amenity medical crowding shelter queue cover needs crowd safety", "dave_build" },
};

const dave_lines = blk: {
    @setEvalBranchQuota(20_000);
    var count: usize = 0;
    for (dave_groups) |group| count += 1 + std.mem.countScalar(u8, group[0], ' ');
    var entries: [count]struct { Text, Text } = undefined;
    var n: usize = 0;
    for (dave_groups) |group| {
        var words = std.mem.splitScalar(u8, group[0], ' ');
        while (words.next()) |word| {
            if (word.len == 0) @compileError("empty advice alias");
            for (entries[0..n]) |entry| {
                if (eq(entry[0], word)) @compileError("duplicate advice alias " ++ word);
            }
            entries[n] = .{ word, group[1] };
            n += 1;
        }
    }
    break :blk std.StaticStringMap(Text).initComptime(entries);
};

fn oneOf(key: Text, comptime keys: Text) bool {
    comptime var it = std.mem.tokenizeScalar(u8, keys, ' ');
    inline while (comptime it.next()) |option| if (eq(key, option)) return true;
    return false;
}

fn adult(who: u64, male: bool) Text {
    const men = [_]Text{ "m1", "m2", "m3" };
    const women = [_]Text{ "f1", "f2", "f3" };
    if (male) return men[@intCast(who % men.len)];
    return women[if (who % 16 == 0) 2 else @intCast(who % 2)];
}

fn thoughtFor(key: Text) ?Text {
    if (oneOf(key, "welcome met_owner")) return null;
    if (oneOf(key, "saw_wild dinosaurs saw_giant saw_newborn")) return "dinos";
    if (oneOf(key, "unsafe robbed kill_upset")) return "scared";
    if (oneOf(key, "long_grass wild_pests")) return "overgrown";
    if (oneOf(key, "scenery played")) return "incredible";
    if (eq(key, "too_dear")) return "expensive";
    if (eq(key, "sent_home")) return "leaving";
    if (eq(key, "saw_kill")) return "saw_hunt";
    if (eq(key, "launch_flop")) return "balloon_queue";
    return key;
}

const Topics = struct {
    rows: [20]Text = undefined,
    count: usize = 0,
    fn add(self: *Topics, topic: Text) void {
        if (self.count == self.rows.len) return;
        for (self.rows[0..self.count]) |other| if (eq(topic, other)) return;
        self.rows[self.count] = topic;
        self.count += 1;
    }
};

fn staff(s: *const Simulation, h: entities.Handle, role: entities.Role) Text {
    const a = s.ops.find(h) orelse return "driver_hello";
    const d = &a.duty;
    if (@import("../staff/staff_adviser.zig").role(role) != null) return @import("../staff/staff_adviser.zig").line(d);
    const working = d.phase == .working;
    const idle = d.phase == .idle;
    return switch (role) {
        .cleaner => if (idle) "cleaner_clean" else if (d.job.task != .sweep) "cleaner_hello" else if (working) "cleaner_sweep" else "cleaner_litter",
        .gardener => switch (d.job.task) {
            .mow => "landscaper_mow",
            .tend => "landscaper_garden",
            else => if (idle) "landscaper_tidy" else "landscaper_off",
        },
        .surveyor => if (idle) "services_wait" else if (d.job.task != .survey) "services_hello" else if (working) "services_notes" else "services_ask",
        .security, .guard => switch (d.job.task) {
            .shield => "guard_alert",
            .security => "guard_scene",
            .assist => if (d.job.subject != null) "guard_aid" else "guard_scene",
            else => if (role == .security or idle) "guard_hello" else "guard_patrol",
        },
        .medic => if (d.seats != 0) "paramedic_drive" else if (working) "paramedic_treat" else if (d.phase == .outbound) "paramedic_rush" else "paramedic_hello",
        .helicopter => switch (a.flight.landing) {
            .pad => if (idle) "paramedic_pad" else "pilot_back",
            .guest => "paramedic_rush",
            .clinic, .coast => "paramedic_drive",
            .animal => "pilot_ranger",
            .home => "pilot_sling",
        },
        .maintenance => if (d.job.task == .mend and working) "mechanic_fence" else if (d.job.task == .repair and working) "mechanic_fix" else if (d.job.order != 0) "staff_busy" else "mechanic_hello",
        .ranger => switch (d.job.task) {
            .care => if (working) "ranger_treat" else "staff_busy",
            .rescue, .collect => "ranger_job",
            else => if (d.job.order != 0) "staff_busy" else "ranger_hello",
        },
        .tour, .bus => switch (d.phase) {
            .boarding => "driver_board",
            .touring => "driver_tour",
            .calling, .driving => "driver_route",
            else => "driver_hello",
        },
        else => "driver_hello",
    };
}

test "Dave aliases map to speech lines independently of thought translation" {
    var count: usize = 0;
    for (dave_groups) |group| {
        var words = std.mem.tokenizeScalar(u8, group[0], ' ');
        while (words.next()) |word| {
            try std.testing.expectEqualStrings(group[1], dave_lines.get(word).?);
            count += 1;
        }
    }
    try std.testing.expectEqual(49, count);
    for ([_]Text{ "", "dave_", "paula:dig", "staffing2", "build:hq", "fee" }) |key| try std.testing.expect(dave_lines.get(key) == null);
    try std.testing.expect(thoughtFor("welcome") == null and thoughtFor("met_owner") == null);
    try std.testing.expectEqualStrings("dinos", thoughtFor("saw_newborn").?);
    try std.testing.expectEqualStrings("unknown", thoughtFor("unknown").?);
}
