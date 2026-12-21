//! Numerical element matcher and diff engine for the 0.3.1 vs Zig interface comparison.
//! One implementation shared by `zig build test-uidiff` and `tools/uidiff/sheet.py`
//! (which reads `.zig-cache/uidiff/report.jsonl` written by this module).
const std = @import("std");
const Allocator = std.mem.Allocator;
const Text = []const u8;

pub const Kind = enum { plate, box, rule, text, icon, button, range, custom, failed, other };

pub const Element = struct {
    view: Text,
    kind: Kind,
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,
    base: f32 = 0,
    em: f32 = 0,
    z: i64 = 0,
    fill: ?u32 = null,
    fill_a: f32 = 1.0,
    border_color: ?u32 = null,
    border_a: f32 = 1.0,
    border_w: f32 = 0,
    radius: f32 = 0,
    text: Text = "",
    font: Text = "",
    color: ?u32 = null,
    alpha: f32 = 1.0,
    cls: Text = "",
    texture: Text = "",
    action: Text = "",
    clipped: bool = false,
    // Working local coords (window-relative when enclosed by primary container).
    lx: f32 = 0,
    ly: f32 = 0,
    lbase: f32 = 0,
    in_win: bool = false,

    pub fn rectScreen(self: Element) [4]f32 {
        if (self.kind == .text) {
            return .{ self.x, self.base - self.em * 0.85, @max(4.0, self.w), @max(4.0, self.em) };
        }
        return .{ self.x, self.y, self.w, self.h };
    }

    fn cx(self: Element) f32 {
        return self.lx + self.w * 0.5;
    }

    fn cy(self: Element) f32 {
        return if (self.kind == .text) self.lbase - self.em * 0.4 else self.ly + self.h * 0.5;
    }

    fn isBoxLike(self: Element) bool {
        return self.kind == .plate or self.kind == .box;
    }
};

pub const Status = enum { diff, known, accepted, fixed, stale, unstable };

pub const Finding = struct {
    view: Text,
    element: Text,
    field: Text,
    ref_val: Text,
    zig_val: Text,
    status: Status = .diff,
    magnitude: f32 = 0,
    ref_box: ?[4]f32 = null,
    zig_box: ?[4]f32 = null,
};

pub const ListEntry = struct {
    view: Text,
    element: Text,
    field: Text,
    note: Text,
};

pub fn parseHex(s: Text) ?u32 {
    const trimmed = if (s.len > 0 and s[0] == '#') s[1..] else s;
    if (trimmed.len < 6) return null;
    return std.fmt.parseInt(u32, trimmed[0..6], 16) catch null;
}

fn jsonFloat(v: std.json.Value) f32 {
    return switch (v) {
        .float => |f| @floatCast(f),
        .integer => |n| @floatFromInt(n),
        else => 0,
    };
}

fn jsonMaxArr(v: std.json.Value) f32 {
    return switch (v) {
        .array => |arr| blk: {
            var m: f32 = 0;
            for (arr.items) |item| m = @max(m, jsonFloat(item));
            break :blk m;
        },
        else => jsonFloat(v),
    };
}

pub fn parseJsonl(a: Allocator, bytes: []const u8) !std.StringHashMap(std.ArrayList(Element)) {
    var by_view = std.StringHashMap(std.ArrayList(Element)).init(a);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\t");
        if (line.len == 0 or line[0] == '#') continue;
        const parsed = try std.json.parseFromSlice(std.json.Value, a, line, .{});
        const obj = parsed.value.object;
        const view = try a.dupe(u8, (obj.get("view") orelse continue).string);
        const kind_s = (obj.get("kind") orelse continue).string;
        const kind: Kind = std.meta.stringToEnum(Kind, kind_s) orelse .other;
        var e = Element{ .view = view, .kind = kind };
        if (obj.get("x")) |v| e.x = jsonFloat(v);
        if (obj.get("y")) |v| e.y = jsonFloat(v);
        if (obj.get("w")) |v| e.w = jsonFloat(v);
        if (obj.get("h")) |v| e.h = jsonFloat(v);
        if (obj.get("base")) |v| e.base = jsonFloat(v);
        if (obj.get("em")) |v| e.em = jsonFloat(v);
        if (obj.get("z")) |v| e.z = switch (v) {
            .integer => |n| n,
            .float => |f| @intFromFloat(f),
            else => 0,
        };
        if (obj.get("fill")) |v| if (v == .string) {
            e.fill = parseHex(v.string);
        };
        if (obj.get("fill_a")) |v| e.fill_a = jsonFloat(v);
        if (obj.get("border_color")) |v| if (v == .string) {
            e.border_color = parseHex(v.string);
        };
        if (obj.get("border_a")) |v| e.border_a = jsonFloat(v);
        if (obj.get("border")) |v| e.border_w = jsonMaxArr(v) else if (e.border_color != null) e.border_w = 1.0;
        if (obj.get("radius")) |v| e.radius = jsonMaxArr(v);
        if (obj.get("text")) |v| if (v == .string) {
            e.text = try a.dupe(u8, v.string);
        };
        if (obj.get("font")) |v| if (v == .string) {
            e.font = try a.dupe(u8, v.string);
        };
        if (obj.get("color")) |v| if (v == .string) {
            e.color = parseHex(v.string);
        };
        if (obj.get("alpha")) |v| e.alpha = jsonFloat(v);
        if (obj.get("cls")) |v| if (v == .string) {
            e.cls = try a.dupe(u8, v.string);
        };
        if (obj.get("texture")) |v| if (v == .string) {
            e.texture = try a.dupe(u8, v.string);
        };
        if (obj.get("action")) |v| if (v == .string) {
            e.action = try a.dupe(u8, v.string);
        };
        if (obj.get("clipped")) |v| if (v == .bool) {
            e.clipped = v.bool;
        };
        if (e.kind == .text) {
            e.y = e.base - e.em * 0.85;
            e.h = e.em;
        }
        e.lx = e.x;
        e.ly = e.y;
        e.lbase = e.base;

        const gop = try by_view.getOrPut(view);
        if (!gop.found_existing) gop.value_ptr.* = .empty;
        try gop.value_ptr.append(a, e);
    }
    return by_view;
}

