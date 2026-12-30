extends "res://tools/check_system.gd"
## 北伐野战掉落。逐字节验证边界和旧表，再用当前巡逻队、装备与存档流程验证。
const Battle = preload("res://game/battle/battle.gd")
const Six = preload("res://game/story/chapter_six.gd")
const TOP := [33, 62, 67, 71, 60, 43, 73, 74]


class Probe:
	extends "res://game/battle/battle.gd"
	var rolls := []

	func rand(n: int) -> int:
		return super.rand(n) if rolls.is_empty() else rolls.pop_front() % n


func check_limits():
	var b := Probe.new()
	b.start(party, -1, 0)
	b.jp_orders = false
	b.ended = "win"
	var officer: int = party.db.patrols[6][0]
	b.sides[1] = [{"id": officer, "hp": 0}, {"id": 252, "hp": 0}]
	# 队首可补发时若后排先有正常战利品，仍发原表的布服。
	b.rolls = [21, 0, 0]
	check(b._roll_drop_item() == 36 and b.rolls.is_empty(), "original rear drop takes priority")
	for k in [officer, 252, 254, 255]:
		b.sides[1][0].id = k
		var counts := {}
		for ticket in range(21, 256):
			b.rolls = [ticket, 255]
			var item := b._roll_drop_item()
			check(not item or item in TOP, "no unrelated gear")
			counts[item] = counts.get(item, 0) + 1
		for item in TOP:
			check(counts.get(item, 0) == (6 if k == officer else 1), "weight %d/%d" % [k, item])
	for fixed in [-4, -3, -2, 0, 21, 50, 79, 96, 112, 123, 124, 127]:
		b.fixed = fixed
		b.rolls = [21, 255]
		check(b._roll_drop_item() == 0, "fixed battle %d" % fixed)
	b.fixed = -1
	for chapter in range(1, 7):
		party.state.chapter = chapter
		for stage in [
			-1, Six.Step.PANGTONG, Six.Step.HANZHONG, Six.Step.BEIFA, Six.Step.LAST, Six.Step.COMPLETE
		]:
			if stage < 0:
				party.state.flags.erase("chapter_six")
			else:
				party.state.flags.chapter_six = stage
			b.rolls = [21, 255]
			var enabled: bool = chapter == 6 and stage >= Six.Step.BEIFA
			check(b._roll_drop_item() == (33 if enabled else 0), "chapter %d step %d" % [chapter, stage])
	b.jp_orders = true
	b.rolls = [21, 255]
	check(b._roll_drop_item() == 0, "JP comparison mode")
	b.jp_orders = false
	for outcome in ["lose", "escape", "baima", "passage", "petition"]:
		b.ended = outcome
		b.done = false
		b.rolls = [21, 255]
		var before: Dictionary = party.state.duplicate(true)
		b.finish()
		check(party.state == before and b.rolls.size() == 2, "no loot on " + outcome)


func check_stock():
	party.state.flags.chapter_six = Six.Step.BEIFA
	for id in party.state.order:
		party.bag(id).clear()
		while party.used_slots(id) < party.LIMIT:
			party.bag(id).append([84, 9, false])
	var b := Probe.new()
	b.jp_orders = false
	b.xp_mult = 0
	var before: Dictionary = party.state.members.duplicate(true)
	for k in TOP + TOP:
		b.start(party, -1, 0)
		for u in b.sides[1]:
			u.hp = 0
		b._check_defeat()
		b.rolls = [21 + TOP.find(k), 255, 255, 255, 255]
		b.finish()
		var after: Dictionary = party.state.duplicate(true)
		b.finish()
		check(b.result.count("获得") == 1 and b.result.ends_with(party.item(k).name), "reward " + str(k))
		check(party.state == after, "finish only once")
		b.rolls.clear()
	check(before == party.state.members, "no autoequip or bag changes")
	check(not party.state.flags.get("halberd", false), "no quest flag for a random halberd")
	check(field.records.write(9), "save full bags: " + field.records.save_error)
	# 北伐掉落也要保留在本档的领取记录中。
	check(field.records.read(9).state.flags.get("li_guang_bow_received", false), "remember Li Guang bow drop")
	check(field.records.restore(9), "reload full bags")
	for k in TOP:
		check(party.state.armory.has([k, 2, false]), "two wins, two pieces " + str(k))
	# 北伐时刘备留守，读档时会交回行装。用当前在队的武将核对穿戴和辎重数量。
	var wearer: int = party.leader()
	party.equip_stock(wearer, 43)
	check(party.worn(wearer, 1) == 43 and party.state.armory.has([43, 1, false]), "equip one spare")
	check(field.records.write(9), "save after equip: " + field.records.save_error)
	check(field.records.restore(9), "reload after equip")
	check(party.worn(wearer, 1) == 43 and party.state.armory.has([43, 1, false]), "no duplicate on load")


func sample():
	var b := Battle.new()
	b.start(party, -1, 0)
	b.ended = "win"
	party.rng.seed = 20261226
	var kept := true
	var counts := {}
	for land in [0, 1, 3]:
		b.terrain = land
		var hits := 0
		var original := 0
		for i in 40000:
			b.sides[1].clear()
			for id in b.patrol():
				b.sides[1].append({"id": id, "hp": 0})
			var start: int = party.rng.state
			b.jp_orders = true
			var old := b._roll_drop_item()
			var end: int = party.rng.state
			party.rng.state = start
			b.jp_orders = false
			var item := b._roll_drop_item()
			kept = kept and party.rng.state == end and (item == old or (not old and item in TOP))
			if old in TOP:
				original += 1
			if item in TOP:
				hits += 1
				counts[item] = counts.get(item, 0) + 1
		print("PATROL land=", land, " wins=40000 original=", original, " top=", hits)
		check(hits >= 2000 and hits <= 2700, "rate for terrain " + str(land))
	check(kept, "original drops and RNG unchanged")
	check(counts.size() == TOP.size(), "all eight pieces reachable")
	print("TOP GEAR ", counts)


func run():
	AudioServer.set_bus_mute(0, true)
	load_game()
	ui.change(ui.Mode.FIELD)
	party.reset()
	field.update_walk()
	field.encounters = false
	party.state.chapter = 6
	party.state.flags.chapter_six = Six.Step.BEIFA
	app.open_map(app.by_code["00"])
	app.place_test(203, 144)
	check_limits()
	check_stock()
	sample()
	print("LATE LOOT checks=", checks, " failures=", failed)
	app.queue_free()
	await process_frame
	await process_frame
	quit(int(failed > 0))
