//! The shared choices in scripts/world/venue_design.gd. A kitchen's
//! appearance and name stay with its lot. Prices still belong to the type.
const std = @import("std");

pub fn themed(id: []const u8) bool {
    return std.mem.eql(u8, id, "food_stand") or std.mem.eql(u8, id, "restaurant");
}

pub const Style = enum(u8) {
    juniper,
    tidewater,
    orchard,

    pub fn cycle(self: Style, backwards: bool) Style {
        return @fromBackingInt((@backingInt(self) + @as(u8, if (backwards) 2 else 1)) % 3);
    }

    pub fn name(self: Style) []const u8 {
        return switch (self) {
            .juniper => "Brassclaw Grill",
            .tidewater => "Tidewater Café",
            .orchard => "Orchard Kitchen",
        };
    }

    pub fn menu(self: Style) []const u8 {
        return switch (self) {
            .juniper => "Charcoal grill",
            .tidewater => "Coastal kitchen",
            .orchard => "Farm kitchen",
        };
    }

    pub fn special(self: Style) []const u8 {
        return switch (self) {
            .juniper => "Smoked brisket",
            .tidewater => "Fish sandwiches",
            .orchard => "Orchard pies",
        };
    }

    pub fn accent(self: Style) u32 {
        return switch (self) {
            .juniper => 0x873e32,
            .tidewater => 0x317579,
            .orchard => 0x526d42,
        };
    }

    // SCN1 stores the local bounding box. The viewer uses that box to
    // pick one of the six meshes from buildings/index.json in models.dp.
    pub fn height(self: Style, id: []const u8) f32 {
        std.debug.assert(themed(id));
        const restaurant = std.mem.eql(u8, id, "restaurant");
        return switch (self) {
            .juniper => if (restaurant) 4.4 else 3.6,
            .tidewater => if (restaurant) 3.971352 else 3.435862,
            .orchard => if (restaurant) 3.875159 else 3.337117,
        };
    }
};
