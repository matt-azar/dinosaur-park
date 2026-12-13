class_name Tracks
extends Node3D
## Footprints and blood trails in a nature reserve, and footprints in a park
## too (Matt, 2026-12-12: "incorporate them wherever practical"; a park has no
## blood, since nothing there is wounded by his rifle or spear) (Matt, 2026-12-12, from the
## survival list he approved: "Footprints and blood trails let you follow
## wounded prey or tell when a predator is near."). Dinosaurs that walk within
## NEAR meters of the owner on foot leave a print each stride, and one his
## rifle or spear has wounded leaves blood every BLOOD_STEP meters while it
## bleeds (`wound`): it goes on losing BLEED_SHARE of what the hit took over
## BLEED_TIME, so a hit animal that gets away may still fall, and the trail
## leads to it. Marks last LAST game-seconds and fade. Standing at one he
## reads it (`read`: whose, how fresh, which way). Three MultiMeshes of
## ground quads (three-toed, round, blood), only the marks within SHOWN meters.
## Not saved. The figures are ours.

const NEAR := 75.0
const SHOWN := 60.0
const LAST := 360.0            # game-seconds a print or a drop of blood shows (three quarters of a day)
const MOST := 900
const BLOOD_STEP := 1.6
const BLEED_SHARE := 0.35      # of a hit's damage, lost again while it bleeds
const BLEED_TIME := 90.0
const READ := 1.8              # meters from a mark at which he reads it
const FRESH := 45.0
const RECENT := 180.0
const HEAVY_KG := 3000.0       # herbivores above this leave round prints

static var it: Tracks

var marks: Array[Dictionary] = []   # {"p", "yaw", "size", "kind" 0 toed 1 round 2 blood, "t" clock when made, "who" name}
var clock := 0.0
var _last := {}                # dinosaur id -> [where it last left a print, which foot]
var _bleed := {}               # dinosaur id -> [health still to lose, seconds left, where it last bled]
var _poll := 0.0               # game-seconds to the next look for new prints
var _draw_t := 0.0             # real seconds to the next redraw
var _rng := RandomNumberGenerator.new()   # where blood falls: the simulation's own draws, seeded from the run
var _mm: Array[MultiMesh] = []


func _ready() -> void:
	it = self
	_rng.seed = hash("tracks %d" % int(Sim.core.call("seed")))
	Sim.register("wildlife", self)   # after the animals have moved
	for k in 3:
		var mi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var quad := PlaneMesh.new()
		quad.size = Vector2(1, 1)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = _picture(k)
		mat.render_priority = 1
		quad.material = mat
		mm.mesh = quad
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-4000, -100, -4000), Vector3(8000, 400, 8000))
		add_child(mi)
		_mm.append(mm)


func _exit_tree() -> void:
	if it == self:
		it = null


## A hit of the owner's on `d` that took `share` of its health: it bleeds.
static func wound(d: Dinosaur, share: float) -> void:
	if it == null or d == null or d.dead or not Game.reserve:
		return
	var e: Array = it._bleed.get(d.get_instance_id(), [0.0, 0.0, d.position])
	e[0] = float(e[0]) + share * BLEED_SHARE
	e[1] = BLEED_TIME
	it._bleed[d.get_instance_id()] = e
	it._add(d.position, 0.0, 0.5, 2, d.display_name)


func bleeding(d: Dinosaur) -> bool:
	return _bleed.has(d.get_instance_id())


func _add(p: Vector3, yaw: float, size: float, kind: int, who: String) -> void:
	var y := Game.map.ground_y(p.x, p.z)
	if y <= Game.WATER_LEVEL + 0.02:
		return   # nothing shows in water
	marks.append({"p": Vector3(p.x, y, p.z), "yaw": yaw, "size": size, "kind": kind, "t": clock, "who": who})
	if marks.size() > MOST:
		marks = marks.slice(marks.size() - MOST)
	_draw_t = 0.0


