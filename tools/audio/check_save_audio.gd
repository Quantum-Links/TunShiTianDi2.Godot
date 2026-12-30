extends "res://tools/check_system.gd"
## 行军菜单和役所共用写档反馈。用两套音效检查新建、覆盖、取消与失败，只写临时存档。


func gamepad_confirm():
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	for pressed in [true, false]:
		button.pressed = pressed
		app._input(button)


func touch_confirm():
	var finger := InputEventScreenTouch.new()
	finger.position = ui.touch._center(ui.touch._keys[ui.touch.A])
	for pressed in [true, false]:
		finger.pressed = pressed
		app._input(finger)


func expect_sound(action: Callable, id: int, label: String):
	var fx = app.sfx
	var index: int = fx._turn
	action.call()
	check(fx._turn == (index + 1) % fx.VOICES, "one sound: " + label)
	var voice: AudioStreamPlayer = fx.players[index]
	check(voice.playing and voice.bus == &"SFX" and voice.stream == fx.clip(id), "clip: " + label)


func exercise(slot: int, accept: Callable):
	var fx = app.sfx
	var record: String = field.records.path(slot)
	field.current.pos = slot - 1
	field.s.gold = slot * 100
	check(not field.records.exists(slot), "fresh slot")
	expect_sound(accept, 0x36, "first save")
	check(field.info.contains("已保存到") and field.records.read(slot).state.gold == slot * 100, "first write")
	var before := FileAccess.get_sha256(record)

	field.s.gold += 1
	expect_sound(accept, fx.CONFIRM, "ask before overwrite")
	check(field.current.id == "confirm" and field.current.pos == 0, "cancel is selected")
	expect_sound(accept, fx.CONFIRM, "confirm cancel")
	check(FileAccess.get_sha256(record) == before, "cancel kept the file")
	expect_sound(accept, fx.CONFIRM, "ask again")
	key(KEY_DOWN)
	expect_sound(accept, 0x36, "confirmed overwrite")
	check(field.info.contains("已保存到") and field.records.read(slot).state.gold == slot * 100 + 1, "overwrite committed")
	check(FileAccess.get_sha256(record + ".bak") == before, "previous save kept")
	var after := FileAccess.get_sha256(record)

	# 模拟队伍还没走到下一格，写入必须失败，不能播成功音。
	accept.call()
	key(KEY_DOWN)
	app.dest = app.pos + Vector2.RIGHT
	expect_sound(accept, fx.CONFIRM, "failed overwrite")
	app.dest = app.pos
	check(field.info == field.records.save_error and FileAccess.get_sha256(record) == after, "refused write")
	print("SAVE SOUND slot=", slot, " enhanced=", fx.stereo)


# 走真实对话。37 是役所柜台，121 和 241 是新野两处代办记录的居民。
func open_office(clerk: int):
	if clerk != 37:
		party.state.chapter = 3 if clerk == 121 else 5
		party.state.flags.xinye_given = true
		party.state.flags[ui.campaign.Progress.stage_key(party.state.chapter)] = 0
	var room: String = app.people.cast[clerk].codes[0]
	app.open_map(app.by_code[room])
	check(app.people.approach(app, clerk), "reach clerk " + room)
	if failed:
		return
	key(KEY_Z)
	finish_text()
	check(field.at_counter() and field.current.title == "役所", "office greeting " + room)
	if failed:
		return
	choose(0)
	finish_text()
	check(field.current.extra.get("record_question", false), "ask before saving " + room)
	if failed:
		return
	expect_sound(choose.bind(0), app.sfx.CONFIRM, "office opens slots without saving")


func check_saves(clerk: int, folder: String):
	party.reset()
	field.update_walk()
	field.records.folder = folder
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	if clerk < 0:
		key(KEY_X)
		choose(5)
	else:
		open_office(clerk)
	if failed:
		return
	check(field.current.id == "slots" and field.at_counter() == (clerk >= 0), "save list " + str(clerk))
	if failed:
		return
	for enhanced in [false, true]:
		app.sfx.stereo = enhanced
		var first := 8 if enhanced else 1
		exercise(first, key.bind(KEY_Z))
		if failed:
			return
		exercise(first + 1, gamepad_confirm)
		if failed:
			return
		exercise(first + 2, touch_confirm)
		if failed:
			return
	field.current.pos = 14
	app.dest = app.pos + Vector2.RIGHT
	expect_sound(key.bind(KEY_Z), app.sfx.CONFIRM, "failed first save")
	app.dest = app.pos
	check(not field.records.exists(15), "no file on failure")
	var turn: int = app.sfx._turn
	check(field.records.write(15) and app.sfx._turn == turn, "storage alone stays silent")

	# 其他分支的东征档在主线版中不可覆盖，拒绝时也不应播放保存成功音。
	field.s.chapter = 6
	field.s.flags = {"chapter_six": ui.campaign.Six.Step.COMPLETE, "end_done": true, "wu": {}}
	field.current.pos = 13
	expect_sound(key.bind(KEY_Z), app.sfx.CONFIRM, "invalid campaign save")
	check(not field.records.exists(14) and field.info == field.records.save_error, "no partial save")
	field.s.flags.erase("wu")
	expect_sound(key.bind(KEY_Z), app.sfx.SAVE, "ordinary clear save")
	var saved: Dictionary = field.records.read(14)
	check(saved.state.flags.end_done and not saved.state.flags.has("wu"), "main story only")
	var file: String = field.records.path(14)
	check(field.records.write_document(file + ".bak", saved), "ordinary backup")
	saved.state.flags.wu = {"intel": 0, "water": 0, "clues": 0, "seen": []}
	check(field.records.write_document(file, saved), "foreign campaign file")
	var hash_before := FileAccess.get_sha256(file)
	field.refresh_slots()
	check(field.Records.expedition_record(field.slots[13]), "identify foreign slot without loading backup")
	check(not field.records.restore(14) and not field.s.flags.has("wu"), "no campaign import")
	check(not field.records.write(14) and FileAccess.get_sha256(file) == hash_before, "preserve other edition")


func run():
	AudioServer.set_bus_mute(0, true)
	load_game()
	field.prefs = ""
	field.encounters = false
	field.touch_style = field.Options.TouchStyle.CROSS
	ui.refresh_touch()
	await process_frame
	var base: String = field.records.folder
	for clerk in [-1, 37, 121, 241]:
		print("SAVE ENTRY ", "menu" if clerk < 0 else app.people.cast[clerk].codes[0])
		check_saves(clerk, base.path_join(str(clerk)))
		if failed:
			break
		field.close()
	print("SAVE AUDIO ", checks, " checks, ", failed, " failures")
	app.queue_free()
	await process_frame
	quit(int(failed > 0))
