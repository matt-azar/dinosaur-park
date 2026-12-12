class_name SurvivalHud
extends Control
## On foot in a nature reserve (Matt, 2026-12-11: "improve the mechanics of
## survival mode... the interface, key mappings, inventory"): the overlay a
## survival shooter would have, drawn in code over the view. A child of the
## Hud's root (so in its scaled units), above the scope.
##   bottom left    health, food, water and rest as bars, and how far off an
##                  animal would make him out (`Player.seen_from`)
##   bottom middle  the hotbar: 1 rifle (rounds), 2 axe, 3 building (what), and
##                  above it meat, canteen and wood with their keys
##   top middle     a compass strip with his huts, lookouts, fires and the
##                  pack he dropped when he died
##   middle         a hit marker (red for a kill), a red arc on the side a bite
##                  came from, and while sighting in the breath he can hold
## Costs nothing while hidden. Every figure it shows is read from the game.

const SLOT := Vector2(78, 54)
const GAP := 6.0
const BOTTOM := 12.0
const ROW := 21.0
const BAR := 130.0
const COMPASS_W := 420.0
const COMPASS_SPAN := deg_to_rad(120.0)   # what the strip shows, side to side
const HOTBAR_TOP := BOTTOM + 54.0 + 26.0  # the prompt sits above this

const INK := Color(0.96, 0.95, 0.9)
const DIM := Color(0.78, 0.8, 0.76, 0.85)
const GOLD := Color(0.98, 0.8, 0.35)
const BACK := Color(0.05, 0.07, 0.065, 0.62)
const VITALS := [
	["Health", Color(0.86, 0.26, 0.22)],
	["Food", Color(0.92, 0.62, 0.22)],
	["Water", Color(0.32, 0.62, 0.96)],
	["Rest", Color(0.66, 0.52, 0.92)],
]

var _font: Font
var _t := 0.0
var hud: Hud   # for the status bar's width, which the compass keeps clear of


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()
	visible = false


## Whether it shows: in a reserve, on foot (or asleep, or up his lookout).
static func shown() -> bool:
	var pl := Game.player
	return Game.reserve and pl != null and pl.rifle != null and pl.rig != null and pl.rig.walking() \
			and (pl.busy in ["", "camp"] or pl.on_lookout())


func _process(delta: float) -> void:
	var on := shown()
	if visible != on:
		visible = on
	if on:
		_t += delta
		queue_redraw()


func _draw() -> void:
	var pl := Game.player
	if pl == null:
		return
	_vitals(pl)
	_hotbar(pl)
	_compass(pl)
	_clock()
	_hurt_from(pl)
	_marker(pl)
	_breath(pl)


