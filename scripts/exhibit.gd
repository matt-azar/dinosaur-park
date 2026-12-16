class_name Exhibit
extends RefCounted
## How good an exhibit is as something to visit: four scores (0..1) and a mark
## out of 10, read from the simulation, never set by hand.
##
##   welfare     the animals' mean comfort
##   visibility  how much of each look guests really got (ParkMap.sight),
##               weighted by how near they stood; before any guest has looked
##               in, an estimate from the path cells in range
##   showing     what guests saw the animals doing (Dinosaur.showing): a herd
##               that hunts, feeds and swims in view against one seen dozing
##   access      path cells with a view of the animals, and viewing buildings
##
## What guests got is added up on each animal (`Dinosaur.watched`, fading
## over half a day, saved), so region numbers changing loses nothing. A card
## is kept `KEEP` game-seconds (`Exhibit.of(region)`).
##
## The mark scales how many guests the exhibit's animals draw
## (`draw_factor`, `ParkSim.report`): `DRAW_LOW` at 0, 1 at `MID_MARK` (what
## the showcase and starter parks' exhibits measure), `DRAW_HIGH` at 10.
##
## Holding pens (Matt, 2026-12-13: with breeding, players keep surplus animals
## in exhibits away from the guests, and what guests cannot see must have no
## guest-facing consequence): an exhibit with no guest path, bus road, tour
## track or viewing building that has any view of its animals (`on_display`
## false; `SEEN_ANY` of a look, out to the guests' `Visitor.VIEW_RANGE`) is
## off display. Its animals draw no guests and are no species on show
## (`Game.species_on_show`), it has no mark (the cards and the advisers say
## "holding pen"), and guests pay its animals no heed (`Dinosaur.pen_hidden`,
## set here). Welfare, food, water and fences still matter there.

const MOST_PLANTED := 200   # trees Paula's one click plants at most
const W_WELFARE := 0.3
const W_VISIBILITY := 0.35
const W_SHOWING := 0.15
const W_ACCESS := 0.2
const SCORES: Array[String] = ["welfare", "visibility", "showing", "access"]
const SCORE_NAMES := {"welfare": "Welfare", "visibility": "Visibility", "showing": "Show", "access": "Access"}

const MID_MARK := 8.0
const DRAW_LOW := 0.7
const DRAW_HIGH := 1.25
const KEEP := 4.0
const WATCH_HALF_LIFE := 0.5     # days
const WATCHED_ENOUGH := 3.0      # weighted seconds of looking before guests' own figures are used
const ROAD_FRONT := 0.25          # a road cell on a bus park, against a path cell (riders pass quickly)
const TRACK_FRONT := 0.6          # a cell of the tour's line
const FRONT_REACH := 14          # cells from an animal that count as a place to watch it from
const FRONT_FULL := 40.0         # such cells for full marks
const FRONT_PER_BUILDING := 8.0  # what a platform, tower or dome entrance in reach is worth
const SHOW_LOW := 0.65           # mean showing() seen that scores 0
const SHOW_HIGH := 1.2           # ... and 1
const SEEN_ANY := 0.05           # the least of a look (ParkMap.sight) that puts an exhibit on display
const HOLDING := "No guest can see into it: a holding pen. Its animals draw no guests and it is not scored, but they still need food, water and comfort."

static var _cards := {}          # region -> Exhibit
static var _planting := {}       # "region:species:most" -> [the map's state, cover_cells' answer]

var region := -1
var animals: Array[Dinosaur] = []
var welfare := 0.0
var visibility := 0.0
var showing := 0.5
var access := 0.0
var mark := 0.0
var watched := false             # visibility and showing come from real guests
var on_display := true           # false: a holding pen no guest can see into (see above)
var front := 0                   # path cells with a view
var ride_front := 0.0            # bus road and tour track with a view, in path cells' worth
var viewing := 0                 # viewing buildings in reach
var _at := -100.0