pub fn loadTsvList(a: Allocator, bytes: []const u8) !std.ArrayList(ListEntry) {
    var out: std.ArrayList(ListEntry) = .empty;
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0 or line[0] == '#') continue;
        var cols = std.mem.splitScalar(u8, line, '\t');
        const view = cols.next() orelse continue;
        const element = cols.next() orelse continue;
        const field = cols.next() orelse continue;
        if (std.mem.eql(u8, view, "view") and std.mem.eql(u8, element, "element")) continue;
        const note = cols.next() orelse "";
        try out.append(a, .{
            .view = try a.dupe(u8, view),
            .element = try a.dupe(u8, element),
            .field = try a.dupe(u8, field),
            .note = try a.dupe(u8, note),
        });
    }
    return out;
}

fn srgbToLinear(c: f32) f32 {
    return if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
}

fn labF(t: f32) f32 {
    return if (t > 0.008856) std.math.pow(f32, t, 1.0 / 3.0) else 7.787 * t + 16.0 / 116.0;
}

pub fn blendRgb(fg: u32, alpha: f32, bg: u32) [3]f32 {
    const a_val = std.math.clamp(alpha, 0.0, 1.0);
    const inv = 1.0 - a_val;
    return .{
        @as(f32, @floatFromInt((fg >> 16) & 255)) / 255.0 * a_val + @as(f32, @floatFromInt((bg >> 16) & 255)) / 255.0 * inv,
        @as(f32, @floatFromInt((fg >> 8) & 255)) / 255.0 * a_val + @as(f32, @floatFromInt((bg >> 8) & 255)) / 255.0 * inv,
        @as(f32, @floatFromInt(fg & 255)) / 255.0 * a_val + @as(f32, @floatFromInt(bg & 255)) / 255.0 * inv,
    };
}

fn rgbToLab(srgb: [3]f32) [3]f32 {
    const r = srgbToLinear(srgb[0]);
    const g = srgbToLinear(srgb[1]);
    const b = srgbToLinear(srgb[2]);
    const x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047;
    const y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b);
    const z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883;
    const fx = labF(x);
    const fy = labF(y);
    const fz = labF(z);
    return .{ 116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz) };
}

pub fn deltaE(fg1: u32, a1: f32, fg2: u32, a2: f32, bg: u32) f32 {
    const l1 = rgbToLab(blendRgb(fg1, a1, bg));
    const l2 = rgbToLab(blendRgb(fg2, a2, bg));
    const dl = l1[0] - l2[0];
    const da = l1[1] - l2[1];
    const db = l1[2] - l2[2];
    return @sqrt(dl * dl + da * da + db * db);
}

/// The border width a player can see: none when the border is the fill's
/// own color, as on 0.3.1's solid buttons.
fn visibleBorder(e: Element) f32 {
    const edge = e.border_color orelse return 0;
    const fill = e.fill orelse return e.border_w;
    if (deltaE(edge, e.border_a, fill, e.fill_a, 0x808080) <= 2.0) return 0;
    return e.border_w;
}

pub fn maskDigits(a: Allocator, s: Text) !Text {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        if (std.ascii.isDigit(s[i])) {
            try out.append(a, '#');
            i += 1;
            while (i < s.len) {
                if (std.ascii.isDigit(s[i])) {
                    i += 1;
                } else if ((s[i] == ',' or s[i] == '.') and i + 1 < s.len and std.ascii.isDigit(s[i + 1])) {
                    i += 2;
                } else break;
            }
        } else {
            try out.append(a, s[i]);
            i += 1;
        }
    }
    return out.toOwnedSlice(a);
}

fn editDistance(a: Allocator, s1: Text, s2: Text) !usize {
    if (s1.len == 0) return s2.len;
    if (s2.len == 0) return s1.len;
    if (s1.len > 128 or s2.len > 128) return @max(s1.len, s2.len);
    var prev = try a.alloc(usize, s2.len + 1);
    var curr = try a.alloc(usize, s2.len + 1);
    for (0..s2.len + 1) |j| prev[j] = j;
    for (s1, 0..) |c1, i| {
        curr[0] = i + 1;
        for (s2, 0..) |c2, j| {
            const cost: usize = if (c1 == c2) 0 else 1;
            curr[j + 1] = @min(@min(curr[j] + 1, prev[j + 1] + 1), prev[j] + cost);
        }
        const tmp = prev;
        prev = curr;
        curr = tmp;
    }
    return prev[s2.len];
}