func _text(at: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string_outline(_font, at, s, align, width, size, 4, Color(0, 0, 0, 0.7))
	draw_string(_font, at, s, align, width, size, col)


# --- Bottom left: vitals ------------------------------------------------------

func _vitals(pl: Player) -> void:
	var vals := [pl.health, 1.0 - pl.hunger, 1.0 - pl.thirst, pl.energy]
	var h := ROW * 4.0 + 34.0
	var box := Rect2(Vector2(12, size.y - BOTTOM - h), Vector2(64 + BAR + 46, h))
	draw_rect(box, BACK)
	# What he is doing and how far off an animal would make him out.
	var stance := pl.stance_name()
	var seen := pl.seen_from()
	var line := stance if pl.busy == "camp" or pl.on_lookout() else "%s, visible from %s" % [stance, Units.dist(seen)]
	var warn := Color(0.55, 0.9, 0.5).lerp(Color(1.0, 0.5, 0.35), clampf((seen - 10.0) / 40.0, 0.0, 1.0))
	_text(box.position + Vector2(10, 20), line, 14, warn if pl.busy == "" else DIM)
	# What ails him, stacked above the box (Ailments).
	var ails := Ailments.status(pl)
	for i in ails.size():
		var row: Array = ails[ails.size() - 1 - i]
		var w := _font.get_string_size(String(row[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 20.0
		var r := Rect2(box.position.x, box.position.y - 26.0 * (i + 1), w, 22.0)
		draw_rect(r, BACK)
		_text(r.position + Vector2(10, 16), String(row[0]), 14, row[1])
	if pl.torch_on:
		_text(box.position + Vector2(box.size.x - 10, 20), "Torch", 13, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	for i in 4:
		var y := box.position.y + 32.0 + ROW * i
		var v: float = clampf(vals[i], 0.0, 1.0)
		var col: Color = VITALS[i][1]
		var low := v < 0.25
		if low:
			col = col.lerp(Color.WHITE, 0.35 * (0.5 + 0.5 * sin(_t * 7.0)))
		_text(Vector2(box.position.x + 10, y + 13), VITALS[i][0], 14, INK if not low else Color(1.0, 0.7, 0.6))
		var bar := Rect2(box.position.x + 64, y + 4, BAR, 10)
		draw_rect(bar, Color(0, 0, 0, 0.55))
		draw_rect(Rect2(bar.position, Vector2(BAR * v, bar.size.y)), col)
		draw_rect(Rect2(bar.position, Vector2(BAR * v, 3)), Color(1, 1, 1, 0.18))
		_text(Vector2(bar.end.x + 8, y + 13), "%d" % roundi(v * 100.0), 13, DIM)


# --- Bottom middle: hotbar ----------------------------------------------------

func _hotbar(pl: Player) -> void:
	var tools: Array = pl.hotbar()   # the number keys and the wheel
	var n := tools.size()
	var wide := SLOT.x * n + GAP * (n - 1)
	var x0 := (size.x - wide) * 0.5
	var y0 := size.y - BOTTOM - SLOT.y
	var darting := pl.held == "rifle" and pl.rifle.ammo == "dart"
	var in_hand := pl.hot()
	for i in n:
		var what: String = tools[i]
		var r := Rect2(Vector2(x0 + i * (SLOT.x + GAP), y0), SLOT)
		var on := what == in_hand
		draw_rect(r, Color(0.12, 0.14, 0.12, 0.85) if on else BACK)
		draw_rect(r, GOLD if on else Color(1, 1, 1, 0.18), false, 2.0 if on else 1.0)
		_text(r.position + Vector2(5, 14), Keys.short("slot_%d" % (i + 1)) if i < 4 else "", 12, GOLD if on else DIM)
		var title: String = Camp.SHORT[what] if Camp.SHORT.has(what) else Player.TOOL_NAMES[what]
		_text(Vector2(r.position.x, r.position.y + 25), title, 15, INK if on else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var sub := ""
		var sub_col := DIM
		match what:
			"dart":
				sub = "Loading" if darting and not pl.rifle.ready_to_fire() and pl.rifle.darts > 0 else "%d left" % pl.rifle.darts
				if pl.rifle.darts <= 1:
					sub_col = Color(1.0, 0.6, 0.45)
			"rifle" when darting:
				sub = "%d / %d" % [pl.rifle.rounds, Rifle.MAG]
			"rifle":
				sub = pl.rifle.status() if pl.rifle.status().length() < 9 else ("Reloading" if pl.rifle.status() == "Reloading" else "Bolt")
				if pl.rifle.rounds <= 1 and sub.contains("of"):
					sub_col = Color(1.0, 0.6, 0.45)
				sub = sub.replace(" of ", " / ")
			"axe":
				sub = "Chop"
			"spear":
				sub = "Thrust"
			"snare":
				sub = "%dw %df" % [Camp.COST[what], Camp.FIBER[what]]
				if int(pl.pack["wood"]) < int(Camp.COST[what]) or int(pl.pack.get("fiber", 0)) < int(Camp.FIBER[what]):
					sub_col = Color(1.0, 0.6, 0.45)
			_:
				sub = "%d wood" % Camp.COST[what]
				if int(pl.pack["wood"]) < int(Camp.COST[what]):
					sub_col = Color(1.0, 0.6, 0.45)
		_text(Vector2(r.position.x, r.position.y + 45), sub, 13, sub_col, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	# Above the slots: what he can eat and drink, and his wood, with their keys.
	var p := pl.pack
	var parts := PackedStringArray(["%s eat: %d cooked, %d raw" % [Keys.short("eat"), int(p["cooked"]), int(p["raw"])],
		"%s drink: %d / %d" % [Keys.short("sip"), int(p.get("water", 0)), Survival.CANTEEN],
		"Wood %d / %d" % [int(p["wood"]), Camp.WOOD_MOST], "%s bandage: %d" % [Keys.short("bandage"), int(p.get("bandage", 0))],
		"%s inventory" % Keys.short("inventory"), "%s use" % Keys.short("use")])
	# Centered, but clear of the vitals box and the minimap in a narrow window
	# (the desktop tiling the game beside another, 2026-12-12): closer spacing
	# first, then as far right of the vitals as it fits.
	var left := 12.0 + 64.0 + BAR + 46.0 + 16.0
	var right := size.x - 250.0
	var row := ""
	var tw := 0.0
	var rx := 0.0
	for gap: String in ["      ", "   "]:
		row = gap.join(parts)
		tw = _font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		rx = (size.x - tw) * 0.5
		if rx >= left and rx + tw <= right:
			break
		if tw <= right - left:
			rx = clampf(rx, left, right - tw)
			break
	draw_rect(Rect2(rx - 8, y0 - 24, tw + 16, 20), BACK)
	_text(Vector2(rx, y0 - 9), row, 13, DIM)


# --- Top middle: compass ------------------------------------------------------

## Clockwise from north (+Z), as `BuildTool.bearing`.
static func _bearing(dx: float, dz: float) -> float:
	return fposmod(atan2(-dx, dz), TAU)


func _compass(pl: Player) -> void:
	var cam := pl.rig.camera
	if cam == null:
		return
	var fwd := -cam.global_basis.z
	var head := _bearing(fwd.x, fwd.z)
	# In a narrow window (the desktop tiling it beside another, 2026-12-12) the
	# strip lay over the status bar's dinosaur count: it narrows to stay clear.
	var wide := COMPASS_W
	if hud != null and hud.status_box != null:
		var clear := hud.status_box.get_rect().end.x + 12.0
		wide = clampf(size.x - 2.0 * clear - 2.0 * 48.0, 160.0, COMPASS_W)
	var box := Rect2((size.x - wide) * 0.5, 10, wide, 26)
	draw_rect(box, BACK)
	var mid := box.position.x + wide * 0.5
	var per := wide / COMPASS_SPAN
	var names := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	for k in 24:
		var b := k * TAU / 24.0
		var off := wrapf(b - head, -PI, PI)
		if absf(off) > COMPASS_SPAN * 0.5:
			continue
		var x := mid + off * per
		if k % 3 == 0:
			var nm: String = names[k / 3]
			_text(Vector2(x - 20, box.position.y + 18), nm, 15 if nm.length() == 1 else 12, GOLD if nm == "N" else INK, HORIZONTAL_ALIGNMENT_CENTER, 40)
		else:
			draw_line(Vector2(x, box.end.y - 7), Vector2(x, box.end.y - 2), DIM, 1.0)
	draw_line(Vector2(mid, box.position.y - 2), Vector2(mid, box.position.y + 4), GOLD, 2.0)
	draw_rect(Rect2(box.end.x + 4, box.position.y, 40, box.size.y), BACK)
	_text(Vector2(box.end.x + 4, box.position.y + 18), "%03d" % (roundi(rad_to_deg(head)) % 360), 13, INK, HORIZONTAL_ALIGNMENT_CENTER, 40)
	# His camp, and the pack where he fell.
	for m: Array in _marks():
		var p: Vector3 = m[0]
		var dx := p.x - pl.position.x
		var dz := p.z - pl.position.z
		var dist := Vector2(dx, dz).length()
		if dist < 3.0:
			continue
		var off := wrapf(_bearing(dx, dz) - head, -PI, PI)
		var edge := absf(off) > COMPASS_SPAN * 0.5
		off = clampf(off, -COMPASS_SPAN * 0.5, COMPASS_SPAN * 0.5)
		var x := mid + off * per
		var col: Color = m[2]
		if edge:
			col.a = 0.5
		var y := box.end.y + 4.0
		draw_colored_polygon(PackedVector2Array([Vector2(x, y), Vector2(x - 5, y + 8), Vector2(x + 5, y + 8)]), col)
		if not edge:
			var far: String = m[3] if m.size() > 3 else Units.dist(dist)
			_text(Vector2(x - 60, y + 22), "%s %s" % [m[1], far], 11, col, HORIZONTAL_ALIGNMENT_CENTER, 120)


## [position, name, color] of what the compass marks.
func _marks() -> Array:
	var out: Array = []
	for b in Game.buildings:
		if not is_instance_valid(b):
			continue
		if b.type == Camp.HUT:
			out.append([b.global_position, "Cabin", Color(0.95, 0.85, 0.55)])
		elif b.type == Camp.TOWER:
			out.append([b.global_position, "Lookout", Color(0.8, 0.9, 0.7)])
	for f in Campfire.all:
		if is_instance_valid(f) and f.fuel > 0.0:
			out.append([f.global_position, "Fire", Color(1.0, 0.6, 0.3)])
	if not Camp.dropped.is_empty():
		out.append([Camp.dropped["p"], "Your pack", Color(0.6, 0.95, 1.0)])
	# Where the wind carries his scent: animals that way smell him (Wind).
	if Game.reserve and Game.player != null:
		var w := Wind.toward()
		out.append([Game.player.position + Vector3(w.x, 0, w.y) * 1000.0, "Scent", Color(0.75, 0.88, 1.0, 0.55 + 0.45 * Wind.strength()), "drifts"])
	if Game.mission != null and is_instance_valid(Game.mission):
		out.append_array(Game.mission.marks())
	out.append_array(Outpost.marks())
	return out


# --- Top: a mission's clock ----------------------------------------------------

## The time so far, the distance left and the best, under the compass and its
## marks (left of the compass it lay over the status bar's dinosaur count).
func _clock() -> void:
	var ms := Game.mission
	if ms == null or not is_instance_valid(ms) or ms.status == "editing":
		return
	# Top left, under the status bar with the menu button (Matt, 2026-12-12).
	var box := Rect2(10, 60, 180, 42)
	draw_rect(box, BACK)
	var col := INK
	if ms.status == "won":
		col = GOLD
	elif ms.status == "failed":
		col = Color(1.0, 0.4, 0.35)
	_text(Vector2(box.position.x, box.position.y + 24), Missions.time_text(ms.elapsed), 24, col, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	var best := ms.best_time
	var sub := ms.clock_line()
	if best > 0.0:
		sub += "   Best %s" % Missions.time_text(best)
	_text(Vector2(box.position.x, box.end.y - 5), sub, 12, DIM, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)


# --- Middle: hit marker, where a bite came from, breath -----------------------

func _marker(pl: Player) -> void:
	# Matt, 2026-12-12: "show a hitmarker ... Make it satisfying": four slanted
	# ticks round the middle that punch out big and snap in, white for a hit,
	# red and larger for a kill (a head shot kill a little larger still), then fade.
	var r := pl.rifle
	if r.mark_t <= 0.0:
		return
	var life := Rifle.MARK_KILL_TIME if r.mark_kill else Rifle.MARK_TIME
	var age := life - r.mark_t
	var pop := 1.0 + 0.55 * (1.0 - smoothstep(0.0, 0.07, age))
	var a := minf(1.0, r.mark_t / 0.15)
	var col := Color(1.0, 0.22, 0.16, a) if r.mark_kill else Color(1, 1, 1, a)
	var inner := (8.0 if r.mark_kill else 6.0) * pop
	var outer := (22.0 if r.mark_kill else 15.0) * pop * (1.12 if r.mark_head and r.mark_kill else 1.0)
	var width := 3.0 if r.mark_kill else 2.2
	var c := size * 0.5
	for k in 4:
		var d := Vector2(1, 1).rotated(k * PI * 0.5).normalized()
		draw_line(c + d * inner, c + d * outer, Color(0, 0, 0, a * 0.55), width + 2.5, true)
	for k in 4:
		var d := Vector2(1, 1).rotated(k * PI * 0.5).normalized()
		draw_line(c + d * inner, c + d * outer, col, width, true)


func _hurt_from(pl: Player) -> void:
	if pl.hurt_dir_t <= 0.0 or pl.hurt_from == Vector3.INF:
		return
	var cam := pl.rig.camera
	var to := pl.hurt_from - pl.position
	var right := cam.global_basis.x
	var fwd := -cam.global_basis.z
	right.y = 0.0
	fwd.y = 0.0
	var a := atan2(to.dot(right.normalized()), to.dot(fwd.normalized()))
	var theta := a - PI * 0.5
	var alpha := minf(1.0, pl.hurt_dir_t)
	draw_arc(size * 0.5, 130.0, theta - 0.4, theta + 0.4, 20, Color(0.9, 0.08, 0.05, 0.75 * alpha), 10.0, true)


func _breath(pl: Player) -> void:
	var r := pl.rifle
	if not r.sighting or r.aim_k < 0.85:
		return
	var w := 120.0
	var at := Vector2((size.x - w) * 0.5, size.y * 0.5 + minf(size.x, size.y) * 0.27)
	draw_rect(Rect2(at, Vector2(w, 5)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(at, Vector2(w * r.lungs, 5)), Color(0.85, 0.9, 0.95, 0.85))
	_text(Vector2(at.x - 40, at.y + 20), "Holding your breath" if r.holding else "Hold %s: steady" % Keys.short("breath"), 13, INK, HORIZONTAL_ALIGNMENT_CENTER, w + 80)
