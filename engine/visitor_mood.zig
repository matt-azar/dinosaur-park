//! Each visitor keeps a record of the visit. The needs kernel supplies the
//! current condition, so inspecting or rating a visitor never advances time.
const std = @import("std");
const Service = @import("catalog.zig").Service;

pub const Input = struct {
    hunger: f64 = 0,
    thirst: f64 = 0,
    bladder: f64 = 0,
    energy: f64 = 1,
    paid: u32 = 0, // what this member paid at admission
    fair: f64 = 200, // Settings.fee_anchor
    elapsed_s: f64 = 46, // a visit old enough to judge the ticket
    crowding: f64 = 0, // guests per path tile
    litter: f64 = 0, // exposure from 0 to 1
    wait_s: f64 = 0, // longest wait for a ride
    closed: bool = false, // sent home early
    child: bool = false,
    soaked: f64 = 0,
};

// Stored by number. Keep the order stable in saves.
const Thought = enum(u8) {
    welcome,
    dinosaurs,
    few_dinos,
    tour,
    museum,
    souvenir,
    value,
    expensive,
    too_dear,
    no_food,
    no_drink,
    no_restroom,
    no_seat,
    dirty,
    crowded,
    queue,
    sent_home,
    storm,
};

fn bit(which: Service) u16 {
    return @as(u16, 1) << @backingInt(which);
}

const service_mask: u16 = (1 << std.enums.values(Service).len) - 1;

// Record the largest penalty for the inspector. Every unmet need still
// counts toward happiness. Equal penalties keep the first thought.
const Review = struct {
    score: f64,
    thought: Thought,
    largest: f64 = 0,

    fn deduct(r: *Review, loss: f64, thought: Thought) void {
        if (!(loss > 0)) return;
        r.score -= loss;
        if (loss > r.largest) {
            r.largest = loss;
            r.thought = thought;
        }
    }
};

pub const Mood = struct {
    excitement: f64 = 0,
    amenity: f64 = 0,
    served: u16 = 0,
    refused: u16 = 0,
    feedback: u8 = 0,

    pub fn validate(self: *const Mood) !void {
        if (!(self.excitement >= 0 and self.excitement <= 1.2) or
            !(self.amenity >= 0 and self.amenity <= 0.2) or
            (self.served | self.refused) & ~service_mask != 0 or
            self.feedback >= std.enums.values(Thought).len)
            return error.InvalidVisitorMood;
    }

    pub fn primary(self: *const Mood) []const u8 {
        return @tagName(@as(Thought, @fromBackingInt(self.feedback)));
    }

    pub fn used(self: *const Mood, which: Service) bool {
        return self.served & bit(which) != 0;
    }

    /// Reward is the gain for this sighting. The ceiling rises from 55%
    /// with one species to 100% with four. Museum visits add on top.
    pub fn watch(self: *Mood, reward: f64, species_count: usize) void {
        if (species_count == 0 or !(reward > 0)) return;
        const extra: f64 = @floatFromInt(@min(3, species_count - 1));
        const museum: f64 = if (self.used(.museum)) 0.25 else 0;
        const cap = @min(1.2, 1.2 * (0.55 + 0.15 * extra) + museum);
        self.excitement = @max(self.excitement, @min(cap, self.excitement + reward));
    }

    /// Record a completed service. The caller applies relief to the needs
    /// kernel separately. Meals can be repeated, attractions count once.
    pub fn service(self: *Mood, which: Service) void {
        switch (which) {
            .tour, .museum, .view, .souvenir => if (self.used(which)) return,
            else => {},
        }
        self.served |= bit(which);
        const gain: f64 = switch (which) {
            .hunger, .tour => 0.05,
            .meal => 0.07,
            .thirst, .view => 0.03,
            .bladder, .souvenir => 0.04,
            .museum, .room, .first_aid, .rest, .play, .shelter => 0,
        };
        self.amenity = @min(0.2, self.amenity + gain);
        if (which == .museum) self.excitement = @min(1.2, self.excitement + 0.25);
    }

    /// One complaint per kind, including purchases made well above fair.
    pub fn refuse(self: *Mood, which: Service) void {
        self.refused |= bit(which);
    }

    pub fn rate(self: *Mood, input: Input) f64 {
        const e = @min(1, self.excitement);
        const tour = self.used(.tour);
        var r: Review = .{
            .score = 0.4 + 0.45 * e + self.amenity,
            .thought = if (e > 0) .dinosaurs else .welcome,
        };
        if (self.used(.play)) r.score += if (input.child) @as(f64, 0.04) else 0.02;
        if (self.used(.souvenir)) r.thought = .souvenir;
        if (self.used(.museum)) r.thought = .museum;
        if (tour) r.thought = .tour;

        // Game.ticket_value. A discounted ticket can be a bargain without
        // increasing the score. Compare the visit to the fair ticket.
        if (input.elapsed_s > 45 and input.fair > 0 and input.fair <= 1e6) {
            const paid: f64 = @floatFromInt(input.paid);
            const worth = input.fair * 0.4 + input.fair * 1.4 * e + (if (tour) input.fair * 0.24 else 0);
            const scale = input.fair * 2.4;
            r.score += std.math.clamp((worth - input.fair) / scale, 0, 0.1);
            if (e < 0.25 and !tour) r.thought = .few_dinos;
            if (e > 0.5 and worth - paid >= scale * 0.08) r.thought = .value;
            r.deduct(@min(0.0625, (paid - worth * 1.5) / scale), .expensive);
        }
        const complaints: f64 = @floatFromInt(@popCount(self.refused));
        r.deduct(@min(0.03, complaints * 0.01), .too_dear);
        r.deduct((@min(input.hunger, 1) - 0.7) * 0.6, .no_food);
        r.deduct((@min(input.thirst, 1) - 0.7) * 0.6, .no_drink);
        r.deduct((@min(input.bladder, 1) - 0.7) * 0.6, .no_restroom);
        r.deduct((0.25 - @max(input.energy, 0)) * 0.6, .no_seat);
        // Game.STORM_PENALTY and Visitor._update_happiness.
        r.deduct(0.08 * @min(1, input.soaked / 15), .storm);
        r.deduct(@min(input.litter * 1.5, 1) * 0.12, .dirty);
        r.deduct(@min((input.crowding - 2.5) * 0.06, 0.08), .crowded);
        // Waiting already costs time and worsens needs. Reaching the
        // safari's patience limit leaves a complaint without a second cost.
        if (input.wait_s >= 80 and r.largest == 0) r.thought = .queue;
        if (input.closed) {
            r.score -= 0.05;
            r.thought = .sent_home;
        }
        self.feedback = @backingInt(r.thought);
        return std.math.clamp(r.score, 0, 1);
    }
};

