extends "res://tools/support/play_story.gd"
## 从普通通关存档出发。路线选择和菜单操作使用独立随机数，不调整游戏原有判定。
var dice := RandomNumberGenerator.new()
var frequency := 81
var different := false
var backtrack := false
var logs := {"paths": 0, "returns": 0, "reloads": 0, "menus": 0, "orders": 0, "switches": 0}
var last_op := 0
var previous_map := ""
var previous := Vector2i(-1, -1)
var watch := -999
var witnessed := false
var written_slots := {}
var deep := false
# 仅在显式检查地图衔接时给后期常规战指定胜果。伏击、撤退、降雨和落雷仍走原来的操作。
const LINK_WINS := [81, 90, 98, 100, 107, 108, 109, 110, 111, 114, 117, 118, 119, 120, 121, 122, 124, 123]
var supplied: Array[int] = []


func launch():
	super.launch()
	dice.seed = opt_number("--flavor=", 7427)
	frequency = maxi(1, opt_number("--every=", 81))
	different = "--routes" in opts
	backtrack = "--turns" in opts
	deep = "--deep" in opts
	if deep:
		logs.merge({"confirmed": 0, "reordered_load": 0, "formed": 0, "advised": 0, "office": 0})
	print("VARIANT ", dice.seed, " every=", frequency, " paths=", different, " detours=", backtrack)


func load_game(slot: int):
	super.load_game(slot)
	# 默认延续原来的随机序列。另测读档后的不同遭遇时才指定新序列。
	var trial := opt_number("--resume-seed=", -1)
	if not stop and trial >= 0:
		army.rng.seed = trial
		print("RESUMED checkpoint=", slot, " seed=", trial)


func route_order() -> Array:
	if not different:
		return DIRS
	var order := DIRS.duplicate()
	for i in [3, 2, 1]:
		var target := dice.randi_range(0, i)
		var value = order[target]
		order[target] = order[i]
		order[i] = value
	if order != DIRS:
		logs.paths += 1
	return order


func snapshot() -> Dictionary:
	var data := {"map": c.code, "stage": c.step, "at": cell(), "party": {}}
	for k in [
		"level",
		"xp",
		"gold",
		"spent",
		"tp",
		"store",
		"armory",
		"key_items",
		"chapter",
		"order",
		"reserve",
		"form",
		"advisor",
		"steps",
		"antidote",
		"smoke",
		"smoke_source",
		"march_slots"
	]:
		data[k] = f.s.get(k)
	for id in f.s.order + f.s.reserve:
		if not f.s.members.has(str(id)):
			continue
		data.party[id] = [army.member(id).hp, army.loadout(id), army.bag(id)]
	return data.duplicate(true)


func menu_close():
	for i in 16:
		if stop or not busy():
			return
		if ui.mode == ui.Mode.TALK:
			pages()
		else:
			key(KEY_X)
	check(false, "back to field " + info())


func resume_slot():
	var folder: String = f.records.folder
	f.records.folder = "user://free_route_slots"
	var i := dice.randi_range(0, 2)
	f.open_commands()
	select(5)
	var existed: bool = f.records.exists(i + 1)
	select(i)
	if not stop and existed:
		# 行军直接存入空格，仅覆盖时询问。重复运行仍按原先的顺序掷骰。
		check(
			f.current.id == "confirm" and f.current.rows == ["取消", "确定"] and f.current.pos == 0,
			"overwrite question"
		)
		if written_slots.has(i) and dice.randi() % 2:
			select(0)
			check(f.current.id == "slots" and f.current.pos == i, "decline overwrite")
			select(i)
		select(1)
	elif not stop:
		check(f.current.id == "slots" and f.current.pos == i, "empty slot saved directly")
	if stop:
		return
	check(f.records.exists(i + 1) and not f.records.save_error, "save slot " + f.records.save_error)
	written_slots[i] = true
	menu_close()
	if stop:
		return
	f.open_commands()
	select(6)
	select(i)
	if stop:
		return
	check(f.current.id == "confirm" and not "备份" in f.current.title, "load question " + f.info)
	if dice.randi() % 2:
		key(KEY_X)
		select(i)
	# 这条同步路线不让出游戏帧。等工作线程完成当前地图后再确认，
	# 读档中的等待、取消和重试由 check_loading 单独覆盖。
	var key_name: String = app.maps[app.by_code[c.code]].key
	var deadline := Time.get_ticks_msec() + 30000
	while app.map_library.preparing(key_name):
		if Time.get_ticks_msec() > deadline:
			check(false, "timeout preparing " + key_name)
			return
		OS.delay_msec(1)
	select(1)
	f.records.folder = folder
	check(not busy(), "resume " + f.info)
	logs.reloads += 1


