extends "res://tools/check_system.gd"
## 宝物提示的开关、存取和显示条件。逐件核对提示所在的格子确实能调查到该物品。
const OPTION = preload("res://game/ui/field_options.gd").Option.TREASURE_HINT
const SHIELD := "385,927"
const TALLY := "247,561"
const SCENES := {
	"4A": Vector2i(20, 6), "44": Vector2i(6, 10), "57": Vector2i(26, 20), "3D": Vector2i(8, 62), "4E": Vector2i(20, 28)
}


func cells() -> Array:
	return app.treasure_hint.active(app)


# 按章节设定剧情进度，地图分屏和兵符都读同一份记录。
func at_chapter(n: int) -> void:
	field.s.chapter = n
	field.s.flags[["chapter_four", "chapter_five", "chapter_six"][n - 4]] = 0


func enter(code: String) -> void:
	app.open_map(app.by_code[code])
	app.fly = false
	ui.change(ui.Mode.FIELD)


func resume() -> void:
	finish_text()
	ui.change(ui.Mode.FIELD)


func open_assist() -> void:
	key(KEY_X)
	choose(7)
	choose(2)
	field.current.pos = field.current.rows.find(OPTION)


func check_option(path: String) -> void:
	check(not field.treasure_hint, "off by default")
	var legacy := ConfigFile.new()
	legacy.set_value("ui", "gold_mult", 4)
	field._apply_prefs(legacy)
	check(not field.treasure_hint, "older config")
	legacy.set_value("ui", "treasure_hint", "true")
	field._apply_prefs(legacy)
	check(not field.treasure_hint, "invalid value stays off")
	enter("4A")
	check(cells().is_empty(), "nothing shown while off")
	open_assist()
	check(field.current.title == "游戏辅助" and field.current.pos == 5, "last assist row")
	check(field.option(OPTION) == ["宝物提示", "关闭"], "off label")
	key(KEY_RIGHT)
	check(field.option(OPTION) == ["宝物提示", "开启"] and cells().size() == 3, "on at once")
	key(KEY_LEFT)
	check(not field.treasure_hint and cells().is_empty(), "off at once")
	key(KEY_Z)
	check(field.treasure_hint, "confirm toggles")
	field.chinese.select(field.chinese.TRADITIONAL)
	check(field.chinese.display("宝物提示") == "寶物提示", "traditional label")
	field.chinese.select(field.chinese.SIMPLIFIED)
	for i in 3:
		key(KEY_X)
	check(ui.mode == ui.Mode.FIELD, "back to the field")
	var stored := ConfigFile.new()
	check(stored.load(path) == OK and stored.get_value("ui", "treasure_hint", false), "saved")
	check(not field.records.snapshot().state.has("treasure_hint"), "outside save data")
	field.treasure_hint = false
	field.load_prefs()
	check(field.treasure_hint, "restored on start")


# 每件隐藏物品至少有一张能进入的地图，站在提示的格子上确认即可取得。
func check_every_item() -> void:
	at_chapter(6)
	field.s.flags.dam_open = true
	var done := {}
	for entry in app.maps:
		if "未使用" in entry.name or entry.kind == 0:
			continue
		var origin := Vector2i(entry.origin[0], entry.origin[1])
		var here := []
		for k: String in party.db.hidden:
			var cell := Vector2i(int(k.get_slice(",", 0)), int(k.get_slice(",", 1))) - origin
			if k != SHIELD and Rect2i(Vector2i.ZERO, app.map_library.images.image(entry.grid).get_size()).has_point(cell):
				here.append([k, cell])
		if here.is_empty():
			continue
		field.s.found.clear()
		enter(entry.code)
		check(cells().size() == here.size(), "%s marks %d of %d" % [entry.code, cells().size(), here.size()])
		for row in here:
			check(row[1] in cells(), "marked " + row[0])
			app.place_test(row[1].x, row[1].y)
			app.form_up(Vector2.DOWN)
			field.investigate()
			finish_text()
			check(field.s.found.has(row[0]), "%s found at the mark %s" % [entry.code, row[0]])
			resume()
			check(row[1] not in cells(), "gone after pickup " + row[0])
			done[row[0]] = true
	check(done.size() == party.db.hidden.size() - 1, "all hidden items covered: %d" % done.size())


