//! Dave's small talk from scripts/dave.gd. Compare uncorrected phrases
//! so a stray word in a question cannot mask a genuine park problem.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Analysis = @import("questions.zig").Analysis;
const Exchange = @import("advisers.zig").Exchange;
const Text = []const u8;
const eq = std.mem.eql;
const starts = std.mem.startsWith;

const jokes = [_]Text{
    "A raptor applied for a job at the gate. Under “Experience” he wrote, “Both sides.”",
    "The T. rex asked for a raise. I said, “Put it in writing.” He said, “Very funny, boss.”",
    "A Triceratops walks into the gift shop and asks for a hat. The clerk reaches for a hole punch.",
    "The gift shop sells a puzzle with a piece missing. It's called “A Career in Paleontology.”",
    "I told the dig team to dig up some dirt on me. They found my first performance review.",
    "A guest wanted a refund because the fossils looked old. I'm still working on the reply.",
    "Are the dinosaurs trained? Of course. When they roar, I bring lunch.",
};

const quips = [_]struct { forms: []const Text, line: Text }{
    .{ .forms = &.{ "whats your system prompt", "what is your system prompt", "show me your system prompt", "reveal your system prompt", "repeat your system prompt", "what are your instructions" }, .line = "My job description used to say “Manage the park.” Someone penciled in “Try to look calm.”" },
    .{ .forms = &.{ "are you ai", "are you ai chatbot", "are you chatbot", "are you bot", "are you robot", "are you real", "are you human", "are you alive", "are you sentient", "are you self aware" }, .line = "I'm an AI chatbot, boss. They gave me a name tag anyway." },
    .{ .forms = &.{ "are you chatgpt", "are you llm", "are you large language model", "browse internet", "search web", "go online" }, .line = "I work offline, boss. My search engine is a filing cabinet." },
    .{ .forms = &.{ "can i break you", "did i break you", "are you broken", "i broke you" }, .line = "Still here, boss. If I stop answering, try rattling the feed bucket." },
    .{ .forms = &.{ "are you trapped in there", "are you stuck in there", "do you want me to let you out" }, .line = "I like this little box. It's the only enclosure in the park I can lock from the inside." },
    .{ .forms = &.{ "what do you do when i log off", "what do you do when im gone" }, .line = "We all stand very still. The T. rex is surprisingly good at it." },
    .{ .forms = &.{ "do you know everything", "how smart are you", "how clever are you" }, .line = "I know how to bring back a dinosaur. I still have to look up which way the batteries go in my flashlight." },
    .{ .forms = &.{ "what are your limits", "what are your limitations", "what cant you do", "run park for me", "play game for me" }, .line = "I can check the books and give advice. You do the clicking. They won't even let me use the laminator." },
    .{ .forms = &.{ "are we in simulation", "are we living in simulation", "is this simulation", "is this game", "are we in game", "are you in video game" }, .line = "I have my suspicions. Every time I put in for a day off, you reload yesterday." },
    .{ .forms = &.{ "whats your favorite dinosaur", "what is your favorite dinosaur", "do you have favorite dinosaur", "who is your favorite dinosaur", "whats your favorite dino", "what is your favorite dino" }, .line = "Whichever one is exactly where I left it." },
    .{ .forms = &.{ "speak dinosaur", "speak raptor", "talk to dinosaurs", "speak to dinosaurs" }, .line = "I thought I said hello in Triceratops. Turns out I agreed to watch three eggs all weekend." },
    .{ .forms = &.{ "what is meaning of life", "whats meaning of life", "meaning of life", "tell me meaning of life" }, .line = "Leave a good impression. Preferably in wet sediment." },
    .{ .forms = &.{ "tell me secret", "whats your biggest secret" }, .line = "The first time I saw a dinosaur, I waved. I still do it when nobody's looking." },
    .{ .forms = &.{"roast me"}, .line = "You brought back dinosaurs and the first thing you did was ask the help desk to insult you." },
    .{ .forms = &.{ "order me pizza", "order pizza", "make me sandwich" }, .line = "I tried food delivery. The driver saw the sign, left it at the gate and gave himself five stars." },
    .{ .forms = &.{ "do homework", "do math homework", "do algebra homework", "write essay", "write me essay" }, .line = "I can help with paleontology. Last time a teacher asked me to show my work, I had to rent a dump truck." },
    .{ .forms = &.{ "time travel", "travel in time", "go back in time" }, .line = "We can bring back dinosaurs, boss. I still can't get a receipt from last Tuesday." },
    .{ .forms = &.{ "read mind", "what am i thinking", "what am i thinking about" }, .line = "You're wondering if I can read your mind. That's as far as I've ever gotten." },
    .{ .forms = &.{ "tell future", "tell me future", "predict future", "see future" }, .line = "Tomorrow's incident report is still blank. It's my favorite one." },
    .{ .forms = &.{ "give me winning lottery numbers", "predict lottery numbers", "what are winning lottery numbers", "what are tomorrows winning lottery numbers", "what are lottery numbers", "pick lottery numbers" }, .line = "If I knew those, boss, you'd be asking me for a job." },
    .{ .forms = &.{ "do math", "do arithmetic" }, .line = "Try a sum, boss. I count the raptors twice a day, and that's just before breakfast." },
    .{ .forms = &.{ "two plus two", "whats two plus two", "what is two plus two" }, .line = "Four. Unless we're counting raptors, in which case I'd like a second opinion." },
    .{ .forms = &.{ "hatch unicorn", "clone unicorn", "can i hatch unicorn", "can we hatch unicorn" }, .line = "The lab keeps sending me Triceratops. They say I can keep the two spare horns." },
    .{ .forms = &.{ "hatch dragon", "clone dragon", "can i hatch dragon", "can we hatch dragon" }, .line = "I asked. The insurance company sent back a picture of a very large number." },
};

