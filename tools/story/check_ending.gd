extends SceneTree
## 两次从洛阳殿前与刘备交谈，中途禁用输入。逐帧导出材质、位置和时间，供片尾对照。
const Six = preload("res://game/story/chapter_six.gd")
const DIR = "res://build/fc2-run/ending/game/"
var output := DIR
var report := "res://build/fc2-run/ending/game.json"
var app
var ui
var f
var c
var ending
var shots := false
var checks := 0
var failures := 0
var result := {}


func _initialize():
	call_deferred("run")


func check(ok: bool, why: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", why, " #", ending.sequence + 1, " frame ", ending.frame)


func press(key := KEY_Z):
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.pressed = true
	app._input(ev)


func capture(name: String):
	if not shots:
		return
	for i in 3:
		await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(output.path_join(name + ".png")) == OK, "capture " + name)


func tile(pos: Vector2) -> Array:
	var q := Vector2i(pos / 16. + app.people.origin)
	return [q.x, q.y]


func go(frame: int):
	check(frame >= ending.frame, "chronological")
	ui.advance(float(frame - ending.frame) / 60.)
	check(ending.frame == frame, "60 Hz @" + str(frame))


func speech(replay := false):
	press()
	var words := []
	for n in 40:
		if ui.mode != ui.Mode.TALK:
			break
		words.append(ui.pages[ui.page])
		if not replay:
			await capture("speech-%02d" % n)
		press()
	var pages := []
	for k in ["7b0", "7b1", "7b2", "7b3", "7b4"]:
		pages.append_array(Array(c.text_for(k).split("\f")))
	check(words == pages and words.size() == 19, "JP #7B0–#7B4 pages " + str(words.size()))
	if words.size() == 19:
		for i in 16:
			check(words[i].begins_with("诸葛亮：" if i in range(6, 13) else "刘备："), "speaker " + str(i))
		check(
			words[16].begins_with("大殿内外") and words[17] == words[18] and words[18].count("万岁") == 2,
			"cheering twice"
		)
	if not replay:
		result.speech = words
	else:
		check(words == result.speech, "repeat audience")
	check(ui.mode == ui.Mode.ENDING and ending.frame == -180, "ending starts")
	check(c.step == Six.Step.COMPLETE and f.s.flags.end_done, "complete")


