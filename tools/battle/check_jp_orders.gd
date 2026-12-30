extends SceneTree
## 对照日版 $9A46、$9AAE、$9CDA 与 $9D09 的指令选择。
const Army = preload("res://game/state/army.gd")
const Battle = preload("res://game/battle/battle.gd")
const JP = Battle.JPCommands
const PATH = "res://tools/fixtures/orders.json"
var army := Army.new()
var b := Battle.new()
var checks := 0
var failures := 0


func check(ok: bool, where: String, row: Array = []):
	checks += 1
	if not ok:
		failures += 1
		if failures <= 10:
			printerr("FAIL ", where, " ", row)


func team(mask: int, ids: Array) -> Array:
	var actors := []
	for i in 5:
		if mask & (1 << i):
			actors.append({"slot": i, "id": ids[i]})
	return actors


func payment():
	# 日版 $9D99 先扣赤心计 2 点，再受 $B9BF 心乱计影响。用原编组王植和
	# 固定乱数下令，仅保留他的排队项，以便在出手前插入干扰。
	for effect in [44, 39, 0]:
		army.reset()
		b.start(army, 12, 0)
		b.initiative_bonus = false
		var u: Dictionary = b.sides[1][0]
		u.hp = u.max_hp / 8
		u.sp = 21
		army.rng.seed = 1
		b.turn()
		b.queue = b.queue.filter(func(row): return is_same(row.unit, u))
		check(b.queue.size() == 1 and b.queue[0].cmd.k == 16 and u.sp == 19, "paid at selection")
		var hp: int = u.hp
		if effect == 44:
			var hero: Dictionary = b.sides[0][0]
			army.state.advisor = hero.id
			army.state.tp = 100
			army.state.spent = 0
			# 选择一个原版智力差判定会通过的种子，保留心乱计自身的命中与扣费。
			var probe := RandomNumberGenerator.new()
			for seed_value in range(1, 256):
				probe.seed = seed_value
				if Battle.FCRandom.strategy(probe.randi(), false).y == 0:
					army.rng.seed = seed_value
					break
			b.magic(hero, u, 44)
			check(b.spell_success, "drain hit")
			check(u.sp == 0, "drain after selection")
		elif effect == 39:
			u.status[39] = true
		b.step()
		check(u.sp == (0 if effect == 44 else 19), "no refund or double charge")
		check(u.hp == hp if effect == 39 else u.hp > hp, "queued effect", [effect, b.message])


func _initialize():
	if not FileAccess.file_exists(PATH):
		printerr("FAIL 缺少指令样本")
		quit(1)
		return
	var samples: Dictionary = Army.integers(JSON.parse_string(FileAccess.get_file_as_string(PATH)))
	army.setup()
	army.reset()
	b.start(army, 0, 0)
	check(
		(
			samples.chances.size() == 232
			and samples.families.size() == 176
			and samples.targets.size() == 62
			and samples.baima.size() == 186
			and samples.orders.size() == 1886
		),
		"sample size"
	)
	for row in samples.chances:
		check(JP.chance(b.jp, row[0], row[1], row[2]) == row[3], "chance", row)
	for row in samples.families:
		for roll in 16:
			check(
				JP.family(b.jp, row[0], row[1], roll, bool(row[2]), bool(row[3]), row[4]) == row[5][roll],
				"family",
				row
			)
	for row in samples.orders:
		var unit := {"sp": row[3]}
		var picked := JP.pick(army, row[0], row[1], row[2], unit.sp)
		check(picked == row[5], "six slots", row)
		b.near_water = row[4] != 1
		b.buffs[0].form = 7 if row[4] == 2 else 0
		b.plans = {4: b.choice("spell", {}, 28)} if row[4] == 3 else {}
		var accepted := JP.admit(b, unit, picked)
		check(accepted == row[6], "water formation", row)
		check(unit.sp == row[7], "paid at order selection", row)
	for row in samples.targets:
		var targets := team(row[1], [1, 2, 3, 4, 5])
		for roll in 16:
			check(JP.target_at(b.jp, targets, roll).slot == row[2][roll], "target", row)
	for row in samples.baima:
		var targets := team(row[2], row[1])
		check(JP.ambush(row[0], targets, targets[0]).slot == row[4], "Baima", row)
	army.rng.seed = 20261225
	b.start(army, 0, 0)
	b.initiative_bonus = false
	b.turn()
	var enemies := 0
	for row in b.queue:
		if row.unit.side == 1:
			enemies += 1
			check(row.cmd.action in ["hit", "spell"], "orders set before first action")
	check(enemies > 0, "opposing army")
	payment()
	print("JP ORDERS checks=", checks, " failures=", failures)
	quit(int(failures > 0))
