//! Dave's local question classifier, matching tools/dave/brain.py.
//! The model only selects an intent and extracts names. Answers and
//! executable actions come exclusively from the current game state.
const std = @import("std");
const Text = []const u8;
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const words_limit = 128;
const dimensions = 128;
const hidden = 256;
pub const Kind = enum { species, building, staff, tech, site, study };
pub const Intent = enum {
    money,
    income,
    costs,
    fee,
    prices,
    rating,
    complaints,
    praise,
    guests,
    dinos,
    dino_health,
    loose,
    fences,
    staff,
    litter,
    crowding,
    needs,
    research,
    unlock,
    digs,
    genome,
    goals,
    weather,
    urgent,
    buildings,
    broken,
    safety,
    scenery,
    buses,
    marketing,
    lodges,
    security,
    gates,
    how_rating,
    how_excite,
    how_needs,
    how_fences,
    how_care,
    how_newdinos,
    how_sell,
    how_staff,
    how_money,
    how_controls,
    species_info,
    building_info,
    how_storms,
    how_save,
    how_medical,
    reserve,
    survival,
    missions,
    interiors,
    breeding,
    seasons,
    hello,
    thanks,
    who,
    help,
    other,
};
const keys = std.enums.values(Kind);
const units = dimensions + keys.len;
const categories = std.enums.values(Intent);
const Table = std.json.ArrayHashMap(Text);
const Head = struct {
    intents: []const Intent,
    kinds: []const Kind,
    species_word: Text,
    threshold: f64,
    forms: std.json.ArrayHashMap(Table),
    vocabulary: Table,
    inputs: u32,
    hidden: u32,
    tests: []const struct { q: Text, intent: Intent, conf: f64 },
};