## The simulation's tick (2026-12-13, it was every frame): the clock the marks
## are dated by, wounds bleeding, and new prints of the animals near him. The
## look for prints was every 0.3 s of real time, so at speed 4 the animals
## left a quarter of the prints. It is game time now.
func sim_tick(sdt: float) -> void:
	var pl: Player = Game.player
	if pl == null or pl.rig == null:
		return
	clock += sdt
	_bleeding(sdt, pl)
	_poll -= sdt
	if _poll <= 0.0:
		_poll = 0.3
		if pl.rig.walking():
			_prints(pl)
		while not marks.is_empty() and clock - float(marks[0]["t"]) > LAST:
			marks.pop_front()


## Drawing: the marks near him, once a second of real time.
func draw_frame(delta: float, _alpha: float) -> void:
	var pl: Player = Game.player
	var on := pl != null and pl.rig != null
	visible = on
	if not on:
		return
	_draw_t -= delta
	if _draw_t <= 0.0:
		_draw_t = 1.0
		_show(pl)


func _bleeding(sdt: float, pl: Player) -> void:
	if sdt <= 0.0 or _bleed.is_empty():
		return
	for id: int in _bleed.keys():
		var d := instance_from_id(id) as Dinosaur
		var e: Array = _bleed[id]
		if d == null or not is_instance_valid(d) or d.dead or float(e[1]) <= 0.0 or float(e[0]) <= 0.0:
			_bleed.erase(id)
			continue
		var lose := minf(float(e[0]), float(e[0]) * sdt / maxf(float(e[1]), sdt))
		e[0] = float(e[0]) - lose
		e[1] = float(e[1]) - sdt
		d.health -= lose
		var last: Vector3 = e[2]
		if Vector2(d.position.x - last.x, d.position.z - last.z).length() >= BLOOD_STEP:
			e[2] = d.position
			_add(d.position + Vector3(_rng.randf_range(-0.3, 0.3), 0, _rng.randf_range(-0.3, 0.3)), d._heading, _rng.randf_range(0.22, 0.5), 2, d.display_name)
		if d.health <= 0.0:
			_bleed.erase(id)
			d.die("bled out after you shot it")
			if d.dead:
				Survival.note_kill(pl, d.species, 0.0)
				pl.say("You", "%s bled out." % d.display_name)


func _prints(pl: Player) -> void:
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.visible:
			continue
		var dx := d.position.x - pl.position.x
		var dz := d.position.z - pl.position.z
		var id := d.get_instance_id()
		if dx * dx + dz * dz > NEAR * NEAR or (d.flight != null and d.flight.active):
			_last.erase(id)
			continue
		var e: Array = _last.get(id, [])
		if e.is_empty():
			_last[id] = [d.position, 0]
			continue
		var from: Vector3 = e[0]
		var girth := d.girth()
		if Vector2(d.position.x - from.x, d.position.z - from.z).length() < maxf(0.9, girth * 1.3):
			continue
		var side := 1.0 if int(e[1]) == 0 else -1.0
		_last[id] = [d.position, 1 - int(e[1])]
		var size := clampf(girth * 0.4, 0.22, 1.5)
		var right := Vector3(cos(d._heading), 0, -sin(d._heading))
		var kind := 1 if not d.is_carnivore() and d.weight_kg() > HEAVY_KG else 0
		_add(d.position + right * side * size * 0.7, d._heading, size, kind, String(Game.SPECIES[d.species]["name"]))
	if _last.size() > 400:
		_last.clear()


func _show(pl: Player) -> void:
	var rows: Array = [[], [], []]
	for m in marks:
		var p: Vector3 = m["p"]
		if Vector2(p.x - pl.position.x, p.z - pl.position.z).length_squared() < SHOWN * SHOWN:
			(rows[int(m["kind"])] as Array).append(m)
	for k in 3:
		var list: Array = rows[k]
		_mm[k].instance_count = list.size()
		for i in list.size():
			var m: Dictionary = list[i]
			var p: Vector3 = m["p"]
			var n := _normal(p)
			var fwd := Vector3(sin(float(m["yaw"])), 0, cos(float(m["yaw"])))
			var x := n.cross(fwd).normalized()
			if x.length_squared() < 0.5:
				x = Vector3.RIGHT
			var z := x.cross(n).normalized()
			var s := float(m["size"])
			_mm[k].set_instance_transform(i, Transform3D(Basis(x * s, n, z * s), p + n * 0.07))
			var a := clampf(1.0 - (clock - float(m["t"])) / LAST, 0.0, 1.0)
			_mm[k].set_instance_color(i, Color(0.42, 0.02, 0.02, 0.35 + 0.55 * a) if k == 2 else Color(0.08, 0.06, 0.04, 0.3 + 0.5 * a))


