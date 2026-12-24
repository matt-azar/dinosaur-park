//! Each visitor keeps a record of the visit. The needs kernel supplies the
//! current condition, so inspecting or rating a visitor never advances time.
const flags = @import("../simulation/saved_flags.zig");
const std = @import("std");
const Service = @import("../../integration/catalog.zig").Service;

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
    taste: @import("visitor_arrivals.zig").Taste = .learner,
    memory: @import("visitor_feedback.zig").Memory = .{},
    parts: ?*Parts = null,
};

// Stored by number. Keep the order stable in saves.
pub const Thought = enum(u8) {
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
    launch_flop,
    saw_guard,
    rowdy_guest,
    unsafe,
    no_help,
    death,
    met_owner,
    neglected_garden,
    long_grass,
    saw_wild,
    wild_pests,
    sick_dino,
    dead_dino,
    saw_kill,
    kill_upset,
    saw_hunt,
    saw_swim,
    saw_giant,
    saw_newborn,
    scenery,
    played,
    treated,
    robbed,
    hidden_dino,
    unhappy_dino,
    escape,
    far_food,
    far_drink,
    far_restroom,
    far_seat,
    broken,
    pricey_food,
    pricey_drink,
    pricey_souvenir,
    pricey_tour,
    pricey_museum,
    pricey_room,
    bus_slow,
    balloon,
    balloon_queue,
};

pub fn flag(thought: Thought) u64 {
    return @as(u64, 1) << @intCast(@backingInt(thought));
}

pub const Parts = struct {
    dinosaurs: f64 = 0,
    amenities: f64 = 0,
    value: f64 = 0,
    safety: f64 = 0,
    weather: f64 = 0,
    crowding: f64 = 0,
    cleanliness: f64 = 0,
    scenery: f64 = 0,
    reasons: u64 = 0,
};

fn bit(which: Service) u16 {
    return @as(u16, 1) << @backingInt(which);
}

pub const thought_mask = flags.mask(Thought, u64);
const service_mask = flags.mask(Service, u16);

// Record the largest penalty for the inspector. Every unmet need still
// counts toward happiness. Equal penalties keep the first thought.
const Review = struct {
    score: f64,
    thought: Thought,
    largest: f64 = 0,
    reasons: u64 = 0,

    fn deduct(r: *Review, loss: f64, thought: Thought) void {
        if (!(loss > 0)) return;
        r.score -= loss;
        r.reasons |= flag(thought);
        if (loss > r.largest) {
            r.largest = loss;
            r.thought = thought;
        }
    }
};

