class_name Medical
extends Node
## Guest emergencies and the people who answer them (Game.medical).
##
## Now and then a guest collapses (Visitor.collapse): fainting in the heat, a
## fall, an allergic reaction, chest pains; more likely for seniors, the worn
## out and the parched, and after a fright from a loose dinosaur; and a
## dinosaur attack can leave a guest badly hurt. Each case must be reached
## within a time limit (shorter if it is critical). Help comes, in order:
##   - a minor case near a First Aid Clinic is helped in on foot;
##   - else the clinic's paramedic drives out (clinics within CLINIC_REACH),
##     treats them on the spot, and takes a critical case back to the clinic;
##   - else (or for a critical case, when it is quicker) the Emergency
##     Helipad's helicopter lands beside them and flies them to a clinic, or
##     to the mainland if the park has none.
## Treated guests carry on (minor) or go home looked after (critical). A guest
## nobody reaches in time is taken away by an ambulance from the mainland, or,
## if mauled, dies of their wounds; they and the guests who saw it collapse
## think the worse of the park ("no_help", "no_medic": Safety, see
## Game.rating_advice).
##
## Paramedics (Medic) and helicopters (Helicopter) are crewed here from the
## buildings, like Staff does for jeeps; they are not saved (nor are guests).
##
## On the tick (2026-12-12, docs/perf/tick-rest.md): the cases' clocks, the
## crews and every paramedic and helicopter step in `sim_tick` (slot
## "medical"), and `draw_frame` draws the buggies and the helicopters between
## their last two ticks.

## Ordinary emergencies (taken ill, a fall: nobody's fault): one for every this
## many guest-days spent in the park. A guest who is in the park a whole day
## has one chance in a thousand; a shorter visit has proportionally less.
## Frights and dinosaur attacks (below) come on top: they happen only when a
## dinosaur is loose, and are not part of this rate.
const GUEST_DAYS_PER_EMERGENCY := 1000.0
## The average of a guest's risk in Visitor._roll_emergency over their time in
## the park: the multipliers (age, heat, exhaustion, thirst), and nothing while
## they are indoors or riding. Dividing by it makes the rate above come out
## true for the park as a whole. Measured: `--disperse` prints it (EMERGENCIES).
const MEAN_RISK := 1.2
## Chance that a guest who flees a loose dinosaur collapses in the fright.
const FRIGHT_CHANCE := 0.05
## Chance a guest attacked by a dinosaur survives the first blow, badly hurt.
const MAUL_SURVIVE := 0.7
const MINOR_LIMIT := 150.0     # game-seconds to reach a minor case
const CRITICAL_LIMIT := 90.0
## A paramedic covers guests within this distance of their clinic.
const CLINIC_REACH := 180.0
## A minor case this close to a clinic is helped in on foot.
const HELP_WALK := 36.0
const WITNESS_RANGE := 20.0
## [what happened, critical]
const KINDS := {
	"faint": ["fainted in the heat", false],
	"fall": ["took a bad fall", false],
	"allergy": ["had a severe allergic reaction", false],
	"asthma": ["had an asthma attack", false],
	"heart": ["collapsed with chest pains", true],
	"panic": ["collapsed in panic after a dinosaur scare", false],
	"fright_fall": ["fell running from a dinosaur", false],
	"mauled": ["was badly hurt by a dinosaur", true],
}

## Open cases: {"guest", "kind", "critical", "left", "by", "reached", "witnesses", "warned"}.
var cases: Array[Dictionary] = []
var medics: Array[Medic] = []
var helis: Array[Helicopter] = []
## Totals, for tests and the inspector.
var treated := 0
var flown := 0
var lost := 0
var _sync_t := 0.0
## Tallies for --disperse: guest-seconds in the park, the same weighted by
## risk, and collapses by cause ("ordinary", "fright", "mauled").
static var guest_seconds := 0.0
static var risk_seconds := 0.0
static var causes := {}


