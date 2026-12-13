class_name LitterRenderer
extends Node3D
## Draws litter on the paths: wrappers, napkins, cups, cans, bottles and food
## boxes (Matt, 2026-12-09: better looking and more varied), one MultiMesh a
## kind (`KINDS`: six draw calls at most, none for a kind with nothing lying),
## rebuilt only when the litter changes. Each piece is a few triangles, built
## in code, a little over life size so it reads from the
## strategy view; its place, turn, size and color come from a hash of the
## cell, so a tile's litter does not jump about as it grows or is swept.
##
## Litter lies only on paths (`ParkMap.add_litter`), so a rebuild walks the
## path cells (kept until `ParkMap.graph_version` moves), not the whole map;
## a cell's pieces are worked out once and kept (`_rec`); the rebuild is
## spread over frames, `BUDGET_USEC` a frame, into new buffers that replace
## each kind's MultiMesh buffer when it is done (2026-12-13, A's finding:
## walking all 65,536 cells and every piece took 5.6 to 6.8 ms a rebuild
## with 5,000 guests, and the pieces alone grow with the litter).

## Pieces on a tile: one for a stray drop, up to this many on a filthy one.
const MAX_PIECES := 9
const PER_LITTER := 3.5
## Kind: how often it turns up (parts of `_total`) and the colors it comes in
## (the instance color, which tints the piece's white parts).
const KINDS := [
	{"name": "wrapper", "share": 5, "tints": [Color(0.86, 0.2, 0.17), Color(0.95, 0.78, 0.2), Color(0.25, 0.5, 0.82), Color(0.8, 0.82, 0.84), Color(0.3, 0.62, 0.35), Color(0.93, 0.5, 0.16)]},
	{"name": "napkin", "share": 4, "tints": [Color(0.95, 0.95, 0.92), Color(0.9, 0.88, 0.8), Color(0.82, 0.74, 0.6)]},
	{"name": "cup", "share": 4, "tints": [Color(0.96, 0.96, 0.94), Color(0.97, 0.9, 0.78), Color(0.8, 0.9, 0.96)]},
	{"name": "can", "share": 3, "tints": [Color(0.82, 0.16, 0.14), Color(0.2, 0.45, 0.78), Color(0.2, 0.6, 0.32), Color(0.78, 0.8, 0.82), Color(0.95, 0.6, 0.12)]},
	{"name": "bottle", "share": 2, "tints": [Color(0.62, 0.82, 0.9), Color(0.5, 0.78, 0.55), Color(0.85, 0.9, 0.92), Color(0.75, 0.55, 0.3)]},
	{"name": "box", "share": 2, "tints": [Color(0.95, 0.94, 0.9), Color(0.9, 0.78, 0.55), Color(0.93, 0.85, 0.4)]},
]

var _version := -1
var _wait := 0.0
var _mm: Array[MultiMesh] = []
var _total := 0
var _cells := PackedInt32Array()      # every path cell (`map.idx_v`)
var _cells_version := -1
var _cells_map := 0
## Floats an instance takes in a MultiMesh's buffer: the transform's three
## rows (basis and origin), then the color.
const STRIDE := 16
## A cell's pieces as worked out (`_pieces`): each its kind then its STRIDE
## floats, MAX_PIECES of them, then the ground's height they were laid on.
const REC := STRIDE + 1
var _rec := {}                         # map.idx_v -> PackedFloat32Array
## Microseconds of a frame a rebuild may take (ours); the rest waits a frame.
const BUDGET_USEC := 500
var _job_at := -1                      # the next of `_cells` to lay (-1: no rebuild under way)
var _job_bufs: Array[PackedFloat32Array] = []
var _job_counts := PackedInt32Array()


func _ready() -> void:
	var big := Game.map_cells * Game.CELL
	for k in KINDS.size():
		_total += int(KINDS[k]["share"])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _piece(String(KINDS[k]["name"]))
		_mm.append(mm)
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))
		add_child(inst)


