class_name Gates
extends Node3D
## Fence gates that open and close (Matt, 2026-12-13: "Add fence gates
## (generate in fal) and require rangers to enter/exit through them. No
## vehicles driving through fences anymore. Safari track gates should use the
## same gate model. Make them actually open and close (slide style rather than
## swing)").
##
## Which edges are gates is the map's (`ParkMap.is_gate`, `hand_gates`,
## `gate_edges`): a section built with the Gate tool, or one where road or
## tour track runs through a fence. Routes and zones are the library's. This
## is how they open: a vehicle whose route crosses one calls it ahead
## (`Drive`, `CALL_AHEAD`), waits short of it until it is open, and keeps
## calling while its body is in the way; the owner on foot opens one within
## `OPEN_FOOT`. With nobody calling for `HOLD` game-seconds it closes. Each
## leaf slides along the fence line behind the sections beside it, the leaves
## of a run of gates parting from the middle (stacked where more go one way).
## In a reserve the owner's own timber gate (`Camp`) swings instead, the same
## mechanism with its own model.
##
## The opening is simulated (on the tick, slot "world"), because vehicles
## wait on it; the leaves are drawn from it, two or three MultiMeshes for the
## whole map. Nothing is saved: a gate is closed when a park is loaded, and
## opens again for whoever calls it.

## Sections a gate built in a park spans: a jeep is 2.1 m wide, a section 2 m.
const WIDE := 2
## What a gate costs, in an ordinary fence and in a high-security one (ours).
const COST := 400
const COST_HIGH := 1200
## How near the end of a wide run of gates (a road's) a vehicle may pass, m.
const CLEAR := 1.6
## How far ahead along its route a vehicle calls a gate, m.
const CALL_AHEAD := 18.0
## How far a gate's leaves slide open in a game-second (1 = fully open).
const SPEED := 0.6
## Game-seconds a gate stays open after its last call.
const HOLD := 1.5
## A gate this open lets a vehicle through.
const OPEN_ENOUGH := 0.92
## The owner on foot opens a gate within this many meters.
const OPEN_FOOT := 2.3

## Based on the fal leaves (tools/environment/office_props.py): a steel one for an
## ordinary fence and a heavy barred one for a high-security fence. Height
## each is drawn at, and how far in front of the fence line it runs.
const LEAF := {
	"basic": {"model": "gate_slide", "height": 2.6, "out": 0.3},
	"high": {"model": "gate_slide_high", "height": 4.7, "out": 0.4},
}
## A leaf this much narrower than its section, m; and between stacked leaves.
const LEAF_GAP := 0.04
const LAYER := 0.17
## The owner's timber gate in a reserve swings (Camp).
const CAMP_MODEL := "camp_gate"
const CAMP_WIDE := 1.7
const CAMP_SWING := 1.45

static var current: Gates = null

## edge -> how far open, 0 to 1 (only gates that are open or opening).
var _open := {}
## edge -> game-seconds it stays called.
var _hold := {}

## What is drawn: one entry a standing gate.
var _leaves: Array[Dictionary] = []
var _leaf_of := {}   # edge -> index in _leaves
var _run_of := {}    # edge -> Array[Vector3i], the run it opens with
var _mm := {}        # kind -> MultiMesh
var _drawn_rev := -1
var _redraw_in := 0.0
var _heights_moved := false


func _ready() -> void:
	current = self
	Sim.register("world", self)


func _exit_tree() -> void:
	if current == self:
		current = null


# --- The mechanism (simulated) -----------------------------------------------------

## Asks the gate on edge `e` to open (or stay open), and the gates in its run
## with it. A vehicle calls it a few times a second while it needs it.
func ask_open(e: Vector3i) -> void:
	_runs_fresh()
	for g: Vector3i in _run_of.get(e, [e]):
		_hold[g] = HOLD
		if not _open.has(g):
			_open[g] = 0.0


## How far open the gate on edge `e` is, 0 to 1.
func openness(e: Vector3i) -> float:
	return float(_open.get(e, 0.0))


## Open enough for a vehicle to pass.
func is_open(e: Vector3i) -> bool:
	return openness(e) >= OPEN_ENOUGH


## The owner on foot at `p` (world): gates within OPEN_FOOT open for him.
func near_owner(p: Vector3) -> void:
	_runs_fresh()
	for leaf in _leaves:
		var mid: Vector3 = leaf["mid"]
		if Vector2(mid.x - p.x, mid.z - p.z).length() < OPEN_FOOT and absf(mid.y - p.y) < 3.0:
			ask_open(leaf["edge"])


func sim_tick(dt: float) -> void:
	if _open.is_empty():
		return
	var map := Game.map
	for e: Vector3i in _open.keys():
		var hold := float(_hold.get(e, 0.0)) - dt
		var gone := map == null or not map.is_standing_gate(e)
		var was := float(_open[e])
		var open := move_toward(was, 1.0 if hold > 0.0 and not gone else 0.0, SPEED * dt)
		if map != null and (was >= OPEN_ENOUGH) != (open >= OPEN_ENOUGH):
			map.set_gate_open(e, open >= OPEN_ENOUGH)   # what the owner at the wheel may pass (ParkMap.BODY_OPEN)
		if open <= 0.0 and hold <= 0.0:
			_open.erase(e)
			_hold.erase(e)
		else:
			_open[e] = open
			_hold[e] = maxf(hold, 0.0)


