class_name HitTest
extends RefCounted

## `--demo --hittest`: are the dinosaurs' hit shapes the animals the player
## sees? For every species, standing as modeled and then bent (neck and head
## turned and lowered, jaw open, tail swung, a leg lifted), the model is looked
## at from the side and from the front on a grid of sight lines. On each line
## what is SEEN is the zone of the nearest part of the mesh (skinned here with
## the skeleton's own pose), and what is HIT is what `DinoModel.ray_hit`, the
## rifle's own test, says. Printed per species and view, with the size of a
## grid cell: lines at the animal that hit nothing (`miss`) and lines past it
## that hit something (`air`), as shares of its outline, and for the head alone
## how many lines at the head count as a head shot (`head`) and how many head
## shots are not at the head (`false`, as a share of the head). The edge of an
## outline falls somewhere inside a cell, so a line counts as wrong only when
## no neighboring line agrees with it either: an error is at least a cell wide.
## The plain counts, edge cells and all, follow in brackets.

const GRID := 96           # cells along the animal's longest side in a view
const MISS_MOST := 0.03    # of the outline
const AIR_MOST := 0.08
const AIR_BENT := 0.10
const HEAD_LEAST := 0.98   # of the lines at the head
const HEAD_BENT := 0.95
const FALSE_MOST := 0.15   # of the head


static var _now := ""


static func run(host: Node) -> void:
	var ok := true
	var t0 := Time.get_ticks_msec()
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hitmap="):
			only = arg.get_slice("=", 1)
	for sp: String in Game.SPECIES:
		if only != "" and sp != only:
			continue
		_now = sp
		var m := DinoModel.new()
		host.add_child(m)
		m.build(sp, Game.SPECIES[sp], 0)
		for pose: String in ["rest", "bent"]:
			if pose == "bent":
				_bend(m)
			var seen := _skinned(m)
			for view: String in ["side", "front"]:
				var r := _compare(m, seen, view)
				# Bent hard at every joint at once the skin stretches between bones, and the shapes do not.
				var bent := pose == "bent"
				var good: bool = r["miss"] <= MISS_MOST and r["air"] <= (AIR_BENT if bent else AIR_MOST) and r["head"] >= (HEAD_BENT if bent else HEAD_LEAST) and r["false"] <= FALSE_MOST
				ok = ok and good
				print("HIT %-15s %-4s %-5s cell %4.1f cm  miss %4.1f%%  air %4.1f%%  head %5.1f%%  false %4.1f%%  [plain %4.1f %4.1f %5.1f %4.1f]  %d shapes%s" % [
					sp, pose, view, r["cell"] * 100.0 * float(Game.SPECIES[sp]["scale"]), r["miss"] * 100.0, r["air"] * 100.0, r["head"] * 100.0, r["false"] * 100.0,
					r["miss0"] * 100.0, r["air0"] * 100.0, r["head0"] * 100.0, r["false0"] * 100.0,
					m._hits.size(), "" if good else "  FAIL"])
		m.free()
	print("HITTEST %s (%d ms)" % ["PASS" if ok else "FAIL", Time.get_ticks_msec() - t0])


static func _bend(m: DinoModel) -> void:
	var sk := m._skel
	var turns := {
		"neck1": Vector3(0.35, 0.3, 0.0), "neck2": Vector3(0.3, 0.3, 0.0), "head": Vector3(0.3, 0.35, 0.1),
		"jaw": Vector3(0.35, 0.0, 0.0), "tail1": Vector3(0.0, 0.3, 0.0), "tail2": Vector3(0.0, 0.3, 0.0),
		"tail3": Vector3(-0.15, 0.3, 0.0), "tail4": Vector3(-0.15, 0.3, 0.0), "body": Vector3(0.12, 0.0, 0.06),
		"thigh_L": Vector3(-0.5, 0.0, 0.0), "shin_L": Vector3(0.6, 0.0, 0.0),
		"thigh_hind_L": Vector3(-0.4, 0.0, 0.0), "thigh_front_R": Vector3(-0.4, 0.0, 0.0),
	}
	for nm: String in turns:
		var b := sk.find_bone(nm)
		if b < 0:
			continue
		var e: Vector3 = turns[nm]
		sk.set_bone_pose_rotation(b, sk.get_bone_rest(b).basis.get_rotation_quaternion() * Quaternion.from_euler(e))


