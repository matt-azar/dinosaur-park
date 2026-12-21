//! Inspect real emergency orders on the short guest and worker cards.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const hud = @import("../hud/hud.zig");
const guest = @import("guests.zig");
const names = @import("../../game/simulation/people_names.zig");
const operations = @import("../../game/staff/operations.zig");
const medical = @import("../../game/staff/dispatch_medical.zig");
const fixture = @import("../../game/staff/operation_test.zig");
const visits = @import("../../presentation/visits.zig");
const roster = @import("../../presentation/staff.zig");
const orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const mesh = @import("../../presentation/rendering/mesh.zig");
const labels = @import("../../tests/hud_text.zig");

test "staff cards: personal medical cause, deadline and assigned paramedic at both 960 by 600 map sizes" {
    var f = try fixture.Park.init();
    defer f.deinit();
    const s = &f.s;
    const h = try fixture.firstCouple(s);
    const companion = s.visits.parties.items[0].members[1].handle;
    var camera = orbit.home(s, 256);
    var panel = visits.Inspector.init(&camera);
    panel.party_id = s.visits.parties.items[0].id;
    panel.handle = h;
    var vertices = mesh.Mesh.init(t.allocator);
    defer vertices.deinit();
    var ui = hud.Ui{};
    ui.guests.page = .guest;
    ui.settings.minimap = true;
    ui.settings.labels = true;
    const canvas = hud.Canvas{ .ui = &ui, .mesh = &vertices, .width = 960, .height = 600 };
    try expect(try medical.emergency(s, h, .heart));
    try expect(!try medical.emergency(s, companion, .fall));
    const order = &s.ops.orders.items[0];
    const case = s.ops.cases.get(order.id).?;
    const causes = [_]medical.Cause{ .faint, .fall, .allergy, .asthma, .panic, .fright_fall, .mauled, .heart };
    const phrases = [_][]const u8{ "fainted", "bad fall", "allergic", "asthma", "panic", "running", "badly", "chest" };
    for ([_]bool{ false, true }) |large| {
        ui.large_map = large;
        for (causes, phrases) |cause, phrase| {
            case.visit.cause = cause;
            order.deadline = order.opened + cause.limit();
            ui.used = 0;
            vertices.clear();
            try guest.draw(canvas, s, panel.report(s));
            try labels.expectText(&vertices, names.visitor(s, h).?.first);
            try labels.expectText(&vertices, phrase);
            try labels.expectText(&vertices, if (cause.critical()) "90 s" else "150 s");
            try equal(cause.critical(), try labels.has(&vertices, "critical"));
        }
    }
    try s.step();
    const actor = s.ops.at(19, 0).?;
    try expect(s.ops.orders.items[0].worker.?.eql(actor.duty.person));
    const medic = names.staff(s, actor.duty.person).?;
    for ([_]bool{ false, true }) |large| {
        ui.large_map = large;
        ui.used = 0;
        vertices.clear();
        try guest.draw(canvas, s, panel.report(s));
        try labels.expectText(&vertices, "90 s");
        try labels.expectText(&vertices, medic.first);
        try labels.expectText(&vertices, medic.last);
        panel.handle = companion;
        ui.used = 0;
        vertices.clear();
        try guest.draw(canvas, s, panel.report(s));
        try expect(!try labels.has(&vertices, "chest pains"));
        panel.handle = h;
        var worker = try roster.Panel.inspect(&camera, s, actor.duty.person);
        ui.used = 0;
        vertices.clear();
        try @import("roster_people.zig").onMap(canvas, s, worker.report(s));
        try labels.expectText(&vertices, medic.first);
        try labels.expectText(&vertices, medic.last);
    }
    try operations.validate(s);
}