pub fn normalizeZig(a: Allocator, raw: []const Element) ![]Element {
    var items: std.ArrayList(Element) = .empty;
    var used = try a.alloc(bool, raw.len);
    @memset(used, false);

    // 1. Merge continued text runs, rules onto preceding box/plate, and concentric border+fill box pairs.
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (used[i]) continue;
        var cur = raw[i];
        // A modal's full-screen input blocker draws nothing and has no 0.3.1
        // counterpart: matched, it pairs with the window's first real button.
        if (cur.kind == .button and std.mem.eql(u8, cur.action, "block")) continue;
        if (cur.kind == .rule) {
            // Try attaching to an immediately preceding box/plate.
            var attached = false;
            var j = items.items.len;
            while (j > 0) {
                j -= 1;
                const cand = &items.items[j];
                if (!cand.isBoxLike()) continue;
                if (@abs(cand.x - cur.x) <= 1.5 and @abs(cand.y - cur.y) <= 1.5 and @abs(cand.w - cur.w) <= 1.5 and @abs(cand.h - cur.h) <= 1.5) {
                    cand.border_color = cur.border_color orelse cur.fill;
                    cand.border_a = cur.border_a;
                    cand.border_w = 1.0;
                    attached = true;
                    break;
                }
            }
            if (attached) continue;
        }
        if (cur.kind == .box and i + 1 < raw.len and !used[i + 1] and raw[i + 1].kind == .box and cur.fill != null and raw[i + 1].fill != null and cur.fill.? != raw[i + 1].fill.?) {
            const inner = raw[i + 1];
            const dx = inner.x - cur.x;
            const dy = inner.y - cur.y;
            const dw = cur.w - inner.w;
            const dh = cur.h - inner.h;
            if (dx >= 0.5 and dx <= 2.5 and @abs(dx - dy) <= 0.6 and @abs(dw - 2 * dx) <= 1.2 and @abs(dh - 2 * dx) <= 1.2) {
                cur.border_color = cur.fill;
                cur.border_a = cur.fill_a;
                cur.border_w = dx;
                cur.fill = inner.fill;
                cur.fill_a = inner.fill_a;
                used[i + 1] = true;
            }
        }
        if (cur.kind == .text) {
            while (i + 1 < raw.len and !used[i + 1] and raw[i + 1].kind == .text) {
                const next = raw[i + 1];
                const gap = next.x - (cur.x + cur.w);
                if (@abs(cur.base - next.base) <= 1.0 and gap >= -2.0 and gap <= @max(10.0, 0.7 * cur.em) and @abs(cur.em - next.em) <= 0.25 and std.mem.eql(u8, cur.font, next.font)) {
                    const sep: Text = if (gap > 2.0 and !std.mem.endsWith(u8, cur.text, " ") and !std.mem.startsWith(u8, next.text, " ")) " " else "";
                    cur.text = try std.fmt.allocPrint(a, "{s}{s}{s}", .{ cur.text, sep, next.text });
                    cur.w = (next.x + next.w) - cur.x;
                    used[i + 1] = true;
                    i += 1;
                } else break;
            }
        }
        try items.append(a, cur);
    }
    return items.toOwnedSlice(a);
}

fn isChrome(view: Text, e: Element) bool {
    if (std.mem.eql(u8, view, "hud") or std.mem.eql(u8, view, "loading") or std.mem.startsWith(u8, view, "title")) return false;
    if (e.y < 65 and e.x < 700) return true; // top-left status plate
    if (e.y < 65 and e.x > 1300) return true; // top-right speed plate
    if (e.x < 70 and e.y >= 110 and e.y <= 650) return true; // left dock
    if (e.y > 820) return true; // bottom build bar
    if (e.x > 1300 and e.y > 580 and e.w < 260 and e.h < 260) return true; // minimap
    return false;
}

fn findPrimaryWindow(view: Text, elems: []const Element) ?usize {
    if (std.mem.eql(u8, view, "hud") or std.mem.eql(u8, view, "loading") or std.mem.eql(u8, view, "title")) return null;
    var best_plate: ?usize = null;
    var best_plate_area: f32 = 0;
    var best_box: ?usize = null;
    var best_box_area: f32 = 0;
    for (elems, 0..) |e, i| {
        if (!e.isBoxLike() or e.clipped) continue;
        if (e.w < 140 or e.h < 80) continue;
        if (e.w > 1550 and e.h > 850) continue; // full-screen dim overlay
        if (isChrome(view, e)) continue;
        const area = e.w * e.h;
        if (e.kind == .plate and area > best_plate_area) {
            best_plate = i;
            best_plate_area = area;
        } else if (e.kind == .box and e.fill_a >= 0.5 and area > best_box_area) {
            best_box = i;
            best_box_area = area;
        }
    }
    return best_plate orelse best_box;
}

fn insideWindow(e: Element, w: Element) bool {
    const px = if (e.kind == .text) e.x else e.x + e.w * 0.5;
    const py = if (e.kind == .text) e.base - e.em * 0.4 else e.y + e.h * 0.5;
    return px >= w.x - 4 and px <= w.x + w.w + 4 and py >= w.y - 4 and py <= w.y + w.h + 4;
}

fn applyWindowOffset(elems: []Element, win: Element) void {
    for (elems) |*e| {
        if (insideWindow(e.*, win)) {
            e.lx = e.x - win.x;
            e.ly = e.y - win.y;
            e.lbase = e.base - win.y;
            e.in_win = true;
        } else {
            e.lx = e.x;
            e.ly = e.y;
            e.lbase = e.base;
            e.in_win = false;
        }
    }
}

fn iou(a: Element, b: Element) struct { score: f32, ratio_min: f32 } {
    const x0 = @max(a.lx, b.lx);
    const y0 = @max(a.ly, b.ly);
    const x1 = @min(a.lx + a.w, b.lx + b.w);
    const y1 = @min(a.ly + a.h, b.ly + b.h);
    if (x1 <= x0 or y1 <= y0) return .{ .score = 0, .ratio_min = 0 };
    const inter = (x1 - x0) * (y1 - y0);
    const aa = @max(1.0, a.w * a.h);
    const ab = @max(1.0, b.w * b.h);
    return .{ .score = inter / (aa + ab - inter), .ratio_min = inter / @min(aa, ab) };
}