## The runs of gates as they stand now (each gate's run: the leaves that open
## together), worked out again when the map's gates have changed.
func _runs_fresh() -> void:
	var map := Game.map
	if map == null or map.gates_rev == _drawn_rev:
		return
	_build(map)


# --- Drawing ------------------------------------------------------------------------

func draw_frame(_delta: float, _alpha: float) -> void:
	var map := Game.map
	if map == null:
		return
	if not Game.terrain.heights_changed.is_connected(_on_heights):
		Game.terrain.heights_changed.connect(_on_heights)
	_redraw_in -= _delta
	if (map.gates_rev != _drawn_rev or _heights_moved) and _redraw_in <= 0.0:
		_redraw_in = 0.25
		_heights_moved = false
		_build(map)
	for leaf in _leaves:
		var t := float(_open.get(leaf["edge"], 0.0))
		if t != float(leaf["shown"]):
			leaf["shown"] = t
			(_mm[leaf["kind"]] as MultiMesh).set_instance_transform(int(leaf["at"]), _leaf_xf(leaf, t))


func _on_heights(_rect: Rect2i) -> void:
	_heights_moved = true


## Every standing gate's leaf: where it stands closed, which way and how far it
## slides (or where its hinge is), and the MultiMesh it is drawn in.
func _build(map: ParkMap) -> void:
	_drawn_rev = map.gates_rev
	_leaves.clear()
	_leaf_of.clear()
	_run_of.clear()
	var counts := {}
	var camp := Game.reserve
	for e in map.gate_edges():
		if _run_of.has(e):
			continue
		var run := map.gate_run(e)
		if run.is_empty():
			continue
		for k in run.size():
			_run_of[run[k]] = run
			var leaf := _leaf(map, run, k, camp)
			leaf["at"] = int(counts.get(leaf["kind"], 0))
			counts[leaf["kind"]] = int(leaf["at"]) + 1
			_leaf_of[run[k]] = _leaves.size()
			_leaves.append(leaf)
	for kind in _mm:
		if not counts.has(kind):
			(_mm[kind] as MultiMesh).instance_count = 0
	for kind in counts:
		var mm := _multimesh(kind)
		mm.instance_count = int(counts[kind])
	for leaf in _leaves:
		leaf["shown"] = float(_open.get(leaf["edge"], 0.0))
		(_mm[leaf["kind"]] as MultiMesh).set_instance_transform(int(leaf["at"]), _leaf_xf(leaf, float(leaf["shown"])))


func _leaf(map: ParkMap, run: Array[Vector3i], k: int, camp: bool) -> Dictionary:
	var e := run[k]
	var v := map.edge_vertices(e)
	var a := _corner(map, v[0])
	var b := _corner(map, v[1])
	var dir := Vector3(1, 0, 0) if e.z == 0 else Vector3(0, 0, 1)
	var normal := dir.cross(Vector3.UP).normalized()
	var mid := (a + b) * 0.5
	if camp and map.hand_gates.has(e):
		return {"edge": e, "kind": "camp", "a": a, "b": b, "mid": mid, "dir": dir}
	var kind := "high" if map.edge_kind(e) == ParkMap.FENCE_HIGH else "basic"
	var spec: Dictionary = LEAF[kind]
	# The leaves part from the middle of the run: the first half slide back,
	# each one section further than the one before it and a layer further out,
	# so they end stacked behind the fence beside the gate; the rest forward.
	var n := run.size()
	var back := (n + 1) / 2
	var cells := -(k + 1) if k < back else n - k
	var layer := k if k < back else n - 1 - k
	var fa := _ground(map, a + dir * cells * Game.CELL)
	var fb := _ground(map, b + dir * cells * Game.CELL)
	var out := normal * (float(spec["out"]) + layer * LAYER)
	return {"edge": e, "kind": kind, "a": a, "b": b, "fa": fa, "fb": fb, "out": out, "mid": mid,
		"height": float(spec["height"]), "model": spec["model"], "dir": dir}


func _corner(map: ParkMap, v: Vector2i) -> Vector3:
	return _ground(map, Vector3(v.x * Game.CELL, 0.0, v.y * Game.CELL))


func _ground(map: ParkMap, p: Vector3) -> Vector3:
	return Vector3(p.x, maxf(map.ground_y(p.x, p.z), Game.WATER_LEVEL), p.z)


