extends RefCounted
## One authority owns a match and its two hidden orders.

var id: String
var kind: String
var teams := []
var front := [0, 0]
var turn := 1
var winner := -1
var caught := ""
var events := []
var orders := {}
var rng := RandomNumberGenerator.new()

func _init(mode: String, sides: Array) -> void:
	id = Crypto.new().generate_random_bytes(12).hex_encode()
	kind = mode
	rng.randomize()
	for side in sides:
		var team := []
		for species_id in side.team:
			var level := int(side.pets[species_id])
			var stats := Dex.stats(species_id, level)
			team.append({"id":species_id,"level":level,"hp":stats.hp,"max_hp":stats.hp,
				"attack":stats.attack,"speed":stats.speed,"energy":2})
		teams.append(team)

func active(side: int) -> Dictionary:
	return teams[side][front[side]]

func submit(side: int, round_id: int, action: String, choice: String) -> bool:
	if side not in [0,1] or winner >= 0 or round_id != turn or orders.has(side):
		return false
	var pet := active(side)
	match action:
		"skill":
			if choice not in Dex.species[pet.id].skills or Dex.skills[choice].cost > pet.energy:
				return false
		"swap":
			if not choice.is_valid_int():
				return false
			var slot := choice.to_int()
			if slot < 0 or slot >= teams[side].size() or slot == front[side] or teams[side][slot].hp <= 0:
				return false
		"capture":
			if side != 0 or kind != "wild":
				return false
		_:
			return false
	orders[side] = {"action":action,"choice":choice,"slot":front[side]}
	return true

func resolve() -> void:
	if orders.size() != 2 or winner >= 0:
		return
	events.clear()
	var first := 0
	var left := _priority(0)
	var right := _priority(1)
	if right > left or (left == right and rng.randi_range(0, 1) == 1):
		first = 1
	for side in [first, 1 - first]:
		var order: Dictionary = orders[side]
		if winner >= 0 or order.slot != front[side]:
			continue
		match order.action:
			"skill": _strike(side, order.choice)
			"swap": _switch(side, order.choice.to_int())
			"capture": _capture()
	orders.clear()
	if winner < 0:
		turn += 1

func _priority(side: int) -> int:
	var bonus := 1000 if orders[side].action in ["swap","capture"] else 0
	return bonus + int(active(side).speed)

func _switch(side: int, slot: int) -> void:
	var previous = Dex.species[active(side).id]
	front[side] = slot
	var next := active(side)
	var pet = Dex.species[next.id]
	var heal := 0
	if Dex.NOURISHES[previous.element] == pet.element:
		heal = mini(next.max_hp - next.hp, ceili(next.max_hp * 0.18))
		next.hp += heal
	next.energy = mini(3, next.energy + 1)
	events.append({"type":"swap","side":side,"slot":slot,"text":"%s 接替首发%s。" % [pet.title,"，相生恢复 %d 体力" % heal if heal else ""]})

func _strike(side: int, skill_id: String) -> void:
	var attacker := active(side)
	var defender := active(1 - side)
	var source = Dex.species[attacker.id]
	var target = Dex.species[defender.id]
	var skill: Dictionary = Dex.skills[skill_id]
	var rate := Dex.multiplier(source.element, target.element)
	var damage := roundi((attacker.attack + skill.power) * rate) + int(skill.extra)
	attacker.energy = mini(3, attacker.energy + 1) if skill.cost == 0 else int(attacker.energy - skill.cost)
	defender.hp = maxi(0, defender.hp - damage)
	var detail := " · 克制" if rate > 1.0 else (" · 受制" if rate < 1.0 else "")
	if skill.extra:
		detail += " · 含%s伤 %d" % [skill.bonus, skill.extra]
	events.append({"type":"strike","side":side,"slot":front[side],"target":front[1-side],"damage":damage,"bonus":skill.bonus,
		"text":"%s · %s → %s  −%d%s" % [source.title,skill.title,target.title,damage,detail]})
	if defender.hp == 0:
		for i in teams[1-side].size():
			if teams[1-side][i].hp > 0:
				front[1-side] = i
				events.append({"type":"enter","side":1-side,"slot":i,"text":"%s 倒下，%s 接阵。" % [target.title,Dex.species[active(1-side).id].title]})
				return
		winner = side

func _capture() -> void:
	var target := active(1)
	var ratio := float(target.hp) / float(target.max_hp)
	var chance := 1.0 if ratio <= 0.25 else 0.18 + 0.68 * (1.0 - ratio)
	if rng.randf() < chance:
		caught = target.id
		winner = 0
		events.append({"type":"capture","text":"缔契成功，%s 回应了你的召唤。" % Dex.species[caught].title})
	else:
		events.append({"type":"miss","text":"灵兽挣脱了契印。降低其体力可提高成功率。"})

func ai_order(side: int) -> void:
	var actor := active(side)
	var skill: String = Dex.species[actor.id].skills[1] if actor.energy >= 2 else "strike"
	submit(side, turn, "skill", skill)

func view(side: int) -> Dictionary:
	return {"id":id,"kind":kind,"teams":teams.duplicate(true),"front":front.duplicate(),
		"turn":turn,"winner":winner,"caught":caught,"events":events.duplicate(true),
		"side":side,"locked":orders.has(side)}
