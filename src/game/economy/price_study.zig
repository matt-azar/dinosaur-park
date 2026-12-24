//! Guests of each park have their own idea of a fair price. The player
//! learns it only from the Guest Services Office, one building type or the
//! park ticket at a time, and each office works on one request at a time.
//! An answer keeps its date. What guests think moves on, and only another
//! study brings a newer figure.
const std = @import("std");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const Table = @import("../buildings/building_records.zig").Table;
const economy = @import("economy.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const prices = @import("prices.zig");
const Text = []const u8;

/// The park ticket, beside the building types of the catalog.
pub const ticket: u16 = std.math.maxInt(u16);
const max_jobs = 32;
const max_answers = 128;
const tag = "FPS2";
const dateless = "FPS1";

pub const Job = struct {
    lot: u32,
    subject: u16,
    /// Surveyor time spent so far, in ticks.
    done: u32 = 0,
};

/// What a study found on its day.
pub const Found = struct {
    subject: u16,
    day: u64,
    /// The fair ticket.
    price: u32 = 0,
    /// For a building type, the guests asked. Their fair prices cover its
    /// whole range.
    guests: prices.Guests = .{},
};

/// Half a day for one surveyor, a quarter for two.
pub fn effort(data: *const Data) u32 {
    return @intCast(@max(1, economy.dayTicks(data) / 2));
}

pub const State = struct {
    len: u8 = 0,
    rows: [max_jobs]Job = undefined,
    /// The latest answer on each subject, in order of subject.
    answers: [max_answers]Found = undefined,
    answered: u8 = 0,

    pub fn jobs(self: *const State) []const Job {
        return self.rows[0..self.len];
    }

    pub fn job(self: *const State, subject: u16) ?Job {
        for (self.jobs()) |row| if (row.subject == subject) return row;
        return null;
    }

    pub fn at(self: *const State, lot: u32) ?Job {
        for (self.jobs()) |row| if (row.lot == lot) return row;
        return null;
    }

    pub fn found(self: *const State, subject: u16) ?Found {
        for (self.answers[0..self.answered]) |row| if (row.subject == subject) return row;
        return null;
    }

    /// The guests a building type was last studied with. Ask them for its
    /// fair prices, which stay as they were that day.
    pub fn guests(self: *const State, book: *const prices.Prices, subject: u16) ?prices.Guests {
        var asked = (self.found(subject) orelse return null).guests;
        asked.seed = book.market.seed;
        return asked;
    }

    pub fn learn(self: *State, answer: Found) void {
        var i: usize = 0;
        while (i < self.answered and self.answers[i].subject < answer.subject) i += 1;
        if (i == self.answered or self.answers[i].subject != answer.subject) {
            // More types than any catalog of ours sells from.
            if (self.answered == max_answers) return;
            std.mem.copyBackwards(Found, self.answers[i + 1 .. self.answered + 1], self.answers[i..self.answered]);
            self.answered += 1;
        }
        self.answers[i] = answer;
    }

    fn drop(self: *State, i: usize) void {
        std.mem.copyForwards(Job, self.rows[i .. self.len - 1], self.rows[i + 1 .. self.len]);
        self.len -= 1;
    }

    pub fn changed(self: *const State) bool {
        return self.len != 0 or self.answered != 0;
    }

    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        if (!self.changed()) return;
        try w.writeAll(tag);
        try w.writeByte(self.len);
        for (self.jobs()) |row| {
            try w.writeInt(u32, row.lot, .little);
            try w.writeInt(u16, row.subject, .little);
            try w.writeInt(u32, row.done, .little);
        }
        try w.writeByte(self.answered);
        for (self.answers[0..self.answered]) |row| {
            try w.writeInt(u16, row.subject, .little);
            try w.writeInt(u64, row.day, .little);
            try w.writeInt(u32, row.price, .little);
            try w.writeInt(u16, row.guests.rating, .little);
            try w.writeInt(i16, row.guests.season, .little);
            try w.writeInt(u32, row.guests.day, .little);
        }
    }

    /// Parks saved before price studies have no record here.
    pub fn read(r: *std.Io.Reader, data: *const Data, day: u64) !State {
        var self = State{};
        if (r.bufferedLen() == 0) return self;
        if (r.bufferedLen() < 4) return error.InvalidPriceStudy;
        const version = try r.take(4);
        const dated = std.mem.eql(u8, version, tag);
        if (!dated and !std.mem.eql(u8, version, dateless)) return error.InvalidPriceStudy;
        self.len = try r.takeByte();
        if (self.len > max_jobs) return error.InvalidPriceStudy;
        for (self.rows[0..self.len], 0..) |*row, i| {
            row.* = .{ .lot = try r.takeInt(u32, .little), .subject = try r.takeInt(u16, .little), .done = try r.takeInt(u32, .little) };
            if (row.lot == 0 or !sells(data, row.subject) or row.done >= effort(data)) return error.InvalidPriceStudy;
            for (self.rows[0..i]) |prior| if (prior.lot == row.lot or prior.subject == row.subject) return error.InvalidPriceStudy;
        }
        if (dated) try self.readAnswers(r, data, day) else try self.readDateless(r, data, day);
        if (!self.changed()) return error.InvalidPriceStudy;
        return self;
    }

    fn readAnswers(self: *State, r: *std.Io.Reader, data: *const Data, day: u64) !void {
        const count = try r.takeByte();
        if (count > max_answers) return error.InvalidPriceStudy;
        for (0..count) |i| {
            const row = Found{
                .subject = try r.takeInt(u16, .little),
                .day = try r.takeInt(u64, .little),
                .price = try r.takeInt(u32, .little),
                .guests = .{
                    .rating = try r.takeInt(u16, .little),
                    .season = try r.takeInt(i16, .little),
                    .day = try r.takeInt(u32, .little),
                },
            };
            if (!sells(data, row.subject) or row.day == 0 or row.day > day or row.price > 1_000_000 or
                row.guests.rating > 10_000 or @abs(@as(i32, row.guests.season)) > 1000 or row.guests.day > day or
                (i > 0 and row.subject <= self.answers[i - 1].subject)) return error.InvalidPriceStudy;
            self.learn(row);
        }
    }

    /// Before fair prices moved, a building type's answer had no date. It
    /// keeps the prices it showed and takes the day of loading.
    fn readDateless(self: *State, r: *std.Io.Reader, data: *const Data, day: u64) !void {
        for (0..try r.takeInt(u16, .little)) |_| {
            const kind = try r.takeInt(u16, .little);
            if (kind == ticket or !sells(data, kind) or self.found(kind) != null) return error.InvalidPriceStudy;
            self.learn(.{ .subject = kind, .day = day });
        }
        const price = try r.takeInt(u32, .little);
        const asked = try r.takeInt(u64, .little);
        if (asked > day or price > 1_000_000 or (asked == 0 and price != 0)) return error.InvalidPriceStudy;
        if (asked != 0) self.learn(.{ .subject = ticket, .day = asked, .price = price });
    }

    /// A request is lost with its office.
    pub fn close(self: *State, lot: u32) void {
        for (self.jobs(), 0..) |row, i| if (row.lot == lot) return self.drop(i);
    }

    /// Every request must sit in a real office. One whose office is gone
    /// is dropped, as it would be in play.
    pub fn validate(self: *State, data: *const Data, table: *const Table) !void {
        var i: usize = 0;
        while (i < self.len) {
            const lot = table.get(self.rows[i].lot) orelse {
                self.drop(i);
                continue;
            };
            if (lot.definition(data).kind != .guest_services) return error.InvalidPriceStudy;
            i += 1;
        }
    }
};