## The mesh as the skeleton poses it now: [points, zone of each].
static func _skinned(m: DinoModel) -> Array:
	var sk := m._skel
	var mi := m.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var mats: Array[Transform3D] = []
	var zones: Array[float] = []
	for i in mi.skin.get_bind_count():
		var b := mi.skin.get_bind_bone(i)
		if b < 0:
			b = sk.find_bone(mi.skin.get_bind_name(i))
		mats.append(sk.global_transform * sk.get_bone_global_pose(b) * mi.skin.get_bind_pose(i))
		zones.append(DinoModel._zone_of(sk.get_bone_name(b)))
	var neck := DinoModel.neck_top(sk, mi)
	var pts := PackedVector3Array()
	var zone := PackedFloat32Array()
	pts.resize(verts.size())
	zone.resize(verts.size())
	for v in verts.size():
		var p := Vector3.ZERO
		var top := 0
		for j in per:
			var w := weights[v * per + j]
			if w > 0.0:
				p += (mats[bones[v * per + j]] * verts[v]) * w
			if w > weights[v * per + top]:
				top = j
		pts[v] = p
		zone[v] = zones[bones[v * per + top]]
		# The top of the neck counts as head (DinoModel.NECK_TOP).
		if zone[v] == Rifle.NECK and verts[v].distance_to(Vector3(neck.y, neck.z, neck.w)) < neck.x:
			zone[v] = Rifle.VITAL
	# The middle of every edge and face too, so the outline has no pinholes.
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for t in range(0, idx.size(), 3):
		var a := pts[idx[t]]
		var b := pts[idx[t + 1]]
		var c := pts[idx[t + 2]]
		var z := zone[idx[t]]
		for q: Vector3 in [(a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5, (a + b + c) / 3.0]:
			pts.append(q)
			zone.append(z)
	return [pts, zone]


static func _compare(m: DinoModel, seen: Array, view: String) -> Dictionary:
	var pts: PackedVector3Array = seen[0]
	var zone: PackedFloat32Array = seen[1]
	# The side view looks along -X (the grid is Z across, Y up), the front view along -Z.
	var across := Vector3.BACK if view == "side" else Vector3.RIGHT
	var toward := Vector3.RIGHT if view == "side" else Vector3.BACK
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var far := -INF
	for p in pts:
		var q := Vector2(p.dot(across), p.y)
		lo = lo.min(q)
		hi = hi.max(q)
		far = maxf(far, p.dot(toward))
	var cell := maxf(hi.x - lo.x, hi.y - lo.y) / GRID
	lo -= Vector2(cell, cell) * 3.0
	var w := int((hi.x - lo.x) / cell) + 4
	var h := int((hi.y - lo.y) / cell) + 4
	var near := PackedFloat32Array()   # the nearest point's depth in each cell
	var what := PackedFloat32Array()   # and its zone (-1: nothing there)
	near.resize(w * h)
	what.resize(w * h)
	near.fill(-INF)
	what.fill(-1.0)
	for i in pts.size():
		var p := pts[i]
		var cx := int((p.dot(across) - lo.x) / cell)
		var cy := int((p.y - lo.y) / cell)
		var k := cy * w + cx
		var depth := p.dot(toward)
		if depth > near[k]:
			near[k] = depth
			what[k] = zone[i]
	var hit := PackedFloat32Array()    # what the rifle's test strikes on each line (-1: nothing)
	hit.resize(w * h)
	hit.fill(-1.0)
	# `ray_hit` passes over a shape whose bounding ball the line misses, so a
	# line that misses every ball strikes nothing: only the lines through a
	# ball (a hair wider) are asked. The answers are the same, in about a third
	# of the time (2026-12-13, to shorten the suite).
	var ask := PackedByteArray()
	ask.resize(w * h)
	for ball: Array in m.hit_shapes():
		var c: Vector3 = ball[0]
		var r: float = float(ball[1]) * 1.001 + cell * 0.01
		var cx0 := maxi(0, int(floor((c.dot(across) - r - lo.x) / cell - 0.5)))
		var cx1 := mini(w - 1, int(ceil((c.dot(across) + r - lo.x) / cell - 0.5)))
		var cy0 := maxi(0, int(floor((c.y - r - lo.y) / cell - 0.5)))
		var cy1 := mini(h - 1, int(ceil((c.y + r - lo.y) / cell - 0.5)))
		for cy in range(cy0, cy1 + 1):
			for cx in range(cx0, cx1 + 1):
				var q := Vector2(lo.x + (cx + 0.5) * cell - c.dot(across), lo.y + (cy + 0.5) * cell - c.y)
				if q.length_squared() <= r * r:
					ask[cy * w + cx] = 1
	var dir := -toward
	for cy in h:
		for cx in w:
			if ask[cy * w + cx] == 0:
				continue
			var from := across * (lo.x + (cx + 0.5) * cell) + Vector3.UP * (lo.y + (cy + 0.5) * cell) + toward * (far + 5.0)
			var struck: Array = m.ray_hit(from, dir, 1000.0)
			hit[cy * w + cx] = -1.0 if struck.is_empty() else float(struck[1])
	var outline := 0
	var heads := 0
	var miss := 0
	var air := 0
	var head_hit := 0
	var head_false := 0
	var miss0 := 0
	var air0 := 0
	var head0 := 0
	var false0 := 0
	for cy in range(1, h - 1):
		for cx in range(1, w - 1):
			var k := cy * w + cx
			var seen_any := false     # anything of the animal on this line or a neighbor
			var seen_head := false
			var hit_any := false
			var hit_head := false
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					var j: int = k + dy * w + dx
					seen_any = seen_any or what[j] >= 0.0
					seen_head = seen_head or what[j] >= Rifle.VITAL
					hit_any = hit_any or hit[j] >= 0.0
					hit_head = hit_head or hit[j] >= Rifle.VITAL
			if what[k] >= 0.0:
				outline += 1
				if hit[k] < 0.0:
					miss0 += 1
					if not hit_any:
						miss += 1
				if what[k] >= Rifle.VITAL:
					heads += 1
					if hit[k] >= Rifle.VITAL:
						head0 += 1
					if hit_head:
						head_hit += 1
			elif hit[k] >= 0.0:
				air0 += 1
				if not seen_any:
					air += 1
			if hit[k] >= Rifle.VITAL and what[k] < Rifle.VITAL:
				false0 += 1
				if not seen_head:
					head_false += 1
	# `--hitmap=SPECIES`: the front view as text. # seen and hit, H head both,
	# h head hit only, s head seen only, + hit only (air), - seen only (miss).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hitmap=") and view == "front" and _now == arg.get_slice("=", 1):
			for cy in range(h - 1, -1, -1):
				var row := ""
				for cx in w:
					var k := cy * w + cx
					var sn := what[k]
					var ht := hit[k]
					if sn >= Rifle.VITAL and ht >= Rifle.VITAL: row += "H"
					elif ht >= Rifle.VITAL: row += "h"
					elif sn >= Rifle.VITAL: row += "s"
					elif sn >= 0.0 and ht >= 0.0: row += "#"
					elif ht >= 0.0: row += "+"
					elif sn >= 0.0: row += "-"
					else: row += "."
				print(row)
	var o := float(maxi(outline, 1))
	var hd := float(maxi(heads, 1))
	return {
		"cell": cell, "miss": miss / o, "air": air / o, "head": head_hit / hd, "false": head_false / hd,
		"miss0": miss0 / o, "air0": air0 / o, "head0": head0 / hd, "false0": false0 / hd,
	}