## A leaf `t` of the way open.
func _leaf_xf(leaf: Dictionary, t: float) -> Transform3D:
	var s := smoothstep(0.0, 1.0, t)
	if leaf["kind"] == "camp":
		# Hinged at its first post, swinging away from the fence line.
		var a: Vector3 = leaf["a"]
		var b: Vector3 = leaf["b"]
		var dir: Vector3 = leaf["dir"]
		var mid := (a + b) * 0.5
		var hinge := mid - dir * (CAMP_WIDE * 0.5)
		hinge.y = Game.terrain.height_at(hinge.x, hinge.z)
		var yaw := atan2(-dir.z, dir.x) + s * CAMP_SWING
		var lean := atan2(b.y - a.y, Game.CELL)
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, lean)
		return Transform3D(basis, hinge + Vector3(0, 0.1, 0)) * Transform3D(Basis(), Vector3(CAMP_WIDE * 0.5, 0, 0))
	var p0: Vector3 = (leaf["a"] as Vector3).lerp(leaf["fa"], s)
	var p1: Vector3 = (leaf["b"] as Vector3).lerp(leaf["fb"], s)
	var span := p1 - p0
	var width := Game.CELL - LEAF_GAP
	var mesh: ArrayMesh = (_mm[leaf["kind"]] as MultiMesh).mesh
	var model_h := maxf(mesh.get_aabb().size.y, 0.1)
	var model_w := maxf(mesh.get_aabb().size.x, 0.1)
	# Along the fence it leans with the ground between its ends.
	var x_axis := span.normalized() * (width / model_w)
	var y_axis := Vector3.UP * (float(leaf["height"]) / model_h)
	var z_axis := (leaf["out"] as Vector3).normalized()
	var pos := (p0 + p1) * 0.5 + (leaf["out"] as Vector3) + Vector3(0, 0.04, 0)
	return Transform3D(Basis(x_axis, y_axis, z_axis), pos)


func _multimesh(kind: String) -> MultiMesh:
	if _mm.has(kind):
		return _mm[kind]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = leaf_mesh(CAMP_MODEL if kind == "camp" else String(LEAF[kind]["model"]))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.name = "Leaves_%s" % kind
	add_child(mi)
	_mm[kind] = mm
	return mm


## Rebuild the original braced and barred leaves as continuous sections.
## Everything fits inside LAYER so neighboring leaves can stack when open.
static func _sliding_mesh(high: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var height: float = LEAF["high" if high else "basic"]["height"]
	var half := (Game.CELL - LEAF_GAP) * 0.5
	var steel := Palette.SLATE.lerp(Palette.SKY_MID, 0.42)
	var frame := Palette.ENAMEL.lerp(Palette.SLATE, 0.4)
	var end := half - 0.075
	for x: float in [-end, end]:
		ParkVisuals.fence_bar(mb, Vector3(x, 0, 0), Vector3(x, height, 0), 0.13, 0.14, frame)
	if high:
		for i in range(-4, 5):
			var x := i * 0.18
			ParkVisuals.fence_bar(mb, Vector3(x, 0.1, 0), Vector3(x, height - 0.1, 0), 0.06, 0.062, steel)
	else:
		for side: float in [-1.0, 1.0]:
			ParkVisuals.fence_bar(mb, Vector3(-end, 0.16, side * 0.046), Vector3(end, height - 0.24, side * 0.046), 0.032, 0.105, frame)
	for i in 5:
		var y := lerpf(0.11, height - 0.11, i * 0.25)
		var band := i == 4 or (high and i == 0)
		var a := Vector3(-end, y, 0)
		var b := Vector3(end, y, 0)
		if band:
			ParkVisuals.hazard_band(mb, a, b, 0.0, 0.1, 0.19)
		else:
			ParkVisuals.fence_bar(mb, a, b, 0.095 if high else 0.056, 0.16, frame if high else steel)
		for x: float in [-end, end]:
			mb.add_box(Transform3D(Basis(), Vector3(x, y, 0)), Vector3(0.15, 0.21, 0.134), steel)
			ParkVisuals.fence_bolts(mb, x, y, 0.134)
	var mesh := mb.commit()
	mesh.surface_set_material(0, Looks.architecture())
	return mesh


## The reserve keeps its swinging timber leaf.
static func leaf_mesh(model: String) -> Mesh:
	if model != CAMP_MODEL:
		return _sliding_mesh(model == LEAF["high"]["model"])
	if ResourceLoader.exists("res://assets/environment/%s.res" % model):
		return ParkArt.mesh(model)
	var box := BoxMesh.new()
	box.size = Vector3(1.9, 2.2, 0.1)
	var st := SurfaceTool.new()
	st.create_from(box, 0)
	var xf := Transform3D(Basis(), Vector3(0, 1.1, 0))
	var arr := ArrayMesh.new()
	var m := st.commit()
	var mt := SurfaceTool.new()
	mt.append_from(m, 0, xf)
	mt.commit(arr)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.62, 0.6)
	arr.surface_set_material(0, mat)
	return arr


## For tests: the edges whose leaves are drawn, and how far open each is drawn.
func drawn() -> Dictionary:
	var out := {}
	for leaf in _leaves:
		out[leaf["edge"]] = float(leaf["shown"])
	return out
