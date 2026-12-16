//! Guest lifecycle for a park with a catalog. Imported captures have no
//! usable building definitions and retain the local route controller.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const Events = @import("guests.zig").Events;
const people = @import("visitor_people.zig");
const records = @import("visitor_records.zig");
const HZ = @import("clock.zig").HZ;

pub fn step(s: *Simulation, events: *Events) !usize {
    try people.litter(s, events.needs.items());
    try people.arrivals(s);
    return 0;
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    if (s.catalog == null) return error.CatalogRequired;
    const v = &s.visits;
    const d = people.report(s);
    try out.print("VISITORS tick={d} open={} guests={d} parties={d} rooms={d} litter={d} rating={d:.4} cap={d} rate={d:.4} exhibited={d} species={d}\n", .{
        s.time.tick, s.buildings.open, v.count(), v.parties.items.len, v.rooms(), v.litter.items.len, v.rating() orelse 0, d.cap, d.rate, d.displayed, d.species,
    });
    try out.writeAll("TOTAL");
    inline for (@typeInfo(records.Summary).@"struct".field_names) |field| {
        const val = @field(v.stats, field);
        switch (@typeInfo(@TypeOf(val))) {
            .float => try out.print(" " ++ field ++ "={d:.4}", .{val}),
            else => try out.print(" " ++ field ++ "={d}", .{val}),
        }
    }
    try out.writeByte('\n');
    const data = s.catalog.?.data();
    for (v.venues.items) |lot| {
        const e = s.buildings.get(lot.id) orelse return error.NoSuchBuilding;
        try out.print("VENUE id={d} type={s} uses={d} refused={d} income={d} queues={d} items={d}\n", .{
            lot.id, e.definition(data).id, lot.uses, lot.refused, lot.income, lot.queue_high, lot.sold,
        });
    }
    for (v.parties.items) |*p| {
        try out.print("PARTY id={d} kind={s} tourist={} size={d} phase={s} lot={d} service={s} cell={d} purse={d} budget={d} arrived={d} through={d} lodging={d} seen={d}\n", .{
            p.id, @tagName(p.kind), p.tourist, p.size, @tagName(p.phase), p.goal.lot, @tagName(p.goal.service), p.goal.cell, p.purse, p.budget, p.joined, p.through, p.lodging, p.observed(),
        });
        for (p.members[0..p.size]) |m| try out.print("GUEST slot={d} generation={d} age={s} taste={s} ticket={d} spent={d} rating={d:.4} excitement={d:.4} feedback={s}\n", .{
            m.handle.index, m.handle.generation, @tagName(m.age), @tagName(m.taste), m.ticket, m.spent, m.rating, m.mood.excitement, m.mood.primary(),
        });
    }
}