fn sanitizeLabel(a: Allocator, s: Text) !Text {
    const out = try a.dupe(u8, s);
    for (out) |*c| {
        if (c.* == '\n' or c.* == '\r' or c.* == '\t') c.* = ' ';
    }
    return out;
}

fn elemLabel(a: Allocator, e: Element) !Text {
    if (e.kind == .text) {
        const masked = try sanitizeLabel(a, try maskDigits(a, e.text));
        const cap = @min(masked.len, 40);
        return std.fmt.allocPrint(a, "text:\"{s}\"", .{masked[0..cap]});
    }
    if (e.kind == .icon) {
        if (e.texture.len > 0) return std.fmt.allocPrint(a, "icon:{s}", .{e.texture});
        return std.fmt.allocPrint(a, "icon:{s}", .{if (e.cls.len > 0) e.cls else "img"});
    }
    if (e.kind == .button) {
        if (e.text.len > 0) {
            const masked = try sanitizeLabel(a, try maskDigits(a, e.text));
            const cap = @min(masked.len, 32);
            return std.fmt.allocPrint(a, "button:\"{s}\"", .{masked[0..cap]});
        }
        if (e.action.len > 0) return std.fmt.allocPrint(a, "button:{s}", .{e.action});
        return std.fmt.allocPrint(a, "button:{s}", .{if (e.cls.len > 0) e.cls else "area"});
    }
    const base_k: Text = if (e.kind == .plate) "plate" else "box";
    if (e.cls.len > 0) return std.fmt.allocPrint(a, "{s}:{s}", .{ base_k, e.cls });
    return a.dupe(u8, base_k);
}

fn fmtHex(a: Allocator, c: ?u32) !Text {
    if (c) |v| return std.fmt.allocPrint(a, "#{x:0>6}", .{v});
    return "none";
}

fn fmtRect(a: Allocator, x: f32, y: f32, w: f32, h: f32) !Text {
    return std.fmt.allocPrint(a, "{d:.1},{d:.1} {d:.1}x{d:.1}", .{ x, y, w, h });
}

fn pushFinding(a: Allocator, out: *std.ArrayList(Finding), view: Text, label: Text, field: Text, rv: Text, zv: Text, mag: f32, rb: ?[4]f32, zb: ?[4]f32) !void {
    try out.append(a, .{
        .view = view,
        .element = label,
        .field = field,
        .ref_val = rv,
        .zig_val = zv,
        .magnitude = mag,
        .ref_box = rb,
        .zig_box = zb,
    });
}

fn uniqueLabels(a: Allocator, findings: []Finding) !void {
    var counts = std.StringHashMap(usize).init(a);
    for (findings) |*f| {
        const key = try std.fmt.allocPrint(a, "{s}\t{s}", .{ f.element, f.field });
        const gop = try counts.getOrPut(key);
        if (!gop.found_existing) {
            gop.value_ptr.* = 1;
        } else {
            gop.value_ptr.* += 1;
            f.element = try std.fmt.allocPrint(a, "{s}#{d}", .{ f.element, gop.value_ptr.* });
        }
    }
}

fn findingLess(_: void, a: Finding, b: Finding) bool {
    const ya: f32 = if (a.ref_box) |rb| rb[1] else if (a.zig_box) |zb| zb[1] else 0;
    const yb: f32 = if (b.ref_box) |rb| rb[1] else if (b.zig_box) |zb| zb[1] else 0;
    if (@abs(ya - yb) > 2.0) return ya < yb;
    const xa: f32 = if (a.ref_box) |rb| rb[0] else if (a.zig_box) |zb| zb[0] else 0;
    const xb: f32 = if (b.ref_box) |rb| rb[0] else if (b.zig_box) |zb| zb[0] else 0;
    if (@abs(xa - xb) > 2.0) return xa < xb;
    const cmp = std.mem.order(u8, a.element, b.element);
    if (cmp != .eq) return cmp == .lt;
    return std.mem.order(u8, a.field, b.field) == .lt;
}