const Model = struct {
    arena: std.heap.ArenaAllocator,
    head: Head,
    scale: f64,
    words: std.StringHashMapUnmanaged(u32) = .empty,
    terms: std.StringHashMapUnmanaged(void) = .empty,
    vectors: []const i8,
    w1: []const f32,
    b1: []const f32,
    w2: []const f32,
    b2: []const f32,

    fn floats(a: Allocator, in: *Reader, n: usize) ![]const f32 {
        const values = try a.alloc(f32, n);
        for (values) |*v| {
            v.* = @bitCast(try in.takeInt(u32, .little));
            if (!std.math.isFinite(v.*) or @abs(v.*) > 1e6) return error.InvalidDaveModel;
        }
        return values;
    }

    fn init(allocator: Allocator, io: std.Io, dir: std.Io.Dir) !Model {
        var arena = std.heap.ArenaAllocator.init(allocator);
        errdefer arena.deinit();
        const a = arena.allocator();
        const word_bytes = try dir.readFileAlloc(io, "words.bin", a, .limited(8 * 1024 * 1024));
        const head_bytes = try dir.readFileAlloc(io, "head.bin", a, .limited(2 * 1024 * 1024));
        var words = Reader.fixed(word_bytes);
        var classifier = Reader.fixed(head_bytes);
        if (!std.mem.eql(u8, try words.take(7), "DAVEW1\n") or !std.mem.eql(u8, try classifier.take(7), "DAVEH2\n")) return error.InvalidDaveModel;
        const count = try words.takeInt(u32, .little);
        if (count > 50000 or count == 0 or try words.takeInt(u32, .little) != dimensions) return error.InvalidDaveModel;
        const scale: f32 = @bitCast(try words.takeInt(u32, .little));
        if (!(scale > 0 and scale < 1)) return error.InvalidDaveModel;
        const list = try words.take(try words.takeInt(u32, .little));
        const vecs = try words.take(count * dimensions);
        const header = try classifier.take(try classifier.takeInt(u32, .little));
        const head = try std.json.parseFromSliceLeaky(Head, a, header, .{});
        if (head.hidden != hidden or head.inputs != units or head.intents.len != categories.len or head.kinds.len != keys.len or !(head.threshold >= 0 and head.threshold <= 1)) return error.InvalidDaveModel;
        var result = Model{
            .arena = undefined,
            .head = head,
            .scale = scale,
            .vectors = @ptrCast(vecs),
            .w1 = try floats(a, &classifier, hidden * units),
            .b1 = try floats(a, &classifier, hidden),
            .w2 = try floats(a, &classifier, categories.len * hidden),
            .b2 = try floats(a, &classifier, categories.len),
        };
        if (classifier.bufferedLen() != 0 or words.bufferedLen() != 0) return error.InvalidDaveModel;
        try result.words.ensureTotalCapacity(a, count);
        var names = std.mem.splitScalar(u8, list, '\n');
        var i: u32 = 0;
        while (names.next()) |token| : (i += 1) {
            if (i >= count or token.len == 0 or result.words.contains(token)) return error.InvalidDaveModel;
            result.words.putAssumeCapacity(token, i);
        }
        if (i != count) return error.InvalidDaveModel;
        for (head.kinds) |kind| {
            const forms = head.forms.map.get(@tagName(kind)) orelse return error.InvalidDaveModel;
            for (forms.map.keys(), forms.map.values()) |form, key| {
                if (form.len > 256 or key.len > 96 or key.len == 0) return error.InvalidDaveModel;
                var pieces = std.mem.tokenizeScalar(u8, form, ' ');
                while (pieces.next()) |piece| try result.terms.put(a, piece, {});
            }
        }
        result.arena = arena;
        return result;
    }

    const Best = struct {
        token: Text = "",
        rank: u32 = std.math.maxInt(u32),

        fn consider(best: *Best, model: *const Model, word: Text, swap: bool) void {
            const term = model.terms.getKey(word);
            const alias = model.head.vocabulary.map.getKey(word);
            if (swap and term == null and alias == null) return;
            const entry = model.words.getEntry(word);
            const rank = if (entry) |e| e.value_ptr.* else if (term != null) @as(u32, 1 << 29) else if (alias != null) @as(u32, (1 << 29) + 1) else return;
            if (rank >= best.rank) return;
            best.rank = rank;
            best.token = if (entry) |e| e.key_ptr.* else term orelse alias.?;
        }
    };

    fn correct(self: *const Model, word: Text) Text {
        const n = word.len;
        if (n < 4 or n > 24 or numeric(word) or self.words.contains(word) or self.terms.contains(word) or self.head.vocabulary.map.contains(word)) return word;
        var tmp: [25]u8 = undefined;
        var best = Best{};
        var names = Best{};
        for (0..n) |i| {
            @memcpy(tmp[0..i], word[0..i]);
            @memcpy(tmp[i .. n - 1], word[i + 1 ..]);
            best.consider(self, tmp[0 .. n - 1], false);
        }
        for (0..n - 1) |i| {
            @memcpy(tmp[0..n], word);
            std.mem.swap(u8, &tmp[i], &tmp[i + 1]);
            names.consider(self, tmp[0..n], true);
            best.consider(self, tmp[0..n], false);
        }
        if (names.token.len != 0) return names.token;
        for ("abcdefghijklmnopqrstuvwxyz") |letter| {
            for (0..n) |i| {
                @memcpy(tmp[0..n], word);
                tmp[i] = letter;
                best.consider(self, tmp[0..n], false);
            }
            for (0..n + 1) |i| {
                @memcpy(tmp[0..i], word[0..i]);
                tmp[i] = letter;
                @memcpy(tmp[i + 1 .. n + 1], word[i..]);
                best.consider(self, tmp[0 .. n + 1], false);
            }
        }
        return if (best.token.len != 0) best.token else word;
    }

    fn resolve(self: *const Model, words: []const Text) ?Name {
        var buf: [256]u8 = undefined;
        var n = @min(4, words.len);
        while (n > 0) : (n -= 1) {
            var pos: usize = 0;
            for (words[0..n]) |word| {
                if (pos + word.len + @as(usize, @intFromBool(pos > 0)) > buf.len) break;
                if (pos > 0) {
                    buf[pos] = ' ';
                    pos += 1;
                }
                @memcpy(buf[pos..][0..word.len], word);
                pos += word.len;
            } else {
                for (self.head.kinds) |kind| {
                    const forms = self.head.forms.map.get(@tagName(kind)).?;
                    if (forms.map.get(buf[0..pos])) |key| return .{ .kind = kind, .key = key, .len = n };
                }
            }
        }
        return null;
    }

    fn score(self: *const Model, result: *Analysis) void {
        var x: [units]f32 = @splat(0);
        for (result.tokens[0..result.num_tokens]) |word| {
            if (numeric(word)) continue;
            const token = self.head.vocabulary.map.get(word) orelse word;
            const rank = self.words.get(token) orelse continue;
            const row = self.vectors[rank * dimensions ..][0..dimensions];
            for (x[0..dimensions], row) |*value, byte| value.* = @floatCast(@as(f64, value.*) + @as(f64, @floatFromInt(byte)) * self.scale);
            result.known += 1;
        }
        var norm: f64 = 0;
        for (x[0..dimensions]) |v| norm += @as(f64, v) * v;
        if (norm > 0) {
            const length = @sqrt(norm);
            for (x[0..dimensions]) |*v| v.* = @floatCast(@as(f64, v.*) / length);
        }
        for (result.names()) |n| {
            const i = std.mem.findScalar(Kind, self.head.kinds, n.kind).?;
            x[dimensions + i] = 1;
        }
        var neurons: [hidden]f32 = undefined;
        for (&neurons, self.b1, 0..) |*value, bias, j| {
            var total: f64 = bias;
            for (x, self.w1[j * units ..][0..units]) |v, w| total += @as(f64, v) * w;
            value.* = @floatCast(@max(0, total));
        }
        var scores: [categories.len]f32 = undefined;
        var peak: f32 = -std.math.inf(f32);
        for (&scores, self.b2, 0..) |*value, bias, j| {
            var total: f64 = bias;
            for (neurons, self.w2[j * hidden ..][0..hidden]) |v, w| total += @as(f64, v) * w;
            value.* = @floatCast(total);
            peak = @max(peak, value.*);
        }
        var best: usize = 0;
        var second: ?usize = null;
        var sum: f64 = 0;
        for (&scores, 0..) |*v, j| {
            v.* = @exp(v.* - peak);
            sum += v.*;
            if (v.* > scores[best]) {
                second = best;
                best = j;
            } else if (j != best and (second == null or v.* > scores[second.?])) second = j;
        }
        result.intent = self.head.intents[best];
        result.second = self.head.intents[second.?];
        result.confidence = scores[best] / sum;
        result.threshold = self.head.threshold;
    }
};