const t = std.testing;

fn expectReview(m: *Mood, input: Input, score: f64, thought: []const u8) !void {
    try t.expectApproxEqAbs(score, m.rate(input), 1e-12);
    try t.expectEqualStrings(thought, m.primary());
    try m.validate();
}

test "one species has a ceiling and more sightings cannot undo a museum visit" {
    var m: Mood = .{};
    m.watch(1, 0);
    m.watch(-1, 1);
    try expectReview(&m, .{ .elapsed_s = 0 }, 0.4, "welcome");
    for ([_]f64{ 0.66, 0.84, 1.02, 1.2 }, 1..) |cap, n| {
        m.watch(2, n);
        try t.expectApproxEqAbs(cap, m.excitement, 1e-12);
    }
    m.watch(1, std.math.maxInt(usize));
    try expectReview(&m, .{ .paid = 200 }, 0.95, "value");
    m = .{};
    m.watch(1, 1);
    m.service(.museum);
    m.service(.museum);
    m.watch(0.1, 1);
    try t.expectApproxEqAbs(0.91, m.excitement, 1e-12);
    try expectReview(&m, .{ .elapsed_s = 30 }, 0.4 + 0.45 * 0.91, "museum");
}

test "a discount does not add stars and even a poor value ticket has limited impact" {
    var m: Mood = .{};
    try expectReview(&m, .{ .paid = 200, .elapsed_s = 45 }, 0.4, "welcome");
    try expectReview(&m, .{ .paid = 120 }, 0.4, "few_dinos");
    try expectReview(&m, .{ .paid = 132 }, 0.375, "expensive");
    try expectReview(&m, .{ .paid = 200 }, 0.3375, "expensive");
    m.watch(1, 4);
    try expectReview(&m, .{ .paid = 100 }, 0.95, "value");
    try expectReview(&m, .{ .paid = 400 }, 0.95, "dinosaurs");
    try expectReview(&m, .{ .paid = 540 }, 0.95, "dinosaurs");
    try expectReview(&m, .{ .paid = 570 }, 0.8875, "expensive");
    try expectReview(&m, .{ .paid = std.math.maxInt(u32) }, 0.8875, "expensive");
    try expectReview(&m, .{ .paid = 285, .fair = 100 }, 0.8875, "expensive");
}

