//! Developer tools edit a private draft. Escape cancels a field, then
//! closes the form. Replacing a design and cloning it are separate actions.
const std = @import("std");
const custom = @import("../scenarios/custom.zig");
const designs = @import("designs.zig");
const Key = designs.Key;
const Rule = custom.Rule;
const Text = []const u8;
const Field = enum { title, goal, brief, lesson, notes };
const Target = union(enum) { field: Field, number: Rule };
const Tab = enum { briefing, rules, notes };
const Question = enum { discard, revert };

pub const Action = union(enum) {
    select: Key,
    field: Field,
    number: Rule,
    bump: struct { rule: Rule, up: bool },
    tab: Tab,
    generate,
    save,
    copy,
    revert,
    confirm,
    cancel,
    back,
};

pub const Form = struct {
    key: ?Key = null,
    draft: designs.Draft = undefined,
    tab: Tab = .briefing,
    saved: bool = false,
    island: bool = false,
    broken: bool = false,
    changed: bool = false,
    ask: ?Question = null,
    notice: Text = "",
    focus: ?Target = null,
    buffer: [640]u8 = undefined,
    used: usize = 0,
    cursor: usize = 0,
    replace: bool = false,

    pub fn typing(self: *const Form) bool {
        return self.key != null and self.ask == null and self.focus != null;
    }

    fn field(self: *Form, f: Field) []u8 {
        return switch (f) {
            .notes => &self.draft.notes,
            inline else => |v| self.draft.spec.bytes(@field(custom.Field, @tagName(v))),
        };
    }

    fn select(self: *Form, target: Target) void {
        self.focus = target;
        switch (target) {
            .field => |f| {
                const src = custom.read(self.field(f));
                @memcpy(self.buffer[0..src.len], src);
                self.used = src.len;
            },
            .number => |r| self.used = (std.fmt.bufPrint(&self.buffer, "{d}", .{self.draft.spec.rules.get(r)}) catch unreachable).len,
        }
        self.cursor = self.used;
        self.replace = true;
    }

    pub fn insert(self: *Form, input: Text) void {
        if (!self.typing() or input.len == 0 or !std.unicode.utf8ValidateSlice(input)) return;
        const max_len: usize = switch (self.focus.?) {
            .field => |f| self.field(f).len,
            .number => 8,
        };
        for (input) |ch| {
            if (ch < 32 or ch == 127) return;
            if (self.focus.? == .number and !std.ascii.isDigit(ch)) {
                self.notice = "Enter a whole number.";
                return;
            }
        }
        const len = if (self.replace) 0 else self.used;
        if (len + input.len > max_len) {
            self.notice = "That field is full. Shorten the text to add more.";
            return;
        }
        if (self.replace) self.cursor = 0;
        const end = self.cursor + input.len;
        std.mem.copyBackwards(u8, self.buffer[end .. len + input.len], self.buffer[self.cursor..len]);
        @memcpy(self.buffer[self.cursor..end], input);
        self.cursor = end;
        self.used = len + input.len;
        self.replace = false;
        self.notice = "";
    }

    fn generate(self: *Form) !void {
        var buf: [200]u8 = undefined;
        try custom.assign(&self.draft.spec.goal, try self.draft.spec.rules.goal(self.key.?.id, &buf));
        self.changed = true;
    }

    fn change(self: *Form, r: Rule, amount: u32) !void {
        const spec = &self.draft.spec;
        const id = self.key.?.id;
        if (spec.rules.get(r) == amount) return;
        const goal = spec.text(.goal);
        var buf: [200]u8 = undefined;
        const auto = std.mem.eql(u8, goal, id.definition().goal) or std.mem.eql(u8, goal, try spec.rules.goal(id, &buf));
        try spec.rules.set(id, r, amount);
        if (auto) switch (r) {
            .money, .fee, .debt, .loose, .deaths, .deadline => {},
            else => try self.generate(),
        };
        self.changed = true;
    }

    fn accept(self: *Form) !void {
        const target = self.focus orelse return;
        const src = std.mem.trim(u8, self.buffer[0..self.used], " ");
        switch (target) {
            .field => |f| {
                if ((f == .title or f == .goal) and src.len == 0) return error.ScenarioTextRequired;
                const dst = self.field(f);
                if (!std.mem.eql(u8, src, custom.read(dst))) {
                    try custom.assign(dst, src);
                    self.changed = true;
                }
            },
            .number => |r| try self.change(r, std.fmt.parseInt(u32, src, 10) catch return error.InvalidScenarioRule),
        }
        self.focus = null;
        self.notice = "";
    }

    fn prev(self: *const Form) usize {
        var i = self.cursor -| 1;
        while (i > 0 and self.buffer[i] & 0xc0 == 0x80) i -= 1;
        return i;
    }

    fn next(self: *const Form) usize {
        var i = @min(self.cursor + 1, self.used);
        while (i < self.used and self.buffer[i] & 0xc0 == 0x80) i += 1;
        return i;
    }

    fn erase(self: *Form, from: usize, to: usize) void {
        std.mem.copyForwards(u8, self.buffer[from..], self.buffer[to..self.used]);
        self.used -= to - from;
        self.cursor = from;
        self.notice = "";
    }

    fn back(self: *Form) void {
        if (self.changed or (self.focus != null and !self.replace)) self.ask = .discard else self.* = .{};
    }

    fn paste(self: *Form, text: Text) void {
        var buf: [640]u8 = undefined;
        var n: usize = 0;
        for (text) |ch| {
            const value = if (std.ascii.isWhitespace(ch)) @as(u8, ' ') else ch;
            if (value == ' ' and (n == 0 or buf[n - 1] == ' ')) continue;
            if (n == buf.len) {
                self.notice = "The clipboard text is too long for this field.";
                return;
            }
            buf[n] = value;
            n += 1;
        }
        self.insert(std.mem.trimEnd(u8, buf[0..n], " "));
    }

    pub fn keypress(self: *Form, physical: u32) bool {
        const sdl = @import("sdl");
        if (self.key == null) return false;
        if (physical == sdl.SDLK_ESCAPE) {
            self.notice = "";
            if (self.ask != null) self.ask = null else if (self.focus != null) self.focus = null else self.back();
            return true;
        }
        if (!self.typing()) return true;
        if (physical == sdl.SDLK_A or physical == sdl.SDLK_V) {
            if (sdl.SDL_GetModState() & (sdl.SDL_KMOD_CTRL | sdl.SDL_KMOD_GUI) != 0) {
                if (physical == sdl.SDLK_A) {
                    self.replace = true;
                    self.cursor = self.used;
                } else {
                    const clipboard = sdl.SDL_GetClipboardText();
                    if (clipboard != null) {
                        defer sdl.SDL_free(clipboard);
                        self.paste(std.mem.span(clipboard));
                    }
                }
                return true;
            }
        }
        switch (physical) {
            sdl.SDLK_RETURN, sdl.SDLK_KP_ENTER, sdl.SDLK_TAB => {
                const prior = self.focus.?;
                self.accept() catch |err| {
                    self.report(err);
                    return true;
                };
                if (physical == sdl.SDLK_TAB) switch (prior) {
                    .field => |f| self.select(.{ .field = switch (f) {
                        .title => .goal,
                        .goal => .brief,
                        .brief => .lesson,
                        .lesson => .title,
                        .notes => .notes,
                    } }),
                    .number => |r| {
                        const keys = Rule.fields(self.key.?.id);
                        const n = std.mem.findScalar(Rule, keys, r) orelse 0;
                        self.select(.{ .number = keys[(n + 1) % keys.len] });
                    },
                };
                return true;
            },
            sdl.SDLK_HOME => self.cursor = 0,
            sdl.SDLK_END => self.cursor = self.used,
            sdl.SDLK_LEFT => self.cursor = if (self.replace) 0 else self.prev(),
            sdl.SDLK_RIGHT => self.cursor = if (self.replace) self.used else self.next(),
            sdl.SDLK_BACKSPACE => if (self.replace) self.erase(0, self.used) else self.erase(self.prev(), self.cursor),
            sdl.SDLK_DELETE => if (self.replace) self.erase(0, self.used) else self.erase(self.cursor, self.next()),
            else => return true,
        }
        self.replace = false;
        return true;
    }

    pub fn report(self: *Form, err: anyerror) void {
        self.notice = switch (err) {
            error.InvalidScenarioRule => "Enter a value in the range shown.",
            error.ImpossibleDeadline => "Allow more than the ranger wait plus six seconds.",
            error.ScenarioTextRequired => "Give this practice a title and an objective.",
            error.ProfileUnavailable => "A local player profile is needed to edit challenges.",
            error.DesignLimit => "The practice list is full. Remove a copy to add one.",
            error.WrongDesign => "This file is invalid. Revert to remove it.",
            else => "Could not update this design. Check the profile folder.",
        };
    }

    /// A returned key requests a fresh list, scrolled to that row. On a
    /// failed save the draft and the last valid on-disk design stay intact.
    pub fn action(self: *Form, index: *const designs.Index, profile: ?std.Io.Dir, io: std.Io, a: Action) !?Key {
        self.notice = "";
        if (a == .select) {
            const key = a.select;
            const row = &index.rows[index.find(key) orelse return error.WrongDesign];
            self.* = .{ .key = key, .saved = row.saved, .island = row.island, .broken = row.broken, .draft = designs.Draft.init(key.id) };
            if (row.broken) return error.WrongDesign;
            self.draft = try designs.draftFor(profile orelse return error.ProfileUnavailable, io, key);
            return null;
        }
        const key = self.key orelse return null;
        if (self.ask) |question| {
            if (a == .cancel or a == .back) self.ask = null;
            if (a == .confirm) {
                if (question == .revert) try designs.revert(profile orelse return error.ProfileUnavailable, io, key);
                self.* = .{};
                if (question == .revert) return .{ .id = key.id };
            }
            return null;
        }
        if (a == .back) {
            self.back();
            return null;
        }
        if (a == .revert and self.saved) {
            self.ask = .revert;
            return null;
        }
        if (self.broken) return error.WrongDesign;
        try self.accept();
        switch (a) {
            .field => |f| self.select(.{ .field = f }),
            .number => |r| if (r.applies(key.id)) self.select(.{ .number = r }),
            .bump => |b| {
                const r = b.rule;
                const amount = self.draft.spec.rules.get(r);
                const range = r.range();
                try self.change(r, std.math.clamp(if (b.up) amount +| range.step else amount -| range.step, range.min, range.max));
            },
            .tab => |tab| self.tab = tab,
            .generate => try self.generate(),
            .save, .copy => {
                const dir = profile orelse return error.ProfileUnavailable;
                try self.draft.spec.validate(key.id);
                if (a == .copy and index.count == index.rows.len) return error.DesignLimit;
                const target = if (a == .copy) try designs.copy(dir, io, key, &self.draft) else saved: {
                    try designs.save(dir, io, key, &self.draft);
                    break :saved key;
                };
                self.* = .{};
                return target;
            },
            else => {},
        }
        return null;
    }
};