## Chance per game-second of an ordinary emergency for a guest of average risk.
static func base_rate() -> float:
	return 1.0 / (GUEST_DAYS_PER_EMERGENCY * Game.DAY_LENGTH * MEAN_RISK)


func _ready() -> void:
	Sim.register("medical", self)


func sim_tick(dt: float) -> void:
	_sync_t -= dt
	if _sync_t <= 0.0:
		_sync_t = 1.0
		_sync()
	for i in range(cases.size() - 1, -1, -1):
		var c := cases[i]
		if not is_instance_valid(c["guest"]) or (c["guest"] as Visitor).dead:
			cases.remove_at(i)
			continue
		if bool(c["reached"]):
			continue
		# A security guard's first aid buys time until the medics come.
		var aid := Guard.AID_SLOW if Game.staff != null and Game.staff.guard_near((c["guest"] as Visitor).position, Guard.AID_REACH) else 1.0
		c["left"] = float(c["left"]) - dt * aid
		if float(c["left"]) <= 0.0:
			_fail(c)
			continue
		if c["by"] == null:
			_dispatch(c)
	for m in medics:
		m.sim_tick(dt)
	for h in helis:
		h.sim_tick(dt)


func draw_frame(delta: float, alpha: float) -> void:
	for m in medics:
		m.draw_frame(delta, alpha)
	for h in helis:
		h.draw_frame(delta, alpha)


# --- Cases -----------------------------------------------------------------------

## A guest has collapsed: open a case and send help.
func report(v: Visitor, kind: String) -> void:
	var info: Array = KINDS.get(kind, ["was taken ill", false])
	var witnesses: Array[Visitor] = []
	for o in Game.visitors:
		if o != v and not o.dead and not o.hidden and o.position.distance_to(v.position) < WITNESS_RANGE:
			witnesses.append(o)
	var c := {"guest": v, "kind": kind, "critical": bool(info[1]), "left": CRITICAL_LIMIT if bool(info[1]) else MINOR_LIMIT,
		"by": null, "reached": false, "witnesses": witnesses, "warned": false}
	var cause := "mauled" if kind == "mauled" else ("fright" if kind == "panic" or kind == "fright_fall" else "ordinary")
	causes[cause] = int(causes.get(cause, 0)) + 1
	cases.append(c)
	_dispatch(c)
	var help := ""
	if c["by"] is Building:
		help = " Others are helping %s to the clinic." % v.him()
	elif c["by"] is Medic:
		help = " A paramedic is on the way."
	elif c["by"] is Helicopter:
		help = " The air ambulance is on its way."
	Game.post("%s %s and needs first aid!%s" % [v.display_name, String(info[0]), help], "alert", c["by"] != null)


func case_of(v: Visitor) -> Dictionary:
	for c in cases:
		if c["guest"] == v:
			return c
	return {}


## One line for the inspector about a guest's emergency.
func case_text(v: Visitor) -> String:
	var c := case_of(v)
	if c.is_empty():
		return ""
	var what := String(KINDS.get(String(c["kind"]), ["was taken ill"])[0])
	var by: Object = Game.live(c["by"])
	var help := "No help is on the way: build a First Aid Clinic nearby, or a Helipad."
	if by is Building:
		help = "Being helped to the %s." % (by as Building).display_name()
	elif by is Medic:
		help = "%s is on the way." % (by as Medic).display_name
	elif by is Helicopter:
		help = "The air ambulance is on the way."
	if bool(c["reached"]):
		return "%s %s%s. Help has arrived." % [v.first_name, what, " (critical)" if bool(c["critical"]) else ""]
	return "%s %s%s. %d s to get help. %s" % [v.first_name, what, " (critical)" if bool(c["critical"]) else "", ceili(float(c["left"])), help]


## A responder has got to the guest: the clock stops.
func reached(c: Dictionary, _by: Object) -> void:
	c["reached"] = true