static func clear() -> void:
	_cards.clear()
	_planting.clear()


## Drops every card that lists `d`, which is being removed (sold, or gone in
## the night) and freed: a card is kept a few seconds and read by the
## inspector, the advisers and the guests' draw (`Dinosaur.remove`).
static func forget(d: Dinosaur) -> void:
	for r: int in _cards.keys():
		if (_cards[r] as Exhibit).animals.has(d):
			_cards.erase(r)


## A reader outside the tick may need fresh scores. Keep them local even
## when several animals share the exhibit. Never publish visibility flags
## for a measurement made by hovering or opening an inspector.
class Preview:
	var cards := {}
	var hidden := {}


## The card for exhibit region `r` (null if it is not an exhibit or is empty).
static func of(r: int, preview: Preview = null) -> Exhibit:
	var map := Game.map
	if map == null or not map.is_exhibit(r):
		return null
	if preview != null and preview.cards.has(r):
		return preview.cards[r]
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	var e: Exhibit = _cards.get(r)
	if e != null and absf(now - e._at) < KEEP + (r % 5) * 0.4:
		return e
	var fresh := Exhibit.new()
	fresh.region = r
	fresh._at = now
	fresh._measure(e)
	if preview != null:
		preview.cards[r] = null if fresh.animals.is_empty() else fresh
		for d in fresh.animals:
			preview.hidden[d] = not fresh.on_display
		return preview.cards[r]
	if fresh.animals.is_empty():
		_cards.erase(r)
		return null
	for d in fresh.animals:
		d.pen_hidden = not fresh.on_display
	_cards[r] = fresh
	return fresh


static func of_dino(d: Dinosaur, preview: Preview = null) -> Exhibit:
	if d.dead or d.loose or d.carried:
		return null
	return of(d.exhibit_region(), preview)


## What `d` draws against its plain `wow()`: its exhibit's mark, or 1 outside one.
static func draw_factor(d: Dinosaur) -> float:
	var e := of_dino(d)
	return 1.0 if e == null else e.draw()


## Nothing for a holding pen (`on_display`).
func draw() -> float:
	if not on_display:
		return 0.0
	if mark < MID_MARK:
		return lerpf(DRAW_LOW, 1.0, mark / MID_MARK)
	return lerpf(1.0, DRAW_HIGH, (mark - MID_MARK) / (10.0 - MID_MARK))


func score(key: String) -> float:
	match key:
		"welfare":
			return welfare
		"visibility":
			return visibility
		"showing":
			return showing
	return access


## The score that costs the mark most.
func weakest() -> String:
	var worst := ""
	var lost := 0.0
	var weights := {"welfare": W_WELFARE, "visibility": W_VISIBILITY, "showing": W_SHOWING, "access": W_ACCESS}
	for key in SCORES:
		var l := (1.0 - score(key)) * float(weights[key])
		if l > lost:
			lost = l
			worst = key
	return worst


## Why `key` is low and what would raise it, in a sentence or two.
func cause(key: String) -> String:
	if not on_display:
		return HOLDING
	match key:
		"welfare":
			var counts := {}
			for d in animals:
				for note in d.comfort_notes():
					counts[note] = int(counts.get(note, 0)) + 1
			var top := ""
			for note: String in counts:
				if top == "" or int(counts[note]) > int(counts[top]):
					top = note
			return "The animals are not content%s. Select one to see what it lacks." % ("" if top == "" else ": " + top.to_lower())
		"visibility":
			if front == 0 and viewing == 0:
				return "No guest path comes within sight of the animals. Run a path along the fence where they spend their time."
			return "Guests %s only about %d%% of what there is to see: trees and ground are in the way. Keep the cover at the back and thin it between the path and where they feed and drink, or build a Viewing Tower, which sees over the treetops." % [
				"see" if watched else "would see", roundi(visibility * 100.0)]
		"showing":
			return "Guests mostly see them dozing or standing about. A feeder and water near the path bring hunting, feeding and wading into view. A herd shows more than one animal. A miserable animal shows worst."
	return "Only %d path tile%s and %d viewing building%s have a view in. More path along the fence, or a Viewing Platform, lets more guests watch at once." % [
		front, "" if front == 1 else "s", viewing, "" if viewing == 1 else "s"]