func take(n: int):
	var s: Dictionary = ending.data.scenes[n]
	go(s.lit)
	var boat: bool = c.ferry.aboard()
	var cast := []
	if boat:
		check(c.ferry.visible and not app.party_member_visible(0), "ship only")
		cast = [109, 0, 0]
	else:
		for i in 3:
			var sheet: Dictionary = app.paper.frames[i]
			var id: int = int(s.party[i])
			check(
				(
					sheet.flat == f.army.sheet(id).flat
					and app.party[i].texture == (sheet.outlined if app.paper.outlined else sheet.plain)
				),
				"sheet"
			)
			check(
				app.spots[i] == app.pos - app.facing[0] * (i * 16) and app.party_member_visible(i),
				"entrance position"
			)
			cast.append(id)
	var observed := {
		map = app.maps[app.index].source,
		from = tile(app.pos),
		dir = ending.DIR.find(app.facing[0]),
		party = cast,
		faces = [],
		trail = []
	}
	if n == 5:
		check(app.people.active.size() == 1 and app.people.active[0].resting, "sleeping Kongming")
		check(tile(app.people.active[0].at) == [99, 679], "bed position")
	elif n == 10:
		check(app.people.active.size() == 9, "court officers")
		for a in app.people.active:
			check(tile(a.at) == [int(a.data.x), int(a.data.y)], "court position")
	else:
		check(app.people.active.is_empty(), "no stray residents")
	check(not ending.visible and ui.shade.color.a == 0., "map lit")
	await capture("%d-start" % (n + 1))
	press(KEY_ESCAPE)
	press(KEY_TAB)
	press()
	check(ui.mode == ui.Mode.ENDING and not app.panel.visible, "no interrupt")
	var start: Vector2 = app.pos
	go(int(s.depart) - 1)
	check(start == app.pos, "wait 120")
	observed.stride = []
	for k in s.stride.size():
		var before: Vector2 = app.pos
		ui.advance(1. / 60.)
		if k == 0:
			observed.depart = ending.frame
		var amount := int((app.pos - before).dot(app.facing[0]))
		check(amount == s.stride[k], "JP scroll at " + str(ending.frame))
		observed.stride.append(amount)
		if not boat:
			for i in 3:
				check(app.spots[i] == app.pos - app.facing[0] * (i * 16), "trail")
		if amount and app.pos == app.dest:
			observed.trail.append(tile(app.pos))
	check(app.pos == start + app.facing[0] * (16 * s.steps), "walking distance")
	observed.to = tile(app.pos)
	observed.arrive = ending.frame + 1
	await capture("%d-arrival" % (n + 1))
	go(int(s.out) - 1)
	check(tile(app.pos) == observed.to and ui.shade.color.a == 0., "rest")
	ui.advance(1. / 60.)
	check(ui.shade.color.a > 0., "fade out")
	observed.out = ending.frame
	go(s.hold)
	check(ending.visible and ending.modulate.a == 1. and ui.shade.color.a == 1., "card")
	check(
		(
			ending.author.text == "林克斯"
			and ending.author.visible
			and ending.role.text == f.chinese.display(s.role)
		),
		"Lin Ke Si"
	)
	check(ending.title.visible == (n == 10), "last title")
	for i in 2:
		var p: TextureRect = ending.portraits[i]
		check(p.visible == (i < s.faces.size()), "portrait count")
		if not p.visible:
			continue
		var id: int = int(s.faces[i])
		check(p.texture != null and p.texture == f.army.face(id), "portrait")
		observed.faces.append(id)
	check(app.bgm.current_track == 15, "ending track")
	observed.hold = ending.frame
	result.scenes.append(observed)
	await capture("%d-staff" % (n + 1))
	go(ending.frame + 239)
	check(ending.modulate.a == 1., "card hold")


func verify_clear_slot():
	# 使用独立目录中的空槽，实际经过菜单的保存、读取、确认三个回调。
	var slot := 12
	press(KEY_X)
	check(f.current.get("id") == "root", "commands after ending")
	if f.current.get("id") != "root":
		return
	f.current.pos = f.current.rows.find("保存")
	press()
	check(f.current.get("id") == "slots", "choose save")
	if f.current.get("id") != "slots":
		return
	f.current.pos = slot - 1
	press()
	var file: String = f.records.path(slot)
	var record: Dictionary = f.records.read(slot)
	check(record.get("state", {}).get("flags", {}).get("end_done", false), "clear flag saved")
	check(ui.mode != ui.Mode.TALK and c.actions.is_empty(), "saving does not start another campaign")
	check(
		not FileAccess.file_exists(file + ".wu.a") and not FileAccess.file_exists(file + ".wu.b"),
		"no side data before loading"
	)
	if record.is_empty():
		return
	var digest := FileAccess.get_sha256(file)
	f.close()
	ui.home()
	ui.title_screen.cursor = ui.title_screen.rows.find("读取记录")
	press()
	check(f.current.get("id") == "slots", "choose clear slot from title")
	if f.current.get("id") != "slots":
		return
	f.current.pos = slot - 1
	press()
	check(f.current.get("id") == "confirm", "confirm clear slot")
	f.current.pos = f.current.rows.find("确定")
	press()
	var deadline := Time.get_ticks_msec() + 30000
	while f.current.get("extra", {}).has("loading_slot"):
		if Time.get_ticks_msec() > deadline:
			check(false, "timeout waiting for cleared Luoyang")
			return
		await process_frame
	check(ui.mode == ui.Mode.FIELD and c.code == "9A" and c.actions.is_empty(), "no postgame invitation")
	check(c.step == Six.Step.COMPLETE and not f.s.flags.has("wu"), "clear save ends with Wei")
	check(app.bgm.current_track == 11 and not app.bgm.finale, "court track after reload")
	check(FileAccess.get_sha256(file) == digest, "clear slot unchanged by load")
	await capture("clear-loaded")