static func _normal(p: Vector3) -> Vector3:
	var t := Game.terrain
	var e := 0.6
	return Vector3(t.height_at(p.x - e, p.z) - t.height_at(p.x + e, p.z), 2.0 * e, t.height_at(p.x, p.z - e) - t.height_at(p.x, p.z + e)).normalized()


## What he makes of the nearest mark within READ of `at`: "" if none.
func read(at: Vector3) -> String:
	var best := {}
	var best_d := READ * READ
	for m in marks:
		var p: Vector3 = m["p"]
		var d := Vector2(p.x - at.x, p.z - at.z).length_squared()
		# Blood matters more than a print beside it.
		if int(m["kind"]) == 2:
			d *= 0.4
		if d < best_d:
			best_d = d
			best = m
	if best.is_empty():
		return ""
	var age := clock - float(best["t"])
	var how := "fresh" if age < FRESH else ("recent" if age < RECENT else "old")
	if int(best["kind"]) == 2:
		var to := _trail(best)
		return "Blood, %s.%s" % [how, (" The trail leads %s." % to) if to != "" else ""]
	return "%s tracks, %s, heading %s" % [best["who"], how, _compass(float(best["yaw"]))]


## Which way the blood trail runs on from `m`: toward the next newer drop.
func _trail(m: Dictionary) -> String:
	var p: Vector3 = m["p"]
	var next := {}
	var i := marks.find(m)
	for k in range(i + 1, marks.size()):
		var o := marks[k]
		if int(o["kind"]) == 2 and o["who"] == m["who"]:
			next = o
			break
	if next.is_empty():
		return ""
	var q: Vector3 = next["p"]
	return _compass(atan2(q.x - p.x, q.z - p.z))


## A heading (atan2(x, z)) as "northeast": north is +Z, east is -X (`SurvivalHud._bearing`).
static func _compass(yaw: float) -> String:
	var names := ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
	return names[int(round(fposmod(atan2(-sin(yaw), cos(yaw)), TAU) / (TAU / 8.0))) % 8]


## The pictures: a three-toed print, a round one, a splash of blood. White on
## clear, toes toward +Z (the top of the picture is -Z in a PlaneMesh's UV, so
## they are drawn toward the bottom).
static func _picture(kind: int) -> ImageTexture:
	var n := 48
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var blobs: Array = []   # [center, radius x, radius y]
	match kind:
		0:
			blobs = [[Vector2(0.5, 0.36), 0.17, 0.2]]
			for k in 3:
				var a := (k - 1) * 0.5
				for s in 6:
					var f := 0.16 + s * 0.07
					blobs.append([Vector2(0.5 + sin(a) * f, 0.4 + cos(a) * f), 0.075 - s * 0.007, 0.075 - s * 0.007])
		1:
			blobs = [[Vector2(0.5, 0.48), 0.33, 0.36]]
			for k in 4:
				blobs.append([Vector2(0.26 + k * 0.16, 0.86 - absf(k - 1.5) * 0.05), 0.07, 0.07])
		_:
			blobs = [[Vector2(0.5, 0.5), 0.2, 0.17], [Vector2(0.3, 0.38), 0.09, 0.08], [Vector2(0.7, 0.62), 0.1, 0.08], [Vector2(0.62, 0.28), 0.06, 0.06], [Vector2(0.34, 0.72), 0.07, 0.06], [Vector2(0.8, 0.4), 0.04, 0.04], [Vector2(0.2, 0.58), 0.04, 0.04]]
	for y in n:
		for x in n:
			var p := Vector2((x + 0.5) / n, (y + 0.5) / n)
			var v := 0.0
			for b: Array in blobs:
				var q: Vector2 = (p - (b[0] as Vector2)) / Vector2(float(b[1]), float(b[2]))
				v = maxf(v, clampf((1.0 - q.length()) * 4.0, 0.0, 1.0))
			if v > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, v))
	return ImageTexture.create_from_image(img)