func _measure(before: Exhibit) -> void:
	var map := Game.map
	animals = map.region_dinosaurs(region)
	if animals.is_empty():
		return
	var comfort := 0.0
	var raw := 0.0
	var seen := 0.0
	var shown := 0.0
	for d in animals:
		comfort += d.comfort
		raw += d.watch_raw
		seen += d.watch_clear
		shown += d.watch_show
	welfare = comfort / animals.size()

	# Places to watch from: path cells within reach of an animal that can see it.
	var cell := Game.CELL
	var reach := FRONT_REACH * cell
	var n := map.n
	# Round every animal, not round their middle: a mixed exhibit's herds can
	# stand far apart, and a box round the middle missed the paths by both.
	# The target has the animal's x and z. Read it once per animal, then
	# keep only the targets within reach of each row, in the original order.
	var targets := PackedVector3Array()
	var nearby := PackedVector3Array()
	targets.resize(animals.size())
	nearby.resize(animals.size())
	var lo := Vector2i(n, n)
	var hi := Vector2i(-1, -1)
	for i in animals.size():
		var d := animals[i]
		targets[i] = d.sight_point()
		var c := d.cell()
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	lo = Vector2i(maxi(0, lo.x - FRONT_REACH), maxi(0, lo.y - FRONT_REACH))
	hi = Vector2i(mini(n - 1, hi.x + FRONT_REACH), mini(n - 1, hi.y + FRONT_REACH))
	var in_reach := 0
	var best_sum := 0.0
	var glimpses := 0                # path, road or track cells with any view in (SEEN_ANY)
	front = 0
	ride_front = 0.0
	# Riders watch too: road counts once buses run a route, track once there
	# is a tour station. A road is four cells wide and only the tour's line
	# is counted, so a cell of either is worth ROAD_FRONT / TRACK_FRONT.
	var buses: bool = Game.staff != null and Game.staff.bus_route.size() >= 2
	var tours := false
	for tb in Game.buildings:
		if tb.type == "tour_station":
			tours = true
			break
	var path := map.path
	var road := map.road
	var track := map.track_mid
	for z in range(lo.y, hi.y + 1):
		var at_z := (z + 0.5) * cell
		var count := 0
		for target in targets:
			if absf(target.z - at_z) <= reach:
				nearby[count] = target
				count += 1
		if count == 0:
			continue
		for x in range(lo.x, hi.x + 1):
			var i := z * n + x
			var ride := 0.0
			if path[i] == 0:
				if buses and road[i] != 0:
					ride = ROAD_FRONT
				elif tours and track[i] != 0:
					ride = TRACK_FRONT
				else:
					continue
			var at_x := (x + 0.5) * cell
			var best := -1.0
			var eye := Vector3.ZERO
			for j in count:
				var target := nearby[j]
				if absf(target.x - at_x) > reach:
					continue
				if best < 0.0:
					eye = Vector3(at_x, map.ground_y(at_x, at_z), at_z) + Visitor.EYE
				best = maxf(best, map.sight(eye, target))
				if best >= 0.99:
					break
			if best < 0.0:
				continue
			if best >= SEEN_ANY:
				glimpses += 1
			if ride > 0.0:
				ride_front += ride * best
				continue
			in_reach += 1
			best_sum += best
			if best >= 0.5:
				front += 1
	viewing = 0
	for b in Game.buildings:
		if (b.data.has("view") or b.data.get("kind", "") == "viewing") and b.data.get("kind", "") != "attraction":
			var at := b.center()
			for d in animals:
				if absf(at.x - d.position.x) < reach and absf(at.z - d.position.z) < reach:
					viewing += 1
					break
	access = clampf((front + ride_front + viewing * FRONT_PER_BUILDING) / FRONT_FULL, 0.0, 1.0)
	on_display = glimpses > 0 or viewing > 0 or _seen_from_afar(lo, hi, buses, tours)

	watched = raw >= WATCHED_ENOUGH
	if watched:
		visibility = clampf(seen / raw, 0.0, 1.0)
		showing = clampf((shown / maxf(0.001, seen) - SHOW_LOW) / (SHOW_HIGH - SHOW_LOW), 0.0, 1.0) if seen > 0.05 else 0.0
	else:
		visibility = best_sum / in_reach if in_reach > 0 else 0.0
		showing = 0.5
	var m := 10.0 * (W_WELFARE * welfare + W_VISIBILITY * visibility + W_SHOWING * showing + W_ACCESS * access)
	# Animals move about, so the places with a view come and go: ease the mark.
	mark = m if before == null else lerpf(before.mark, m, 0.35)


