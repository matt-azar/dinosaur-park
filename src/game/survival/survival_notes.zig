//! From assets/outpost/notes.json in the original reading order.
//! The motor pool log and radio wall card are site-specific.
const std = @import("std");
pub const Note = struct { role: enum { ordinary, garage, relay } = .ordinary, title: []const u8, text: []const u8 };
pub const stories = [_]Note{
    .{ .title = "Incubator log, room B. E. Hale", .text = "Tray 4: twelve eggs set. Temperature steady at 31.2. Humidity low again, refilled the pans by hand. Tray 6 still empty. Brandt wants it filled by Friday." },
    .{ .title = "Supply list. P. Lund", .text = "For the next boat: diesel, six drums. Fence wire, two rolls. Coffee. Batteries for the handsets. Formalin. Padlocks, ten. Somebody took the last ones." },
    .{ .title = "Shift handover, fence crew. J. Okoye", .text = "North line walked at 0600. All posts sound. Current on. East gate chain replaced. Night log for the 14th is missing from the book. Ask Pereira." },
    .{ .title = "Incubator log, room B. E. Hale", .text = "Tray 4 hatched. Eleven out, one shell not opened. Tray 6 filled. Brandt says tray 4 was eleven from the start. I set twelve." },
    .{ .title = "Letter, never sent. M. Ruiz", .text = "Dear Ana, the work is going better than anyone hoped. I can't say more than that. The food is bad and the rain never stops. I sleep well. Tell Papa I will be home by the dry season." },
    .{ .title = "Veterinary notes. M. Ruiz", .text = "Juveniles 3 to 9 weighed. All above the curve. Number 7 watches the door when I come in. Not afraid. They have started calling to each other at night. A two-note call. Recording it." },
    .{ .title = "Shift handover, fence crew. J. Okoye", .text = "Pereira not at the 0600 handover. His bunk made. Walked the north line alone. Current on. Earth at post 31 dug out from the inside. Filled it in." },
    .{ .title = "Radio log. P. Lund", .text = "1900. Coast station, routine. Weather fair. 2300. Coast station, no answer. 0100. Static. Knocking at the hut door. Okoye, I think. Did not open. 0130. Knocking again. Lower on the door this" },
    .{ .title = "Memo from the station chief. K. Brandt", .text = "To all staff. The program is ahead of schedule. From today tray counts are kept by me alone. Talk about the north line stays out of the logs. Keep to your buildings after dark." },
    .{ .title = "Incubator log, room B. E. Hale", .text = "Tray 6 hatched. Did not count them. Brandt had taken them before I came in. Shells swept up. [The rest of the page is water-damaged.]" },
    .{ .title = "Veterinary notes. M. Ruiz", .text = "Number 7 not in the pen at feeding. Gate shut and locked. The lock had been oiled. Nobody here oils locks. The others quiet all day. Calling again tonight, from further off. Answered from the hills." },
    .{ .title = "A torn page. No name", .text = "[Water-damaged.] ...not the fence. The fence held. We counted wrong from the start, or we never counted at all. Ruiz thinks they" },
    .{ .title = "Shift handover, fence crew. No name", .text = "North line not walked. Current off since 0200. Generator running fine. Nobody turned it off. Leaving the book here." },
    .{ .title = "Supply list. P. Lund", .text = "Boat did not come. Diesel, one drum. Rifle rounds: what is left is in the crates, one by each building. Padlocks, none. We do not need them now." },
    .{ .title = "Letter, never sent. E. Hale", .text = "If this reaches the mainland, we are all right. The lab door is shut and we keep a lamp lit. Something walks on the roof at night. Light, unhurried. Brandt has the radio's battery. Lund has" },
    .{ .title = "Veterinary notes, last page. M. Ruiz", .text = "Tray 4, tray 6, the ones from the north line. I think it is all one group now. They are not hungry. There is food enough out there. So why do they come back every night" },
    .{ .role = .garage, .title = "Motor pool. T. Sato", .text = "Truck 2 in for a new fan belt. Battery out, plugs out, both put away. Brandt's order: no vehicle leaves the yard without his signature. Okoye came for the keys at 0200. Said he only wanted to drive the north line. Told him to ask Brandt. Keys are in the usual place." },
    .{ .role = .relay, .title = "Card on the relay wall", .text = "To reach the coast station: battery, handset, tuning coil and antenna lead fitted. Transmit on the marked dial. The coast station keeps a watch day and night." },
};

fn Index(comptime count: usize) type {
    if (count < 2 or count > std.math.maxInt(u8)) @compileError("outpost note count outside save limits");
    return struct { garage: u8, relay: u8, ordinary: [count - 2]u8 };
}

fn index(comptime notes: []const Note) Index(notes.len) {
    var garage: ?u8 = null;
    var relay: ?u8 = null;
    var ordinary: [notes.len - 2]u8 = undefined;
    var n: usize = 0;
    for (notes, 0..) |note, i| switch (note.role) {
        .garage => if (garage != null) @compileError("duplicate garage note") else {
            garage = @intCast(i);
        },
        .relay => if (relay != null) @compileError("duplicate relay note") else {
            relay = @intCast(i);
        },
        .ordinary => {
            if (n == ordinary.len) @compileError("missing site-specific note");
            ordinary[n] = @intCast(i);
            n += 1;
        },
    };
    return .{ .garage = garage.?, .relay = relay.?, .ordinary = ordinary };
}
pub const sites = index(&stories);

test "saved note indices and ordinary order survive role lookup" {
    try std.testing.expectEqual(16, sites.garage);
    try std.testing.expectEqual(17, sites.relay);
    const reordered = comptime index(&.{ stories[17], stories[0], stories[16], stories[1] });
    try std.testing.expectEqual(0, reordered.relay);
    try std.testing.expectEqual(2, reordered.garage);
    try std.testing.expectEqualSlices(u8, &.{ 1, 3 }, &reordered.ordinary);
}