var brain: ?Model = null;

pub fn load(a: Allocator, io: std.Io, dir: std.Io.Dir) !void {
    const model = try Model.init(a, io, dir);
    unload();
    brain = model;
}
pub fn unload() void {
    if (brain) |*model| model.arena.deinit();
    brain = null;
}
pub fn loaded() bool {
    return brain != null;
}

fn numeric(word: Text) bool {
    if (word.len == 0) return false;
    for (word) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

pub const Name = struct { kind: Kind, key: Text, len: usize, at: usize = 0 };
pub const Analysis = struct {
    intent: Intent = .other,
    second: Intent = .other,
    confidence: f64 = 0,
    threshold: f64 = 0.45,
    known: usize = 0,
    // Corrected words borrow this buffer or the immutable model.
    bytes: [256]u8 = undefined,
    words: [words_limit]Text = undefined,
    count: usize = 0,
    tokens: [words_limit]Text = undefined,
    num_tokens: usize = 0,
    remainder: [words_limit]Text = undefined,
    other: usize = 0,
    matched: [words_limit]Name = undefined,
    num_matched: usize = 0,

    pub fn names(self: *const Analysis) []const Name {
        return self.matched[0..self.num_matched];
    }
    pub fn all(self: *const Analysis) []const Text {
        return self.words[0..self.count];
    }
    pub fn rest(self: *const Analysis) []const Text {
        return self.remainder[0..self.other];
    }

    pub fn has(self: *const Analysis, token: Text) bool {
        for (self.all()) |word| if (std.mem.eql(u8, word, token)) return true;
        return false;
    }
    pub fn any(self: *const Analysis, alternatives: Text) bool {
        var list = std.mem.tokenizeScalar(u8, alternatives, ' ');
        while (list.next()) |token| if (self.has(token)) return true;
        return false;
    }
    pub fn firstNumber(self: *const Analysis) ?u32 {
        for (self.all()) |word| if (word.len <= 9 and numeric(word)) return std.fmt.parseInt(u32, word, 10) catch continue;
        return null;
    }

    pub fn split(self: *Analysis, text: Text) void {
        self.* = .{};
        const line = text[0..@min(text.len, self.bytes.len)];
        var at: usize = 0;
        var start: usize = 0;
        var i: usize = 0;
        while (i <= line.len) : (i += 1) {
            const c = if (i < line.len) line[i] else 0;
            if (std.ascii.isAlphanumeric(c)) {
                self.bytes[at] = std.ascii.toLower(c);
                at += 1;
            } else if (c == '\'') continue else if (std.mem.startsWith(u8, line[i..], "’")) {
                i += 2;
            } else if (at > start) {
                const raw = self.bytes[start..at];
                self.words[self.count] = raw;
                self.count += 1;
                start = at;
            }
        }
    }

    pub fn read(self: *Analysis, text: Text) void {
        self.split(text);
        const model = if (brain) |*m| m else return;
        for (self.words[0..self.count]) |*word| word.* = model.correct(word.*);
        var i: usize = 0;
        while (i < self.count) {
            if (model.resolve(self.all()[i..])) |hit| {
                self.matched[self.num_matched] = hit;
                self.matched[self.num_matched].at = self.other;
                self.num_matched += 1;
                if (hit.kind == .species) {
                    self.tokens[self.num_tokens] = model.head.species_word;
                    self.num_tokens += 1;
                } else {
                    @memcpy(self.tokens[self.num_tokens..][0..hit.len], self.words[i..][0..hit.len]);
                    self.num_tokens += hit.len;
                }
                i += hit.len;
            } else {
                self.tokens[self.num_tokens] = self.words[i];
                self.num_tokens += 1;
                self.remainder[self.other] = self.words[i];
                self.other += 1;
                i += 1;
            }
        }
        model.score(self);
    }
};

test "every question in Dave's shipped model matches the reference classification" {
    const t = std.testing;
    const io = t.io;
    var dir = std.Io.Dir.cwd().openDir(io, "assets/dave", .{}) catch std.Io.Dir.cwd().openDir(io, "../assets/dave", .{}) catch return error.SkipZigTest;
    defer dir.close(io);
    try load(t.allocator, io, dir);
    defer unload();
    const head = brain.?.head;
    var result = Analysis{};
    for (head.tests) |row| {
        result.read(row.q);
        errdefer std.debug.print("question {s}\n", .{row.q});
        try t.expectEqual(row.intent, result.intent);
        try t.expectApproxEqAbs(row.conf, result.confidence, 0.0002);
    }
}

/// Reference questions belong to the loaded model. Used by the headless
/// smoke check to exercise live lookups without training or touching RNG.
pub fn reference(index: usize) ?Text {
    const model = if (brain) |*m| m else return null;
    return if (index < model.head.tests.len) model.head.tests[index].q else null;
}

// A rushed price question can omit the vowels in a building name. Restrict
// this fallback to unique, multiword labels after ordinary name resolution.
fn skeleton(words: []const Text, out: *[40]u8) ?Text {
    if (words.len < 2) return null;
    var n: usize = 0;
    for (words, 0..) |word, i| {
        if (n + word.len + @as(usize, @intFromBool(i > 0)) > out.len) return null;
        if (i != 0) {
            out[n] = ' ';
            n += 1;
        }
        for (word) |letter| {
            if (std.mem.findScalar(u8, "aeiou", letter) != null) continue;
            out[n] = letter;
            n += 1;
        }
    }
    if (n < 6) return null;
    return out[0..n];
}

pub fn priceAlias(text: Text, data: *const @import("../../integration/catalog.zig").Data) ?Text {
    var raw = Analysis{};
    raw.split(text);
    var tokens: [24]Text = undefined;
    var n: usize = 0;
    outer: for (raw.all()) |word| {
        for ([_]Text{ "the", "a", "an", "our", "my", "please", "dave", "any" }) |filler| {
            if (std.mem.eql(u8, filler, word)) continue :outer;
        }
        if (n == tokens.len) return null;
        tokens[n] = word;
        n += 1;
    }
    if (n < 5) return null;
    const start: usize = if (std.mem.eql(u8, tokens[0], "how") and std.mem.eql(u8, tokens[1], "much")) 3 else if (std.mem.eql(u8, tokens[0], "what") and std.mem.eql(u8, tokens[1], "does")) 2 else return null;
    const verb = tokens[start - 1];
    if (std.mem.eql(u8, tokens[n - 1], "cost")) n -= 1 else if (std.mem.eql(u8, verb, "does")) return null;
    if (!std.mem.eql(u8, verb, "does") and !std.mem.eql(u8, verb, "for") and !std.mem.eql(u8, verb, "is")) return null;
    var key: [40]u8 = undefined;
    const short = skeleton(tokens[start..n], &key) orelse return null;
    var found: ?Text = null;
    for (data.buildings) |b| {
        if (b.hidden) continue;
        var label = Analysis{};
        label.split(b.name);
        var buf: [40]u8 = undefined;
        if (!std.mem.eql(u8, short, skeleton(label.all(), &buf) orelse continue)) continue;
        if (found != null) return null;
        found = b.id;
    }
    return found;
}