pub const Ticket = struct {
    worth: f64,
    scale: f64,
    bonus: f64,
    penalty: f64,

    /// Compare offers against the same worth and penalty used by exit reviews.
    pub fn value(fair: f64, excitement: f64, tour: bool, paid: f64) Ticket {
        const worth = fair * 0.4 + fair * 1.4 * excitement + (if (tour) fair * 0.24 else 0);
        const scale = fair * 2.4;
        return .{ .worth = worth, .scale = scale, .bonus = std.math.clamp((worth - fair) / scale, 0, 0.1), .penalty = std.math.clamp((paid - worth * 1.5) / scale, 0, 0.0625) };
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

    /// A shared balloon trip replaces the normal deck bonus, and may
    /// finish after a rider has seen a different deck on this visit.
    pub fn flight(self: *Mood) void {
        self.served |= bit(.view);
        self.amenity = @min(0.2, self.amenity + 0.04);
    }

    /// One complaint per kind, including purchases made well above fair.
    pub fn refuse(self: *Mood, which: Service) void {
        self.refused |= bit(which);
    }

    /// The price of this service has put them off, or they paid and minded.
    pub fn balked(self: *const Mood, which: Service) bool {
        return self.refused & bit(which) != 0;
    }

    /// Talking to the owner lifts the whole party's rating for the rest
    /// of the visit. Walk mode shows it as "+5% satisfaction".
    pub const met_owner_bonus = 0.05;

    pub fn rate(self: *Mood, input: Input) f64 {
        const e = @min(1, self.excitement);
        const tour = self.used(.tour);
        const n = input.memory;
        const family = input.taste == .family;
        const scenery_gain = [_]f64{ 0, 0.03, 0.045, 0.055, 0.06 };
        const decor: f64 = switch (input.taste) {
            .nature => 2,
            .thrill => 0.6,
            else => 1,
        };
        const untidy: f64 = switch (input.taste) {
            .nature => 1.5,
            .thrill => 0.7,
            else => 1,
        };
        const bonus: f64 = if (family) 1.4 else 1;
        var parts = Parts{ .dinosaurs = 0.45 * e };
        var r: Review = .{
            .score = 0.4 + parts.dinosaurs,
            .thought = if (e > 0) .dinosaurs else .welcome,
        };
        const room: f64 = if (family) 0.25 else 0.2;
        // Scenery counts beside the services, so gardens and statues still
        // lift reviews in a park whose guests are well fed (economy tuning,
        // 2026-12-21; 0.3.1 shared one cap and decorations added nothing).
        r.score += @min(room, self.amenity * bonus) + scenery_gain[@min(4, @popCount(n.scenery))] * decor;
        if (n.scenery != 0) r.reasons |= flag(.scenery);
        if (self.used(.play)) {
            const kinds: f64 = @floatFromInt(@max(1, @popCount(n.play)));
            r.score += kinds * bonus * (if (input.child) @as(f64, 0.04) else 0.02);
            r.reasons |= flag(.played);
        }
        if (n.saw(.met_owner)) {
            r.score += met_owner_bonus;
            r.reasons |= flag(.met_owner);
        }
        parts.amenities = r.score - 0.4 - parts.dinosaurs;
        var previous = r.score;
        if (self.used(.souvenir)) r.thought = .souvenir;
        if (self.used(.museum)) r.thought = .museum;
        if (n.balloon) {
            r.thought = .balloon;
            r.reasons |= flag(.balloon);
        }
        if (tour) {
            r.thought = .tour;
            r.reasons |= flag(.tour);
        }

        // Game.ticket_value. A discounted ticket can be a bargain without
        // increasing the score. Compare the visit to the fair ticket.
        if (input.elapsed_s > 45 and input.fair > 0 and input.fair <= 1e6) {
            const paid: f64 = @floatFromInt(input.paid);
            const ticket = Ticket.value(input.fair, e, tour, paid);
            r.score += ticket.bonus;
            if (e < 0.25 and !tour) r.thought = .few_dinos;
            if (e > 0.5 and ticket.worth - paid >= ticket.scale * 0.08) r.thought = .value;
            r.deduct(ticket.penalty, .expensive);
        }
        const complaints: f64 = @floatFromInt(@popCount(self.refused));
        r.deduct(@min(0.03, complaints * 0.01), .too_dear);
        for (std.enums.values(Service)) |service_id| {
            if (self.refused & bit(service_id) == 0) continue;
            const complaint: Thought = switch (service_id) {
                .hunger, .meal => .pricey_food,
                .thirst => .pricey_drink,
                .souvenir => .pricey_souvenir,
                .view, .tour => .pricey_tour,
                .museum => .pricey_museum,
                .room => .pricey_room,
                else => continue,
            };
            r.reasons |= flag(complaint);
        }
        if (n.flop) r.deduct(0.06, .launch_flop);
        parts.value = r.score - previous;
        previous = r.score;
        r.deduct((@min(input.hunger, 1) - 0.7) * 0.6, if (n.complaints & flag(.far_food) != 0) .far_food else .no_food);
        r.deduct((@min(input.thirst, 1) - 0.7) * 0.6, if (n.complaints & flag(.far_drink) != 0) .far_drink else .no_drink);
        r.deduct((@min(input.bladder, 1) - 0.7) * 0.6, if (n.complaints & flag(.far_restroom) != 0) .far_restroom else .no_restroom);
        r.deduct((0.25 - @max(input.energy, 0)) * 0.6, if (n.complaints & flag(.far_seat) != 0) .far_seat else .no_seat);
        parts.amenities += r.score - previous;
        previous = r.score;
        if (n.saw(.saw_guard)) {
            r.score += 0.03;
            r.reasons |= flag(.saw_guard);
        }
        if (n.obscured > 8 and n.obscured > n.clear) r.reasons |= flag(.hidden_dino);
        if (n.saw(.unhappy_dino)) r.reasons |= flag(.unhappy_dino);
        r.deduct(0.8 * n.fear, .escape);
        if (n.saw(.rowdy)) r.deduct(0.06, .rowdy_guest);
        if (n.saw(.robbed)) r.deduct(0.06, .robbed);
        if (n.saw(.unsafe)) r.deduct(0.05, .unsafe);
        if (n.saw(.no_help)) r.deduct(0.3, .no_help);
        if (n.saw(.treated)) r.reasons |= flag(.treated);
        if (n.saw(.sick_dino)) r.deduct(0.015, .sick_dino);
        if (n.saw(.dead_dino)) r.deduct(0.04, .dead_dino);
        parts.safety = r.score - previous;
        if (n.saw_kill) r.reasons |= flag(.saw_kill);
        if (n.upset) r.reasons |= flag(.kill_upset);
        for ([_]Thought{ .saw_hunt, .saw_swim, .saw_giant, .saw_newborn }, 0..) |thought, i| {
            if (n.shows & (@as(u8, 1) << @intCast(i)) != 0) r.reasons |= flag(thought);
        }
        previous = r.score;
        if (n.neglected) r.deduct(0.03 * untidy, .neglected_garden);
        r.deduct(0.06 * untidy * @min(n.scruff * 1.25, 1), .long_grass);
        const nuisance = 0.05 * untidy * @min(n.pests * 1.25, 1);
        if (n.saw(.wild_pests)) r.deduct(nuisance, .wild_pests) else r.score -= nuisance;
        if (n.saw(.saw_wild)) {
            r.score += 0.02 * decor;
            r.reasons |= flag(.saw_wild);
        }
        parts.scenery = r.score - previous;
        parts.weather = -0.08 * @min(1, input.soaked / 15);
        parts.cleanliness = -@min(input.litter * 1.5, 1) * 0.12;
        parts.crowding = -std.math.clamp((input.crowding - 2.5) * 0.06, 0, 0.08);
        r.deduct(-parts.weather, .storm);
        if (n.complaints & flag(.dirty) != 0) r.deduct(-parts.cleanliness, .dirty) else r.score += parts.cleanliness;
        r.deduct(-parts.crowding, .crowded);
        // Waiting already costs time and worsens needs. Reaching the
        // safari's patience limit leaves a complaint without a second cost.
        if (r.largest == 0) {
            if (n.complaints & flag(.balloon_queue) != 0) {
                r.thought = .balloon_queue;
            } else if (n.complaints & flag(.queue) != 0 or (input.wait_s >= 80 and !n.balloon)) {
                r.thought = .queue;
            }
        }
        if (input.closed) {
            r.score -= 0.05;
            parts.value -= 0.05;
            r.thought = .sent_home;
        }
        if (n.saw(.death)) {
            r.score = 0;
            r.thought = .death;
            parts = .{ .safety = -0.4 };
        }
        parts.reasons = r.reasons | n.complaints | flag(r.thought);
        if (input.parts) |output| output.* = parts;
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
    try expectReview(&m, .{ .litter = 0.5, .memory = .{ .complaints = flag(.dirty) } }, 0.31, "dirty");
    try expectReview(&m, .{ .crowding = 100, .litter = 1, .memory = .{ .complaints = flag(.dirty) } }, 0.2, "dirty");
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

test "saved Thought ordinals" {
    try flags.expectOrder(Thought, "welcome dinosaurs few_dinos tour museum souvenir value expensive too_dear" ++
        " no_food no_drink no_restroom no_seat dirty crowded queue sent_home storm" ++
        " launch_flop saw_guard rowdy_guest unsafe no_help death met_owner neglected_garden long_grass" ++
        " saw_wild wild_pests sick_dino dead_dino saw_kill kill_upset saw_hunt saw_swim saw_giant" ++
        " saw_newborn scenery played treated robbed hidden_dino unhappy_dino escape far_food" ++
        " far_drink far_restroom far_seat broken pricey_food pricey_drink pricey_souvenir pricey_tour pricey_museum" ++
        " pricey_room bus_slow balloon balloon_queue");
    try flags.expectOrder(Service, "hunger thirst meal bladder souvenir rest first_aid play museum" ++
        " room view tour shelter");
}