test "a safari adds amenities and felt worth, a souvenir counts once" {
    var m: Mood = .{};
    m.service(.souvenir);
    m.service(.souvenir);
    try expectReview(&m, .{ .elapsed_s = 10 }, 0.44, "souvenir");
    m.watch(0.4, 1);
    try expectReview(&m, .{ .paid = 200 }, 0.62, "souvenir");
    m.service(.tour);
    m.service(.tour);
    try expectReview(&m, .{ .paid = 200 }, 0.67 + 40.0 / 480.0, "tour");
    for (0..5) |_| m.service(.meal);
    try t.expectEqual(@as(f64, 0.2), m.amenity);
    m.watch(1, 4);
    try expectReview(&m, .{ .paid = 200 }, 1, "value");
}

test "overpriced purchases count per kind and cap at three complaints" {
    var m: Mood = .{};
    m.refuse(.meal);
    m.refuse(.meal);
    try expectReview(&m, .{}, 0.39, "too_dear");
    m.service(.meal);
    m.refuse(.room);
    m.refuse(.souvenir);
    m.refuse(.tour);
    try expectReview(&m, .{}, 0.44, "too_dear");
}

test "needs accumulate but the primary thought tracks the worst current problem" {
    var m: Mood = .{};
    try expectReview(&m, .{ .hunger = 0.7, .thirst = 0.7, .bladder = 0.7, .energy = 0.25 }, 0.4, "few_dinos");
    try expectReview(&m, .{ .hunger = 0.8 }, 0.34, "no_food");
    try expectReview(&m, .{ .hunger = 0.8, .thirst = 0.9 }, 0.22, "no_drink");
    try expectReview(&m, .{ .bladder = 1 }, 0.22, "no_restroom");
    try expectReview(&m, .{ .energy = 0 }, 0.25, "no_seat");
    try expectReview(&m, .{ .hunger = 1, .thirst = 1, .bladder = 1, .energy = 0 }, 0, "no_food");
    m.service(.meal);
    try expectReview(&m, .{}, 0.47, "few_dinos");
}

test "bounded crowd and litter costs, queue patience, and early closure" {
    var m: Mood = .{};
    try expectReview(&m, .{ .crowding = 2.5, .wait_s = 79 }, 0.4, "few_dinos");
    try expectReview(&m, .{ .crowding = 3.5 }, 0.34, "crowded");
    try expectReview(&m, .{ .litter = 0.5 }, 0.31, "dirty");
    try expectReview(&m, .{ .crowding = 100, .litter = 1 }, 0.2, "dirty");
    try expectReview(&m, .{ .wait_s = 80 }, 0.4, "queue");
    try expectReview(&m, .{ .closed = true, .wait_s = 90 }, 0.35, "sent_home");
}

test "reject corrupt mood fields before interpreting saved bits and feedback" {
    for ([_]Mood{
        .{ .excitement = std.math.nan(f64) },
        .{ .excitement = 1.21 },
        .{ .amenity = -0.01 },
        .{ .amenity = std.math.inf(f64) },
        .{ .feedback = 255 },
        .{ .served = 0x8000 },
        .{ .refused = 0x8000 },
    }) |m| try t.expectError(error.InvalidVisitorMood, m.validate());
}

test "rating the same visit is stable, play scales with age and needs relief is separate" {
    var m: Mood = .{};
    for ([_]Service{ .rest, .room, .first_aid, .play, .play }) |which| m.service(which);
    try expectReview(&m, .{ .elapsed_s = 5, .child = true }, 0.44, "welcome");
    try expectReview(&m, .{ .elapsed_s = 5 }, 0.42, "welcome");
    m.service(.hunger);
    m.service(.thirst);
    m.service(.bladder);
    m.service(.view);
    m.service(.view);
    const input: Input = .{ .thirst = 0.8 };
    try expectReview(&m, input, 0.51, "no_drink");
    const saved = m;
    try expectReview(&m, input, 0.51, "no_drink");
    try t.expectEqualDeep(saved, m);
    try expectReview(&m, .{}, 0.57, "few_dinos");
    for (std.enums.values(Service)) |which| {
        m.service(which);
        m.refuse(which);
        try t.expect(m.used(which));
    }
    try t.expectEqual(service_mask, m.served);
    try t.expectEqual(service_mask, m.refused);
    try m.validate();
}