func run():
	shots = "--shots" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
			report = output.path_join("game.json")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	app = load("res://game/main.tscn").instantiate()
	app.get_node("Music").settings_path = ""
	root.add_child(app)
	app.front.field.records.folder = "user://qa_ending_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	app.front.field.prefs = app.front.field.records.folder.path_join("settings.cfg")
	app.set_process(false)
	app.set_process_input(false)
	ui = app.front
	c = ui.campaign
	f = ui.field
	ending = ui.ending
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	f.army.reset(true)
	f.fast_text = true
	f.pixel = "--smooth" not in OS.get_cmdline_user_args()
	f.chinese.select("hant" if "--hant" in OS.get_cmdline_user_args() else "hans")
	ui.refresh_language()
	f.s.chapter = 6
	f.s.flags.chapter_six = Six.Step.EPILOG
	f.s.flags.luoyang_rest = true
	f.s.flags.wei_done = true
	c.roster.join(7)
	c.roster.join(12)
	c.roster.join(8)
	c.roster.sync_story()
	f.update_walk()
	app.open_map(app.by_code["8C"])
	app.history.append([app.index, Vector2(23.5, 9.5) * 16, Vector2.DOWN])
	app.open_map(app.by_code["9A"], true)
	app.pos = Vector2(7.5, 6.5) * 16
	app.form_up(Vector2.UP, true)
	app.refresh()
	var party: Array = f.s.order.duplicate()
	var history: Array = app.history.duplicate(true)
	var original: Array = app.spots.duplicate()
	check(app.bgm.current_track == 15, "$78 after rest")
	result = {scenes = [], track = app.bgm.current_track}
	await speech()
	if ui.mode != ui.Mode.ENDING:
		quit(1)
		return
	for i in 11:
		await take(i)
	check(ending.data.end == 9240, "Japanese Rev 1 ending duration")
	go(int(ending.data.end))
	check(ui.mode == ui.Mode.FIELD and c.code == "9A" and not ending.visible, "return")
	check(
		not app.bgm.finale and app.bgm.current_track == 11 and app.bgm.playing, "palace music after credits"
	)
	check(f.s.order == party, "restore order %s -> %s" % [party, f.s.order])
	check(original == app.spots, "restore spots")
	check(history == app.history, "restore history")
	check(app.paper.frames[0].flat == f.army.sheet(f.army.marching()[0]).flat, "marching sheet restored")
	check(not c.ferry.aboard() and app.facing[0] == Vector2.UP and app.people.by_role(1) != null, "court")
	await capture("court-restored")
	check(c.actions.is_empty() and not f.s.flags.has("wu"), "main story ends in Luoyang")
	await speech(true)
	ui.advance(180.)
	check(ui.mode == ui.Mode.FIELD and f.s.order == party and history == app.history, "replay")
	check(not app.bgm.finale and app.bgm.current_track == 11, "palace music after replay")
	await verify_clear_slot()
	app.open_map(app.by_code["8C"], true)
	check(f.s.flags.luoyang_rest and app.bgm.current_track == 7, "Luoyang city after completion")
	c.new_game()
	check(not app.bgm.finale and app.bgm.field_track() != 15, "normal new game music")
	var file := FileAccess.open(report, FileAccess.WRITE)
	file.store_string(JSON.stringify(result, " "))
	file.close()
	print("ENDING ", checks, " checks ", failures, " failures")
	quit(1 if failures else 0)