func complete_order(ids: Array):
	f.open_commands()
	select(1)
	select(0)
	for id in ids:
		if stop or id == army.LADY:
			continue
		check(f.current.id == "order" and id in f.current.extra.waiting, "order entry " + str(id))
		if not stop:
			select(f.current.extra.waiting.find(id))
	if stop:
		return
	key(KEY_X if dice.randi() % 2 else KEY_Z)
	check(not busy() and f.s.order == ids, "confirmed field order " + str(ids))


func exercise_order(ids: Array):
	var before := snapshot()
	var swap := ids.duplicate()
	var a := dice.randi_range(0, ids.size() - 1)
	var b := (a + dice.randi_range(1, ids.size() - 1)) % ids.size()
	swap[a] = ids[b]
	swap[b] = ids[a]
	if army.LADY in before.order:
		swap.insert(before.order.find(army.LADY), army.LADY)
	complete_order(swap)
	if stop:
		return
	logs.confirmed += 1
	logs.formed += int(before.form > 0)
	logs.advised += int(before.advisor > 0)
	if dice.randi() % 3 == 0:
		resume_slot()
		logs.reordered_load += 1
	if stop:
		return
	var expected := before.duplicate(true)
	expected.order = swap
	check(snapshot() == expected, "only marching order changes on confirm/reload " + info())
	if not stop:
		complete_order(before.order)


func transfer_officer(selection: int, id: int):
	if not deep or stop:
		super.transfer_officer(selection, id)
		return
	var before := snapshot()
	facing(U)
	action()
	check(c.code == "S41-2" and f.current.get("title") == "编成所", "visit open office")
	select(selection)
	check(f.current.get("id") == "members", "office officer list")
	menu_close()
	check(snapshot() == before, "office cancel changes nothing")
	super.transfer_officer(selection, id)
	if stop:
		return
	var expected: int = 0 if selection == 2 and id == before.advisor else before.advisor
	check(f.s.advisor == expected and f.s.form == before.form, "office keeps adviser and formation")
	var after := snapshot()
	resume_slot()
	check(snapshot() == after, "office changes persist after save/load")
	logs.office += 1


func visit_order():
	var ids: Array = f.s.order.filter(func(n): return n != army.LADY)
	f.open_commands()
	select(1)
	select(0)
	if ids.size() > 1:
		for i in dice.randi_range(1, ids.size() - 1):
			select(dice.randi_range(0, f.current.rows.size() - 1))
		if dice.randi() % 2:
			key(KEY_X)
	menu_close()
	logs.orders += 1
	if deep and ids.size() > 1 and not stop:
		exercise_order(ids)


func inspect_menu():
	f.open_commands()
	var choices := [0, 2, 3]
	var which: int = choices[dice.randi_range(0, choices.size() - 1)]
	select(which)
	if stop:
		return
	if f.current.id in ["members", "packs"] and not f.current.rows.is_empty():
		select(dice.randi_range(0, f.current.rows.size() - 1))
		for i in dice.randi_range(1, 4):
			key([KEY_UP, KEY_DOWN, KEY_PAGEDOWN, KEY_PAGEUP][dice.randi_range(0, 3)])
	menu_close()
	logs.menus += 1


func activity():
	var old := snapshot()
	var r := dice.randi_range(0, 9)
	if r < 4:
		resume_slot()
	elif r < 7:
		visit_order()
	elif r == 7:
		f.chinese.toggle()
		inspect_menu()
		f.chinese.toggle()
		logs.switches += 1
	else:
		inspect_menu()
	if stop:
		return
	check_field()
	var after := snapshot()
	for k in old:
		if old[k] != after[k]:
			print("CHANGED ", k, " ", str(old[k]).left(280), " -> ", str(after[k]).left(280))
			check(false, "state change after menu %d: %s" % [r, k])
	check(app.pos == app.dest, "stationary after menu")


func can_stop() -> bool:
	return (
		not stop
		and not busy()
		and ui.mode == ui.Mode.FIELD
		and app.pos == app.dest
		and not c.ferry.canal.riding
		and not c.ferry.canal.gathering
		and not f.combat
		and not f.s.order.is_empty()
	)


# 街亭撤退只让队伍走过该格。折回再入仍要交战，不能当成下一拨守军。
func detour_step(d: Vector2i):
	var next := cell() + d
	var guard: int = c.FieldEvents.encounter(c.chapter, c.step, c.code, next, f.s.flags)
	super.walk(d)
	if stop or guard < 101 or guard > 105:
		return
	if f.combat or ui.mode in [ui.Mode.ENCOUNTER, ui.Mode.SIEGE]:
		fight(guard)
		if stop:
			return
		check(
			f.fight.ended == "escape" and not f.s.flags.get("done_%d" % guard, false),
			"Jieting detour keeps the guards"
		)
		print("GUARD RETURN ", guard, " ", next, " ", cell())