## Treated where they lay, and back on their feet.
func treated_on_spot(c: Dictionary) -> void:
	_close(c, true)
	treated += 1
	if is_instance_valid(c["guest"]) and not (c["guest"] as Visitor).dead:
		var v: Visitor = Game.live(c["guest"])
		v.stand_up()
		Game.post("%s has been treated by the paramedic and is back on %s feet." % [v.display_name, v.his()], "good", true)


## Treated at the clinic after walking in.
func treated_at_clinic(v: Visitor) -> void:
	var c := case_of(v)
	if c.is_empty():
		v.stand_up()
		return
	_close(c, true)
	treated += 1
	v.stand_up()
	Game.post("%s has been patched up at the clinic." % v.display_name, "good", true)


## Brought to a clinic (or the mainland) by buggy or helicopter: they go home looked after.
func delivered(c: Dictionary, by_air: bool) -> void:
	_close(c, true)
	if by_air:
		flown += 1
	else:
		treated += 1
	if is_instance_valid(c["guest"]) and not (c["guest"] as Visitor).dead:
		var v: Visitor = Game.live(c["guest"])
		var where := "the mainland hospital" if by_air and String(c.get("to", "")) == "mainland" else "the clinic"
		Game.post("%s is in good hands at %s." % [v.display_name, where], "good", true)
		v.to_hospital(by_air)


## The guest walking to the clinic lost their way (a path was removed): send help again.
func redispatch(v: Visitor) -> void:
	var c := case_of(v)
	if not c.is_empty():
		c["by"] = null
		_dispatch(c)


func _close(c: Dictionary, helped: bool) -> void:
	c["done"] = true
	cases.erase(c)
	for w: Variant in c["witnesses"]:
		if is_instance_valid(w) and not (w as Visitor).dead:
			(w as Visitor).saw_emergency(helped)


## Nobody reached them in time.
func _fail(c: Dictionary) -> void:
	var v: Visitor = Game.live(c["guest"])
	var by: Object = Game.live(c["by"])
	_close(c, false)
	lost += 1
	if String(c["kind"]) == "mauled":
		Game.post("Nobody reached %s in time: %s died of %s injuries. A First Aid Clinic or a Helipad could have saved %s." % [v.display_name, v.he(), v.his(), v.him()], "alert")
		v.die_of_wounds()
	else:
		Game.post("Nobody reached %s in time: an ambulance from the mainland took %s away. Build a First Aid Clinic within about %s, or a Helipad." % [v.display_name, v.him(), Units.dist(CLINIC_REACH, false, 10)], "alert")
		v.evacuate()
	if is_instance_valid(by) and by is Medic:
		(by as Medic)._finish()


# --- Sending help ------------------------------------------------------------------

func _dispatch(c: Dictionary) -> void:
	var v: Visitor = Game.live(c["guest"])
	var critical := bool(c["critical"])
	# Walked in by their party, if a clinic is just along the path.
	if not critical:
		for b in Game.buildings:
			if b.data.get("kind", "") != "clinic" or b.broken:
				continue
			if b.center().distance_to(v.position) < HELP_WALK and v.help_to(b):
				c["by"] = b
				return
	var medic := _nearest_free_medic(v.position)
	var heli := _free_heli(v.position)
	var use_heli := heli != null
	if medic != null and heli != null:
		# The helicopter for a critical case when it would get there first.
		var by_road := medic.position.distance_to(v.position) / (Medic.SPEED * 0.75) + 5.0
		var by_air := heli.position.distance_to(v.position) / (Helicopter.CRUISE_SPEED * 0.8) + Helicopter.SPOOL_TIME + 12.0
		use_heli = critical and by_air < by_road
	if use_heli:
		heli.assign_case(c)
		c["by"] = heli
	elif medic != null:
		medic.assign(c)
		c["by"] = medic
	elif not bool(c["warned"]) and medics.is_empty() and helis.is_empty():
		c["warned"] = true


