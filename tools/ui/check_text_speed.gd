extends "res://tools/check_system.gd"
## 同一段文字走不同入口。验证逐字时间、补全与翻页分离、瞬间切换，以及战报原有时钟。
const WORDS := "寨里有匹白额马，请主公过目。"
const TWO_LINES := WORDS + "　寨门已经打开。"
var answers := 0


func set_speed(instant: bool):
	if field.fast_text != instant:
		field.Options.adjust(field, field.Options.Option.TEXT_SPEED, 1)
	check(field.option(4)[1] == ("瞬间" if instant else "正常"), "settings text speed")


func confirm_dialogue():
	var before: Dictionary = field.current
	var letters: int = field.visible_letters()
	var event := InputEventScreenTouch.new()
	event.position = Vector2(root.size) * .5
	for down in [true, false]:
		event.pressed = down
		app._input(event)
	check(is_same(field.current, before) and field.visible_letters() == letters, "tap cannot advance text")
	ui.touch_key(KEY_ENTER, false)


func check_count(id: String, count: int, want: int):
	check(count == want, "%s at 0.2 s: %d, expected %d" % [id, count, want])


func check_fc_speed():
	set_speed(false)
	check(field.TEXT_RATE == 30., "FC fast Chinese, 2 frames per full character")
	# 同一页在 30、60、120、144 Hz 下逐帧比对。换行只影响原文下标。
	for hz in [30, 60, 120, 144]:
		var line := "东汉末年，朝纲日衰\n天下再起纷争"
		var length := line.replace("\n", "").length()
		ui.pages = PackedStringArray([line])
		ui.page = 0
		ui.change(ui.Mode.TALK)
		ui.show_page()
		for frame in range(1, hz + 1):
			ui.advance(1. / hz)
			var shown := line.left(ui.words.visible_characters).replace("\n", "").length()
			check(shown == mini(length, frame * 30 / hz), "talk %d Hz frame %d" % [hz, frame])
		ui.change(ui.Mode.FIELD)
	for tick in range(WORDS.length() * 2 + 1):
		check(ui.siege.reveal(WORDS, tick).length() == tick / 2, "muster, ambush and retreat " + str(tick))
	set_speed(true)
	check(ui.siege.reveal(WORDS, 0) == WORDS, "instant notices")


func talk_and_ask(instant: bool):
	var tag := "instant" if instant else "normal"
	set_speed(instant)
	for i in 2:
		ui.campaign.say(WORDS)
		check(ui.words.visible_characters == (WORDS.length() if instant else 0), "fresh page or repeat")
		ui.advance(.2)
		check_count("field", ui.words.visible_characters, WORDS.length() if instant else 6)
		if not i:
			await snap(tag + "-01-talk")
		if not instant:
			key(KEY_Z)
			check(
				ui.mode == ui.Mode.TALK and ui.words.visible_characters == WORDS.length(), "fill field page"
			)
		key(KEY_Z)
		check(ui.mode != ui.Mode.TALK, "close field page")
	var before := answers
	field.story_question(WORDS, func(i): answers += int(i == 0))
	ui.advance(.2)
	check_count("question", ui.words.visible_characters, WORDS.length() if instant else 6)
	await snap(tag + "-02-question")
	if not instant:
		key(KEY_Z)
		check(
			(
				ui.words.visible_characters == WORDS.length()
				and field.current.id == "confirm"
				and answers == before
			),
			"fill question before answering"
		)
		await snap(tag + "-03-options")
	key(KEY_Z)
	check(answers == before + 1, "exactly one answer")
	field.story_question(WORDS, func(i): answers += int(i == 0))
	if not instant:
		key(KEY_X)
		check(
			field.current.id == "confirm" and ui.words.visible_characters == 0 and answers == before + 1,
			"B cannot answer before options"
		)
		key(KEY_Z)
	key(KEY_X)
	check(ui.mode != ui.Mode.COMMAND and answers == before + 1, "decline visible options")
	party.receive_key(0x64)
	ui.campaign.offer_item_use(["use", 0x64, [], []])
	check(ui.words.visible_characters == (ui.words.text.length() if instant else 0), "item question starts")
	ui.advance(3.)
	check(ui.words.visible_characters == ui.words.text.length(), "item question completes by itself")
	key(KEY_X)
	check(0x64 in field.s.key_items, "decline keeps item")


func check_shop(instant: bool):
	party.reset()
	party.bag(1).clear()
	field.s.gold = 5000
	field.service({"lines": [0x4e]})
	ui.advance(.2)
	check_count("merchant", field.visible_letters(), -1 if instant else 6)
	await snap(("instant" if instant else "normal") + "-04-shop")
	for i in 3:
		key(KEY_Z)
	ui.advance(.2)
	check_count("next purchase", field.visible_letters(), -1 if instant else 6)
	for i in 4:
		key(KEY_Z)
	check(
		field.s.gold == 4750 and party.bag(1) == [[84, 5, false]],
		"rapid repeat purchases while text is printing"
	)
	check_count("same prompt keeps progress", field.visible_letters(), -1 if instant else 6)
	ui.advance(3.)
	check(field.visible_letters() == -1, "merchant line completed")
	key(KEY_X)
	check(field.current.id == "offers", "return to offers")
	field.close()


