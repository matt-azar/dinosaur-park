class_name Erosion
extends RefCounted
## Rain on a new island (Matt, 2026-12-11: "make the island's topography look
## more realistic"). Drops of water run downhill over the height field, pick up
## soil where they speed up and drop it where they slow down, so slopes are cut
## into gullies and valleys that join as they go down and the soil ends in
## fans at their feet. Only new islands: a saved park keeps its heights.
## The method is the usual droplet erosion; the figures are ours.

const INERTIA := 0.06        ## how much a drop keeps its way rather than turn downhill
const CAPACITY := 4.0        ## soil a drop can carry, by speed, water and fall
const MIN_CAPACITY := 0.01
const ERODE := 0.25          ## share of the shortfall taken up a step
const DEPOSIT := 0.3         ## share of the surplus dropped a step
const EVAPORATE := 0.02
const GRAVITY := 4.0
const STEPS := 48
const SCALE := 20.0           ## meters to the drop's own units (the figures above are for heights of a few units)


## Runs `drops` drops over `heights` ((n+1)^2 corners). `weight` (same size)
## says how much each corner may change (0: never), so the land round the
## landing stays as it was. A drop starts on a corner picked by the RNG, among
## corners at least `start_above` meters up.
##
## The drops run in the native library (`native/src/erosion.zig`, through
## `MapKernel.erode`: workstream F, 2026-12-13), which follows `run_gd` below
## step for step, so the island is the same to the bit (`--terraintest` holds
## the two together: a change to the method is made in both). The random
## numbers are drawn here, three a drop in `run_gd`'s order, and handed over.
## Safe on a worker thread: the kernel made here is this call's own and
## touches no map.
static func run(heights: PackedFloat32Array, n: int, weight: PackedFloat32Array, drops: int, seed_value: int, start_above := 4.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7349 + 11
	var picks := PackedInt32Array()
	var jitter := PackedFloat32Array()
	picks.resize(drops)
	jitter.resize(drops * 2)
	for d in drops:
		picks[d] = rng.randi()   # 32 bits: the kernel reads them unsigned
		jitter[d * 2] = rng.randf()
		jitter[d * 2 + 1] = rng.randf()
	var worn: PackedFloat32Array = Native.make("MapKernel", Terrain.KERNEL).erode(heights, n, weight, picks, jitter, start_above, Game.WATER_LEVEL)
	if worn.size() != heights.size():
		push_error("Erosion: the library refused a field of %d corners for %d cells" % [heights.size(), n])
		return
	# Into the caller's own array (a packed array is passed by reference).
	heights.clear()
	heights.append_array(worn)


## The same in GDScript, as it was before the library ran it: the reference
## `--terraintest` compares `run` with. The game does not call it.
static func run_gd(heights: PackedFloat32Array, n: int, weight: PackedFloat32Array, drops: int, seed_value: int, start_above := 4.0) -> void:
	var w := n + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7349 + 11
	# Work in the drop's units on a copy, then put back only the weighted change.
	var h := PackedFloat32Array()
	h.resize(heights.size())
	var starts := PackedInt32Array()
	for i in heights.size():
		h[i] = heights[i] / SCALE
		if weight[i] > 0.0 and heights[i] > start_above:
			starts.append(i)
	if starts.is_empty():
		return
	# The 3 x 3 brush a drop wears the ground with (centered on its nearest corner).
	var bw: Array[float] = [0.5, 1.0, 0.5, 1.0, 2.0, 1.0, 0.5, 1.0, 0.5]
	var bsum := 8.0
	var top := float(n) - 1.001
	for _d in drops:
		var si := starts[rng.randi() % starts.size()]
		var px := float(si % w) + rng.randf() - 0.5
		var pz := float(si / w) + rng.randf() - 0.5
		px = clampf(px, 1.0, top)
		pz = clampf(pz, 1.0, top)
		var dx := 0.0
		var dz := 0.0
		var speed := 1.0
		var water := 1.0
		var soil := 0.0
		for _s in STEPS:
			var ix := int(px)
			var iz := int(pz)
			var fx := px - ix
			var fz := pz - iz
			var i00 := iz * w + ix
			var h00 := h[i00]
			var h10 := h[i00 + 1]
			var h01 := h[i00 + w]
			var h11 := h[i00 + w + 1]
			var gx := (h10 - h00) * (1.0 - fz) + (h11 - h01) * fz
			var gz := (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx
			var here := h00 * (1.0 - fx) * (1.0 - fz) + h10 * fx * (1.0 - fz) + h01 * (1.0 - fx) * fz + h11 * fx * fz
			dx = dx * INERTIA - gx * (1.0 - INERTIA)
			dz = dz * INERTIA - gz * (1.0 - INERTIA)
			var dl := sqrt(dx * dx + dz * dz)
			if dl < 0.000001:
				break
			dx /= dl
			dz /= dl
			var nx := px + dx
			var nz := pz + dz
			if nx < 1.0 or nz < 1.0 or nx > top or nz > top:
				break
			var jx := int(nx)
			var jz := int(nz)
			var ex := nx - jx
			var ez := nz - jz
			var j := jz * w + jx
			var there := h[j] * (1.0 - ex) * (1.0 - ez) + h[j + 1] * ex * (1.0 - ez) + h[j + w] * (1.0 - ex) * ez + h[j + w + 1] * ex * ez
			var fall := there - here
			# Into the sea: what it carries settles on the bed and it is gone.
			if there * SCALE < Game.WATER_LEVEL - 0.5:
				break
			var cap := maxf(-fall * speed * water * CAPACITY, MIN_CAPACITY)
			if soil > cap or fall > 0.0:
				# Uphill, it fills the hollow it stands in; slowing, it drops some.
				var put := minf(fall, soil) if fall > 0.0 else (soil - cap) * DEPOSIT
				soil -= put
				h[i00] += put * (1.0 - fx) * (1.0 - fz) * weight[i00]
				h[i00 + 1] += put * fx * (1.0 - fz) * weight[i00 + 1]
				h[i00 + w] += put * (1.0 - fx) * fz * weight[i00 + w]
				h[i00 + w + 1] += put * fx * fz * weight[i00 + w + 1]
			else:
				var take := minf((cap - soil) * ERODE, -fall)
				var cx := clampi(int(round(px)), 1, n - 1)
				var cz := clampi(int(round(pz)), 1, n - 1)
				var k := 0
				var got := 0.0
				for oz in range(-1, 2):
					for ox in range(-1, 2):
						var ci := (cz + oz) * w + cx + ox
						var cut := take * bw[k] / bsum * weight[ci]
						h[ci] -= cut
						got += cut
						k += 1
				soil += got
			speed = sqrt(maxf(0.0, speed * speed - fall * GRAVITY))
			water *= 1.0 - EVAPORATE
			px = nx
			pz = nz
	for i in heights.size():
		if weight[i] > 0.0:
			heights[i] = h[i] * SCALE
