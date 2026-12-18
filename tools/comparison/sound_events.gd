# reference.py --probe tools/comparison/sound_events.gd --method _brush_test
# --marker "CUE PROBE PASS" -- --brushtest --cells=128 --speed=0
	if _frame != 10:
		return
	Audio.start()
	assert(Audio.enabled and Game.events != null)
	Audio._now = 20
	Audio._cooldown.clear()
	Audio._last_money = Game.money
	var receipts: Array[String] = []
	for entry: Array in [[0,1499,1],[0,1500,1],[1,1500,1],[2,1500,1],[2,-999,1],[2,-1000,1],[2.99,-1000,1],[3,-1000,1],[4,1500,0],[5,0,1]]:
		Game.speed = float(entry[2])
		Audio._pending_ui = ""
		Game.money += int(entry[1])
		Audio._now = 20.0 + float(entry[0])
		Audio._watch_money()
		receipts.append(Audio._pending_ui)
	print("CUES receipts=", receipts)
	assert(receipts == ["","ui_coins_in","","ui_coins_in","","ui_coins_out","","ui_coins_out","",""])
	var messages: Array[String] = []
	for entry: Array in [[0,"Can't place","warn"],[0,"Bad path","warn"],[1,"Bad path","warn"],[1,"Escape","alert"],[3.99,"Escape","alert"],[4,"Escape","alert"],[4,"Objective complete","good"]]:
		Audio._now = 30.0 + float(entry[0])
		Audio._pending_ui = ""
		Audio._on_message(str(entry[1]),str(entry[2]))
		messages.append(Audio._pending_ui)
	print("CUES messages=", messages)
	assert(messages == ["ui_deny","","msg_warn","msg_alert","","msg_alert","msg_objective"])
	Audio.ui("msg_alert")
	Audio.ui("ui_coins_in")
	assert(Audio._pending_ui == "msg_alert")
	var first := int(Audio.stats.get("thunder",0))
	var nearby := 0
	Audio._rng.seed = 142731
	for strike: int in 64:
		Audio._flash = 0.0
		Game.events.flash = 1
		Audio._thunder(0)
		var delay: float = Audio._thunder_at - Audio._now
		assert(delay >= 0.2 and delay <= 3.5)
		assert(Audio._thunder_near == (delay < 1.2))
		if Audio._thunder_near:
			nearby += 1
		Audio._now = Audio._thunder_at - 0.001
		Audio._thunder(0)
		assert(Audio.stats.get("thunder",0) == first+strike)
		Audio._now = Audio._thunder_at
		Audio._thunder(0)
		assert(Audio.stats.get("thunder",0) == first+strike+1)
	Audio._hushed = false
	Audio._flash = 0.0
	Audio._thunder(0)
	assert(Audio._thunder_at > 0)
	Audio._hush(0.1)
	assert(Audio._thunder_at <= 0)
	print("CUES thunder near=", nearby, " far=", 64-nearby)
	print("CUE PROBE PASS")
	get_tree().quit()
