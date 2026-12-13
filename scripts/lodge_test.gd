class_name LodgeTest
extends Node
## --demo --lodgetest: staff housing (Staff._house) and the Employee Lodge.
##
##  - With no lodge the staff take free rooms at the Resort Hotel, two to a
##    room, and guests cannot book those rooms. Dave says what it costs.
##  - They never take a room a guest has booked. Those left with no bed come
##    over from the mainland, booked as "Staff transport" at $150 each a day
##    (Matt, 2026-12-13), and Dave says what a lodge would save.
##  - A lodge houses twelve first, the hotel gets rooms back, and the lodgers'
##    rent is booked as "Staff rent" at the end of the day.
##  - With beds for everyone no hotel room is held and Dave is quiet.

var main: Node
var _frame := 0
var s := {}
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("LODGE %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _has_advice() -> bool:
	for it in Game.manager.survey():
		if it["id"] == "housing:lodge":
			return true
	return false


func _lodge(k: int) -> Building:
	var gate := Game.map.entrance_cell
	return main._place_near("staff_lodge", gate + Vector2i(-14 + k * 6, 22), 40)


func _process(_delta: float) -> void:
	_frame += 1
	var st := Game.staff
	if _frame == 20:
		Game.research.unlock_all()
		var hotel: Building = null
		for b in Game.buildings:
			if b.type == "resort":
				hotel = b
		if hotel == null:
			hotel = main._place_near("resort", Game.map.entrance_cell + Vector2i(0, 14), 40)
		s["hotel"] = hotel
		_check(hotel != null, "a Resort Hotel to test with")
	elif _frame == 80:
		var hotel: Building = s["hotel"]
		var n := st.headcount()
		var h := st.housing
		var rooms := ceili(n / float(Staff.STAFF_PER_ROOM))
		_check(n > 0 and int(h["staff"]) == n, "everyone employed is counted (%d)" % n)
		_check(int(h["rooms"]) == rooms and hotel.staff_rooms == rooms and int(h["hotel"]) == n and int(h["lodged"]) == 0,
			"with no lodge %d staff hold %d hotel rooms" % [n, hotel.staff_rooms])
		_check(hotel.vacancies() == hotel.rooms() - hotel.occupants.size() - rooms, "guests cannot book those rooms")
		_check(st.rent() == 0, "nobody at the hotel pays rent")
		_check(_has_advice(), "Dave advises an Employee Lodge")
		# Guests book every room but two: staff keep to what is free.
		var fakes: Array[Visitor] = []
		while hotel.occupants.size() < hotel.rooms() - 2:
			var g := Visitor.new()
			fakes.append(g)
			hotel.occupants.append(g)
		s["fakes"] = fakes
		st._house()
		var away := n - mini(2, rooms) * Staff.STAFF_PER_ROOM
		_check(hotel.staff_rooms == mini(2, rooms) and hotel.vacancies() == 0 and int(st.housing["none"]) == away,
			"staff never take a booked room (%d held, %d without a bed)" % [hotel.staff_rooms, int(st.housing["none"])])
		_check(st.commute_cost() == away * 150 and Staff.COMMUTE_COST == 150, "transport is $150 each a day ($%d)" % st.commute_cost())
		var said := ""
		for it in Game.manager.survey():
			if it["id"] == "housing:lodge":
				said = String(it.get("text", ""))
		_check(away == 0 or ("mainland" in said and "$%s a day)" % Hud.thousands(away * 150) in said), "Dave counts the transport: %s" % said)
		if away > 0:
			var before := Game.money
			Game._end_of_day()
			var booked := -int(Game.finance_yesterday.get("Staff transport", 0))
			_check(booked == away * 150 and Game.RUNNING_CATEGORIES.has("Staff transport"), "the transport is charged at the end of the day ($%d)" % booked)
			_check(before - Game.money >= booked, "the money went")
		for g: Visitor in fakes:
			hotel.occupants.erase(g)
			g.free()
		s["n"] = n
		s["lodge"] = _lodge(0)
		_check(s["lodge"] != null, "a lodge is built")
	elif _frame == 140:
		var hotel: Building = s["hotel"]
		var lodge: Building = s["lodge"]
		var n: int = s["n"]
		var in_lodge := mini(n, 12)
		_check(lodge.beds() == 12 and lodge.residents == in_lodge and int(st.housing["lodged"]) == in_lodge, "the lodge houses %d" % lodge.residents)
		_check(hotel.staff_rooms == ceili((n - in_lodge) / float(Staff.STAFF_PER_ROOM)), "the hotel gets rooms back (%d still held)" % hotel.staff_rooms)
		_check(st.rent() == in_lodge * Staff.LODGE_RENT and Staff.LODGE_RENT == 20, "rent is $20 each a day ($%d)" % st.rent())
		_check(Interior.has_room(lodge) and Interior.room_key(lodge) == "lodge", "the lodge can be walked into")
		var money := Game.money
		var rent := st.rent()
		Game._end_of_day()
		_check(int(Game.finance_yesterday.get("Staff rent", 0)) == rent and rent > 0, "the rent is booked at the end of the day")
		_check(not Game.finance_yesterday.has("Staff transport"), "everyone has a bed, so no transport is charged")
		s["money"] = money
		var k := 1
		while st.headcount() > 12 * k and k < 12:
			_lodge(k)
			k += 1
		s["lodges"] = k
	elif _frame == 200:
		var hotel: Building = s["hotel"]
		var h := st.housing
		_check(int(h["lodged"]) == int(h["staff"]) and int(h["rooms"]) == 0 and hotel.staff_rooms == 0 and int(h["none"]) == 0,
			"%d lodges house all %d, no hotel room is held" % [int(s["lodges"]), int(h["staff"])])
		_check(not _has_advice(), "Dave has nothing more to say about housing")
		print("LODGETEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
		get_tree().quit(0 if failures.is_empty() else 1)
