//! Park constants exported from Game. Prices use whole park dollars.
const std = @import("std");

pub const Settings = struct {
    cell: f64,
    map_sizes: []const u16,
    water_level: f64,
    day_length: f64,
    old_day_length: f64,
    start_money: u32,
    start_fee: u32,
    fee_anchor: f64,
    child_ticket: f64,
    senior_ticket: f64,
    concession_shares: []const f64,
    cost_path: u32,
    cost_track: u32,
    cost_road: u32,
    cost_footbridge: u32,
    cost_road_bridge: u32,
    cost_track_bridge: u32,
    cost_fence: u32,
    cost_tree: u32,
    cost_giant_tree: u32,
    /// Parks saved before low plants existed lack this.
    cost_low_plant: u32 = 10,
    cost_terrain: u32,
    cost_grass: u32,
    dino_upkeep: u32,
    hatch_genome: f64,
    incubation: f64,
    grow_days: f64,
    lab_time: f64,
    entrance_move_cost: u32,
    second_entrance_cost: u32,
    second_entrance_upkeep: u32,
    entrance_gap: u16,
    move_cost: u32,
    building_move_share: f64,
    building_move_least: u32,
    treat_cost: u32,
    spay_share: f64,
    sale_share: f64,
    repair_cost: u32,
    fix_cost: u32,
    contractor_cost: u32,
    tranq_cost: u32,
    death_compensation: u32,
    shot_hp: f64,

    /// The player's name for an island of `cells` per side (Matt,
    /// 2026-12-20: 768 cells is Huge and the older sizes each moved down
    /// a name). Saves keep cells, never names.
    pub fn islandName(cells: u32) []const u8 {
        return if (cells <= 128) "Tiny" else if (cells <= 192) "Small" else if (cells <= 256) "Medium" else if (cells <= 384) "Large" else "Huge";
    }

    pub fn supportsSize(self: *const Settings, n: u32) bool {
        for (self.map_sizes) |size| if (size == n) return true;
        return false;
    }

    pub fn validate(s: *const Settings) !void {
        if (s.map_sizes.len == 0 or s.map_sizes.len > 32 or !(s.cell >= 1 and s.cell <= 4) or
            !(@abs(s.water_level) <= 128) or s.entrance_gap == 0) return error.InvalidMapSettings;
        var last: u16 = 0;
        for (s.map_sizes) |size| {
            if (size < 64 or size > 1024 or size <= last or s.entrance_gap >= size) return error.InvalidMapSettings;
            last = size;
        }
        if (!(s.day_length >= 1 and s.day_length <= 86400) or @floor(s.day_length * @import("clock.zig").HZ) != s.day_length * @import("clock.zig").HZ or
            !(s.old_day_length >= 1 and s.old_day_length <= 86400)) return error.InvalidDayLength;
        if (!(s.fee_anchor > 0 and s.fee_anchor <= 1e6) or s.start_fee > 1_000_000 or
            s.concession_shares.len < 2 or s.concession_shares.len > 32 or
            s.concession_shares[0] != 0 or s.concession_shares[s.concession_shares.len - 1] != 1) return error.InvalidTicketSettings;
        var previous: f64 = -1;
        for (s.concession_shares) |share| {
            if (!(share > previous and share <= 1)) return error.InvalidTicketSettings;
            previous = share;
        }
        for ([_]f64{ s.child_ticket, s.senior_ticket, s.building_move_share, s.spay_share, s.sale_share, s.hatch_genome }) |fraction| {
            if (!(fraction >= 0 and fraction <= 1)) return error.InvalidFraction;
        }
        for ([_]f64{ s.incubation, s.grow_days, s.lab_time, s.shot_hp }) |value| {
            if (!(value > 0 and value <= 1e6)) return error.InvalidParkSetting;
        }
        inline for (@typeInfo(Settings).@"struct".field_names) |field| {
            if (@TypeOf(@field(s, field)) == u32 and @field(s, field) > 100_000_000) return error.InvalidParkCost;
        }
    }
};