pub fn diffView(a: Allocator, view: Text, ref_raw: []const Element, zig_raw: []const Element) ![]Finding {
    var ref_list: std.ArrayList(Element) = .empty;
    for (ref_raw) |e| {
        if (e.clipped or e.z < 0) continue;
        if (e.kind == .range or e.kind == .custom or e.kind == .failed or e.kind == .other) continue;
        try ref_list.append(a, e);
    }
    const ref_elems = ref_list.items;
    const zig_elems = try normalizeZig(a, zig_raw);

    var findings: std.ArrayList(Finding) = .empty;
    const ref_win_opt = findPrimaryWindow(view, ref_elems);
    const zig_win_opt = findPrimaryWindow(view, zig_elems);
    var text_bg: u32 = 0x808080;
    if (ref_win_opt != null and zig_win_opt != null) {
        const rw = ref_elems[ref_win_opt.?];
        const zw = zig_elems[zig_win_opt.?];
        text_bg = rw.fill orelse 0xf3e7cb;
        const max_d = @max(@max(@abs(rw.x - zw.x), @abs(rw.y - zw.y)), @max(@abs(rw.w - zw.w), @abs(rw.h - zw.h)));
        if (max_d > 1.0) {
            try pushFinding(a, &findings, view, "window", "rect", try fmtRect(a, rw.x, rw.y, rw.w, rw.h), try fmtRect(a, zw.x, zw.y, zw.w, zw.h), max_d, rw.rectScreen(), zw.rectScreen());
        }
        applyWindowOffset(ref_elems, rw);
        applyWindowOffset(zig_elems, zw);
    }

    // 1. Texts
    var r_texts: std.ArrayList(usize) = .empty;
    var z_texts: std.ArrayList(usize) = .empty;
    for (ref_elems, 0..) |e, i| if (e.kind == .text) try r_texts.append(a, i);
    for (zig_elems, 0..) |e, i| if (e.kind == .text) try z_texts.append(a, i);
    var r_used = try a.alloc(bool, ref_elems.len);
    var z_used = try a.alloc(bool, zig_elems.len);
    @memset(r_used, false);
    @memset(z_used, false);

    // Pass 1a: exact raw text, Pass 1b: exact digit-masked text
    for ([_]bool{ false, true }) |masked| {
        for (r_texts.items) |ri| {
            if (r_used[ri]) continue;
            const re = ref_elems[ri];
            const rk = if (masked) try maskDigits(a, re.text) else re.text;
            var best_zi: ?usize = null;
            var best_dist: f32 = 160.0;
            for (z_texts.items) |zi| {
                if (z_used[zi]) continue;
                const ze = zig_elems[zi];
                if (re.in_win != ze.in_win) continue;
                const zk = if (masked) try maskDigits(a, ze.text) else ze.text;
                if (!std.mem.eql(u8, rk, zk)) continue;
                const dist = std.math.hypot(re.lx - ze.lx, re.lbase - ze.lbase);
                if (dist < best_dist) {
                    best_dist = dist;
                    best_zi = zi;
                }
            }
            if (best_zi) |zi| {
                r_used[ri] = true;
                z_used[zi] = true;
                try compareTextPair(a, &findings, view, re, zig_elems[zi], text_bg, false);
            }
        }
    }
    // Pass 1c: near-position or edit-distance wording match
    for (r_texts.items) |ri| {
        if (r_used[ri]) continue;
        const re = ref_elems[ri];
        var best_zi: ?usize = null;
        var best_score: f32 = std.math.inf(f32);
        for (z_texts.items) |zi| {
            if (z_used[zi]) continue;
            const ze = zig_elems[zi];
            if (re.in_win != ze.in_win) continue;
            const dist = std.math.hypot(re.lx - ze.lx, re.lbase - ze.lbase);
            const ed = try editDistance(a, re.text, ze.text);
            const max_len: f32 = @floatFromInt(@max(@max(re.text.len, ze.text.len), 1));
            const ned = @as(f32, @floatFromInt(ed)) / max_len;
            if ((dist <= 28.0) or (dist <= 120.0 and ned <= 0.45)) {
                const score = dist + ned * 40.0;
                if (score < best_score) {
                    best_score = score;
                    best_zi = zi;
                }
            }
        }
        if (best_zi) |zi| {
            r_used[ri] = true;
            z_used[zi] = true;
            try compareTextPair(a, &findings, view, re, zig_elems[zi], text_bg, true);
        }
    }
    for (r_texts.items) |ri| if (!r_used[ri]) {
        const re = ref_elems[ri];
        try pushFinding(a, &findings, view, try elemLabel(a, re), "missing", re.text, "-", 50.0, re.rectScreen(), null);
    };
    for (z_texts.items) |zi| if (!z_used[zi]) {
        const ze = zig_elems[zi];
        try pushFinding(a, &findings, view, try elemLabel(a, ze), "extra", "-", ze.text, 50.0, null, ze.rectScreen());
    };

    // 2. Plates & Boxes
    for (ref_elems, 0..) |re, ri| {
        if (!re.isBoxLike()) continue;
        var best_zi: ?usize = null;
        var best_iou: f32 = 0;
        for (zig_elems, 0..) |ze, zi| {
            if (z_used[zi] or !ze.isBoxLike() or re.in_win != ze.in_win) continue;
            const ov = iou(re, ze);
            if (ov.ratio_min >= 0.5 and ov.score > best_iou) {
                best_iou = ov.score;
                best_zi = zi;
            }
        }
        if (best_zi) |zi| {
            r_used[ri] = true;
            z_used[zi] = true;
            const ze = zig_elems[zi];
            const label = try elemLabel(a, re);
            const rb = re.rectScreen();
            const zb = ze.rectScreen();
            const max_d = @max(@max(@abs(re.lx - ze.lx), @abs(re.ly - ze.ly)), @max(@abs(re.w - ze.w), @abs(re.h - ze.h)));
            if (max_d > 1.0) {
                try pushFinding(a, &findings, view, label, "rect", try fmtRect(a, re.lx, re.ly, re.w, re.h), try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), max_d, rb, zb);
            }
            if (re.fill != null and ze.fill != null) {
                const de = deltaE(re.fill.?, re.fill_a, ze.fill.?, ze.fill_a, 0x808080);
                if (de > 2.0) {
                    try pushFinding(a, &findings, view, label, "fill", try fmtHex(a, re.fill), try fmtHex(a, ze.fill), de, rb, zb);
                }
                if (@abs(re.fill_a - ze.fill_a) > 0.02) {
                    try pushFinding(a, &findings, view, label, "alpha", try std.fmt.allocPrint(a, "{d:.3}", .{re.fill_a}), try std.fmt.allocPrint(a, "{d:.3}", .{ze.fill_a}), @abs(re.fill_a - ze.fill_a) * 100.0, rb, zb);
                }
            }
            if (@abs(re.radius - ze.radius) > 0.5) {
                try pushFinding(a, &findings, view, label, "radius", try std.fmt.allocPrint(a, "{d:.1}", .{re.radius}), try std.fmt.allocPrint(a, "{d:.1}", .{ze.radius}), @abs(re.radius - ze.radius) * 5.0, rb, zb);
            }
            const rbw = visibleBorder(re);
            const zbw = visibleBorder(ze);
            if (@abs(rbw - zbw) > 0.5) {
                try pushFinding(a, &findings, view, label, "border_width", try std.fmt.allocPrint(a, "{d:.1}", .{rbw}), try std.fmt.allocPrint(a, "{d:.1}", .{zbw}), @abs(rbw - zbw) * 10.0, rb, zb);
            } else if (rbw > 0 and zbw > 0 and re.border_color != null and ze.border_color != null) {
                const bde = deltaE(re.border_color.?, re.border_a, ze.border_color.?, ze.border_a, 0x808080);
                if (bde > 2.0) {
                    try pushFinding(a, &findings, view, label, "border_color", try fmtHex(a, re.border_color), try fmtHex(a, ze.border_color), bde, rb, zb);
                }
            }
        } else {
            try pushFinding(a, &findings, view, try elemLabel(a, re), "missing", try fmtRect(a, re.lx, re.ly, re.w, re.h), "-", 25.0, re.rectScreen(), null);
        }
    }
    for (zig_elems, 0..) |ze, zi| {
        if (!z_used[zi] and ze.isBoxLike()) {
            try pushFinding(a, &findings, view, try elemLabel(a, ze), "extra", "-", try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), 25.0, null, ze.rectScreen());
        }
    }

    // 3. Buttons & Icons
    for (ref_elems, 0..) |re, ri| {
        if (re.kind != .button) continue;
        var best_zi: ?usize = null;
        var best_score: f32 = -1;
        for (zig_elems, 0..) |ze, zi| {
            if (z_used[zi] or ze.kind != .button or re.in_win != ze.in_win) continue;
            const ov = iou(re, ze);
            const cd = std.math.hypot(re.cx() - ze.cx(), re.cy() - ze.cy());
            if (ov.ratio_min >= 0.5 or (cd <= 20.0 and @abs(re.w - ze.w) <= 12.0 and @abs(re.h - ze.h) <= 12.0)) {
                const score = ov.score + 1.0 / (1.0 + cd);
                if (score > best_score) {
                    best_score = score;
                    best_zi = zi;
                }
            }
        }
        if (best_zi) |zi| {
            r_used[ri] = true;
            z_used[zi] = true;
            const ze = zig_elems[zi];
            const max_d = @max(@max(@abs(re.lx - ze.lx), @abs(re.ly - ze.ly)), @max(@abs(re.w - ze.w), @abs(re.h - ze.h)));
            if (max_d > 1.0) {
                try pushFinding(a, &findings, view, try elemLabel(a, re), "rect", try fmtRect(a, re.lx, re.ly, re.w, re.h), try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), max_d, re.rectScreen(), ze.rectScreen());
            }
        } else {
            try pushFinding(a, &findings, view, try elemLabel(a, re), "missing", try fmtRect(a, re.lx, re.ly, re.w, re.h), "-", 20.0, re.rectScreen(), null);
        }
    }
    for (zig_elems, 0..) |ze, zi| {
        if (!z_used[zi] and ze.kind == .button) {
            try pushFinding(a, &findings, view, try elemLabel(a, ze), "extra", "-", try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), 20.0, null, ze.rectScreen());
        }
    }

    for (ref_elems, 0..) |re, ri| {
        if (re.kind != .icon or re.texture.len == 0) continue;
        var best_zi: ?usize = null;
        var best_cd: f32 = 140.0;
        for (zig_elems, 0..) |ze, zi| {
            if (z_used[zi] or ze.kind != .icon or re.in_win != ze.in_win) continue;
            if (!std.mem.eql(u8, re.texture, ze.texture)) continue;
            const cd = std.math.hypot(re.cx() - ze.cx(), re.cy() - ze.cy());
            if (cd < best_cd) {
                best_cd = cd;
                best_zi = zi;
            }
        }
        if (best_zi) |zi| {
            r_used[ri] = true;
            z_used[zi] = true;
            const ze = zig_elems[zi];
            const max_d = @max(@max(@abs(re.lx - ze.lx), @abs(re.ly - ze.ly)), @max(@abs(re.w - ze.w), @abs(re.h - ze.h)));
            if (max_d > 1.0) {
                try pushFinding(a, &findings, view, try elemLabel(a, re), "rect", try fmtRect(a, re.lx, re.ly, re.w, re.h), try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), max_d, re.rectScreen(), ze.rectScreen());
            }
        }
    }
    for (ref_elems, 0..) |re, ri| {
        if (r_used[ri] or re.kind != .icon) continue;
        var best_zi: ?usize = null;
        var best_cd: f32 = 28.0;
        for (zig_elems, 0..) |ze, zi| {
            if (z_used[zi] or ze.kind != .icon or re.in_win != ze.in_win) continue;
            const cd = std.math.hypot(re.cx() - ze.cx(), re.cy() - ze.cy());
            if (cd < best_cd) {
                best_cd = cd;
                best_zi = zi;
            }
        }
        if (best_zi) |zi| {
            r_used[ri] = true;
            z_used[zi] = true;
            const ze = zig_elems[zi];
            const max_d = @max(@max(@abs(re.lx - ze.lx), @abs(re.ly - ze.ly)), @max(@abs(re.w - ze.w), @abs(re.h - ze.h)));
            if (max_d > 1.0) {
                try pushFinding(a, &findings, view, try elemLabel(a, re), "rect", try fmtRect(a, re.lx, re.ly, re.w, re.h), try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), max_d, re.rectScreen(), ze.rectScreen());
            }
        } else {
            try pushFinding(a, &findings, view, try elemLabel(a, re), "missing", try fmtRect(a, re.lx, re.ly, re.w, re.h), "-", 15.0, re.rectScreen(), null);
        }
    }
    for (zig_elems, 0..) |ze, zi| {
        if (!z_used[zi] and ze.kind == .icon) {
            try pushFinding(a, &findings, view, try elemLabel(a, ze), "extra", "-", try fmtRect(a, ze.lx, ze.ly, ze.w, ze.h), 15.0, null, ze.rectScreen());
        }
    }

    std.mem.sort(Finding, findings.items, {}, findingLess);
    try uniqueLabels(a, findings.items);
    return findings.toOwnedSlice(a);
}