func walk(d: Vector2i):
	if stop:
		return
	var old_map: String = c.code
	var start := cell()
	var rev := previous - start
	if (
		backtrack
		and previous_map == old_map
		and rev.length_squared() == 1
		and c.code != "56"
		and can_stop()
		and dice.randi() % 71 == 0
	):
		var point := Vector2(previous) * 16. + Vector2(8, 8)
		if (
			app.valid(point)
			and app.grid.get_pixelv(previous).g8 < 8
			and not app.doors.has(previous + Vector2i(app.people.origin))
			and not app.people.occupied(point)
		):
			detour_step(rev)
			if not can_stop() or c.code != old_map:
				return
			if cell() == previous:
				detour_step(-rev)
				logs.returns += 1
				if not can_stop() or c.code != old_map or cell() != start:
					return
	previous_map = old_map
	previous = start
	super.walk(d)
	if not can_stop():
		return
	if (
		steps > last_op + 4
		and (dice.randi() % frequency == 0 or (old_map != c.code and dice.randi() % 4 == 0))
	):
		last_op = steps
		activity()


func checkpoint(slot: int):
	if "--field-links" in opts:
		print("SCRIPTED RESULTS THROUGH ", slot, " ", supplied)
	print("FREESTYLE ", slot, " ", logs)
	super.checkpoint(slot)


func combat_turn(group: int):
	if "--field-links" in opts and group in LINK_WINS and f.current.id == "battle" and not f.fight.ended:
		check(group == f.fight.fixed and not group in supplied, "unique battle for route check %d" % group)
		if stop:
			return
		supplied.append(group)
		trace("supplied_result", [group, "win"], true)
		for enemy in f.fight.sides[1]:
			f.fight.set_hp(enemy, 0)
		f.fight._check_defeat()
		check(f.fight.ended == "win", "route result %d" % group)
		f.settle()
		return
	if f.current.id != "result" or f.fight.ended != "lose" or group != watch:
		super.combat_turn(group)
		return
	var id: int = f.s.flags.recovery
	var point: Dictionary = c.recovery.db.points[id]
	var flag := "done_%d" % group
	var gold: int = f.s.gold
	key()
	pages()
	here("败战 %d 复归 %d" % [group, id])
	check(c.code == point.room and cell() == Vector2i(point.at[0], point.at[1]), "revival point")
	check(not f.s.flags.get(flag, false) and f.s.gold == gold, "defeat flag and gold")
	check(not army.active().is_empty(), "party able to move")
	if stop:
		return
	resume_slot()
	if stop:
		return
	match c.code:
		"R45-20":
			go(9, 15)
		"6F":
			go(8, 14)
			if c.code == "6F":
				walk(D)
		_:
			go(7, 30)
	check(c.code == point.town, "exit recovery room")
	if not stop:
		print("RECOVERY ", group, " ", id, " ", point.room, " -> ", c.code, " ", cell())
		witnessed = true
		stop = true


func run():
	if "--legacy-ma" in opts:
		launch()
		pages()
		f.records.folder = "user://legacy_ma"
		# 按玩家实际操作从标题读档，检查旧场景对白是否被正确关闭。
		ui.home()
		key(KEY_DOWN)
		key()
		check(f.current.get("id") == "slots" and f.home_load, "open title load menu")
		select(1)
		check(f.current.get("id") == "confirm", "confirm old Ma household save")
		select(1)
		check(
			ui.mode == ui.Mode.FIELD and not ui.box.visible and f.saved_slot == 2,
			"read old Ma household save"
		)
		check(c.code == "R47-8" and cell().y <= 11 and app.people.cue == "ma_open", "behind students")
		greet(82)
		greet(83)
		check(f.s.flags.get("met_ma", false), "spoke with Ma Liang")
		go(9, 14)
		walk(D)
		city("P49-9")
		go(23, 30)
		city("00")
		print("MA OLD SLOT ", stage(), " checks=", checks, " status=", "FAIL" if stop else "PASS")
		quit(int(stop))
		return
	watch = opt_number("--observe=", -999)
	if watch == -999:
		super.run()
		return
	launch()
	var first := opt_number("--from=", 1)
	if first > 1:
		load_game(first - 1)
	for part in range(first, opt_number("--to=", first) + 1):
		if stop:
			break
		segment = part
		pathlog = FileAccess.open(DIR + "watch%d.jsonl" % part, FileAccess.WRITE)
		call("part%d" % part)
		if not stop:
			checkpoint(part)
		pathlog.close()
		pathlog = null
	print("OBSERVED ", watch, " checks=", checks, " ", logs, " status=", "PASS" if witnessed else "FAIL")
	quit(int(not witnessed))
