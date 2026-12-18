//! Display names and opinion text from NpcProfile, Taste and Game.
//! The label only depends on the saved visitor number and party, so
//! selecting a guest consumes no simulation randomness.
const std = @import("std");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const mood = @import("../../game/visitors/visitor_mood.zig");
const records = @import("../../game/visitors/visitor_records.zig");
const Taste = @import("../../game/visitors/visitor_arrivals.zig").Taste;
const Text = []const u8;
const Remark = struct { text: Text, good: bool };
pub fn remark(tag: mood.Thought) Remark {
    return switch (tag) {
        .welcome => .{ .text = "Glad to be here", .good = true },
        .dinosaurs => .{ .text = "I loved seeing the dinosaurs", .good = true },
        .few_dinos => .{ .text = "Hardly saw any dinosaurs", .good = false },
        .tour => .{ .text = "The safari tour was amazing", .good = true },
        .balloon => .{ .text = "Floated over the dinosaurs in a hot air balloon", .good = true },
        .balloon_queue => .{ .text = "The queue for the balloon ride was too long", .good = false },
        .museum => .{ .text = "The fossil museum was fascinating", .good = true },
        .souvenir => .{ .text = "Bought a nice souvenir", .good = true },
        .value => .{ .text = "Great value for the ticket price", .good = true },
        .expensive => .{ .text = "The ticket was too expensive", .good = false },
        .too_dear => .{ .text = "The prices are too high", .good = false },
        .no_food => .{ .text = "Was hungry and couldn't find food", .good = false },
        .no_drink => .{ .text = "Was thirsty and couldn't find a drink", .good = false },
        .no_restroom => .{ .text = "Couldn't find a restroom", .good = false },
        .no_seat => .{ .text = "Got tired with nowhere to sit", .good = false },
        .dirty => .{ .text = "The paths were covered in litter", .good = false },
        .crowded => .{ .text = "The park was too crowded", .good = false },
        .queue => .{ .text = "The tour queue was too long", .good = false },
        .sent_home => .{ .text = "The park closed early and we were sent home", .good = false },
        .storm => .{ .text = "Got soaked in a storm with no shelter", .good = false },
        .launch_flop => .{ .text = "Came for the big launch and it wasn't there", .good = false },
        .saw_guard => .{ .text = "Felt safe with security about", .good = true },
        .rowdy_guest => .{ .text = "A guest made an ugly scene and nobody dealt with it", .good = false },
        .unsafe => .{ .text = "I did not feel safe", .good = false },
        .no_help => .{ .text = "Was taken ill and no first aid came in time", .good = false },
        .death => .{ .text = "A guest was killed by a dinosaur", .good = false },
        .met_owner => .{ .text = "Met the park owner", .good = true },
        .neglected_garden => .{ .text = "The gardens looked neglected", .good = false },
        .long_grass => .{ .text = "The grass by the paths was overgrown", .good = false },
        .saw_wild => .{ .text = "Spotted wild goats and pigs near the path", .good = true },
        .wild_pests => .{ .text = "Goats and pigs were all over the place", .good = false },
        .sick_dino => .{ .text = "Worried about a sick dinosaur", .good = false },
        .dead_dino => .{ .text = "Upset by a dead dinosaur", .good = false },
        .saw_kill => .{ .text = "Saw a carnivore bring down a dinosaur", .good = true },
        .kill_upset => .{ .text = "Had to watch a dinosaur being killed", .good = false },
        .saw_hunt => .{ .text = "Watched a predator hunt and feed", .good = true },
        .saw_swim => .{ .text = "Watched a dinosaur swim and fish", .good = true },
        .saw_giant => .{ .text = "Watched a Brachiosaurus feed high in a giant tree", .good = true },
        .saw_newborn => .{ .text = "Saw a newly hatched dinosaur", .good = true },
        .scenery => .{ .text = "The scenery made the walk special", .good = true },
        .played => .{ .text = "The play areas were fun", .good = true },
        .treated => .{ .text = "Was well looked after by the park's first aiders", .good = true },
        .robbed => .{ .text = "Someone stole my money", .good = false },
        .hidden_dino => .{ .text = "Could hardly see the dinosaurs for the trees", .good = false },
        .unhappy_dino => .{ .text = "One of the dinosaurs looked miserable in its pen", .good = false },
        .escape => .{ .text = "Terrified by an escaped dinosaur", .good = false },
        .far_food => .{ .text = "I was hungry and the food was too far away", .good = false },
        .far_drink => .{ .text = "I was thirsty and the drinks were too far away", .good = false },
        .far_restroom => .{ .text = "The restrooms were too far away", .good = false },
        .far_seat => .{ .text = "It was too far between places to sit", .good = false },
        .broken => .{ .text = "Something I wanted to use was broken", .good = false },
        .pricey_food => .{ .text = "The food was overpriced", .good = false },
        .pricey_drink => .{ .text = "The drinks were overpriced", .good = false },
        .pricey_souvenir => .{ .text = "The souvenirs were overpriced", .good = false },
        .pricey_tour => .{ .text = "The safari tour cost too much", .good = false },
        .pricey_museum => .{ .text = "The museum charged too much", .good = false },
        .bus_slow => .{ .text = "I waited for a bus that never came", .good = false },
        .pricey_room => .{ .text = "The resort rooms were too expensive", .good = false },
    };
}