## Whether a guest anywhere within `Visitor.VIEW_RANGE` of an animal, on a
## path, a bus road (once buses run) or the tour's line (once tours run), has
## at least SEEN_ANY of a look at it: the wider ring round `_measure`'s box,
## asked only when that box found no view. A pen with no paths about it is
## a quick scan.
func _seen_from_afar(lo: Vector2i, hi: Vector2i, buses: bool, tours: bool) -> bool:
	var map := Game.map
	var n := map.n
	var cell := Game.CELL
	var far := Visitor.VIEW_RANGE
	var more := ceili(far / cell) - FRONT_REACH
	var lo2 := Vector2i(maxi(0, lo.x - more), maxi(0, lo.y - more))
	var hi2 := Vector2i(mini(n - 1, hi.x + more), mini(n - 1, hi.y + more))
	for z in range(lo2.y, hi2.y + 1):
		for x in range(lo2.x, hi2.x + 1):
			var i := z * n + x
			if map.path[i] == 0 and not (buses and map.road[i] != 0) and not (tours and map.track_mid[i] != 0):
				continue
			var p := Vector3((x + 0.5) * cell, 0.0, (z + 0.5) * cell)
			p.y = map.ground_y(p.x, p.z)
			for d in animals:
				if p.distance_to(d.position) <= far and map.sight(p + Visitor.EYE, d.sight_point()) >= SEEN_ANY:
					return true
	return false


# --- What the advisers change on the ground ----------------------------------

## Trees whose removal would let guests see the exhibit's animals where they
## are hard to see (`Dinosaur.hid_cells`, and where they stand now): lines
## from the path cells within FRONT_REACH of each such place that are mostly
## blocked are walked as `ParkMap.sight` walks them, and each ordinary tree
## under the line is counted. Best first, at most `most`, each in the way of
## at least two looks, and never so many that an animal is left with fewer
## trees round it than its species wants (giant trees are never taken).
## About 10 ms for a herd of eleven on the showcase: the manager's review asks
## it in parts, a tick each (`blockers_job`, `blockers_step`, `blockers_done`).
static func blockers(r: int, most := 24) -> Array[Vector2i]:
	var job := blockers_job(r)
	while blockers_step(job):
		pass
	return blockers_done(job, most)


## Places `blockers_step` looks at in one part (about 1 ms on the showcase).
const BLOCKER_LOOKS := 8