func _nearest_free_medic(p: Vector3) -> Medic:
	var best: Medic = null
	var best_d := INF
	for m in medics:
		if not m.is_free() or not is_instance_valid(m.home) or m.home.broken:
			continue
		if m.home.center().distance_to(p) > CLINIC_REACH:
			continue
		var d := m.position.distance_to(p)
		if d < best_d:
			best_d = d
			best = m
	return best


## The nearest helicopter that is free, or busy with a dinosaur it can drop.
func _free_heli(p: Vector3) -> Helicopter:
	var best: Helicopter = null
	var best_d := INF
	for h in helis:
		if not h.can_divert():
			continue
		var d := h.position.distance_to(p) + (0.0 if h.is_free() else 200.0)
		if d < best_d:
			best_d = d
			best = h
	return best


func nearest_clinic(p: Vector3) -> Building:
	var best: Building = null
	var best_d := INF
	for b in Game.buildings:
		if b.data.get("kind", "") == "clinic":
			var d := b.center().distance_to(p)
			if d < best_d:
				best_d = d
				best = b
	return best


## Whether a guest at `p` would get help: a clinic in reach or a helipad.
func covered(p: Vector3) -> bool:
	if not helis.is_empty():
		return true
	var c := nearest_clinic(p)
	return c != null and c.center().distance_to(p) <= CLINIC_REACH


# --- Crews -------------------------------------------------------------------------

## Whether the park has a helicopter, which comes with a Helipad: only it
## moves a dinosaur (Matt, 2026-12-13: "you can't move dinosaurs until you
## have a helicopter"). Nests are moved without it.
func has_helicopter() -> bool:
	for b in Game.buildings:
		if b.data.get("kind", "") == "helipad":
			return true
	return false

## Matches paramedics and helicopters to clinics and helipads; idle helicopters
## take loose dinosaurs no other helicopter is after.
func _sync() -> void:
	for i in range(medics.size() - 1, -1, -1):
		var m := medics[i]
		if not is_instance_valid(m.home) or not Game.buildings.has(m.home):
			m.dismiss()
			if Game.selected == m:
				Game.select(null)
			m.queue_free()
			medics.remove_at(i)
	for i in range(helis.size() - 1, -1, -1):
		var h := helis[i]
		if not is_instance_valid(h.home) or not Game.buildings.has(h.home):
			h.dismiss()
			if Game.selected == h:
				Game.select(null)
			h.queue_free()
			helis.remove_at(i)
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		if kind == "clinic":
			var have := false
			for m in medics:
				have = have or m.home == b
			if not have:
				var m := Medic.new()
				m.setup(b)
				Game.entities.add_child(m)
				medics.append(m)
		elif kind == "helipad":
			var have := false
			for h in helis:
				have = have or h.home == b
			if not have:
				var h := Helicopter.new()
				h.setup(b)
				Game.entities.add_child(h)
				helis.append(h)
	# Loose dinosaurs: carnivores first.
	var taken := {}
	for h in helis:
		if not h.task.is_empty() and String(h.task["type"]) == "tranq":
			taken[h.task["target"]] = true
	for pass_n in 2:
		for d in Game.dinosaurs:
			if d.dead or d.carried or not d.loose or taken.has(d) or d.state == Dinosaur.State.SLEEP:
				continue
			if d.is_carnivore() != (pass_n == 0):
				continue
			var free: Helicopter = null
			for h in helis:
				if h.is_free() and (free == null or h.position.distance_to(d.position) < free.position.distance_to(d.position)):
					free = h
			if free == null:
				return
			free.assign_tranq(d)
			taken[d] = true


## Everything that can be inspected or talked to: paramedics, helicopters and
## the security carts.
func units() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for m in medics:
		out.append(m)
	for h in helis:
		out.append(h)
	# The Security Posts' carts are picked and spoken to the same way.
	if Game.security != null:
		for c in Game.security.carts:
			out.append(c)
	return out
