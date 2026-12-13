extends Node
## --demo --shoptest: shops that sell a range of items (ShopItems).
##
##  - The Souvenir Shop lists its items, each with a fair price, and has no
##    single price. Each item is priced on its own for every shop of the type
##    (Game.price_of / set_type_price "type/item"), in the Park window's list.
##  - A save from before items, which priced the whole shop, moves that price
##    onto every item as far from fair as it was.
##  - Guests browse: at fair prices many buy, not all. Children go for the
##    plush toy, seniors for postcards and the field guide. Dear prices sell
##    less and send guests away griping (refusals), cheap ones sell more, and
##    a guest short of money buys the dear items less.
##  - In the real flow (Visitor._begin_service, _finish_wait) each member of a
##    party browses, buyers pay the item's price from the party's purse into
##    "Souvenirs", and the shop's books count items sold, buyers, lookers and
##    refusals. They are saved, and so are the item prices.
## Prints SHOP figures lines (conversion and spend per guest type) and
## SHOPTEST PASS.

var main: Node
var failures: Array[String] = []
var _frame := 0
const TRIES := 4000


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("SHOP %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 30:
		_run()
		print("SHOPTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
		get_tree().quit(0 if failures.is_empty() else 1)


func _guest(age: String, origin: String, excitement: float, cash: int) -> Visitor:
	var g := Visitor.new()
	g.setup(Game.map.entrance_cell, Game.next_visitor_number(), age)
	g.origin = origin
	g.excitement = excitement
	g.happiness = 0.7
	g.cash = cash
	return g


## [buy share, refused share, mean spend per guest who goes in, {item id:
## share of items bought}, items per buyer]
func _stats(g: Visitor, b: Building) -> Array:
	var bought := 0
	var refused := 0
	var spend := 0
	var items := 0
	var by := {}
	for i in TRIES:
		var got := ShopItems.basket(g, b, g.cash)
		if got.is_empty():
			continue
		if got[0].has("refused"):
			refused += 1
			continue
		bought += 1
		for pick in got:
			items += 1
			spend += int(pick["price"])
			by[pick["id"]] = int(by.get(pick["id"], 0)) + 1
	for k: String in by:
		by[k] = float(by[k]) / maxf(1.0, items)
	return [float(bought) / TRIES, float(refused) / TRIES, float(spend) / TRIES, by, float(items) / maxf(1.0, bought)]


func _favorite(by: Dictionary) -> String:
	var best := ""
	for k: String in by:
		if best == "" or float(by[k]) > float(by[best]):
			best = k
	return best


func _set_all(mult: float) -> void:
	for it: Dictionary in ShopItems.of("souvenir_shop"):
		Game.set_type_price(ShopItems.key("souvenir_shop", String(it["id"])), roundi(int(it["price"]) * mult))


func _run() -> void:
	Visitor.rng.seed = 1213
	var items := ShopItems.of("souvenir_shop")
	var ids := {}
	var fair_ok := true
	for it: Dictionary in items:
		ids[it["id"]] = true
		fair_ok = fair_ok and int(it["price"]) > 0
	_check(items.size() >= 5 and ids.size() == items.size() and fair_ok, "the Souvenir Shop sells %d items, each with a fair price" % items.size())
	_check(not Game.BUILDINGS["souvenir_shop"].has("price") and Game.fair_of("souvenir_shop") == 0, "the shop has no single price")
	var keys := Game.price_keys()
	_check(keys.has("souvenir_shop/plush") and keys.has("food_stand") and not keys.has("souvenir_shop"), "the price list has each item, not the shop")

	var b: Building = main._place_near("souvenir_shop", Game.map.entrance_cell + Vector2i(6, 6), 30)
	_check(b != null, "a Souvenir Shop is built")
	if b == null:
		return
	_check(b.price == 0 and b.is_priced(), "it charges nothing at the door and has prices")

	# Prices per item.
	Game.set_type_price("souvenir_shop/tshirt", 60)
	_check(Game.price_of("souvenir_shop/tshirt") == 60 and Game.price_of("souvenir_shop/plush") == Game.fair_of("souvenir_shop/plush") and b.price == 0, "an item's price is set on its own")
	_check(Game.price_day("souvenir_shop") == Game.day, "the books see the day an item's price changed")
	Game.set_type_price("souvenir_shop", 80)
	_check(Game.price_of("souvenir_shop/plush") == Game.fair_of("souvenir_shop/plush") * 2 and not Game.type_prices.has("souvenir_shop"), "a price for the whole shop moves onto its items")
	var old := {"souvenir_shop": 60, "food_stand": 30}
	var old_days := {"souvenir_shop": 4}
	ShopItems.migrate(old, old_days)
	_check(not old.has("souvenir_shop") and int(old["souvenir_shop/postcards"]) == roundi(Game.fair_of("souvenir_shop/postcards") * 1.5) and int(old["food_stand"]) == 30 and int(old_days.get("souvenir_shop/fossil", -1)) == 4,
		"an old save's shop price moves onto the items (x1.5)")
	var fair_old := {"souvenir_shop": 40}
	ShopItems.migrate(fair_old, {})
	_check(fair_old.is_empty(), "an old save at the fair price leaves every item at fair")
	_set_all(1.0)

	# Browsing: who buys what.
	var adult := _guest("Adult", "Local", 0.7, 600)
	var child := _guest("Child", "Local", 0.7, 600)
	var senior := _guest("Senior", "Local", 0.7, 600)
	var tourist := _guest("Adult", "Tourist", 0.7, 2000)
	var calm := _guest("Adult", "Local", 0.32, 600)
	var thrilled := _guest("Adult", "Local", 1.1, 600)
	var poor := _guest("Adult", "Local", 0.7, 110)
	var rows := {}
	for pair: Array in [["adult", adult], ["child", child], ["senior", senior], ["tourist", tourist], ["calm", calm], ["thrilled", thrilled], ["poor", poor]]:
		rows[pair[0]] = _stats(pair[1], b)
		var r: Array = rows[pair[0]]
		print("SHOP figures %-8s buys %2d%%  refused %2d%%  %.2f items a buyer  spend $%5.1f a guest who goes in  favorite %s" % [pair[0], roundi(float(r[0]) * 100.0), roundi(float(r[1]) * 100.0), float(r[4]), float(r[2]), _favorite(r[3])])
	var a: Array = rows["adult"]
	_check(float(a[0]) > 0.35 and float(a[0]) < 0.9, "at fair prices many guests buy, not all (%d%%)" % roundi(float(a[0]) * 100.0))
	_check(_favorite(rows["child"][3]) == "plush", "children go for the plush toy")
	var sen: Dictionary = rows["senior"][3]
	_check(float(sen.get("postcards", 0.0)) + float(sen.get("guide", 0.0)) > 0.5, "seniors buy postcards and field guides most")
	_check(float(rows["thrilled"][0]) > float(rows["calm"][0]) + 0.2, "excited guests buy more often")
	_check(float(rows["tourist"][2]) > float(a[2]), "tourists spend more")
	var poor_by: Dictionary = rows["poor"][3]
	_check(float(poor_by.get("fossil", 0.0)) < float((a[3] as Dictionary).get("fossil", 0.0)) * 0.6, "a guest short of money buys the dearest item less")
	if "taste" in adult:
		adult.set("taste", "learner")
		var learner := _stats(adult, b)
		_check(float((learner[3] as Dictionary).get("guide", 0.0)) > float((a[3] as Dictionary).get("guide", 0.0)), "learners buy more field guides")
		adult.set("taste", "")
	_set_all(2.0)
	var dear := _stats(adult, b)
	_set_all(0.5)
	var cheap := _stats(adult, b)
	_set_all(1.0)
	print("SHOP figures adult at half price buys %d%% ($%.1f), at fair %d%% ($%.1f), at double %d%% ($%.1f), refused %d%%" % [
		roundi(float(cheap[0]) * 100.0), float(cheap[2]), roundi(float(a[0]) * 100.0), float(a[2]), roundi(float(dear[0]) * 100.0), float(dear[2]), roundi(float(dear[1]) * 100.0)])
	_check(float(dear[0]) < float(a[0]) * 0.5 and float(dear[1]) > 0.2, "double prices sell far less and turn guests away")
	_check(float(cheap[0]) > float(a[0]), "half prices sell more")
	_check(float(a[2]) > float(dear[2]) and float(a[2]) > float(cheap[2]), "the fair prices take the most")
	for g: Visitor in [adult, child, senior, tourist, calm, thrilled, poor]:
		g.free()

	# The real flow: a party goes in, each browses.
	var lead := _guest("Adult", "Local", 0.7, 100000)
	Game.entities.add_child(lead)
	Game.visitors.append(lead)
	lead.position = Game.map.cell_center(Game.map.access_cells(b, "visitor")[0])
	var money0 := Game.money
	var takings0 := int(Game.finance_today.get("Souvenirs", 0))
	var cash0 := lead.cash
	var trips := 0
	var buyers := 0
	for i in 200:
		lead._bought_souvenir = false
		lead.state = Visitor.S.USE
		lead._goal_building = b
		lead._use = ""
		if not lead._begin_service(b, "souvenir"):
			continue
		trips += 1
		var before := b.customers
		lead._finish_wait()
		buyers += b.customers - before
		if i == 0:
			_check(lead._bought_souvenir, "a guest who went in does not come back")
	var spent := cash0 - lead.cash
	var sold := 0
	var took := 0
	for id: String in b.sold:
		sold += int((b.sold[id] as Array)[0])
		took += int((b.sold[id] as Array)[1])
	print("SHOP figures real flow: %d trips, %d bought (%d items), %d looked and left, %d put off by prices, $%d spent ($%.1f a trip)" % [trips, buyers, sold, b.looked, b.refusals, spent, float(spent) / maxf(1.0, trips)])
	_check(trips == 200 and buyers > 40 and buyers < 190, "in the real flow some buy and some don't (%d of %d)" % [buyers, trips])
	_check(sold > buyers and sold < buyers * ShopItems.MOST, "some buy more than one thing (%d items, %d buyers)" % [sold, buyers])
	_check(took == spent and b.revenue == spent and b.customers_today() == buyers, "the books count each item sold and its takings")
	_check(int(Game.finance_today.get("Souvenirs", 0)) - takings0 == spent and Game.money - money0 == spent, "the takings go to Souvenirs")
	_check(b.looked + b.refusals + buyers == trips, "every guest who went in bought, looked or was put off")

	# Saving.
	Game.set_type_price("souvenir_shop/guide", 55)
	var d: Dictionary = JSON.parse_string(JSON.stringify(b.to_dict()))
	var copy := Building.new()
	copy.type = b.type
	copy.data = b.data
	copy.load_dict(d)
	var same := copy.sold.size() == b.sold.size()
	for id: String in b.sold:
		same = same and str(copy.sold.get(id)) == str(b.sold[id])
	_check(same and copy.looked == b.looked and copy.sold_today("plush") == b.sold_today("plush") and copy.price == 0, "the shop's item books are saved")
	b.close_day()
	_check(b.sold_today("plush") == 0 and b.looked_today() == 0, "a new day starts the item counts afresh")
	copy.free()
	var gd: Dictionary = JSON.parse_string(JSON.stringify(Game.to_dict()))
	Game.set_type_price("souvenir_shop/guide", 40)
	Game.from_dict(gd)
	_check(Game.price_of("souvenir_shop/guide") == 55, "item prices are saved")
	_set_all(1.0)