## One piece of litter lying on the ground at the origin. White parts take
## the instance's color; darker parts stay a darker shade of it.
static func _piece(kind: String) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var white := Color(1, 1, 1)
	var gray := Color(0.62, 0.62, 0.64)
	var lie := Basis(Vector3.BACK, PI * 0.5)   # a cylinder's axis laid along X
	match kind:
		"wrapper":
			# A torn-open wrapper: three creased panels, the ends twisted up.
			mb.add_box(Transform3D(Basis(Vector3.BACK, 0.08), Vector3(0, 0.02, 0)), Vector3(0.2, 0.012, 0.13), white)
			mb.add_box(Transform3D(Basis(Vector3.BACK, 0.75) * Basis(Vector3.UP, 0.25), Vector3(0.125, 0.05, 0.005)), Vector3(0.1, 0.012, 0.11), Color(0.86, 0.86, 0.86))
			mb.add_box(Transform3D(Basis(Vector3.BACK, -0.5) * Basis(Vector3.UP, -0.3), Vector3(-0.125, 0.04, -0.005)), Vector3(0.09, 0.012, 0.1), Color(0.78, 0.78, 0.78))
			mb.add_box(Transform3D(Basis(Vector3.UP, 0.1), Vector3(0, 0.028, 0)), Vector3(0.07, 0.004, 0.135), Color(1.3, 1.3, 1.3))
		"napkin":
			# A screwed-up napkin: a lumpy ball with a corner sticking out.
			mb.add_sphere(Transform3D(Basis(Vector3.UP, 0.4), Vector3(0, 0.045, 0)), Vector3(0.08, 0.05, 0.07), 5, 3, white)
			mb.add_box(Transform3D(Basis(Vector3.BACK, 0.5) * Basis(Vector3.UP, 0.6), Vector3(0.075, 0.035, 0.02)), Vector3(0.1, 0.01, 0.09), Color(0.9, 0.9, 0.9))
			mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.45) * Basis(Vector3.UP, -0.3), Vector3(-0.03, 0.03, -0.07)), Vector3(0.08, 0.01, 0.08), Color(0.84, 0.84, 0.84))
		"cup":
			# A paper cup on its side: tapered, a band round it, lid and straw.
			var xf := Transform3D(lie, Vector3(0.1, 0.055, 0))
			mb.add_cylinder(xf, 0.04, 0.055, 0.2, 7, white)
			mb.add_cylinder(Transform3D(lie, Vector3(0.03, 0.055, 0)), 0.048, 0.052, 0.07, 7, Color(0.85, 0.25, 0.2), false)
			mb.add_cylinder(Transform3D(lie, Vector3(-0.1, 0.055, 0)), 0.058, 0.058, 0.015, 7, Color(0.88, 0.88, 0.9))
			mb.add_beam(Vector3(-0.1, 0.06, 0.01), Vector3(-0.2, 0.02, 0.05), 0.014, 0.014, Color(0.9, 0.3, 0.25))
		"can":
			# A drinks can on its side, dented in the middle.
			mb.add_cylinder(Transform3D(lie, Vector3(0.085, 0.045, 0)), 0.045, 0.04, 0.085, 7, white)
			mb.add_cylinder(Transform3D(lie, Vector3(0.0, 0.045, 0)), 0.04, 0.045, 0.085, 7, white)
			mb.add_cylinder(Transform3D(lie, Vector3(0.09, 0.045, 0)), 0.036, 0.036, 0.006, 7, gray)
			mb.add_cylinder(Transform3D(lie, Vector3(-0.085, 0.045, 0)), 0.036, 0.036, 0.006, 7, gray)
		"bottle":
			# A plastic bottle on its side: body, label, shoulder, neck and cap.
			mb.add_cylinder(Transform3D(lie, Vector3(0.14, 0.045, 0)), 0.045, 0.045, 0.2, 7, white)
			mb.add_cylinder(Transform3D(lie, Vector3(0.07, 0.045, 0)), 0.047, 0.047, 0.08, 7, Color(1.5, 1.5, 1.5), false)
			mb.add_cylinder(Transform3D(lie, Vector3(-0.06, 0.045, 0)), 0.045, 0.018, 0.05, 7, white, false)
			mb.add_cylinder(Transform3D(lie, Vector3(-0.11, 0.045, 0)), 0.018, 0.018, 0.03, 6, white, false)
			mb.add_cylinder(Transform3D(lie, Vector3(-0.14, 0.045, 0)), 0.022, 0.022, 0.025, 6, Color(0.5, 0.5, 0.55))
		_:
			# A food box left open: tray, lid thrown back, a leftover inside.
			mb.add_box(Transform3D(Basis(), Vector3(0, 0.025, 0)), Vector3(0.2, 0.05, 0.16), white, MeshBuilder.NO_BOTTOM)
			mb.add_box(Transform3D(Basis(), Vector3(0, 0.052, 0)), Vector3(0.17, 0.004, 0.13), Color(0.7, 0.68, 0.62))
			mb.add_box(Transform3D(Basis(Vector3.RIGHT, -1.0), Vector3(0, 0.1, -0.115)), Vector3(0.2, 0.012, 0.16), Color(0.92, 0.92, 0.92))
			mb.add_box(Transform3D(Basis(Vector3.UP, 0.5), Vector3(0.03, 0.065, 0.01)), Vector3(0.07, 0.03, 0.05), Color(0.72, 0.5, 0.28))
	return mb.commit()


