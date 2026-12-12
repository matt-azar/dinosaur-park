class_name TicketTest
extends Node
## --demo --tickettest: ticket discounts (Game.ticket_for, concession).
##
##  - By default a child pays half the ticket and a senior three quarters,
##    an adult all of it.
##  - A discount set in quarters changes what that age pays and nothing else,
##    and cannot go below nothing or above the full ticket.
##  - A bigger discount lowers the mean ticket the crowd at home weighs, so
##    more guests come (ParkSim.report's price factor).
##  - A party at the gate pays the sum of its members' tickets, as "Tickets".
##  - The shares are saved.

var main: Node
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("TICKET %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _process(_delta: float) -> void:
	set_process(false)
	Game.entrance_fee = 300
	Game.set_concession("Child", Game.CHILD_TICKET)
	Game.set_concession("Senior", Game.SENIOR_TICKET)
	_check(Game.ticket_for("Adult") == 300 and Game.ticket_for("Child") == 150 and Game.ticket_for("Senior") == 225,
		"defaults: adult $%d, child $%d, senior $%d" % [Game.ticket_for("Adult"), Game.ticket_for("Child"), Game.ticket_for("Senior")])
	var shares := Party.age_share("Child") + Party.age_share("Adult") + Party.age_share("Senior")
	_check(absf(shares - 1.0) < 0.001 and Party.age_share("Child") > 0.1 and Party.age_share("Senior") > 0.03,
		"the age shares of arrivals add up (child %.2f, senior %.2f)" % [Party.age_share("Child"), Party.age_share("Senior")])
	var mean_before := Game.mean_ticket()
	var rate_before := float(ParkSim.report()["price_f"])
	Game.set_concession("Child", 0.25)
	_check(Game.ticket_for("Child") == 75 and Game.ticket_for("Senior") == 225 and Game.ticket_for("Adult") == 300,
		"a child's quarter ticket changes only the child's price")
	_check(Game.mean_ticket() < mean_before, "a bigger discount lowers the mean ticket ($%.0f to $%.0f)" % [mean_before, Game.mean_ticket()])
	if rate_before >= 0.0:
		var rate_after := float(ParkSim.report()["price_f"])
		_check(rate_after > rate_before, "so more guests come (price factor %.3f to %.3f)" % [rate_before, rate_after])
	Game.set_concession("Senior", 2.0)
	_check(Game.ticket_for("Senior") == 300, "a share over 1 is the full ticket")
	Game.set_concession("Senior", -1.0)
	_check(Game.ticket_for("Senior") == 0, "a share under 0 is free")
	Game.set_concession("Adult", 0.5)
	_check(Game.ticket_for("Adult") == 300, "adults always pay the full ticket")
	Game.set_concession("Senior", 0.5)
	# A party at the gate pays each member's ticket.
	var made := false
	for i in 30:
		var info := Party.roll()
		var ages := {}
		for who: Dictionary in Party.cast(info):
			ages[String(who.get("age", "Adult"))] = true
		if not (ages.has("Child") or ages.has("Senior")) and i < 29:
			continue
		var money := Game.money
		var party := ParkSim.spawn_party(info)
		var want := 0
		for v: Visitor in party.members:
			want += Game.ticket_for(v.age_group)
		_check(Game.money - money == want, "a party of %d (%s) pays $%d at the gate, its members' tickets" % [party.members.size(), ", ".join(ages.keys()), Game.money - money])
		made = true
		break
	_check(made, "a party came in")
	var saved := Game.to_dict()
	Game.set_concession("Child", 1.0)
	Game.set_concession("Senior", 1.0)
	Game.from_dict(saved)
	_check(is_equal_approx(Game.concession("Child"), 0.25) and is_equal_approx(Game.concession("Senior"), 0.5), "the shares are saved")
	print("TICKETTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)
