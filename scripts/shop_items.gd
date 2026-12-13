class_name ShopItems
## Shops that sell a range of items (Matt, 2026-12-13: "several items at
## various prices, and not every guest who enters buys"). A building type
## lists them under `"items"` in Game.BUILDINGS; the Souvenir Shop is the one
## that does. Each item has an id, a name, the price guests think fair
## (`"price"`) and who it appeals to (`"age"`: child, adult, senior; `"taste"`:
## extra for a guest's Taste; `"tourist"`: extra for tourists).
##
## The player prices each item for every shop of the type, in the same price
## table as every other shop: Game.price_of / Game.set_type_price with the key
## "type/item" (`key`). The shop itself has no single price (`Building.price`
## is 0), so guests are not put off before they go in: they browse.
##
## In the shop (`choose`, Visitor._browse) each member of the party looks
## around and buys one thing or nothing, paid from the party's purse:
##   - Mood: the chance he is in a mood to buy at all. More the more excited
##     he is, more for tourists and children.
##   - What he likes: each item's appeal for his age group, taste and origin.
##   - What he will pay: an item above his limit (Visitor.price_limit at the
##     item's fair price: how well off and how happy he is, the mascot) is
##     out, and so is one the purse cannot cover. Below fair an item tempts
##     more, above it less (`_fit`), and a dear item tempts less when it would
##     take a big share of what is left in the purse (`_reach`).
##   - His odds of buying are his mood times how tempting what he likes is
##     (less as items are priced out, more when they are cheap). He picks
##     among those by appeal times temptation.
##   - Having bought, he may pick up another thing (`another`): more likely
##     the more in the mood he is, up to `MOST` items.
##   - Leaving empty-handed because of the prices counts as a refusal in the
##     shop's books and leaves the price gripe; leaving because nothing caught
##     his eye counts him as a looker (`Building.looked`).
## These figures are ours (2026-12-13), not Matt's.

const SEP := "/"
## Before items, the whole shop had one price: these were those fair prices.
## A save that priced the shop is moved onto its items by the same ratio (`migrate`).
const OLD_FAIR := {"souvenir_shop": 40}
## Mood to buy: at excitement 0.3 and at 1.1 or more, before the extras.
const MOOD_LOW := 0.45
const MOOD_HIGH := 0.9
const MOOD_TOURIST := 0.1
const MOOD_CHILD := 0.1
const MOOD_MAX := 0.95
## Odds of buying stop here, however cheap.
const ODDS_MAX := 0.97
## Having bought, the odds of another item: this times his mood. At most `MOST` items.
const ANOTHER := 0.35
const MOST := 3


## The items a building type sells (empty for most).
static func of(type: String) -> Array:
	return Game.BUILDINGS[type].get("items", []) if Game.BUILDINGS.has(type) else []


static func has_items(type: String) -> bool:
	return not of(type).is_empty()


## The price key of one item ("souvenir_shop/plush").
static func key(type: String, id: String) -> String:
	return type + SEP + id


static func is_item_key(k: String) -> bool:
	return k.contains(SEP)


## The building type of a price key (an item's shop, or the key itself).
static func type_of(k: String) -> String:
	return k.get_slice(SEP, 0)


## The item a price key names (empty if none).
static func item(k: String) -> Dictionary:
	if not is_item_key(k):
		return {}
	var id := k.get_slice(SEP, 1)
	for it: Dictionary in of(type_of(k)):
		if String(it["id"]) == id:
			return it
	return {}


static func fair(k: String) -> int:
	return int(item(k).get("price", 0))


## What the player sees: the plush toy is the mascot when the park has one.
static func name_of(it: Dictionary) -> String:
	if String(it["id"]) == "plush" and Game.marketing != null and Game.marketing.mascot != "":
		return "Plush %s" % String(Game.SPECIES[Game.marketing.mascot]["name"])
	return String(it["name"])


## The lowest and highest price of a type's items.
static func price_range(type: String) -> Vector2i:
	var r := Vector2i(1 << 30, 0)
	for it: Dictionary in of(type):
		var p := Game.price_of(key(type, String(it["id"])))
		r = Vector2i(mini(r.x, p), maxi(r.y, p))
	return r if r.y > 0 else Vector2i.ZERO


## How much `v` likes an item (0: not at all).
static func appeal(v: Visitor, it: Dictionary) -> float:
	var ages: Array = it.get("age", [1.0, 1.0, 1.0])
	var a := float(ages[0 if v.age_group == "Child" else (2 if v.age_group == "Senior" else 1)])
	if v.origin == "Tourist":
		a += float(it.get("tourist", 0.0))
	var taste: Variant = v.get("taste")
	if taste is String and taste != "":
		a += float((it.get("taste", {}) as Dictionary).get(taste, 0.0))
	return maxf(0.0, a)