func check_conditions() -> void:
	field.s.found.clear()
	enter("21")
	at_chapter(4)
	check(cells().is_empty(), "tally sealed before chapter five")
	at_chapter(5)
	field.s.flags.erase("done_37")
	check(cells().is_empty(), "tally sealed before the battle")
	field.s.flags.done_37 = true
	check(cells() == [Vector2i(23, 6)], "tally marked afterwards")
	at_chapter(6)
	field.s.flags.dam_open = false
	enter("57")
	check(cells().is_empty(), "nothing marked under water")
	field.s.flags.dam_open = true
	enter("57")
	check(cells().size() == 2, "marked on the dry riverbed")
	enter("03")
	check(cells().is_empty(), "visible chests are not marked")
	enter("00")
	check(cells().is_empty(), "nothing on the world map")
	enter("4A")
	for mode in [ui.Mode.TALK, ui.Mode.COMMAND, ui.Mode.APPROACH, ui.Mode.ENCOUNTER, ui.Mode.SIEGE]:
		ui.mode = mode
		check(cells().is_empty(), "hidden in mode %d" % mode)
	ui.mode = ui.Mode.FIELD
	app.overview = true
	check(cells().is_empty(), "hidden in the overview")
	app.overview = false
	# 火焰盾在出村线外。通关后提示放在客栈西侧路尽头，面向西能取到。
	enter("P60-24")
	check(cells().is_empty(), "shield beyond the exit stays unmarked")
	field.s.flags.chapter_six = preload("res://game/story/chapter_six.gd").Step.COMPLETE
	field.s.flags.end_done = true
	enter("P60-24")
	check(cells() == [Vector2i(4, 22)], "postgame shield marked at its real spot")
	app.place_test(4, 22)
	app.form_up(Vector2.LEFT)
	key(KEY_Z)
	finish_text()
	check(field.s.found.has("385,927") and cells().is_empty(), "shield taken from the marked spot")
	resume()
	field.s.flags.erase("end_done")


# 两种视角都要落在对应格子的中心，且排在建筑之前。
func check_views() -> void:
	var hint = app.treasure_hint
	for tilted in [true, false]:
		app.tilted = tilted
		enter("44")
		app.place_test(6, 10)
		app.refresh()
		var star: Sprite2D = hint.stars[0]
		check(star.visible and hint.stars.filter(func(s): return s.visible).size() == 1, "one star")
		if tilted:
			check(star.position.is_equal_approx(app.paper.project(Vector2(6.5, 5.5))), "projected onto the tile")
			for item in app.paper.all_items:
				for part in item.sprites:
					check(not part.visible or part.z_index < star.z_index, "in front of buildings")
		else:
			var gap: Vector2 = (star.position - app.map_anchor(app.get_viewport_rect().size)) / app.zoom
			check((gap - (Vector2(6.5, 5.5) * 16. - app.pos)).length() < 1., "flat view tile center")
	app.tilted = true
	var sheet: Image = hint.make_sheet().get_image()
	for i in hint.FRAMES:
		check(sheet.get_pixel(hint.CELL * i + hint.CELL / 2, hint.CELL / 2) == Color.WHITE, "lit in frame %d" % i)


func take_shots() -> void:
	field.s.found.clear()
	at_chapter(6)
	field.s.flags.dam_open = true
	for tilted in [true, false]:
		app.tilted = tilted
		for code in SCENES:
			enter(code)
			app.place_test(SCENES[code].x, SCENES[code].y)
			app.elapsed = 3.4
			app.refresh()
			await snap("%s_%s" % [code, "tilted" if tilted else "flat"])
	app.tilted = true
	enter("4A")
	app.place_test(20, 6)
	app.refresh()
	open_assist()
	field.queue_redraw()
	await snap("menu")


func run():
	shots = "--shots" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			out_folder = arg.trim_prefix("--output=")
	if shots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_folder))
	AudioServer.set_bus_mute(0, true)
	load_game()
	await process_frame
	party.reset()
	ui.xuzhou()
	field.update_walk()
	field.encounters = false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(field.records.folder))
	field.prefs = field.records.folder.path_join("preferences.cfg")
	check_option(field.prefs)
	check_every_item()
	check_conditions()
	check_views()
	if shots:
		await take_shots()
	app.queue_free()
	await process_frame
	await process_frame
	print("TREASURE HINT ", checks, " checks, ", failed, " failures")
	quit(int(failed > 0))
