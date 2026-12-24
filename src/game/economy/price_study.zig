//! Guests of each park have their own idea of a fair price. The player
//! learns it only from the Guest Services Office, one building type or the
//! park ticket at a time, and each office works on one request at a time.
const std = @import("std");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const Table = @import("../buildings/building_records.zig").Table;
const economy = @import("economy.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Text = []const u8;

/// The park ticket, beside the building types of the catalog.
pub const ticket: u16 = std.math.maxInt(u16);
const max_jobs = 32;
const max_kinds = 512;
const tag = "FPS1";

pub const Job = struct {
    lot: u32,
    subject: u16,
    /// Surveyor time spent so far, in ticks.
    done: u32 = 0,
};

pub const Found = struct { price: u32, day: u64 };

/// Half a day for one surveyor, a quarter for two.
pub fn effort(data: *const Data) u32 {
    return @intCast(@max(1, economy.dayTicks(data) / 2));
}

pub const State = struct {
    len: u8 = 0,
    rows: [max_jobs]Job = undefined,
    known: std.StaticBitSet(max_kinds) = .empty,
    /// The fair ticket moves with the park, so its answer has a date.
    admission: ?Found = null,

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

    pub fn knows(self: *const State, subject: u16) bool {
        if (subject == ticket) return self.admission != null;
        return subject < max_kinds and self.known.isSet(subject);
    }

    fn drop(self: *State, i: usize) void {
        std.mem.copyForwards(Job, self.rows[i .. self.len - 1], self.rows[i + 1 .. self.len]);
        self.len -= 1;
    }

    pub fn changed(self: *const State) bool {
        return self.len != 0 or self.known.count() != 0 or self.admission != null;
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
        try w.writeInt(u16, @intCast(self.known.count()), .little);
        var it = self.known.iterator(.{});
        while (it.next()) |kind| try w.writeInt(u16, @intCast(kind), .little);
        const found = self.admission orelse Found{ .price = 0, .day = 0 };
        try w.writeInt(u32, found.price, .little);
        try w.writeInt(u64, found.day, .little);
    }

    /// Parks saved before price studies have no record here.
    pub fn read(r: *std.Io.Reader, data: *const Data, day: u64) !State {
        var self = State{};
        if (r.bufferedLen() == 0) return self;
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.take(4), tag)) return error.InvalidPriceStudy;
        self.len = try r.takeByte();
        if (self.len > max_jobs) return error.InvalidPriceStudy;
        for (self.rows[0..self.len], 0..) |*row, i| {
            row.* = .{ .lot = try r.takeInt(u32, .little), .subject = try r.takeInt(u16, .little), .done = try r.takeInt(u32, .little) };
            if (row.lot == 0 or !sells(data, row.subject) or row.done >= effort(data)) return error.InvalidPriceStudy;
            for (self.rows[0..i]) |prior| if (prior.lot == row.lot or prior.subject == row.subject) return error.InvalidPriceStudy;
        }
        for (0..try r.takeInt(u16, .little)) |_| {
            const kind = try r.takeInt(u16, .little);
            if (kind == ticket or !sells(data, kind) or self.known.isSet(kind)) return error.InvalidPriceStudy;
            self.known.set(kind);
        }
        const found = Found{ .price = try r.takeInt(u32, .little), .day = try r.takeInt(u64, .little) };
        if (found.day > day or found.price > 1_000_000 or (found.day == 0 and found.price != 0)) return error.InvalidPriceStudy;
        if (found.day != 0) self.admission = found;
        if (!self.changed()) return error.InvalidPriceStudy;
        return self;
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
    if (subject >= @min(max_kinds, data.buildings.len)) return false;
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
    if (subject != ticket and state.knows(subject)) return error.NoChange;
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
            state.admission = .{ .price = value, .day = book.day };
        } else {
            state.known.set(subject);
            value = book.prices.fair(data, subject);
        }
        s.events.emit(.{ .tick = s.time.tick, .kind = .price_studied, .value = value, .detail = id(data, subject) });
    }
}

test {
    _ = @import("price_study_test.zig");
}