test "design form accepts an active field, updates the goal and confirms deletions" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var index = designs.Index{};
    index.refresh(tmp.dir, t.io);
    var form = Form{};
    _ = try form.action(&index, tmp.dir, t.io, .{ .select = .{ .id = .transit } });
    _ = try form.action(&index, tmp.dir, t.io, .{ .field = .title });
    form.paste(" Park\r\ncafé ");
    _ = try form.action(&index, tmp.dir, t.io, .back);
    try t.expectEqual(.discard, form.ask.?);
    _ = try form.action(&index, tmp.dir, t.io, .cancel);
    try t.expect(form.typing());
    _ = form.keypress(8);
    form.insert("é route");
    _ = try form.action(&index, tmp.dir, t.io, .{ .number = .riders });
    form.insert("999");
    try t.expectError(error.InvalidScenarioRule, form.action(&index, tmp.dir, t.io, .copy));
    _ = form.keypress(27);
    _ = try form.action(&index, tmp.dir, t.io, .{ .bump = .{ .rule = .riders, .up = true } });
    const key = (try form.action(&index, tmp.dir, t.io, .copy)).?;
    index.refresh(tmp.dir, t.io);
    const row = &index.rows[index.find(key).?];
    try t.expectEqualStrings("Park café route", row.spec.text(.title));
    try t.expectEqual(45, row.spec.rules.riders);
    try t.expect(std.mem.find(u8, row.spec.text(.goal), "45") != null);
    _ = try form.action(&index, tmp.dir, t.io, .{ .select = key });
    _ = try form.action(&index, tmp.dir, t.io, .revert);
    _ = try form.action(&index, tmp.dir, t.io, .cancel);
    _ = try designs.draftFor(tmp.dir, t.io, key);
    _ = try form.action(&index, tmp.dir, t.io, .revert);
    _ = try form.action(&index, tmp.dir, t.io, .confirm);
    try t.expectError(error.FileNotFound, designs.draftFor(tmp.dir, t.io, key));
}