fn compareTextPair(a: Allocator, out: *std.ArrayList(Finding), view: Text, re: Element, ze: Element, bg: u32, wording_diff: bool) !void {
    const label = try elemLabel(a, re);
    const rb = re.rectScreen();
    const zb = ze.rectScreen();
    if (wording_diff and !std.mem.eql(u8, re.text, ze.text)) {
        try pushFinding(a, out, view, label, "text", re.text, ze.text, 40.0, rb, zb);
    }
    const dx = @abs(re.lx - ze.lx);
    const db = @abs(re.lbase - ze.lbase);
    if (dx > 1.0 or db > 1.0) {
        try pushFinding(a, out, view, label, "pos", try std.fmt.allocPrint(a, "{d:.1},{d:.1}", .{ re.lx, re.lbase }), try std.fmt.allocPrint(a, "{d:.1},{d:.1}", .{ ze.lx, ze.lbase }), @max(dx, db), rb, zb);
    }
    if (@abs(re.em - ze.em) > 0.25) {
        try pushFinding(a, out, view, label, "em", try std.fmt.allocPrint(a, "{d:.2}", .{re.em}), try std.fmt.allocPrint(a, "{d:.2}", .{ze.em}), @abs(re.em - ze.em) * 6.0, rb, zb);
    }
    if (re.font.len > 0 and ze.font.len > 0 and !std.mem.eql(u8, re.font, ze.font)) {
        try pushFinding(a, out, view, label, "font", re.font, ze.font, 12.0, rb, zb);
    }
    if (re.color != null and ze.color != null) {
        const de = deltaE(re.color.?, re.alpha, ze.color.?, ze.alpha, bg);
        if (de > 2.0) {
            try pushFinding(a, out, view, label, "color", try fmtHex(a, re.color), try fmtHex(a, ze.color), de, rb, zb);
        }
    }
    if (@abs(re.alpha - ze.alpha) > 0.02) {
        try pushFinding(a, out, view, label, "alpha", try std.fmt.allocPrint(a, "{d:.3}", .{re.alpha}), try std.fmt.allocPrint(a, "{d:.3}", .{ze.alpha}), @abs(re.alpha - ze.alpha) * 100.0, rb, zb);
    }
}