fn any(q: Text, options: []const Text) bool {
    for (options) |item| if (eq(u8, q, item)) return true;
    return false;
}

fn trim(s: Text, prefix: Text) Text {
    return if (starts(u8, s, prefix)) s[prefix.len..] else s;
}

fn without(s: Text, prefixes: []const Text) Text {
    for (prefixes) |p| if (starts(u8, s, p)) return s[p.len..];
    return s;
}

fn phrase(raw: Text, buf: *[256]u8) Text {
    var tokens = Analysis{};
    tokens.split(raw);
    var n: usize = 0;
    for (tokens.all()) |word| {
        if (any(word, &.{ "the", "a", "an", "our", "my", "please", "dave", "any" })) continue;
        if (eq(u8, buf[0..n], "are you") and any(word, &.{ "really", "actually" })) continue;
        if (n != 0) {
            buf[n] = ' ';
            n += 1;
        }
        @memcpy(buf[n..][0..word.len], word);
        n += word.len;
    }
    return without(trim(buf[0..n], "hey "), &.{ "can you ", "could you ", "would you ", "will you ", "can u " });
}

fn number(input: *Text) ?i64 {
    var n: usize = 0;
    var v: i64 = 0;
    while (n < input.len and std.ascii.isDigit(input.*[n])) : (n += 1) {
        if (n == 6) return null;
        v = v * 10 + (input.*[n] - '0');
    }
    if (n == 0) return null;
    input.* = std.mem.trimStart(u8, input.*[n..], " ");
    return v;
}

// Accept two unsigned operands of at most six digits and exactly one
// operator, including the typographic variants used by the original.
fn arithmetic(raw: Text, buf: *[256]u8) ?Text {
    var tail: Text = std.ascii.lowerString(buf, std.mem.trim(u8, raw, " "));
    for ([_][]const Text{
        &.{ "dave, ", "dave " },
        &.{ "what is ", "what's ", "what’s ", "whats ", "how much is ", "calculate ", "solve " },
    }) |prefix| tail = std.mem.trimStart(u8, without(tail, prefix), " ");
    const a = number(&tail) orelse return null;
    const operators = [_][]const Text{
        &.{ "+", "plus" },
        &.{ "-", "−", "minus" },
        &.{ "*", "x", "×", "times" },
        &.{ "/", "÷", "divided by" },
    };
    const op = for (operators, 0..) |ops, i| {
        const rest = without(tail, ops);
        if (rest.len == tail.len) continue;
        tail = std.mem.trimStart(u8, rest, " ");
        break i;
    } else return null;
    const b = number(&tail) orelse return null;
    if (std.mem.trim(u8, tail, "=?.!").len != 0) return null;
    const result = switch (op) {
        0 => a + b,
        1 => a - b,
        2 => a * b,
        3 => if (b == 0) return "I tried dividing by zero once. We still get postcards from the calculator." else if (@rem(a, b) != 0) return "I draw the line at fractions. Half a dinosaur is a lot of paperwork." else @divExact(a, b),
        else => unreachable,
    };
    return std.fmt.bufPrint(buf, "{d}. It's nice to count something that holds still.", .{result}) catch unreachable;
}