## `blockers` begun: exhibit `r`'s animals and every place to look at (as they
## are now), and the path cells round all of them, found in one sweep row by
## row (so each place's own list keeps the order a sweep of its square gave,
## and the sort in `blockers_step` its ties).
static func blockers_job(r: int) -> Dictionary:
	var map := Game.map
	var n := map.n
	var animals := map.region_dinosaurs(r)
	var looks: Array = []
	var lo := Vector2i(n, n)
	var hi := Vector2i(-1, -1)
	for d in animals:
		var lift := d.sight_point().y - d.position.y
		var places: Array[Vector2i] = d.hid_cells.duplicate()
		if not places.has(d.cell()):
			places.append(d.cell())
		for t in places:
			looks.append([t, lift])
			lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
			hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
	var paths := PackedInt32Array()
	if not looks.is_empty():
		lo = Vector2i(maxi(0, lo.x - FRONT_REACH), maxi(0, lo.y - FRONT_REACH))
		hi = Vector2i(mini(n - 1, hi.x + FRONT_REACH), mini(n - 1, hi.y + FRONT_REACH))
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				if map.path[z * n + x] != 0:
					paths.append(z * n + x)
	return {"region": r, "animals": animals, "looks": looks, "paths": paths, "next": 0,
		"tally": {}, "seen": {}, "eyes": {}}


## The next BLOCKER_LOOKS places of `job`: the lines to each from its nearer
## path cells, and the trees under those mostly blocked counted. True while
## places are left.
static func blockers_step(job: Dictionary) -> bool:
	var map := Game.map
	var n := map.n
	var looks: Array = job["looks"]
	var paths: PackedInt32Array = job["paths"]
	var tally: Dictionary = job["tally"]
	var seen: Dictionary = job["seen"]
	var eyes: Dictionary = job["eyes"]
	var first: int = job["next"]
	var last := mini(looks.size(), first + BLOCKER_LOOKS)
	for k in range(first, last):
		var t: Vector2i = looks[k][0]
		var lift: float = looks[k][1]
		# Animals share places (a herd, a favorite spot): each place and
		# height is looked at once and counted as often as it comes up.
		var key := "%d,%d,%.3f" % [t.x, t.y, lift]
		var found: Array = seen.get(key, [])
		if not seen.has(key):
			var tp := map.cell_center(t)
			tp.y = map.ground_y(tp.x, tp.z) + lift
			# The nearer path cells, a few dozen at most.
			var near: Array = []
			for i in paths:
				var x := i % n
				var z := i / n
				if absi(x - t.x) <= FRONT_REACH and absi(z - t.y) <= FRONT_REACH:
					near.append([absi(x - t.x) + absi(z - t.y), i])
			near.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
			for j in mini(near.size(), 30):
				var pi: int = near[j][1]
				var eye: Vector3 = eyes.get(pi, Vector3.INF)
				if eye == Vector3.INF:
					eye = map.cell_center(Vector2i(pi % n, pi / n))
					eye.y = map.ground_y(eye.x, eye.z)
					eye += Visitor.EYE
					eyes[pi] = eye
				# The library's line first: at least half clear there (it dims
				# for giants' crowns too) is clear enough here.
				if map.sight(eye, tp) >= 0.5:
					continue
				var in_way := _trees_in_way(eye, tp)
				if not in_way.is_empty():
					found.append(in_way)
			seen[key] = found
		for in_way: Array[Vector2i] in found:
			for c: Vector2i in in_way:
				tally[c] = int(tally.get(c, 0)) + 1
	job["next"] = last
	return last < looks.size()


## `blockers` ended: the trees of `job`'s count, best first, at most `most`.
static func blockers_done(job: Dictionary, most := 24) -> Array[Vector2i]:
	var map := Game.map
	var out: Array[Vector2i] = []
	var tally: Dictionary = job["tally"]
	# The animals still there (the parts took a few ticks).
	var animals: Array[Dinosaur] = []
	for x in (job["animals"] as Array):
		var d := Game.live(x) as Dinosaur
		if d != null and not d.dead:
			animals.append(d)
	if animals.is_empty():
		return out
	var ranked: Array = []
	for c: Vector2i in tally:
		if int(tally[c]) >= 2 and map.tree[map.idx_v(c)] == ParkMap.TREE:
			ranked.append([int(tally[c]), c])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]) or (int(a[0]) == int(b[0]) and (a[1] as Vector2i) < (b[1] as Vector2i)))
	var taken := {}
	for e: Array in ranked:
		if out.size() >= most:
			break
		var c: Vector2i = e[1]
		if _cover_left_ok(animals, c, taken):
			out.append(c)
			taken[c] = true
	return out