## How much `v` is in a mood to buy anything.
static func mood(v: Visitor) -> float:
	var m := lerpf(MOOD_LOW, MOOD_HIGH, clampf((v.excitement - 0.3) / 0.8, 0.0, 1.0))
	if v.origin == "Tourist" and v.age_group != "Child":
		m += MOOD_TOURIST
	if v.age_group == "Child":
		m += MOOD_CHILD
	return minf(MOOD_MAX, m)


## How tempting a price is against fair: more below it, less above.
static func _fit(price: int, fair_price: int) -> float:
	return clampf(1.5 - 0.5 * float(price) / maxf(1.0, fair_price), 0.3, 1.25)


## A dear item tempts less when it would take a big share of the purse.
static func _reach(price: int, purse: int) -> float:
	return clampf(float(purse) / maxf(1.0, price * 5.0), 0.25, 1.0)


## Having bought, the odds that `v` picks up another thing.
static func another(v: Visitor) -> float:
	return ANOTHER * mood(v)


## What `v` does in shop `b` with `purse` to spend (the party's).
## Returns {"id", "price"} for what he buys, {"refused": true} when the
## prices sent him away, or {} when nothing caught his eye. `got`: items he
## has already picked up this visit (he wants another thing), which he
## leaves, and a further item is only weighed, never blamed on the prices.
static func choose(v: Visitor, b: Building, purse: int, got := {}) -> Dictionary:
	var rng := Visitor.rng
	var liked := 0.0    # appeal of all he likes
	var tempted := 0.0  # of that, what the prices and his purse leave tempting
	var priced_out := false
	var picks: Array[Array] = []   # [weight, id, price]
	for it: Dictionary in of(b.type):
		var a := appeal(v, it)
		if a <= 0.0:
			continue
		liked += a
		var id := String(it["id"])
		if got.has(id):
			continue
		var price := Game.price_of(key(b.type, id))
		var fair_price := int(it["price"])
		if price > v.price_limit(b, fair_price):
			priced_out = true
			continue
		if price > purse:
			continue
		var w := a * _fit(price, fair_price) * _reach(price, purse)
		tempted += w
		picks.append([w, id, price])
	if liked <= 0.0 or picks.is_empty():
		return {"refused": true} if priced_out and got.is_empty() else {}
	var cover := tempted / liked
	var m := mood(v)
	var odds := minf(ODDS_MAX, m * cover)
	if not got.is_empty():
		odds = 1.0   # the odds of another thing were rolled already (`another`)
	if rng.randf() >= odds:
		# Not buying. The prices are to blame for the share of the time he
		# would have bought had nothing been priced out or dear.
		var lost := m - odds
		if priced_out and lost > 0.0 and rng.randf() * maxf(0.001, 1.0 - odds) < lost:
			return {"refused": true}
		return {}
	var total := 0.0
	for p: Array in picks:
		total += float(p[0])
	var roll := rng.randf() * total
	for p: Array in picks:
		roll -= float(p[0])
		if roll <= 0.0:
			return {"id": p[1], "price": p[2]}
	var last: Array = picks[-1]
	return {"id": last[1], "price": last[2]}


## Everything `v` buys in shop `b` from `purse`: [{"id", "price"}, ...], or
## nothing (empty), or [{"refused": true}] when the prices sent him away.
static func basket(v: Visitor, b: Building, purse: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pick := choose(v, b, purse)
	if pick.has("refused"):
		out.append(pick)
		return out
	var got := {}
	var left := purse
	while not pick.is_empty():
		out.append(pick)
		got[pick["id"]] = true
		left -= int(pick["price"])
		if got.size() >= MOST or Visitor.rng.randf() >= another(v):
			break
		pick = choose(v, b, left, got)
	return out


## Every price key: building types with a price, and each item of a type
## that sells items, right after it (Game.price_keys).
static func price_keys() -> Array[String]:
	var out: Array[String] = []
	for t: String in Game.BUILDINGS:
		if int(Game.BUILDINGS[t].get("price", 0)) > 0:
			out.append(t)
		for it: Dictionary in of(t):
			out.append(key(t, String(it["id"])))
	return out


## A save from before items priced the whole shop (`OLD_FAIR`): its price
## moves onto every item, as far from fair as the player had set it.
static func migrate(prices: Dictionary, days: Dictionary) -> void:
	for t: String in OLD_FAIR:
		if not prices.has(t):
			continue
		var ratio := float(prices[t]) / float(OLD_FAIR[t])
		prices.erase(t)
		if absf(ratio - 1.0) > 0.01:
			for it: Dictionary in of(t):
				var fair_price := int(it["price"])
				prices[key(t, String(it["id"]))] = maxi(0, roundi(fair_price * ratio))
		if days.has(t):
			for it: Dictionary in of(t):
				days[key(t, String(it["id"]))] = days[t]
			days.erase(t)
