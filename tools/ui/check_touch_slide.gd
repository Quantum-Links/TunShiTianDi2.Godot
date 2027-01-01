extends "res://tools/check_system.gd"
## The slide style: a finger sliding anywhere outside A/B steers the party and moves menu cursors.
const Options = preload("res://game/ui/field_options.gd")
const Geometry = preload("res://game/ui/touch_layout.gd")
const Editor = preload("res://game/ui/touch_layout_editor.gd")
const STEP := 1. / 60.
var pad
var reach := 0.
var turn := 0.
var start := Vector2.ZERO
var taps := 0


func contact(id: int, at: Vector2, down: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = at
	event.pressed = down
	event.canceled = canceled
	app._input(event)


func drag(id: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = at
	app._input(event)


func flick(direction: Vector2) -> void:
	contact(0, start, true)
	contact(0, start + direction * reach * 1.5, false)
	pad._process(STEP)


func button(i: int) -> Vector2:
	return pad._center(pad._keys[i])


func tap(at: Vector2) -> void:
	contact(7, at, true)
	contact(7, at, false)


func heading() -> Vector2:
	return app.walking_direction()


func measure() -> void:
	reach = pad.SLIDE * pad.geometry.slide_unit
	turn = pad.TURN * pad.geometry.slide_unit
	start = Vector2(root.size) * Vector2(.3, .4)


func check_style_option() -> void:
	check(field._last_touch_style == Options.TouchStyle.DISC, "the disc stays the default")
	for value in [Options.TouchStyle.DISC, Options.TouchStyle.CROSS, Options.TouchStyle.SLIDE]:
		check(Options.shown_style(value) == value, "keep style %d" % value)
	for value in [Options.TouchStyle.HIDDEN, 99, -1, "invalid", 3., null]:
		check(Options.shown_style(value) == Options.TouchStyle.DISC, "fall back to the disc for " + str(value))
	field.prefs = "user://test_slide_%d.cfg" % OS.get_process_id()
	field.touch_style = Options.TouchStyle.SLIDE
	ui.refresh_touch()
	field.save_prefs()
	field.touch_style = Options.TouchStyle.CROSS
	field.load_prefs()
	ui.refresh_touch()
	check(field.option(Options.Option.TOUCH_STYLE) == ["虚拟摇杆样式", "滑动"], "slide saved")
	key(KEY_F1)
	check(not pad.visible, "hide")
	contact(0, start, true)
	contact(1, start + Vector2(90., 0.), true)
	check(pad.visible and field.touch_style == Options.TouchStyle.SLIDE, "two fingers restore sliding")
	drag(0, start + Vector2.DOWN * reach * 3.)
	check(heading() == Vector2.ZERO, "the restoring fingers do not steer")
	contact(0, start, false)
	contact(1, start, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(field.prefs))
	field.prefs = ""


func check_shape() -> void:
	check(pad.visible and not pad._pad.visible, "no pad is drawn")
	check(pad._keys[pad.A].is_visible_in_tree() and pad._keys[pad.B].is_visible_in_tree(), "A and B stay")
	check(pad._hit(pad._center(pad._pad)) == pad.NONE, "the hidden pad takes no touches")
	check(reach > 8. and reach < root.size.y * .05, "a short slide is enough")
	var g := Geometry.new()
	for window in [Vector2(2400., 1080.), Vector2(1280., 960.)]:
		g.arrange(Rect2(Vector2.ZERO, window), false, {})
		var desktop := g.slide_unit
		g.arrange(Rect2(Vector2.ZERO, window), true, {})
		check(is_equal_approx(g.slide_unit, desktop), "larger phone buttons keep the same slide")


## Input events only, between two frames.
func check_steering() -> void:
	contact(0, start, true)
	check(heading() == Vector2.ZERO, "resting a finger does not move")
	drag(0, start + Vector2(-.8, .5) * reach)
	check(heading() == Vector2.ZERO, "a tremor does not move")
	var at := start + Vector2(-1.1, .4) * reach
	drag(0, at)
	check(heading() == Vector2.LEFT, "a short slide sets the direction")
	for i in 40:
		at += Vector2(-.4, .15) * reach
		drag(0, at)
	check(heading() == Vector2.LEFT, "a long slanted slide keeps its direction")
	# Measured against the first slide, so this fails if turning becomes as easy as starting.
	for roll in [Vector2(1.6, 0.), Vector2(.6, 1.6), Vector2(0., -1.6), Vector2(1.2, 1.2)]:
		drag(0, at + roll * reach)
		check(heading() == Vector2.LEFT, "a thumb rolling while it holds does not turn")
		drag(0, at)
	# Four seconds of slow drift, more than twice the distance of a turn.
	for i in 240:
		at += Vector2(.006, .008) * turn
		drag(0, at)
		pad._process(STEP)
	check(heading() == Vector2.LEFT, "slow drift never adds up to a turn")
	at += Vector2(1.1, 0.) * turn
	drag(0, at)
	check(heading() == Vector2.RIGHT, "going back needs only a short slide")
	at += Vector2(.4, -1.3) * turn
	drag(0, at)
	check(heading() == Vector2.UP, "turn up without lifting")
	# A slide spread over ten frames, as on a phone.
	for i in 10:
		at += Vector2(0., .13) * turn
		drag(0, at)
		pad._process(STEP)
	check(heading() == Vector2.DOWN, "turn down without lifting")
	contact(2, start + Vector2(0., 150.), true)
	drag(2, start + Vector2(200., 150.))
	contact(2, start, false)
	check(heading() == Vector2.DOWN, "a second sliding finger does not interfere")
	drag(0, button(pad.A))
	check(heading() != Vector2.ZERO and not pad.held(4), "sliding over A does not press it")
	contact(0, button(pad.A), false)
	pad._process(STEP)
	check(heading() == Vector2.ZERO and not pad._arrow.visible, "lifting stops")
	contact(0, start, true)
	drag(0, start + Vector2.RIGHT * reach * 2.)
	check(heading() == Vector2.RIGHT and pad._arrow.visible, "the arrow shows the direction")
	contact(0, start, false, true)
	check(heading() == Vector2.ZERO, "a touch taken over by the system stops at once")
	contact(3, start + Vector2(0., 120.), true)
	contact(0, start, true)
	drag(0, start + Vector2.UP * reach * 2.)
	check(heading() == Vector2.UP, "a resting finger gives way")
	pad.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(heading() == Vector2.ZERO and pad._slider == pad.NONE, "leaving the app stops")
	drag(0, start)
	check(heading() == Vector2.ZERO, "the old finger is forgotten after leaving the app")
	contact(0, start, false)
	contact(3, start, false)


func check_map() -> void:
	flick(Vector2.RIGHT)
	check(heading() == Vector2.ZERO, "a flick is sampled once")
	contact(0, start, true)
	drag(0, start + Vector2.RIGHT * reach * 1.2)
	await snap("walking")
	# The menu opens while the finger still holds the direction it was walking in.
	tap(button(pad.B))
	check(field.current.get("id") == "root" and heading() == Vector2.ZERO, "opening a menu lets go")
	var row: int = field.current.pos
	pad._process(1.)
	drag(0, start + Vector2.DOWN * reach * 6.)
	pad._process(1.)
	check(field.current.pos == row, "a walking slide does not reach the menu")
	tap(button(pad.B))
	check(ui.mode == ui.Mode.FIELD, "B closes the menu")
	drag(0, start)
	check(heading() == Vector2.ZERO, "walking on needs a new touch")
	contact(0, start, false)


func check_menu() -> void:
	tap(button(pad.B))
	field.current.pos = 0
	flick(Vector2.DOWN)
	check(field.current.pos == 1, "one quick flick moves one row")
	contact(0, start, true)
	drag(0, start + Vector2.DOWN * reach * 1.2)
	pad._process(.3)
	check(field.current.pos == 2, "a slow slide also moves one row")
	pad._process(.1)
	check(field.current.pos == 3, "holding on repeats")
	await snap("menu")
	contact(0, start + Vector2.DOWN * reach * 1.2, false)
	pad._process(1.)
	check(field.current.pos == 3, "lifting stops the cursor")
	field.close()


## Settings accept taps, so one touch must be either a tap or a slide.
func check_setting_taps(window: Vector2i) -> void:
	root.size = window
	await process_frame
	measure()
	taps = 0
	field.open_settings(true)
	choose(1)
	var count := func(_at): taps += 1
	pad.setting_tapped.connect(count)
	field.current.pos = 0
	tap(start)
	check(taps == 1 and field.current.pos == 0, "a tap is not a slide")
	flick(Vector2.DOWN)
	check(taps == 1 and field.current.pos == 1, "a flick is not a tap")
	contact(0, start, true)
	drag(0, start + Vector2.DOWN * reach * 1.1)
	drag(0, start)
	contact(0, start, false)
	check(taps == 1 and field.current.pos == 2, "a slide that returns is not a tap")
	pad.setting_tapped.disconnect(count)
	pad._process(STEP)
	field.close()


func check_editor() -> void:
	var saved := {"pad": Vector3(.3, .5, 1.2)}
	field.touch_layout = saved.duplicate()
	ui.refresh_touch()
	field.open_settings(true)
	choose(1)
	field.current.pos = field.current.rows.find(Options.Option.TOUCH_LAYOUT)
	key(KEY_ENTER)
	var editor: Editor = pad.editor
	check(editor != null and editor.selected == 1, "editing starts with a button")
	if not editor:
		return
	var g: Geometry = pad.geometry
	check(editor._key_at(g.centers[0]) == -1, "the hidden pad cannot be picked")
	for expected in [2, 1]:
		editor._activate(Editor.Action.PICK)
		check(editor.selected == expected, "only A and B take turns")
	await snap("editor")
	var target: Vector2 = g.centers[0]
	contact(0, g.centers[1], true)
	drag(0, target)
	contact(0, target, false)
	check(g.centers[1].distance_to(target) < 1., "a button may use the free side")
	editor._activate(Editor.Action.RESET)
	check(editor.draft == saved, "reset keeps the place of the hidden pad")
	contact(0, g.centers[1], true)
	drag(0, target)
	contact(0, target, false)
	editor._activate(Editor.Action.SAVE)
	check(g.centers[1].distance_to(target) < 1. and field.touch_layout.size() == 2, "saved")
	field.touch_style = Options.TouchStyle.DISC
	ui.refresh_touch()
	check(g.centers[0].distance_to(g.centers[1]) > g.radii[0] + g.radii[1], "the pad pushes the button aside")
	field.touch_style = Options.TouchStyle.SLIDE
	field.touch_layout = {}
	ui.refresh_touch()
	field.close()


func check_battle() -> void:
	party.state.level = 55
	party.rest()
	field.begin_combat(7)
	field.fight.start(party, 7, 0)
	field.battle_root()
	check(pad.layout == pad.Layout.BATTLE and field.current.id == "battle", "battle commands")
	field.current.pos = 0
	contact(0, start, true)
	drag(0, start + Vector2.DOWN * reach * 1.2)
	pad._process(.3)
	check(field.current.pos == 2, "one slide moves one battle command")
	pad._process(.1)
	check(field.current.pos == 4, "holding on repeats in battle")
	await snap("battle")
	contact(0, start, false)
	field.end_combat()


func run() -> void:
	shots = "--shots" in OS.get_cmdline_user_args()
	out_folder = "res://build/touch_slide"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			out_folder = arg.trim_prefix("--output=")
	if shots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_folder))
	AudioServer.set_bus_mute(0, true)
	# The headless window is far smaller than any screen.
	root.size = Vector2i(1560, 720)
	load_game()
	await process_frame
	pad = ui.touch
	if not pad.visible:
		key(KEY_F1)
	# Frames drawn for screenshots would otherwise advance the repeat timer.
	pad.process_mode = Node.PROCESS_MODE_DISABLED
	measure()
	ui.xuzhou()
	ui.change(ui.Mode.FIELD)
	party.reset()
	check_style_option()
	check_shape()
	check_steering()
	await check_map()
	await check_menu()
	# In the 4:3 window a slide is shorter than the tolerance of a tap.
	for window in [Vector2i(1280, 960), Vector2i(1560, 720)]:
		await check_setting_taps(window)
	await check_editor()
	await check_battle()
	print("TOUCH SLIDE ", checks, " checks, ", failed, " failures")
	app.queue_free()
	await process_frame
	quit(int(failed > 0))