## The ordinary tree cells under a mostly blocked line from `eye` to
## `target` (empty if the line is clear enough, or ground hides it anyway).
static func _trees_in_way(eye: Vector3, target: Vector3) -> Array[Vector2i]:
	var map := Game.map
	var n := map.n
	var cell := Game.CELL
	var found: Array[Vector2i] = []
	var ax := clampi(int(eye.x / cell), 0, n - 1)
	var az := clampi(int(eye.z / cell), 0, n - 1)
	var bx := clampi(int(target.x / cell), 0, n - 1)
	var bz := clampi(int(target.z / cell), 0, n - 1)
	var steps := maxi(absi(bx - ax), absi(bz - az))
	if steps < 2:
		return found
	var s := 1.0
	var inv := 1.0 / steps
	for i in range(1, steps):
		var t := i * inv
		var cx := ax + roundi((bx - ax) * t)
		var cz := az + roundi((bz - az) * t)
		var line_y := lerpf(eye.y, target.y, t)
		var ground := map.terrain.vh(cx, cz)
		if ground > line_y + 0.4:
			found.clear()
			return found
		if map.tree[cz * n + cx] == ParkMap.TREE and line_y < ground + ParkMap.SIGHT_TREE_TOP:
			s *= ParkMap.SIGHT_TREE
			found.append(Vector2i(cx, cz))
	if s >= 0.5:
		found.clear()
	return found


## Whether every animal near `c` keeps the cover its species wants
## (`Dinosaur.cover`: the trees within `COVER_REACH` or the exhibit's share)
## once `c` and the cells in `taken` are cleared.
static func _cover_left_ok(animals: Array[Dinosaur], c: Vector2i, taken: Dictionary) -> bool:
	var map := Game.map
	var reach := Dinosaur.COVER_REACH
	for d in animals:
		var a := d.cell()
		if absi(a.x - c.x) > reach or absi(a.y - c.y) > reach:
			continue
		var want: float = float(d.data["forest"]) * Dinosaur.COVER_OK
		if want <= 0.0:
			continue
		var counts := map.region_tree_counts(d.exhibit_region())
		if float(counts.y - taken.size() - 1) / maxf(1.0, counts.x) >= want:
			continue
		var land := 0
		var trees := 0
		for z in range(maxi(0, a.y - reach), mini(map.n, a.y + reach + 1)):
			for x in range(maxi(0, a.x - reach), mini(map.n, a.x + reach + 1)):
				var i := z * map.n + x
				if map.water[i] != 0:
					continue
				land += 1
				var here := Vector2i(x, z)
				if map.tree[i] != 0 and here != c and not taken.has(here):
					trees += 1
		if float(trees) / maxf(1.0, land) < want:
			return false
	return true


## Trees exhibit `r` lacks for `species`: none while its share of trees is
## at least `Dinosaur.COVER_OK` of what the species wants, else enough to
## bring it up to the whole of it (so it does not sit at the edge).
static func cover_short(r: int, species: String) -> int:
	var want: float = Game.SPECIES[species]["forest"]
	var counts := Game.map.region_tree_counts(r)
	if want <= 0.0 or counts.x == 0 or float(counts.y) / counts.x >= want * Dinosaur.COVER_OK:
		return 0
	return maxi(1, ceili(want * counts.x) - counts.y)