fn sells(data: *const Data, subject: u16) bool {
    if (subject == ticket) return true;
    if (subject >= data.buildings.len) return false;
    const b = &data.buildings[subject];
    return b.price != 0 or b.meal_price != 0 or b.items.len != 0;
}

pub fn name(data: *const Data, subject: u16) Text {
    return if (subject == ticket) "park ticket" else data.buildings[subject].name;
}

pub fn id(data: *const Data, subject: u16) Text {
    return if (subject == ticket) "entrance" else data.buildings[subject].id;
}

fn parse(data: *const Data, text: Text) !u16 {
    if (std.mem.eql(u8, text, "entrance")) return ticket;
    for (data.buildings, 0..) |b, i| {
        if (std.mem.eql(u8, b.id, text) and sells(data, @intCast(i))) return @intCast(i);
    }
    return error.UnknownPrice;
}

fn surveyors(s: *const Simulation, lot: u32) u32 {
    var n: u32 = 0;
    for (s.ops.actors.items) |*a| n += @intFromBool(a.duty.post.role == .surveyor and a.duty.post.lot == lot);
    return n;
}

/// Hand a request to the free office with the most surveyors. Returns the
/// subject's stable ID for the event.
pub fn request(s: *Simulation, text: Text) !Text {
    const data = s.catalog.?.data();
    const subject = try parse(data, text);
    const state = &s.economy.?.studies;
    if (state.job(subject) != null) return error.StudyUnderWay;
    var offices: usize = 0;
    var staffed: usize = 0;
    var best: u32 = 0;
    var most: u32 = 0;
    for (s.buildings.rows.items) |e| {
        if (e.definition(data).kind != .guest_services or e.ready > s.time.tick) continue;
        offices += 1;
        const crew = surveyors(s, e.id);
        staffed += @intFromBool(crew != 0);
        if (state.at(e.id) == null and crew > most) {
            most = crew;
            best = e.id;
        }
    }
    if (offices == 0) return error.NoGuestOffice;
    if (staffed == 0) return error.NoSurveyors;
    if (best == 0 or state.len == max_jobs) return error.OfficesBusy;
    state.rows[state.len] = .{ .lot = best, .subject = subject };
    state.len += 1;
    return id(data, subject);
}

