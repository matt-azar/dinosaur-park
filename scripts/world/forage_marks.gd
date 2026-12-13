class_name ForageMarks
extends MultiMeshInstance3D
## Fruit on the trees that bear forage for the owner (Matt, 2026-12-12, on
## our proposal: a bearing tree looked like any other). Round the owner on foot
## in a reserve, each bearing tree within RANGE cells shows up to FRUIT
## fruits on its low branches, fewer as it is picked and none once stripped.
## One MultiMesh, rebuilt when he changes cell or every few seconds.

const RANGE := 14              # cells
const FRUIT := 5
const SIZE := 0.17             # meters across
const COLORS := [Color(0.95, 0.42, 0.12), Color(0.92, 0.2, 0.16), Color(0.98, 0.78, 0.2)]

var _cell := ParkMap.NO_CELL
var _t := 0.0


func _ready() -> void:
	var ball := SphereMesh.new()
	ball.radius = SIZE * 0.5
	ball.height = SIZE
	ball.radial_segments = 6
	ball.rings = 3
	# Lit with the game's own ambient: a plain material drew black in the shade.
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/fruit.gdshader")
	ball.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = ball
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-4000, -100, -4000), Vector3(8000, 400, 8000))


func _process(delta: float) -> void:
	var pl: Player = Game.player
	var on := Game.has(&"survival") and Game.wildlife != null and pl != null and pl.rig != null and pl.rig.walking()
	visible = on
	if not on:
		_cell = ParkMap.NO_CELL
		return
	_t -= delta
	var c := Game.map.world_to_cell(pl.position)
	if c == _cell and _t > 0.0:
		return
	_cell = c
	_t = 2.0
	var spots := fruit_round(c)
	multimesh.instance_count = spots.size()
	for i in spots.size():
		var s: Array = spots[i]
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, s[0]))
		multimesh.set_instance_color(i, s[1])


## [position, color] of every fruit to show round the cell `c`.
static func fruit_round(c: Vector2i) -> Array:
	var out: Array = []
	var map := Game.map
	for dz in range(-RANGE, RANGE + 1):
		for dx in range(-RANGE, RANGE + 1):
			var t := c + Vector2i(dx, dz)
			if not map.in_bounds(t) or map.tree[map.idx_v(t)] == 0 or not Game.wildlife.bears(t):
				continue
			var n := int(floor(Game.wildlife.forage_left(t) * FRUIT + 0.01))
			if n <= 0:
				continue
			var at := ParkVisuals.tree_spot(t.x, t.y)
			var col: Color = COLORS[int(Terrain._hash01(t.x * 7 + 1, t.y * 3 + 5) * 2.999)]
			for k in n:
				var a := Terrain._hash01(t.x + k * 13, t.y * 5 + k) * TAU
				var r := 0.55 + 0.6 * Terrain._hash01(t.x * 3 + k, t.y + k * 7)
				var x := at.x + sin(a) * r
				var z := at.y + cos(a) * r
				out.append([Vector3(x, map.ground_y(x, z) + 1.25 + 1.1 * Terrain._hash01(t.x + k * 5, t.y * 11 + k), z), col])
	return out
