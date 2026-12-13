class_name AchieveTest
extends Node
## --achievetest (with --demo; added by main.gd): the achievements.
##   The roster has one per species and ends with the secret, which tells
##   nothing until earned. Looking at the park earns what it shows (a
##   headquarters, an exhibit, an open park) and not what it does not (an
##   animal that arrived grown is no hatching). Each is earned once, logged,
##   and kept in a file of its own that another park reads. Bringing the
##   giant down earns the secret.
## Prints ACHIEVETEST PASS or the checks that failed.

var main: Node
var _frame := 0
var _fails: Array[String] = []
var _heard: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok:
		_fails.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 30:
		return
	var a := Achievements
	a.start_test()
	a.unlocked.connect(func(id: String) -> void: _heard.append(id))
	var last: Dictionary = a.roster[a.roster.size() - 1]
	_check("one per species (%d in all)" % a.roster.size(), a.roster.size() == Achievements.LIST.size() - 1 + Game.SPECIES.size())
	_check("the secret is last", last["id"] == Achievements.SECRET and last.get("secret", false))
	_check("the secret tells nothing", a.title_of(last) == "???" and not a.text_of(last).contains(Titan.NAME) and not a.text_of(last).contains("gun"))
	_check("nothing earned at first", a.count() == 0)
	a._survey()
	_check("the park's headquarters, exhibit and opening are seen", a.has("exhibit") and a.has("open") and a.has("hq") == (Game.count_buildings_of_type("park_hq") > 0))
	_check("an animal that arrived grown is no hatching", not a.has("species_edmontosaurus"))
	_check("each is told once", _heard.has("exhibit") and _heard.count("exhibit") == 1)
	var said := false
	for n: Dictionary in Game.notices:
		if String(n["text"]).begins_with("Achievement: First Exhibit") and bool(n["minor"]):
			said = true
	_check("logged quietly in Notifications", said)
	var before := _heard.size()
	a._survey()
	_check("never earned twice", _heard.size() == before and not a.unlock("exhibit"))
	for d in Game.dinosaurs:
		if not d.dead:
			d.hatched = true
	Game.last_profit = 60000
	Game.day = maxi(Game.day, 2)
	a._survey()
	var some := false
	for d in Game.dinosaurs:
		if not d.dead:
			some = a.has("species_" + d.species)
	_check("a hatched species is earned", some)
	_check("profit steps", a.has("profit10") and a.has("profit50") and not a.has("profit200"))
	_check("guest numbers are not given away", not a.has("guests600"))
	# A rating counts by one rule for goals, exercises and achievements
	# (`Game.rating_counts`, 2026-12-13): here from 50 guests.
	var kept := Game.feedback.duplicate()
	Game.feedback.clear()
	for i in Achievements.RATING_GUESTS - 1:
		Game.record_feedback(0.95, {}, [])
	a._survey()
	var early := a.has("rating4")
	Game.record_feedback(0.95, {}, [])
	a._survey()
	_check("a rating counts from 50 guests", not early and a.has("rating4") and a.has("rating45"))
	Game.feedback = kept
	Game._update_rating()
	# The secret.
	var titan := Game.titan
	_check("the giant comes", titan.summon())
	titan.take_damage(Titan.MAX_HEALTH - 10.0)
	_check("wounding it earns nothing", not a.has(Achievements.SECRET))
	titan.take_damage(20.0)
	_check("bringing it down earns the secret", a.has(Achievements.SECRET) and a.title_of(last) == String(last["title"]) and a.text_of(last) == String(last["text"]))
	# Another park, another day: the file is the player's.
	var had := a.count()
	a.start_test(true)
	_check("kept across parks (%d of %d)" % [a.count(), had], a.count() == had and a.has(Achievements.SECRET) and a.has("exhibit"))
	a.start_test()
	_check("the test leaves nothing behind", a.count() == 0 and not FileAccess.file_exists(Achievements.TEST_PATH))
	print("ACHIEVETEST %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	get_tree().quit(0 if _fails.is_empty() else 1)
