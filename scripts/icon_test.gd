class_name IconTest
extends Node
## --demo --icontest: every item the build menu offers (park and reserve) has
## a picture (BuildIcons), the flyout's buttons carry it, and the hover card
## says what the old tooltip said: price, upkeep, size and where it may stand.

var main: Node
var _frame := 0


func _init(m: Node) -> void:
	main = m


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 30:
		return
	var fails: Array[String] = []
	var missing := BuildIcons.missing()
	if not missing.is_empty():
		fails.append("no picture for %s (run --bakeicons)" % ", ".join(missing))
	var hud: Hud = main.hud
	for cats: Array in [hud._make_categories(), hud._reserve_categories()]:
		for cat: Array in cats:
			for e: Array in cat[1]:
				var id := BuildIcons.icon_id(String(e[1]), String(e[2]))
				if id.is_empty() or BuildIcons.texture(id) == null:
					fails.append("%s has no picture" % e[0])
				var facts := Hud.card_facts(e)
				if String(facts["text"]).is_empty():
					fails.append("%s: card has no text" % e[0])
				if String(facts["text"]).contains(";"):
					fails.append("%s: semicolon in card text" % e[0])
	var rest: Dictionary = Hud.card_facts(["Restaurant", "building", "restaurant", 7000, Game.BUILDINGS["restaurant"]["desc"]])
	var chips := ""
	for c: Array in rest["chips"]:
		chips += String(c[0]) + "|"
	if not chips.contains("$7,000") or not chips.contains("$1,200 a day") or not chips.contains(" x "):
		fails.append("restaurant chips: " + chips)
	if (rest["needs"] as Array).is_empty() or String(rest["needs"][0][0]) != "Must touch a path" or String(rest["text"]).contains("Must touch"):
		fails.append("restaurant needs: %s / %s" % [rest["needs"], rest["text"]])
	# The flyout's buttons wear their pictures, and pointing shows the card.
	main.build_tool.set_tool("building", "restaurant")
	await get_tree().process_frame
	var with_icon := 0
	for item: Array in hud._item_buttons:
		if (item[0] as Button).icon != null:
			with_icon += 1
	if with_icon != hud._item_buttons.size() or with_icon == 0:
		fails.append("%d of %d buttons have a picture" % [with_icon, hud._item_buttons.size()])
	hud.card_for_tool()
	if hud._card == null:
		fails.append("no hover card")
	hud._hide_card()
	for f in fails:
		print("ICONTEST FAIL ", f)
	print("ICONTEST %s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)
