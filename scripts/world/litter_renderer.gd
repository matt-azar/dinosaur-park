class_name LitterRenderer
extends MultiMeshInstance3D
## Draws litter on the paths as small scraps (one MultiMesh, one draw call),
## rebuilt only when the litter changes.

const MAX_SCRAPS_PER_TILE := 6

var _version := -1
var _wait := 0.0


func _ready() -> void:
	var mb := MeshBuilder.new()
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.03, 0)), Vector3(0.28, 0.05, 0.2), Color(0.93, 0.93, 0.88))
	mb.add_box(Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.3, 0.06, 0.15)), Vector3(0.12, 0.12, 0.12), Color(0.85, 0.25, 0.2))
	mb.add_box(Transform3D(Basis(Vector3.UP, -0.4), Vector3(-0.25, 0.03, 0.2)), Vector3(0.18, 0.05, 0.25), Color(0.35, 0.55, 0.85))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mb.commit()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var big := Game.MAP_CELLS * Game.CELL
	custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))


func _process(delta: float) -> void:
	_wait -= delta
	var map := Game.map
	if _wait > 0.0 or map.litter_version == _version:
		return
	_wait = 0.5
	_version = map.litter_version
	var xforms: Array[Transform3D] = []
	for i in map.litter.size():
		var amount := map.litter[i]
		if amount < 0.15:
			continue
		var c := map.cell_of(i)
		var base := map.cell_center(c)
		var count := mini(MAX_SCRAPS_PER_TILE, ceili(amount * 2.0))
		for k in count:
			var h := Terrain._hash01(c.x * 7 + k, c.y * 13 + k * 3)
			var h2 := Terrain._hash01(c.x * 11 + k * 5, c.y * 3 + k)
			var p := base + Vector3((h - 0.5) * 1.6, 0, (h2 - 0.5) * 1.6)
			p.y = Game.terrain.height_at(p.x, p.z) + 0.02
			xforms.append(Transform3D(Basis(Vector3.UP, h * TAU), p))
	multimesh.instance_count = xforms.size()
	for k in xforms.size():
		multimesh.set_instance_transform(k, xforms[k])
