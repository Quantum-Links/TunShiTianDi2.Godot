extends SceneTree
## 用真实武将和计策表验证敌军的决策、资源限制与结算边界。
const Army = preload("res://game/state/army.gd")
const Battle = preload("res://game/battle/battle.gd")
var party := Army.new()
var b := Battle.new()
var checks := 0
var errors := 0
var decisions := 0
var ids := {}


class OrderProbe:
	extends "res://game/battle/battle.gd"
	var roll := 0

	func rand(n: int) -> int:
		return roll % n


func check(ok: bool, label: String):
	checks += 1
	if not ok:
		errors += 1
		if errors <= 12:
			printerr("FAIL ", label, " group=", b.fixed, " round=", b.round_no)


func setup(group: int, chapter := 5, land := 0):
	party.reset()
	party.state.chapter = chapter
	party.state.level = 55 if chapter == 6 else 38
	party.state.tp = 160
	party.state.order = [2, 3, 11, 70, 8]
	party.state.advisor = 8
	for id in party.state.order:
		var gear := [41, 72, 55] if chapter == 6 else [40, 48, 54]
		var wear := gear.map(func(k): return [k, 1, true])
		party.state.members[str(id)] = {"hp": party.maximum(id), "bag": [], "wear": wear}
	b.start(party, group, land)


func check_order(u: Dictionary):
	# 同一组随机数必须得到原卡指令、目标、扣费和下一次掷骰位置。
	var before := party.rng.state
	var sp: int = u.sp
	var expected := Battle.JPCommands.choose(b, u)
	var after := party.rng.state
	var paid: int = u.sp
	party.rng.state = before
	u.sp = sp
	var actual := b.opponent(u)
	decisions += 1
	ids[u.id] = true
	check(actual == expected, "order and target match FC")
	check(party.rng.state == after and u.sp == paid, "RNG and prepayment match FC")


func sweep():
	for group in party.db.battles.size():
		for mode in 4:
			setup(group)
			if b.ended != "":
				continue
			b.near_water = mode == 1
			b.near_trees = mode == 2
			if mode == 1:
				b.set_form(0, 3)
			if mode == 2:
				b.sides[0][0].status[46] = true
				b.buffs[0][32] = true
				b.sides[1].back().hp = 1
			if mode == 3:
				b.buffs[0][33] = true
				b.set_form(1, 8)
				if b.live(1).size() == 5:
					b.set_hp(b.sides[1].back(), 0)
			for u in b.live(1):
				check_order(u)
			b.initiative_bonus = false
			b.turn(true)
			if group == 29:
				check(b.queue.is_empty(), "pursuit keeps retreat orders")
			else:
				check(b.queue.size() == b.live(1).size(), "one command per enemy")
				for row in b.queue:
					check(row.cmd.action in ["hit", "spell"], "all orders fixed before action")
	for chapter in range(1, 7):
		for terrain in [0, 1, 3]:
			for i in 30:
				setup(Battle.RANDOM_ENCOUNTER, chapter, terrain)
				b.near_water = terrain == 3
				b.near_trees = terrain == 1
				for u in b.live(1):
					check_order(u)
		# 同一武将既能守城也能在野外带队。巡逻表单独核验，不能跳过守城时已见的武将。
		for id in party.db.patrols[chapter]:
			var leader := b.unit(id, 1, 0)
			leader.sp = leader.enemyTP
			b.sides[1][0] = leader
			check_order(leader)
	# 古城张飞是一条零兵力的地图事件，不能给他添加战斗回合。
	setup(16, 2)
	check(b.ended == "win" and b.live(1).is_empty(), "Gucheng event has no active opponent")
	for group in party.db.battles.size():
		if group == 16:
			continue
		for id in party.db.battles[group]:
			if id:
				check(ids.has(id), "all active enemies " + str(id))
	for id in range(251, 256):
		check(ids.has(id), "every patrol type")


func check_queue(group: int):
	setup(123, 6)
	party.state.advisor = 0
	var probe := OrderProbe.new()
	probe.start(party, group, 0)
	probe.initiative_bonus = false
	var soldier := probe.unit(252, 1, 0)
	soldier.sp = 0
	probe.sides[1] = [soldier]
	var team := probe.live(0)
	check(team.size() == 5, "five field targets")
	probe.set_hp(team[4], 1)
	# $9AAE 五人健在。即使最后一人只剩一兵，选人仍按原表，允许随机重复。
	var slots := [0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 0, 0, 0]
	for roll in slots.size():
		probe.roll = roll
		probe.turn(true)
		var cmd: Dictionary = probe.queue[0].cmd
		check(cmd.action == "hit" and is_same(cmd.target, team[slots[roll]]), "FC target " + str(roll))
	# 最后一轮已选中首位，若其倒下，普攻顺延至下一位。
	probe.set_hp(team[0], 0)
	check(probe.step() and is_same(probe.victim, team[1]), "retarget fallen target")

	# 荀彧按原卡在排队时付火神计的费用，执行时不能再扣一次。
	probe.roll = 0
	var caster := probe.unit(140, 1, 0)
	caster.sp = caster.enemyTP
	probe.sides[1] = [caster]
	probe.turn(true)
	var order: Dictionary = probe.queue[0].cmd
	var remaining: int = caster.enemyTP - probe.rules.enemySP[5]
	check(order.k == 5 and order.get("prepaid", false) and caster.sp == remaining, "spell prepaid")
	check(probe.step() and probe.tactic == 5 and caster.sp == remaining, "spell paid only once")


func _initialize():
	party.db = Army.integers(preload("res://data/system.json").data.duplicate(true))
	party.rng.seed = 830242
	sweep()
	# 随机战、普通剧情战、城战和末战均在排队时选定目标与计策。
	for group in [Battle.RANDOM_ENCOUNTER, 0, 47, 123]:
		check_queue(group)
	print(
		"ENEMY AI ",
		checks,
		" checks, ",
		decisions,
		" choices, ",
		ids.size(),
		" enemy IDs, ",
		errors,
		" failures"
	)
	quit(int(errors > 0))