pub const ApplyResult = struct {
    findings: []Finding,
    diff_count: usize,
    known_count: usize,
    accepted_count: usize,
    fixed_count: usize,
    stale_count: usize,
    unstable_count: usize,
};

fn keyOf(a: Allocator, view: Text, element: Text, field: Text) !Text {
    return std.fmt.allocPrint(a, "{s}\t{s}\t{s}", .{ view, element, field });
}

pub fn applyLists(
    a: Allocator,
    recorded_views: *const std.StringHashMap(void),
    raw_findings: []const Finding,
    known: []const ListEntry,
    accepted: []const ListEntry,
    unstable: []const ListEntry,
) !ApplyResult {
    var known_set = std.StringHashMap(void).init(a);
    var accepted_set = std.StringHashMap(void).init(a);
    var unstable_set = std.StringHashMap(void).init(a);
    var seen = std.StringHashMap(void).init(a);

    for (known) |e| try known_set.put(try keyOf(a, e.view, e.element, e.field), {});
    for (accepted) |e| try accepted_set.put(try keyOf(a, e.view, e.element, e.field), {});
    for (unstable) |e| try unstable_set.put(try keyOf(a, e.view, e.element, e.field), {});

    var out: std.ArrayList(Finding) = .empty;
    var res = ApplyResult{
        .findings = &.{},
        .diff_count = 0,
        .known_count = 0,
        .accepted_count = 0,
        .fixed_count = 0,
        .stale_count = 0,
        .unstable_count = 0,
    };

    for (raw_findings) |f0| {
        var f = f0;
        const k = try keyOf(a, f.view, f.element, f.field);
        try seen.put(k, {});
        if (unstable_set.contains(k)) {
            f.status = .unstable;
            res.unstable_count += 1;
        } else if (accepted_set.contains(k)) {
            f.status = .accepted;
            res.accepted_count += 1;
        } else if (known_set.contains(k)) {
            f.status = .known;
            res.known_count += 1;
        } else {
            f.status = .diff;
            res.diff_count += 1;
        }
        try out.append(a, f);
    }

    for (known) |e| {
        const k = try keyOf(a, e.view, e.element, e.field);
        if (!recorded_views.contains(e.view)) {
            res.stale_count += 1;
            try out.append(a, .{ .view = e.view, .element = e.element, .field = e.field, .ref_val = "-", .zig_val = "-", .status = .stale });
        } else if (!seen.contains(k)) {
            res.fixed_count += 1;
            try out.append(a, .{ .view = e.view, .element = e.element, .field = e.field, .ref_val = "-", .zig_val = "-", .status = .fixed });
        }
    }
    for (accepted) |e| {
        if (!recorded_views.contains(e.view)) {
            res.stale_count += 1;
            try out.append(a, .{ .view = e.view, .element = e.element, .field = e.field, .ref_val = "-", .zig_val = "-", .status = .stale });
        }
    }

    res.findings = try out.toOwnedSlice(a);
    return res;
}