func check_fight(instant: bool):
	var tag := "instant" if instant else "normal"
	var b = field.fight
	party.reset()
	field.begin_combat(0)
	field.battle_text_line(TWO_LINES, field.battle_root)
	check(field.visible_letters() == (-1 if instant else 0), "battle text begins")
	ui.advance(.2)
	check_count("battle", field.visible_letters(), -1 if instant else 6)
	await snap(tag + "-05-battle")
	if not instant:
		var echo := InputEventKey.new()
		echo.keycode = KEY_Z
		echo.pressed = true
		echo.echo = true
		app._input(echo)
		check(field.visible_letters() == 6, "key repeat ignored")
		ui.advance(.35)
		check(field.visible_letters() == 17 and b.message == TWO_LINES, "second line, full logical message")
		await snap(tag + "-06-second-line")
		confirm_dialogue()
		check(field.current.id == "battle_text" and field.visible_letters() == -1, "A fills only")
		app._input(echo)
		check(
			field.current.id == "battle_text" and b.message == TWO_LINES,
			"holding confirm after completion does not turn the page"
		)
		await snap(tag + "-07-full")
	confirm_dialogue()
	check(field.current.id == "battle", "A advances completed page")
	field.pages.clear()
	field.go("play", "", [], Callable())
	b.queue.clear()
	b.add_pages(b.queue, "722")
	check(field.play_action() and b.story_page, "scripted story page")
	var first: String = b.message
	var duration: float = field.timer
	ui.advance(.2)
	check_count("in-round dialogue", field.visible_letters(), -1 if instant else 6)
	check(field.timer == duration, "story waits, no combat time elapsed")
	await snap(tag + "-08-story")
	if not instant:
		key(KEY_SPACE)
		check(
			b.message == first and field.timer == duration and field.visible_letters() == -1,
			"fill in-round story only"
		)
	key(KEY_SPACE)
	ui.advance(.01)
	check(
		b.story_page and b.message != first and field.visible_letters() == (-1 if instant else 0),
		"new in-round page"
	)
	ui.advance(5.)
	check(field.visible_letters() == -1 and field.timer > 0., "full page waits for input")
	var waiting: float = field.timer
	preload("res://tools/support/dialogue_steps.gd").back_inputs(app, ui.touch)
	check(field.timer == waiting, "B cannot turn an in-round story page")
	field.offer_zhou_cang()
	ui.advance(.2)
	check_count("recruit", ui.words.visible_characters, ui.words.text.length() if instant else 6)
	if not instant:
		key(KEY_X)
		check(
			field.current.id == "confirm" and ui.words.visible_characters == 6,
			"B cannot decline a partial recruitment question"
		)
		key(KEY_Z)
	key(KEY_X)
	check(field.current.id == "battle_text" and not field.s.members.has("12"), "decline recruitment")
	b.story_page = false
	b.actor = {}
	b.queue.clear()
	b.ended = "win"
	field.show_result()
	var amount: int = field.s.gold
	var xp: int = field.s.xp
	ui.advance(.2)
	var count: int = field.visible_letters()
	if count >= 0:
		count = field.current.title.left(count).replace("　", "").replace("\n", "").length()
	check_count("rewards", count, -1 if instant else 6)
	await snap(tag + "-09-result")
	if not instant:
		key(KEY_ENTER)
		check(field.current.id == "result" and field.visible_letters() == -1, "first enter completes result")
		await snap(tag + "-10-reward")
	preload("res://tools/support/result_pages.gd").read_all(field, key, check, KEY_ENTER)
	check(
		not field.combat and field.s.gold == amount and field.s.xp == xp,
		"leave result without duplicate reward"
	)


func check_timed_reports():
	party.reset()
	field.begin_combat(0)
	field.battle_root()
	var b = field.fight
	var play = b.playback
	b.actor = b.sides[0][0]
	b.victim = b.sides[1][0]
	play.clear()
	play.report(b, 15, 0x32)
	play.report(b, 85, 0x34, 0, true)
	play.report(b, 135, 0x37, 0, true, 0, 43)
	play.ticks = 208
	var timeline: Array = play.pages.duplicate(true)
	check(play.page_at(14) == -1 and play.text_at(14, "unused").is_empty(), "nothing before action frame")
	var duration := 208. / 60.
	check(play.report_letters(0, 15. / 60., duration) == 0, "attack starts printing")
	check(play.report_letters(0, 21. / 60., duration) == 3, "attack progressive")
	check(
		play.report_letters(1, 85. / 60., duration) == play.pages[0][1].length() + 1,
		"append keeps first line"
	)
	check(play.report_letters(2, 135. / 60., duration) == -1, "damage numbers from settlement frame")
	check(play.ticks == 208 and play.pages == timeline, "unchanged report times")
	field.pages.clear()
	field.go("play", "", [], Callable())
	field.timer = field.playback_duration() * (play.ticks - 21.) / play.ticks
	for quick in [false, true]:
		set_speed(quick)
		field.queue_redraw()
		await snap(("instant" if quick else "normal") + "-11-action")
	field.close()


func run():
	shots = DisplayServer.get_name() != "headless" and "--shots" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			out_folder = arg.trim_prefix("--output=")
	if shots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_folder))
	AudioServer.set_bus_mute(0, true)
	load_game()
	await process_frame
	field.prefs = ""
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	party.reset()
	field.update_walk()
	check_fc_speed()
	for quick in [false, true]:
		await talk_and_ask(quick)
		await check_shop(quick)
		await check_fight(quick)
	await check_timed_reports()
	print("TEXT SPEED ", checks, " checks, ", failed, " failures")
	app.queue_free()
	await process_frame
	await process_frame
	quit(int(failed > 0))