pub const Name = @import("../../game/simulation/people_names.zig").Name;
pub const name = @import("../../game/simulation/people_names.zig").guest;

pub fn taste(t: Taste) Text {
    return switch (t) {
        .thrill => "thrill-seeker",
        .nature => "nature lover",
        .family => "family visitor",
        .learner => "learner",
    };
}
pub fn many(t: Taste) Text {
    return switch (t) {
        .thrill => "Thrill-seekers",
        .nature => "Nature lovers",
        .family => "Families",
        .learner => "Learners",
    };
}
pub fn aim(t: Taste) Text {
    return switch (t) {
        .thrill => "Came for carnivores, hunts and big views.",
        .nature => "Came for herbivores, herds, gardens and a quiet stroll.",
        .family => "Came for play areas, food, souvenirs and baby dinosaurs.",
        .learner => "Came to learn about new species at the exhibits, museum and tour.",
    };
}
pub fn party(p: *const records.Party) Text {
    return switch (p.kind) {
        .family => "Family",
        .single_parent => "Parent and children",
        .couple => "Couple",
        .friends => "Friends",
        .seniors => "Seniors",
        .grandparents => "Grandparents and children",
        .alone => "Solo visitor",
    };
}
pub fn age(person: *const records.Person) Text {
    return switch (person.age) {
        .child => "Child",
        .adult => "Adult",
        .senior => "Senior",
    };
}
pub fn phase(p: *const records.Party) Text {
    return switch (p.phase) {
        .choosing => "Looking around",
        .walking => "Walking",
        .queuing => "In line",
        .serving => "Visiting",
        .riding => "On a ride",
        .leaving => "Heading home",
        .stranded => "No route to the exit",
        .transit => "On the bus",
        .assisted => "Getting help",
    };
}
pub fn state(s: *const Sim, p: *const records.Party, buf: []u8) !Text {
    const label = phase(p);
    if (p.exiting() or p.phase == .assisted or p.phase == .choosing) return label;
    if (s.buildings.get(p.goal.lot)) |e| {
        const b = e.definition(s.catalog.?.data()).name;
        const prefix: Text = switch (p.phase) {
            .walking => "Walking to",
            .queuing => "Waiting at",
            .riding => "Riding at",
            .transit => "Taking the bus to",
            else => "Visiting",
        };
        return std.fmt.bufPrint(buf, "{s} {s}", .{ prefix, b });
    }
    if (p.goal.service == .view) return if (p.phase == .walking) "Walking to see the dinosaurs" else "Watching the dinosaurs";
    return label;
}
