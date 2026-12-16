extends RefCounted
## SCN1 gives the viewer placements in meters, independent of the camera and LOD.
## Keep this order and the 36-byte records in sync with engine/viewer/scenery.zig.

enum Kind { CONIFER, CYCAD, BROADLEAF, GIANT, ROCK, BUILDING, GATE, TOWER, DOME, GARDEN, PLATFORM, PAD }
const MAX_ROWS := 131072
const FOLIAGE := [Palette.MOSS, Palette.LEAF, Palette.JADE, Palette.DEEP_TEAL]
# Approximate footprint and above-ground height per meter of Rocks.width.
# The outcrop includes the two smaller stones flanking its center.
const STONE_SIZE: Array[Vector3] = [
	Vector3(1.00, 0.60, 0.88), Vector3(1.22, 0.20, 0.82), Vector3(0.43, 1.27, 0.36),
	Vector3(1.08, 0.52, 0.80), Vector3(0.81, 0.87, 0.65),
]


static func _row(file: FileAccess, kind: int, variant: int, tint: Color, base: Vector3,
		size: Vector3, yaw: float) -> void:
	file.store_8(kind)
	file.store_8(variant)
	file.store_16(0)
	file.store_32(tint.to_rgba32() >> 8)
	file.store_float(base.x)
	file.store_float(base.y)
	file.store_float(base.z)
	file.store_float(size.x)
	file.store_float(size.y)
	file.store_float(size.z)
	file.store_float(fposmod(yaw, TAU))


static func _kind(key: String) -> int:
	match key:
		"entrance", "entrance_small":
			return Kind.GATE
		"viewing_tower", "camp_tower", "ruin_tank":
			return Kind.TOWER
		"viewing_dome":
			return Kind.DOME
		"garden", "grand_garden", "flower_garden", "topiary":
			return Kind.GARDEN
		"viewing_platform", "gazebo", "bus_stop":
			return Kind.PLATFORM
		"helipad", "balloon_field", "dig_pit", "picnic_area", "playground", "herbivore_feeder", "carnivore_feeder":
			return Kind.PAD
	return Kind.BUILDING


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var game := tree.root.get_node("Game")
	var visuals: ParkVisuals = tree.current_scene.visuals
	var map: ParkMap = game.map
	var buildings: Array[Building] = game.buildings
	var trees := map.tree.size() - map.tree.count(0)
	var rocks := map.rock.size() - map.rock.count(0)
	var count := trees + rocks + buildings.size()
	if count > MAX_ROWS:
		printerr("Too many scenery records: ", count)
		return false
	if map.tree_dirty_all or not map.tree_dirty.is_empty():
		visuals._rebuild_trees()
	var start := file.get_position()
	file.store_32(count)
	# The tree transforms already include growth, rotation and jitter.
	# Walk chunk coordinates in order so rebuilding one chunk cannot reorder a save.
	var span: float = ParkVisuals.CHUNK * game.CELL
	for c: Vector2i in visuals._all_chunks():
		if not visuals._tree_rows.has(c):
			continue
		var origin := Vector3((c.x + 0.5) * span, 0, (c.y + 0.5) * span)
		var rows: Array = visuals._tree_rows[c][0]
		for family in FOLIAGE.size():
			var first := ParkVisuals.TREE_START[family]
			for k in range(first, ParkVisuals.TREE_START[family + 1]):
				var box := visuals._tree_meshes[k].get_aabb()
				for xf: Transform3D in rows[k]:
					var base := origin + xf.origin
					var shade := Terrain._hash01(floori(base.x * 3), floori(base.z * 5))
					var leaf: Color = FOLIAGE[family]
					var tint := leaf.lerp(Palette.LEAF, shade * 0.4).darkened(0.12 * (1.0 - shade))
					_row(file, family, k - first, tint, base, box.size * xf.basis.get_scale(),
							atan2(xf.basis.z.x, xf.basis.z.z))

	for i in map.rock.size():
		var code := map.rock[i]
		if code == 0:
			continue
		var c := map.cell_of(i)
		var shape := Rocks.shape_of(code)
		if shape >= STONE_SIZE.size() or Rocks.size_of(code) >= Rocks.SIZES:
			return false
		var size := STONE_SIZE[shape] * Rocks.width(Rocks.size_of(code))
		var yaw := Terrain._hash01(c.x * 5 + 1, c.y * 3 + 7) * TAU
		var color := Palette.ROCK_LIT.lerp(Palette.LIMESTONE, Terrain._hash01(c.x + 31, c.y + 57) * 0.42)
		_row(file, Kind.ROCK, shape, color, ParkVisuals.rock_base(game.terrain, c), size, yaw)

	for b in buildings:
		# The center uses the rotated footprint. Keep the local dimensions
		# unrotated so the viewer can also orient doors and roof ridges.
		var lot: Vector2i = b.data["size"]
		var height := b.shared_model().get_aabb().end.y
		var size := Vector3(lot.x * game.CELL, height, lot.y * game.CELL)
		var accent: Color = b.data.get("color", Palette.SAGE_ROOF)
		var tint := Palette.CREAM_PLASTER.lerp(accent, 0.45)
		_row(file, _kind(b.type), b.type.hash() & 255, tint, b.center(), size, b.rot * PI * 0.5)
	if file.get_error() != OK or file.get_position() - start != 4 + 36 * count:
		return false
	print("SCENERY trees=%d rocks=%d buildings=%d" % [trees, rocks, buildings.size()])
	return true
