extends "res://tools/check_chapter_six.gd"
## 使用 build/fc2-run/source/locations.json 里的寻宝路线。
## 每项均从对应入口的落脚格出发，不把队长直接放上目标格。
const PLANS = "res://build/fc2-run/source/locations.json"
const ORDER = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
var inputs := 0
var completed := 0
var entered := {}


func quantity(k: int) -> int:
	var amount: int = f.s.key_items.count(k)
	var lists := [f.s.store, f.s.armory]
	for m in f.s.members.values():
		lists.append(m.bag)
		lists.append(m.get("wear", []))
	for list in lists:
		for row in list:
			if row[0] == k:
				amount += int(row[1])
	return amount


func start_at(r: Dictionary):
	f.s.flags.erase("tomb_floor")
	if r.code == "6D":
		var site := "%02X" % int(r.site)
		var city := "8F" if site == "22" else "90"
		app.open_map(app.by_code[city])
		app.place_test({"22": 5, "6C": 19, "6D": 25}[site], 6)
		app.route_step(Vector2.UP, "6D")
		check(app.warehouse_site() == site, "warehouse " + site)
	else:
		app.open_map(app.by_code[r.code])
		app.place_test(r.start[0], r.start[1])
	check(cell() == Vector2i(r.start[0], r.start[1]) and c.code == r.code, "start " + r.key)


func travel(r: Dictionary) -> bool:
	var dest := Vector2i(r.x, r.y)
	var dirs: Array = []
	for letter in r.path:
		dirs.append(ORDER["UDLR".find(letter)])
	var retries := 0
	while not dirs.is_empty():
		var old := cell()
		var d: Vector2i = dirs.pop_front()
		walk(d)
		inputs += 1
		if ui.busy() or c.code != r.code:
			if ui.mode == ui.Mode.TALK:
				pages()
			if ui.busy() or c.code != r.code:
				return false
		if old == cell():
			if retries >= 24 or r.code in ["55", "56"]:
				return false
			retries += 1
			# 居民占据窄道时原地等他让开，不移除居民或忽略碰撞。
			if retries < 9 and app.people.occupied(app.pos + Vector2(d) * 16):
				for t in 80:
					app.people.advance(app, 1. / 60.)
				dirs.push_front(d)
			else:
				dirs = route(dest)
	return cell() == dest


func examine(r: Dictionary):
	start_at(r)
	if not travel(r):
		check(false, "walk " + r.key + " to " + str(Vector2i(r.x, r.y)))
		return
	var k := int(r.item)
	var label: String = r.key
	check(not app.noclip and f.search_key(app.pos) == label and not f.s.found.has(label), "fresh " + label)
	# 在同一格丢下一件。先领取固定奖励，再调查才能取回，两者互不覆盖。
	var loose := 0x5c if k != 0x5c else 0x5d
	army.stash(loose)
	var index: int = f.s.armory.find_custom(func(a): return a[0] == loose)
	f.discard_one(f.s.armory, index)
	var before := quantity(k)
	var other := quantity(loose)
	var gold: int = f.s.gold
	check(f.investigate(), "search " + label)
	pages()
	var diff: int = f.s.gold - gold
	var correct: bool = (
		(diff >= army.db.rules.goldChest[k] and diff < 2 * army.db.rules.goldChest[k])
		if k < 8
		else quantity(k) == before + 1
	)
	check(
		f.s.found.has(label) and correct and not ui.busy(),
		"receive " + label + " #" + str(k) + " gold " + str(diff)
	)
	check(f.s.get("dropped", []) == [label, loose] and quantity(loose) == other, "ground stays " + label)
	if r.kind == "chests":
		check(app.grid.get_pixelv(cell()).r8 == 1, "chest opened " + label)
	var received := quantity(k)
	gold = f.s.gold
	check(f.investigate(), "search again " + label)
	pages()
	check(
		not f.s.has("dropped") and quantity(loose) == other + 1 and f.s.found.has(label), "recover " + label
	)
	check(f.investigate(), "empty " + label)
	pages()
	check(
		quantity(k) == received and quantity(loose) == other + 1 and f.s.gold == gold and not ui.busy(),
		"no duplicate " + label
	)
	completed += 1
	entered[r.code] = true
	print("PICK ", label, " ", r.code, " ", r.x, ",", r.y, " item=", k, " inputs=", inputs)


func early_tally():
	for scenario in [
		[3, Three.Step.HE_YI],
		[3, Three.Step.RAID],
		[4, Four.Step.DEATH],
		[4, Four.Step.ARROWS],
		[5, Five.Step.TALLY]
	]:
		f.s.chapter = scenario[0]
		c.set_stage(scenario[1])
		app.open_map(app.by_code["21"])
		app.place_test(23, 7)
		walk(Vector2i.UP)
		check(cell() == Vector2i(23, 6), "tally position")
		f.investigate()
		pages()
		check(
			not f.s.found.has("247,561") and not c.roster.carries(0x76),
			"tally hidden before Jingzhou " + str(scenario)
		)
		army.stash(0x5c)
		f.discard_one(f.s.armory, f.s.armory.find_custom(func(a): return a[0] == 0x5c))
		check(f.investigate(), "early ground search")
		pages()
		check(
			not f.s.has("dropped") and not f.s.found.has("247,561"),
			"early search must not swallow ground item"
		)
	f.s.flags.done_37 = true
	f.investigate()
	pages()
	check(c.roster.carries(0x76) and f.s.found.has("247,561"), "tally without inn hint")


func run():
	AudioServer.set_bus_mute(0, true)
	app = load("res://game/main.tscn").instantiate()
	app.get_node("Music").settings_path = ""
	root.add_child(app)
	app.set_process(false)
	ui = app.front
	c = ui.campaign
	f = ui.field
	army = f.army
	f.fast_text = true
	f.encounters = false
	f.records.folder = "user://treasure_test_" + str(OS.get_process_id())
	await process_frame
	key(KEY_ENTER)
	await process_frame
	key(KEY_ENTER)
	await process_frame
	preload("res://tools/support/dialogue_steps.gd").opening(ui)
	await process_frame
	pages()
	inject([8, 2, 3, 11], 65)
	early_tally()
	inject([8, 2, 3, 11], 65)
	f.s.chapter = 6
	f.s.flags.merge(
		{
			"done_37": true,
			"map_done": true,
			"meng_done": true,
			"meng_pass": true,
			"done_80": true,
			"dam_open": true,
			"done_49": true,
			"pass_burned": true
		}
	)
	c.set_stage(Step.LAST)
	topup()
	app.noclip = false
	var rows = JSON.parse_string(FileAccess.get_file_as_string(PLANS))
	if not rows is Array or rows.size() != 221:
		printerr("FAIL missing plans ", PLANS)
		quit(1)
		return
	var other := []
	for r in rows:
		if r.path == null:
			other.append(r.key)
			continue
		f.s.gold = 100
		examine(r)
		if ui.busy() or failures >= 18:
			break
	check(other == ["186,423", "69,2191", "385,927"], "single boat and two isolated originals " + str(other))
	check(completed == 218 and f.s.found.size() == 218, "walked all " + str(completed))
	print(
		"TREASURE ROUTES ",
		completed,
		" maps=",
		entered.size(),
		" inputs=",
		inputs,
		" checks=",
		checks,
		" failures=",
		failures
	)
	quit(1 if failures else 0)