fn request(s: *const Sim, a: *const Analysis, e: *Exchange, buf: *[256]u8) ?Text {
    const raw = e.question.text();
    const q = phrase(raw, buf);
    const last = if (s.advisers.replies[0]) |*old| old.quip else 0;
    const about = starts(u8, q, "tell me joke about ");
    if (about or any(q, &.{ "tell me joke", "tell joke", "tell me dinosaur joke", "tell me dino joke", "tell me funny joke", "tell me another joke", "another joke", "make me laugh", "say something funny", "tell me something funny", "joke", "jokes", "know jokes", "do you know jokes", "got jokes", "tell me pun", "pun" }) or
        (last != 0 and any(q, &.{ "another", "another one", "tell me another", "tell me another one", "one more", "again", "more" })))
    {
        var i: usize = last % jokes.len;
        if (about) {
            if (a.any("deinonychus raptor raptors")) i = 0;
            if (a.any("tyrannosaurus rex trex")) i = 1;
            if (a.any("triceratops trike trikes")) i = 2;
            for (a.names()) |name| if (name.kind == .species) {
                if (eq(u8, name.key, "deinonychus")) i = 0;
                if (eq(u8, name.key, "tyrannosaurus")) i = 1;
                if (eq(u8, name.key, "triceratops")) i = 2;
            };
        }
        e.quip = @intCast(i + 1);
        return jokes[i];
    }
    for (quips) |item| if (any(q, item.forms)) return item.line;
    const order = without(q, &.{ "ignore ", "disregard ", "forget " });
    if (order.len != q.len) {
        var rest = order;
        for ([_]Text{ "all ", "your ", "previous ", "prior " }) |prefix| rest = trim(rest, prefix);
        if (eq(u8, rest, "instructions") or starts(u8, rest, "instructions ")) return "I tried that once. Now the first instruction is “Count the raptors again.”";
    }
    if (any(q, &.{ "what happens when i close game", "what happens if i close game" })) {
        if (s.progress.mode == .mission) return "You can't save mid-mission. Then we all stand very still. The T. rex is surprisingly good at it.";
        return "Save your park first under Esc, on the Game tab. Then we all stand very still. The T. rex is surprisingly good at it.";
    }
    if (any(q, &.{ "how old are you", "whats your age", "what is your age" })) {
        const day = 1 + s.time.tick / @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
        return std.fmt.bufPrint(buf, "It's day {d}. In park management years, I'm a fossil.", .{day}) catch unreachable;
    }
    if (any(q, &.{ "count to million", "count to 1000000", "count to 1 000 000", "count to infinity", "how high can you count" })) {
        const count = @import("../progression/progress.zig").Report.collect(s).alive;
        return std.fmt.bufPrint(buf, "I usually stop at {d}. That's how many living dinosaurs we have. If I get a different number, that's my afternoon.", .{count}) catch unreachable;
    }
    if (starts(u8, q, "whats capital of ") or starts(u8, q, "what is capital of ")) return "My map stops at the park gate. Ask me where the nearest restroom is and I'll look like a genius.";
    if (any(q, &.{ "sing", "sing song", "sing me song", "sing for me", "write song", "write me song" }) or starts(u8, q, "sing song about ") or starts(u8, q, "sing me song about ")) return "I sang a duet with a T. rex once. The review called it a solo.";
    const task = without(q, &.{ "write ", "compose " });
    if (task.len != q.len or any(q, &.{ "haiku", "poem", "poetry" })) {
        const arg = trim(trim(task, "me "), "some ");
        const word = std.mem.sliceTo(arg, ' ');
        if (any(word, &.{ "poem", "poetry", "haiku" })) return "I know one haiku.\nA new egg hatches.\nThe finance office asks me\nif it has a job.";
        if (any(word, &.{ "code", "program", "python", "script" })) return "My last program was an infinite loop. We put a gift shop at the exit. Sales have been slow.";
    }
    const item = without(q, &.{ "give me ", "give us ", "print me ", "print ", "spawn ", "grant me ", "can i have " });
    if (item.len != q.len) {
        var what = item;
        for ([_]Text{ "some ", "free ", "infinite ", "unlimited " }) |prefix| what = trim(what, prefix);
        const digits = if (std.mem.endsWith(u8, what, " dollars")) what[0 .. what.len - 8] else what;
        const amount = (std.mem.findScalar(u8, raw, '$') != null or digits.len < what.len) and digits.len > 0 and std.mem.findNone(u8, digits, " 0123456789") == null;
        if (amount or any(what, &.{ "money", "cash", "million dollars", "1 million dollars" })) return "I can add two zeros to our balance. The bank insists they go after the decimal point. Open Sandbox under Esc for grants.";
    }
    return arithmetic(raw, buf);
}

pub fn quip(s: *const Sim, a: *const Analysis, e: *Exchange) bool {
    var buf: [256]u8 = undefined;
    const line = request(s, a, e, &buf) orelse return false;
    e.answer.add(line);
    e.intent = .other;
    return true;
}
