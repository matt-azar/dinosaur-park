class_name TitanTest
extends Node
## --demo --titantest: a whole visit of the giant (scripts/entities/titan.gd).
## A tyrannosaur is put in the predator pen first, so there is an exhibit to
## tear open. Run with --speed=4.

var failures: Array[String] = []
var rex: Dinosaur
var _t := 0.0
var _stage := 0
var _fences := 0
var _buildings := 0
var _far := 0.0
var _left_at := -1.0
var _scared := false
var _top_speed := 0.0
var _last := Vector3.ZERO
var _fewest := 1 << 30
var _wrecks := false
var _most_broken := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("TITANTEST failed: ", what)


func _process(delta: float) -> void:
	var titan := Game.titan
	var dt := Game.sim_dt(delta)
	_t += dt
	match _stage:
		0:
			if _t < 20.0:
				return
			var map := Game.map
			var cx := map.n / 2
			var at := Vector2i(cx + 12, 24)
			# Dry ground of an Allosaurus's exhibit, near it (one wading is in no
			# region, so the nearest cell of its exhibit is looked for).
			var found := false
			for d in Game.dinosaurs:
				if found or d.species != "allosaurus":
					continue
				var r: int = d.exhibit_region()
				if not map.is_exhibit(r):
					continue
				for reach in 12:
					for dz in range(-reach, reach + 1):
						for dx in range(-reach, reach + 1):
							var c: Vector2i = d.cell() + Vector2i(dx, dz)
							if not found and map.in_bounds(c) and map.region_of(c) == r:
								at = c
								found = true
			rex = BuildTool.spawn_dino("tyrannosaurus", at, 1.0, 1.0)
			print("TITAN rex region %d exhibit %s loose %s, %d fence sections" % [rex.exhibit_region(), map.is_exhibit(rex.exhibit_region()), rex.loose, map.all_fence_edges().size()])
			_check(not rex.loose and map.is_exhibit(rex.exhibit_region()), "the test's tyrannosaur starts in an exhibit")
			_check(is_equal_approx(Titan.CHANCE, 0.001), "one day in a thousand")
			_check(not titan.active() and titan.can_come(), "away and able to come")
			_fences = map.all_fence_edges().size()
			_buildings = Game.buildings.size()
			# Guests to run from it: the demo park has none yet 20 s in, and since the
			# guest rate went to two thirds (2026-12-11) the ones who came during the
			# visit were sometimes too few to meet it, so the check below rested on luck.
			for i in 12:
				ParkSim.spawn_party(Party.roll())
			_check(titan.summon() and titan.active(), "summoned")
			_check(not titan.summon(), "never two at once")
			var near := INF
			for b in Game.buildings:
				near = minf(near, titan.origin.distance_to(b.center()))
			_far = near
			_check(near > 60.0, "comes from an empty part of the map (%d m from the nearest building)" % int(near))
			_check(absf(titan.model.head_height() - Titan.HEIGHT) < 0.5, "as tall as it should be (%.1f m)" % titan.model.head_height())
			_last = titan.position
			_stage = 1
			_t = 0.0
		1:
			if titan.active():
				if dt > 0.0:
					_top_speed = maxf(_top_speed, Vector2(titan.position.x - _last.x, titan.position.z - _last.z).length() / dt)
				_last = titan.position
				_fewest = mini(_fewest, Game.map.all_fence_edges().size())
				_wrecks = _wrecks or not Game.map.broken.is_empty()
				var down := 0
				for b in Game.buildings:
					if b.broken:
						down += 1
				_most_broken = maxi(_most_broken, down)
				for v in Game.visitors:
					if v.state == Visitor.S.FLEE and titan.scares(v.position):
						_scared = true
				if titan.mode == Titan.Mode.LEAVING and _left_at < 0.0:
					_left_at = _t
				_check(_t < Titan.LIMIT + 120.0, "gone within the time limit")
				if _t < Titan.LIMIT + 120.0:
					return
			var tally: Dictionary = titan.tally
			print("TITAN %s origin %d m out, left after %.0f s, gone after %.0f s, top speed %.1f m/s" % [tally, int(_far), _left_at, _t, _top_speed])
			print("TITAN ", titan.summary())
			_check(not titan.active() and titan.model == null, "gone, and its model with it")
			_check(titan.position.distance_to(titan.origin) < Titan.FOOT * 2.0, "vanished where it came from")
			_check(_left_at > 0.0 and _left_at <= Titan.LIMIT + 1.0, "turned for home in time")
			_check(int(tally["fences"]) <= maxi(Titan.MIN_FENCES, int(_fences * Titan.FENCE_SHARE)) + 12, "only some of the fences (%d of %d)" % [int(tally["fences"]), _fences])
			_check(int(tally["fences"]) > 0 and _fewest < _fences, "fences flattened")
			_check(_wrecks, "flattened fences are left for the mechanics to rebuild")
			_check(int(tally["freed"]) >= 1, "the tyrannosaur's exhibit torn open")
			_check(is_instance_valid(rex) and rex.cause_of_death != "killed by " + Titan.NAME, "the tyrannosaur spared")
			var killed := 0
			for d in Game.dinosaurs:
				if d.cause_of_death == "killed by " + Titan.NAME:
					killed += 1
					_check(d.species != "tyrannosaurus", "no tyrannosaur killed")
			_check(killed == int(tally["dinosaurs"]) and killed >= 1 and killed <= Titan.MAX_DINOS, "some of the other dinosaurs killed (%d)" % killed)
			_check(Game.buildings.size() == _buildings, "every building still stands")
			_check(int(tally["buildings"]) >= 1 and int(tally["buildings"]) <= Titan.MAX_BUILDINGS and _most_broken >= 1, "some buildings broken down (%d)" % int(tally["buildings"]))
			_check(int(tally["guests"]) <= Titan.MAX_GUESTS, "guests struck within the limit (%d)" % int(tally["guests"]))
			_check(_scared or Game.visitors.is_empty(), "guests run from it")
			_check(_top_speed < Titan.RUN * 1.2, "never faster than its run")
			# Shot down: it comes again, has a lot of health, and only a hit hurts.
			var secs := Titan.MAX_HEALTH / Helicopter.GUN_DAMAGE
			_check(secs >= 30.0 and secs <= 120.0, "a significant amount of shooting to kill (%.0f s on target)" % secs)
			_check(titan.summon() and is_equal_approx(titan.health, Titan.MAX_HEALTH), "comes again at full health")
			var chest := titan.position + Vector3.UP * Titan.HEIGHT * 0.6
			var from := chest + Vector3(40, 25, 10)
			var hit := titan.ray_hit(from, (chest - from).normalized(), 180.0)
			_check(hit > 30.0 and hit < from.distance_to(chest), "a shot at its chest hits (%.1f m)" % hit)
			_check(titan.ray_hit(from, (chest + Vector3(0, 0, 25) - from).normalized(), 180.0) < 0.0, "a shot wide of it misses")
			_check(titan.ray_hit(from, (chest - from).normalized(), 10.0) < 0.0, "out of reach is a miss")
			_check(is_equal_approx(TitanBar.share(), 1.0), "the health bar starts full")
			titan.take_damage(Titan.MAX_HEALTH * 0.25)
			_check(absf(TitanBar.share() - 0.75) < 0.001, "the health bar follows its health")
			titan.health = Titan.MAX_HEALTH
			_check(not titan.take_damage(Titan.MAX_HEALTH - 10.0) and titan.mode == Titan.Mode.RAGE, "nearly dead it rages on")
			_check(titan.take_damage(20.0) and titan.mode == Titan.Mode.DYING and titan.active(), "then it falls")
			_check(not titan.scares(titan.position) and not titan.take_damage(100.0), "down, it frightens nobody and takes no more")
			_stage = 2
			_t = 0.0
		2:
			if titan.active() and _t < Titan.LIE + 10.0:
				_check(titan.position.distance_to(_last) < 0.01 or _t < 0.5, "down, it does not move")
				_last = titan.position
				return
			_check(not titan.active() and titan.model == null and titan.kills == 1, "its body goes after a while")
			_check(titan.can_come() and titan.summon(), "killing it does not stop it coming back")
			titan._gone()
			print("TITANTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
			get_tree().quit(0 if failures.is_empty() else 1)