pub fn writeReportJsonl(out: *std.Io.Writer, findings: []const Finding) !void {
    for (findings) |f| {
        try out.print("{{\"view\":\"{s}\",\"status\":\"{s}\",\"magnitude\":{d:.2},\"element\":", .{ f.view, @tagName(f.status), f.magnitude });
        try std.json.Stringify.encodeJsonString(f.element, .{}, out);
        try out.writeAll(",\"field\":");
        try std.json.Stringify.encodeJsonString(f.field, .{}, out);
        try out.writeAll(",\"ref\":");
        try std.json.Stringify.encodeJsonString(f.ref_val, .{}, out);
        try out.writeAll(",\"zig\":");
        try std.json.Stringify.encodeJsonString(f.zig_val, .{}, out);
        if (f.ref_box) |b| try out.print(",\"ref_box\":[{d:.1},{d:.1},{d:.1},{d:.1}]", .{ b[0], b[1], b[2], b[3] });
        if (f.zig_box) |b| try out.print(",\"zig_box\":[{d:.1},{d:.1},{d:.1},{d:.1}]", .{ b[0], b[1], b[2], b[3] });
        try out.writeAll("}\n");
    }
}

test "interface diff matcher merges runs, borders, checks deltaE and enforces lists" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    // 1. Text run merging & concentric border+fill merging
    const zig_raw = [_]Element{
        .{ .view = "window.staff", .kind = .plate, .x = 210, .y = 110, .w = 600, .h = 400, .fill = 0xf3e7cb, .fill_a = 0.92, .radius = 8 },
        .{ .view = "window.staff", .kind = .box, .x = 220, .y = 120, .w = 100, .h = 30, .fill = 0x1e4a48, .radius = 3 },
        .{ .view = "window.staff", .kind = .box, .x = 221, .y = 121, .w = 98, .h = 28, .fill = 0xf3e7cb, .radius = 2 },
        .{ .view = "window.staff", .kind = .text, .x = 230, .base = 140, .em = 15, .w = 34, .font = "SourceSans3-500", .color = 0x2b231d, .text = "Dave:" },
        .{ .view = "window.staff", .kind = .text, .x = 268, .base = 140, .em = 15, .w = 40, .font = "SourceSans3-500", .color = 0x2b231d, .text = "Hello" },
    };
    const norm = try normalizeZig(a, &zig_raw);
    try t.expectEqual(@as(usize, 3), norm.len);
    try t.expectEqual(@as(?u32, 0x1e4a48), norm[1].border_color);
    try t.expectEqual(@as(?u32, 0xf3e7cb), norm[1].fill);
    try t.expectEqualStrings("Dave: Hello", norm[2].text);

    // 2. Window-relative coordinates suppress child position noise when window shifts by +10,+10
    const ref_raw = [_]Element{
        .{ .view = "window.staff", .kind = .plate, .x = 200, .y = 100, .w = 600, .h = 400, .fill = 0xf3e7cb, .fill_a = 0.92, .radius = 8 },
        .{ .view = "window.staff", .kind = .box, .x = 210, .y = 110, .w = 100, .h = 30, .fill = 0xf3e7cb, .border_color = 0x1e4a48, .border_w = 1, .radius = 3 },
        .{ .view = "window.staff", .kind = .text, .x = 220, .base = 130, .em = 15, .w = 78, .font = "SourceSans3-500", .color = 0x2b231d, .text = "Dave: Hello" },
    };
    const found = try diffView(a, "window.staff", &ref_raw, &zig_raw);
    try t.expectEqual(@as(usize, 1), found.len);
    try t.expectEqualStrings("window", found[0].element);
    try t.expectEqualStrings("rect", found[0].field);

    // 3. CIELAB deltaE and list enforcement (DIFF, FIXED, STALE)
    try t.expect(deltaE(0x000000, 1.0, 0x000000, 1.0, 0xffffff) < 0.01);
    try t.expect(deltaE(0x000000, 1.0, 0xffffff, 1.0, 0xffffff) > 90.0);

    var views = std.StringHashMap(void).init(a);
    try views.put("window.staff", {});
    const known = [_]ListEntry{
        .{ .view = "window.staff", .element = "text:\"Gone\"", .field = "missing", .note = "fixed" },
        .{ .view = "window.old", .element = "window", .field = "rect", .note = "stale" },
    };
    const applied = try applyLists(a, &views, found, &known, &.{}, &.{});
    try t.expectEqual(@as(usize, 1), applied.diff_count);
    try t.expectEqual(@as(usize, 1), applied.fixed_count);
    try t.expectEqual(@as(usize, 1), applied.stale_count);

    // 4. Inside-window elements never match outside-window chrome even when local coordinates collide.
    const ref_cross = [_]Element{
        .{ .view = "menu.game", .kind = .plate, .x = 400, .y = 150, .w = 600, .h = 400, .fill = 0xf3e7cb, .fill_a = 0.92 },
        .{ .view = "menu.game", .kind = .text, .x = 430, .base = 180, .em = 20, .w = 90, .font = "Fraunces-Italic-600", .color = 0x1e4a48, .text = "Title" },
    };
    const zig_cross = [_]Element{
        .{ .view = "menu.game", .kind = .plate, .x = 400, .y = 150, .w = 600, .h = 400, .fill = 0xf3e7cb, .fill_a = 0.92 },
        .{ .view = "menu.game", .kind = .text, .x = 30, .base = 30, .em = 15, .w = 60, .font = "SourceSans3-500", .color = 0x1e4a48, .text = "Cloudy" },
    };
    const cross = try diffView(a, "menu.game", &ref_cross, &zig_cross);
    try t.expectEqual(@as(usize, 2), cross.len);
    try t.expectEqualStrings("extra", cross[0].field);
    try t.expectEqualStrings("missing", cross[1].field);
}