func _process(delta: float) -> void:
	_wait -= delta
	var map := Game.map
	if _job_at >= 0 and _cells_map != map.get_instance_id():
		_job_at = -1
	if _job_at < 0:
		if _wait > 0.0 or map.litter_version == _version:
			return
		_wait = 0.5
		_version = map.litter_version
		_start(map)
	_lay(map, BUDGET_USEC)


## A rebuild from the first path cell, into empty buffers.
func _start(map: ParkMap) -> void:
	if _cells_version != map.graph_version or _cells_map != map.get_instance_id():
		if _cells_map != map.get_instance_id():
			_rec.clear()
		_cells_version = map.graph_version
		_cells_map = map.get_instance_id()
		_cells.clear()
		for i in map.path.size():
			if map.path[i] != 0:
				_cells.append(i)
	_job_at = 0
	_job_bufs.clear()
	for k in KINDS.size():
		_job_bufs.append(PackedFloat32Array())
	_job_counts.resize(KINDS.size())
	_job_counts.fill(0)


## Lays the pieces of the path cells from `_job_at` on for up to `budget`
## microseconds (any, if 0); when the last is laid, the buffers are drawn.
func _lay(map: ParkMap, budget: int) -> void:
	var t0 := Time.get_ticks_usec()
	var litter := map.litter
	var at := _job_at
	while at < _cells.size():
		if budget > 0 and (at & 31) == 0 and at > _job_at and Time.get_ticks_usec() - t0 > budget:
			_job_at = at
			return
		var i := _cells[at]
		at += 1
		var amount := litter[i]
		if amount < 0.15:
			continue
		var rec := _pieces(map, i)
		var count := mini(MAX_PIECES, ceili(amount * PER_LITTER))
		for k in count:
			var kind := int(rec[k * REC])
			_job_bufs[kind].append_array(rec.slice(k * REC + 1, k * REC + REC))
			_job_counts[kind] += 1
	_job_at = -1
	for k in KINDS.size():
		var mm := _mm[k]
		mm.instance_count = _job_counts[k]
		if _job_counts[k] > 0:
			mm.buffer = _job_bufs[k]


## Cell `i`'s MAX_PIECES pieces (REC floats each, then the ground's height),
## worked out the first time and again if the ground under it moved.
func _pieces(map: ParkMap, i: int) -> PackedFloat32Array:
	var c := map.cell_of(i)
	var base := map.cell_center(c)
	var ground := map.ground_y(base.x, base.z)
	var rec: PackedFloat32Array = _rec.get(i, PackedFloat32Array())
	if rec.size() == MAX_PIECES * REC + 1 and absf(rec[-1] - ground) < 0.01:
		return rec
	rec = PackedFloat32Array()
	for k in MAX_PIECES:
		var h := Terrain._hash01(c.x * 7 + k, c.y * 13 + k * 3)
		var h2 := Terrain._hash01(c.x * 11 + k * 5, c.y * 3 + k)
		var h3 := Terrain._hash01(c.x * 5 + k * 17, c.y * 19 + k * 7)
		var h4 := Terrain._hash01(c.x * 23 + k * 3, c.y * 29 + k * 11)
		# Which kind: by its share.
		var pick := int(h3 * _total) % _total
		var kind := 0
		while pick >= int(KINDS[kind]["share"]):
			pick -= int(KINDS[kind]["share"])
			kind += 1
		var p := base + Vector3((h - 0.5) * 1.7, 0, (h2 - 0.5) * 1.7)
		p.y = map.ground_y(p.x, p.z) + 0.015
		var size := 0.95 + h4 * 0.45
		# Turned any way round, and lying a little askew.
		var b := (Basis(Vector3.UP, h4 * TAU) * Basis(Vector3.RIGHT, (h - 0.5) * 0.3) * Basis(Vector3.BACK, (h2 - 0.5) * 0.3)).scaled(Vector3(size, size, size))
		var palette: Array = KINDS[kind]["tints"]
		var tint: Color = palette[int(h * 97.0 + h2 * 31.0) % palette.size()]
		rec.append_array(PackedFloat32Array([kind, b.x.x, b.y.x, b.z.x, p.x, b.x.y, b.y.y, b.z.y, p.y, b.x.z, b.y.z, b.z.z, p.z, tint.r, tint.g, tint.b, tint.a]))
	rec.append(ground)
	_rec[i] = rec
	return rec
