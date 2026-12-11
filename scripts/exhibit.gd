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

static var _cards := {}          # region -> Exhibit

var region := -1
var animals: Array[Dinosaur] = []
var welfare := 0.0
var visibility := 0.0
var showing := 0.5
var access := 0.0
var mark := 0.0
var watched := false             # visibility and showing come from real guests
var front := 0                   # path cells with a view
var ride_front := 0.0            # bus road and tour track with a view, in path cells' worth
var viewing := 0                 # viewing buildings in reach
var _at := -100.0


static func clear() -> void:
	_cards.clear()


## The card for exhibit region `r` (null if it is not an exhibit or is empty).
static func of(r: int) -> Exhibit:
	var map := Game.map
	if map == null or not map.is_exhibit(r):
		return null
	var now := (Game.day + Game.day_time) * Game.DAY_LENGTH
	var e: Exhibit = _cards.get(r)
	if e != null and absf(now - e._at) < KEEP + (r % 5) * 0.4:
		return e
	var fresh := Exhibit.new()
	fresh.region = r
	fresh._at = now
	fresh._measure(e)
	if fresh.animals.is_empty():
		_cards.erase(r)
		return null
	_cards[r] = fresh
	return fresh


static func of_dino(d: Dinosaur) -> Exhibit:
	if d.dead or d.loose or d.carried:
		return null
	return of(d.exhibit_region())


## What `d` draws against its plain `wow()`: its exhibit's mark, or 1 outside one.
static func draw_factor(d: Dinosaur) -> float:
	var e := of_dino(d)
	return 1.0 if e == null else e.draw()


func draw() -> float:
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
	var center := Vector3.ZERO
	for d in animals:
		comfort += d.comfort
		raw += d.watch_raw
		seen += d.watch_clear
		shown += d.watch_show
		center += d.position
	welfare = comfort / animals.size()
	center /= animals.size()

	# Places to watch from: path cells within reach of an animal that can see it.
	var cell := Game.CELL
	var reach := FRONT_REACH * cell
	var n := map.n
	var cc := map.world_to_cell(center)
	var spread := 0
	for d in animals:
		var c := d.cell()
		spread = maxi(spread, maxi(absi(c.x - cc.x), absi(c.y - cc.y)))
	var box := mini(FRONT_REACH + spread, 30)
	var in_reach := 0
	var best_sum := 0.0
	front = 0
	ride_front = 0.0
	# Riders watch too: road counts once buses run a route, track once there
	# is a tour station. A road is three cells wide and only the tour's line
	# is counted, so a cell of either is worth ROAD_FRONT / TRACK_FRONT.
	var buses: bool = Game.staff != null and Game.staff.bus_route.size() >= 2
	var tours := false
	for tb in Game.buildings:
		if tb.type == "tour_station":
			tours = true
			break
	for z in range(maxi(0, cc.y - box), mini(n, cc.y + box + 1)):
		for x in range(maxi(0, cc.x - box), mini(n, cc.x + box + 1)):
			var i := z * n + x
			var ride := 0.0
			if map.path[i] == 0:
				if buses and map.road[i] != 0:
					ride = ROAD_FRONT
				elif tours and map.track_mid[i] != 0:
					ride = TRACK_FRONT
				else:
					continue
			var p := Vector3((x + 0.5) * cell, 0.0, (z + 0.5) * cell)
			p.y = map.ground_y(p.x, p.z)
			var best := -1.0
			for d in animals:
				if absf(d.position.x - p.x) > reach or absf(d.position.z - p.z) > reach:
					continue
				best = maxf(best, map.sight(p + Visitor.EYE, d.sight_point()))
				if best >= 0.99:
					break
			if best < 0.0:
				continue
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
			if absf(at.x - center.x) < reach + spread * cell and absf(at.z - center.z) < reach + spread * cell:
				viewing += 1
	access = clampf((front + ride_front + viewing * FRONT_PER_BUILDING) / FRONT_FULL, 0.0, 1.0)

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