## Cells to plant so exhibit `r` has the share of trees `species` wants
## (`cover_short`): anywhere inside it at least three cells from the guests'
## paths, furthest first, so the cover goes at the back and does not block
## the view. At most `most` at a time.
static func cover_cells(r: int, species: String, most := MOST_PLANTED) -> Array[Vector2i]:
	var map := Game.map
	var out: Array[Vector2i] = []
	var count := mini(cover_short(r, species), most)
	if count <= 0:
		return out
	# Kept until anything on the map changes (about 5 ms an exhibit to work
	# out, and Paula asks every review).
	var name := "%d:%s:%d" % [r, species, most]
	var state := [map.get_instance_id(), map.changes, map._k.rev()]
	var kept: Array = _planting.get(name, [])
	if not kept.is_empty() and kept[0] == state:
		return (kept[1] as Array[Vector2i]).duplicate()
	var cells: PackedInt32Array = map.region_cells.get(r, PackedInt32Array())
	var gaps := _path_gaps(cells, 8)
	# Further from the paths first, then by a hash of the cell (so it is not a
	# block in one corner), then by the cell itself: not by chance. As whole
	# numbers (score, then the cell's index) sorted by the engine, since a
	# sort by a script function was most of the 10 ms an exhibit took.
	var scored := PackedInt64Array()
	for i in cells:
		var back: int = gaps.get(i, 9)
		if back < 3:
			continue
		# map.can_place_tree(c), the array reads first.
		if map.path[i] != 0 or map.track[i] != 0 or map.road[i] != 0 or map.tree[i] != 0 or map.rock[i] != 0:
			continue
		var c := Vector2i(i % map.n, i / map.n)
		if not map.is_walkable(c):
			continue
		scored.append(((back * 1000 + (hash(c) & 255)) << 32) | i)
	scored.sort()
	for k in mini(count, scored.size()):
		var i := int(scored[scored.size() - 1 - k] & 0xffffffff)
		out.append(Vector2i(i % map.n, i / map.n))
	_planting[name] = [state, out.duplicate()]
	return out


## `_path_gap` for every cell of `cells` at once (cell index -> cells to the
## nearest path, Chebyshev, `reach` + 1 past `reach`): one spread out from the
## paths round them, so a whole exhibit costs about as much as its area.
static func _path_gaps(cells: PackedInt32Array, reach: int) -> Dictionary:
	var map := Game.map
	var n := map.n
	var out := {}
	if cells.is_empty():
		return out
	var lo := Vector2i(n, n)
	var hi := Vector2i(-1, -1)
	for i in cells:
		lo = Vector2i(mini(lo.x, i % n), mini(lo.y, i / n))
		hi = Vector2i(maxi(hi.x, i % n), maxi(hi.y, i / n))
	lo = Vector2i(maxi(0, lo.x - reach), maxi(0, lo.y - reach))
	hi = Vector2i(mini(n - 1, hi.x + reach), mini(n - 1, hi.y + reach))
	var w := hi.x - lo.x + 1
	var h := hi.y - lo.y + 1
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(reach + 1)
	var front: Array[int] = []
	for z in h:
		for x in w:
			if map.path[(lo.y + z) * n + lo.x + x] != 0:
				dist[z * w + x] = 0
				front.append(z * w + x)
	for k in range(1, reach + 1):
		var next: Array[int] = []
		for j in front:
			var x0 := j % w
			var z0 := j / w
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var x := x0 + dx
					var z := z0 + dz
					if x < 0 or z < 0 or x >= w or z >= h:
						continue
					if dist[z * w + x] > k:
						dist[z * w + x] = k
						next.append(z * w + x)
		front = next
	for i in cells:
		out[i] = dist[(i / n - lo.y) * w + (i % n - lo.x)]
	return out


## Cells from `c` to the nearest guest path (Chebyshev), up to `reach`.
static func _path_gap(c: Vector2i, reach: int) -> int:
	var map := Game.map
	var n := map.n
	for k in range(0, reach + 1):
		for z in range(maxi(0, c.y - k), mini(n, c.y + k + 1)):
			for x in range(maxi(0, c.x - k), mini(n, c.x + k + 1)):
				if (absi(x - c.x) == k or absi(z - c.y) == k) and map.path[z * n + x] != 0:
					return k
	return reach + 1