/// Each morning, and once on loading, take what guests think is fair from
/// the park. It depends only on saved records and the day.
pub fn follow(s: *Simulation) void {
    const book = if (s.economy) |*e| e else return;
    var sum: f64 = 0;
    var rated: f64 = 0;
    for (1..4) |back| {
        if (book.day <= back) break;
        sum += s.visits.books.rating(book.day - back) orelse continue;
        rated += 1;
    }
    const weather = @import("../../world/weather.zig");
    const noon = @as(f64, @floatFromInt((book.day - 1) % weather.days)) + 0.5;
    book.prices.market = .{
        .seed = s.input.seed,
        .rating = if (rated == 0) prices.Guests.usual_rating else @intFromFloat(@round(std.math.clamp(sum / rated, 0, 1) * 10_000)),
        .season = @intFromFloat(@round(1000 * weather.swing(noon))),
        .day = @intCast(@min(book.day, std.math.maxInt(u32))),
    };
}

/// Once a second. A request waits while its office has nobody on duty.
pub fn advance(s: *Simulation) void {
    if (s.time.tick % HZ != 0) return;
    const book = if (s.economy) |*e| e else return;
    const state = &book.studies;
    const data = s.catalog.?.data();
    var i: usize = 0;
    while (i < state.len) {
        const row = &state.rows[i];
        row.done += surveyors(s, row.lot) * HZ;
        if (row.done < effort(data)) {
            i += 1;
            continue;
        }
        const subject = row.subject;
        state.drop(i);
        var value: u32 = 0;
        if (subject == ticket) {
            value = @intFromFloat(@round(@import("../visitors/visitor_people.zig").report(s).fair_fee));
            state.learn(.{ .subject = ticket, .day = book.day, .price = value });
        } else {
            state.learn(.{ .subject = subject, .day = book.day, .guests = book.prices.market });
            value = book.prices.fair(data, subject);
        }
        s.events.emit(.{ .tick = s.time.tick, .kind = .price_studied, .value = value, .detail = id(data, subject) });
    }
}

test {
    _ = @import("price_study_test.zig");
}
