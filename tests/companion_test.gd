extends Node
## Familiars, steeds and other summoned creatures (CombatEngine "companions & mounts", combat.special "summon"):
## the new beasts, the generic summon, Find Familiar (forms, own initiative, no attacks, Help, touch delivery,
## dismiss and recall, the 10 gp, ritual casting), Find Steed, Phantom Steed, and how they are owned, saved
## and taken along by the session. Riding is covered by mount_test.
## Run: Godot --headless --path . res://tests/companion_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
const GAME := "zz companion_test (delete me)"
const ANN := 2    # a pretend peer id: the player is added with Session._join_character, as a real join does

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

var st: Dictionary
var eng: CombatEngine

func board(w := 30, h := 14) -> void:
	st = EngineBase.new_state(w, h)
	eng = CombatEngine.new(st)

func premade(part: String) -> Dictionary:
	for ch in CharacterStore.premades():
		if part in str(ch.name):
			return ch.duplicate(true)
	return {}

func add_pc(sheet: Dictionary, at: Vector2i, owner := 1) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), sheet, owner)
	c.pos = at
	c.coins = {"gp": 50}
	st.combatants[c.id] = c
	return c

func add_mon(mid: String, team: String, at: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_monster(eng.new_id("m"), mid)
	c.team = team
	c.pos = at
	st.combatants[c.id] = c
	return c

## Quill with Phantom Steed in the book and prepared (as a 5th-level wizard would have it).
func wizard_sheet() -> Dictionary:
	var ch := premade("Quill")
	ch.classes = [{"id": "artificer", "level": 1, "subclass": ""}, {"id": "wizard", "level": 5, "subclass": "scribes"}]
	ch.spells = {"artificer": ["guidance", "magic_stone", "cure_wounds", "faerie_fire"],
		"wizard": ["fire_bolt", "shocking_grasp", "mage_hand", "shield", "magic_missile", "misty_step", "phantom_steed"]}
	ch.spellbook = ["shield", "find_familiar", "magic_missile", "misty_step", "phantom_steed", "detect_magic"]
	return ch

func paladin_sheet() -> Dictionary:
	var ch := premade("Seraphine")
	ch.spells = {"paladin": ["bless", "cure_wounds", "shield_of_faith", "divine_favor", "find_steed"]}
	return ch

func act(c: Dictionary, aid: String) -> Dictionary:
	return eng.find_action(c, aid)

func familiar_of(c: Dictionary) -> Dictionary:
	var l: Array = eng.companions_of(c, "familiar")
	return l[0] if not l.is_empty() else {}

func wealth(c: Dictionary) -> int:
	return Inventory.wealth_cp(Inventory.coins(c))

## Give `c` the turn in a fight that is under way.
func give_turn(c: Dictionary) -> void:
	st.turn = st.order.find(c.id)
	eng.begin_turn(c)

func _ready() -> void:
	_bestiary()
	_generic()
	_familiar()
	_familiar_in_a_fight()
	_water_forms()
	_touch()
	_dismiss_recall()
	_steed()
	_phantom()
	await _session()
	print("COMPANION TEST: %d passed, %d failed" % [passes, fails])
	if fails > 0:
		print("COMPANION TEST FAILED")
	get_tree().quit(1 if fails > 0 else 0)

func _bestiary() -> void:
	print("== bestiary")
	for mid in ["owl", "bat", "cat", "hawk", "rat", "raven", "weasel", "frog", "spider", "pseudodragon", "warhorse", "riding_horse", "pony", "mule", "mastiff",
			"camel", "elk", "crab", "lizard", "poisonous_snake"]:
		var m: Dictionary = Data.monster(mid)
		check(not m.is_empty(), "%s is in the bestiary" % mid)
		if m.is_empty():
			continue
		var c: Dictionary = CombatantFactory.from_monster("probe", mid)
		check(int(c.max_hp) >= 1 and int(c.ac) >= 9 and c.scores.size() == 6, "%s builds a creature" % mid)
	var owl: Dictionary = CombatantFactory.from_monster("o", "owl")
	check(int(owl.fly) == 60 and owl.tags.has("flyby") and owl.size == "tiny" and int(owl.max_hp) == 1, "an owl flies 60 ft with Flyby")
	check(Lighting.sense_ft(owl, "darkvision") == 120, "an owl has darkvision 120 ft")
	var wh: Dictionary = CombatantFactory.from_monster("w", "warhorse")
	check(wh.size == "large" and int(wh.sz) == 2 and int(wh.speed) == 60 and int(wh.max_hp) == 19 and int(wh.attacks[0].to_hit) == 6, "a warhorse is Large, speed 60, 19 HP, hooves +6")
	var rh: Dictionary = CombatantFactory.from_monster("r", "riding_horse")
	check(rh.size == "large" and int(rh.speed) == 60 and int(rh.max_hp) == 13 and int(rh.ac) == 10, "a riding horse is Large, speed 60, 13 HP, AC 10")
	check(str(Data.monster("pony").size) == "medium" and str(Data.monster("mastiff").size) == "medium" and str(Data.monster("mule").size) == "medium", "ponies, mules and mastiffs are Medium")
	check(str(Data.monster("pseudodragon").type) == "dragon" and CombatantFactory.from_monster("p", "pseudodragon").tags.has("magic_resistance"), "a pseudodragon is a dragon with Magic Resistance")

func _generic() -> void:
	print("== generic summon")
	board()
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4), ANN)
	var o: Dictionary = eng.summon_creature(wiz, "mastiff", Vector2i(6, 4))
	check(not o.is_empty() and st.combatants.has(o.id), "a bestiary creature is summoned")
	check(o.kind == "summon" and o.team == wiz.team and int(o.owner) == ANN and str(o.summoner) == str(wiz.id), "it is its summoner's: same side, same player")
	check(o.pos == Vector2i(6, 4) and int(o.max_hp) == 5 and int(o.attacks[0].to_hit) == 3, "it stands where it was called, with the bestiary's numbers")
	check(o.get("vanishes", false) and o.get("dismissable", false) and not o.get("no_attack", false) and not o.get("own_init", false), "it can be dismissed, can attack, and acts with its summoner")
	var o2: Dictionary = eng.summon_creature(wiz, "mastiff", Vector2i(6, 4))
	check(o2.name == "Mastiff 2" and o2.pos != o.pos, "a second one gets its own name and space")
	check(eng.summon_creature(wiz, "no_such_beast", Vector2i(6, 4)).is_empty(), "an unknown creature isn't summoned")
	# Its summoner can dismiss it with an action.
	var da := act(wiz, "dismiss:" + str(o.id))
	check(not da.is_empty() and da.enabled and da.cost == "action", "the summoner has a Dismiss action for it")
	check(eng.execute(wiz.id, "dismiss:" + str(o.id), {}) and not st.combatants.has(o.id), "dismissed, it is gone from the map")
	# In a fight it acts right after its summoner and can attack; at 0 HP it vanishes.
	var gob := add_mon("goblin", "enemy", Vector2i(7, 5))
	gob.hp = 200
	gob.max_hp = 200
	eng.start_combat()
	check(st.order.find(o2.id) == st.order.find(wiz.id) + 1, "a summon takes its turn right after its summoner")
	give_turn(o2)
	check(act(o2, "atk:m0").enabled, "a summoned mastiff can bite")
	eng.apply_damage(o2, [{"amount": 50, "type": "fire"}], gob)
	check(o2.dead and o2.get("gone", false), "at 0 HP it vanishes")
	eng.end_turn()
	check(not st.combatants.has(o2.id) and not o2.id in st.order, "and is taken off the map and out of the order when its turn passes")
	check(not eng.current().is_empty() and eng.alive(eng.current()), "the fight goes on with the next creature")
	# A timed, concentration-free summon ends with its marker; a concentration one with the concentration.
	board()
	wiz = add_pc(wizard_sheet(), Vector2i(4, 4))
	var t1: Dictionary = eng.summon_creature(wiz, "rat", Vector2i(5, 4))
	t1.summon_group = "gx"
	eng.add_effect(wiz, {"name": "Rat", "tag": "summon_timer", "src": wiz.id, "summon_group": "gx", "rounds": 2, "tick_cid": wiz.id, "tick_on": "start"})
	eng.tick_effects(wiz.id, "start")
	check(not t1.dead, "a timed summon lasts while its marker does")
	eng.tick_effects(wiz.id, "start")
	check(t1.dead and t1.get("gone", false), "and leaves when the time is up")
	var t2: Dictionary = eng.summon_creature(wiz, "rat", Vector2i(5, 5))
	t2.conc_summon = wiz.id + ":summon_beast"
	eng.start_concentration(wiz, "summon_beast", "Summon Beast")
	eng.end_concentration(wiz, true)
	check(t2.dead and t2.get("gone", false), "a concentration summon leaves with the concentration")

func _familiar() -> void:
	print("== find familiar")
	board()
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4), ANN)
	var a := act(wiz, "rit:find_familiar")
	check(not a.is_empty() and a.enabled, "Find Familiar can be cast as a ritual from the spellbook")
	check(act(wiz, "sp:find_familiar").is_empty(), "it isn't prepared, so only the ritual is offered")
	check(a.target == "point" and int(a.range) == 10, "the familiar appears at a point within 10 ft")
	check(a.get("choices", []).size() == 15 and str(a.get("choice_key", "")) == "form", "the caster picks one of fifteen forms (three of them water forms)")
	check(a.choices.any(func(r): return r[0] == "owl" and "fly 60 ft" in str(r[1]) and "darkvision 120 ft" in str(r[1])), "each form shows its numbers (owl: fly 60 ft, darkvision 120 ft)")
	check(a.get("choices2", []).size() == 3 and str(a.get("choice_key2", "")) == "spirit", "and whether it is a celestial, fey or fiend")
	check(CombatEngine.action_cast_seconds(a, Data.spell("find_familiar")) == 4200, "the ritual takes 1 hour 10 minutes")
	# Ten gold pieces of materials, used up.
	wiz.coins = {"gp": 9, "sp": 9}
	a = act(wiz, "rit:find_familiar")
	check(not a.enabled and "10 gp" in str(a.reason), "without 10 gp of materials it can't be cast (%s)" % str(a.reason))
	check(not eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "owl"}}) and familiar_of(wiz).is_empty(), "the engine refuses it too")
	wiz.coins = {"gp": 25}
	var slots_before: Array = wiz.slots_used.duplicate()
	check(not eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(12, 4), "opts": {"form": "owl"}}), "a point more than 10 ft away is out of range")
	check(wealth(wiz) == 2500, "and nothing was paid for the failed casting")
	check(eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "owl", "spirit": "celestial"}}), "the ritual is cast")
	var owl := familiar_of(wiz)
	check(not owl.is_empty() and owl.monster_id == "owl" and owl.pos == Vector2i(5, 4), "an owl familiar appears at the chosen point")
	check(wealth(wiz) == 1500, "10 gp of materials are used up (%d cp left)" % wealth(wiz))
	check(wiz.slots_used == slots_before, "a ritual spends no spell slot")
	check(str(owl.type) == "celestial" and "celestial" in str(owl.summary), "it is a celestial, not a beast")
	check(int(owl.owner) == ANN and owl.team == "party" and str(owl.summoner) == str(wiz.id) and owl.kind == "summon", "it belongs to the wizard's player")
	check(owl.get("familiar", false) and owl.get("own_init", false) and owl.get("no_attack", false) and owl.get("vanishes", false), "it is flagged as a familiar")
	check(int(owl.fly) == 60 and int(owl.max_hp) == 1, "with an owl's statistics")
	# What it can and can't do.
	var acts: Array = eng.get_actions(owl)
	check(not acts.any(func(x): return str(x.id).begins_with("atk:")), "a familiar has no attack actions")
	check(eng.attacks_of(owl).is_empty() and eng.best_melee(owl).is_empty(), "nor any attack to make an opportunity attack with")
	for id in ["help", "dash", "disengage", "dodge", "hide"]:
		check(acts.any(func(x): return x.id == id and x.enabled), "a familiar can %s" % id)
	# Casting again gives it a new form: still one familiar.
	check(eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(4, 5), "opts": {"form": "cat", "spirit": "fiend"}}), "the spell is cast again")
	var fams: Array = eng.companions_of(wiz, "familiar")
	check(fams.size() == 1 and fams[0].monster_id == "cat" and str(fams[0].type) == "fiend" and not st.combatants.has(owl.id), "the familiar takes the new form (one familiar only)")
	check(wealth(wiz) == 500, "and another 10 gp is used up")
	# Unknown form or spirit: the first on the list.
	wiz.coins = {"gp": 30}
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(4, 5), "opts": {"form": "tarrasque", "spirit": "dragon"}})
	check(familiar_of(wiz).monster_id == "owl" and str(familiar_of(wiz).type) == "fey", "a form the spell doesn't offer falls back to the first one")
	# A monster caster (no purse) isn't asked for gold.
	var mage := add_mon("mage", "party", Vector2i(10, 10))
	mage.casting[0].spells.append("find_familiar")
	check(eng.spell_gold_cost(mage, {"spell": "find_familiar"}, Data.spell("find_familiar")) == 0, "a creature with no purse isn't asked for the 10 gp")
	# Not in a fight: the casting time is an hour.
	add_mon("goblin", "enemy", Vector2i(20, 4))
	eng.start_combat()
	give_turn(wiz)
	check(act(wiz, "rit:find_familiar").is_empty() and not act(wiz, "ritq:find_familiar").get("enabled", false), "Find Familiar can't be cast in a fight")

func _familiar_in_a_fight() -> void:
	print("== a familiar in a fight")
	board()
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4))
	var fighter := add_pc(premade("Grukka"), Vector2i(8, 5))
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "owl"}})
	var owl := familiar_of(wiz)
	var gob := add_mon("goblin", "enemy", Vector2i(9, 5))
	gob.hp = 300
	gob.max_hp = 300
	# Own initiative: with a huge bonus it goes first, with a terrible one last. (A summon would follow the wizard.)
	owl.init_bonus = 100
	eng.start_combat()
	check(owl.id in st.order and st.order[0] == owl.id, "the familiar rolls its own initiative (first, with +100)")
	eng.end_combat()
	owl.init_bonus = -100
	eng.start_combat()
	check(st.order[-1] == owl.id, "and comes last with -100 (%s)" % str(st.order))
	check(st.order.size() == 4, "everyone is in the order once (%s)" % str(st.order))
	# Help: the familiar distracts the goblin, and the next ally attack has advantage.
	give_turn(owl)
	eng.move(owl, Vector2i(9, 4))
	check(eng.dist(owl, gob) <= 5, "the owl flies up to the goblin")
	check(eng.attack_advantage(fighter, gob, true, eng.best_melee(fighter)) <= 0, "no advantage for the fighter yet")
	check(eng.execute(owl.id, "help", {"targets": [gob.id]}), "the familiar takes the Help action")
	check(eng.has_tag(gob, "helped"), "the goblin is distracted")
	check(eng.attack_advantage(fighter, gob, true, eng.best_melee(fighter)) > 0, "the fighter's next attack on it has advantage")
	# Flyby: the owl flies off without drawing an opportunity attack.
	check(eng.opportunity_threats(owl, [Vector2i(9, 3), Vector2i(9, 2), Vector2i(9, 1)]).is_empty(), "an owl's Flyby: leaving the goblin's reach provokes nothing")
	gob.turn.reaction = true
	eng.move(owl, Vector2i(9, 1))
	check(gob.turn.get("reaction", true) and int(owl.hp) == 1, "the goblin keeps its reaction and the owl is unharmed")
	# The familiar makes no opportunity attacks itself.
	eng.move(owl, Vector2i(9, 4), true)
	check(eng.opportunity_threats(gob, [Vector2i(10, 6), Vector2i(11, 7)]).all(func(o): return o.id != owl.id), "a familiar threatens no opportunity attack")
	# A cat has no Flyby: walking away from the goblin provokes.
	eng.end_combat()
	wiz.coins = {"gp": 50}
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "cat"}})
	var cat := familiar_of(wiz)
	cat.pos = Vector2i(9, 4)
	eng.start_combat()
	give_turn(cat)
	check(eng.opportunity_threats(cat, [Vector2i(9, 3), Vector2i(9, 2)]).size() == 1, "a cat familiar does provoke when it walks off")
	# It dies on its own turn (the goblin's opportunity attack): gone when the turn passes, and the order holds.
	gob.attacks[0].to_hit = 100
	gob.tags["halfling_lucky"] = true   # a natural 1 is rerolled, so the attack all but always lands
	var n_before: int = st.order.size()
	eng.move(cat, Vector2i(9, 1))
	check(cat.dead and cat.get("gone", false), "the goblin's opportunity attack ends the 2 HP cat")
	check(st.combatants.has(cat.id), "it stays in the record until its turn passes")
	var nxt_id: String = st.order[(int(st.turn) + 1) % st.order.size()]
	eng.end_turn()
	check(not st.combatants.has(cat.id) and st.order.size() == n_before - 1, "then it is off the map and out of the order")
	check(eng.current().id == nxt_id, "and the turn passes to whoever was next")
	check(familiar_of(wiz).is_empty() and not wiz.has("pocket_familiar"), "the wizard has no familiar now (cast again to call it back)")


## Find Familiar's water forms (octopus, quipper, sea horse) and swimming: water isn't difficult terrain for a
## swimmer, a swimmer in water moves at its swimming speed, and a creature with no land speed never leaves it.
func _water_forms() -> void:
	print("== water forms")
	board(30, 24)
	# A pool: columns 6-12, rows 2-6.
	for x in range(6, 13):
		for y in range(2, 7):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4), ANN)
	var a := act(wiz, "rit:find_familiar")
	check(a.choices.any(func(r): return r[0] == "quipper" and "water only" in str(r[1]) and "swim 40 ft" in str(r[1])), "the quipper is listed as water only, swim 40 ft")
	check(a.choices.any(func(r): return r[0] == "octopus" and "5 ft" in str(r[1]) and "swim 30 ft" in str(r[1])), "the octopus walks 5 ft and swims 30 ft")
	var q := CombatantFactory.from_monster("q", "quipper")
	check(int(q.swim) == 40 and q.get("water_only", false) and q.tags.has("blood_frenzy"), "a quipper swims 40 ft, only in water, with Blood Frenzy")
	var oc := CombatantFactory.from_monster("o", "octopus")
	check(int(oc.swim) == 30 and not oc.get("water_only", false), "an octopus can leave the water")
	# No water near the point: refused before the gold is spent.
	wiz.coins = {"gp": 30}
	board_far_from_water(wiz)
	check(not eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(4, 20), "opts": {"form": "quipper"}}), "a quipper can't be called where there is no water")
	check(wealth(wiz) == 3000 and familiar_of(wiz).is_empty(), "and nothing was paid or summoned")
	wiz.pos = Vector2i(4, 4)
	# Next to the pool: it appears in the water, even if the point picked is the bank.
	check(eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "quipper", "spirit": "fey"}}), "a quipper is called beside the pool")
	var fish := familiar_of(wiz)
	check(not fish.is_empty() and eng.cell(fish.pos) == EngineBase.WATER, "it appears in the water (%s)" % str(fish.get("pos", "")))
	check(eng.eff_speed(fish) == 40, "it moves at its swimming speed (%d)" % eng.eff_speed(fish))
	var reach: Dictionary = eng.reachable(fish, 40)
	var dry := false
	for p in reach.keys():
		if eng.cell(p) != EngineBase.WATER:
			dry = true
	check(not dry, "it can't move out of the water")
	check(reach.has(Vector2i(12, 2)) or reach.has(Vector2i(12, 6)), "but swims the length of the pool (water isn't difficult terrain for it)")
	# A walker wading in pays double; a swimmer doesn't.
	var fighter := add_pc(premade("Seraphine"), Vector2i(5, 3))
	st.in_combat = true
	var wade: Dictionary = eng.reachable(fighter, 30)
	check(wade.has(Vector2i(6, 3)) and int(wade[Vector2i(6, 3)].cost) == 10, "a walker wades into water at double cost")
	var octo := add_mon("octopus", "party", Vector2i(7, 5))
	check(eng.eff_speed(octo) == 30, "an octopus in the water swims 30 ft")
	var rr: Dictionary = eng.reachable(octo, 30)
	check(rr.has(Vector2i(11, 5)) and int(rr[Vector2i(11, 5)].cost) == 20, "and isn't slowed by water")
	octo.pos = Vector2i(2, 10)
	check(eng.eff_speed(octo) == 5, "out of the water it crawls 5 ft")
	st.in_combat = false
	# Blood Frenzy.
	var gob := add_mon("goblin", "enemy", Vector2i(20, 10))
	var q2 := add_mon("quipper", "party", Vector2i(21, 10))
	check(eng.attack_advantage(q2, gob, true) <= 0, "no frenzy against an unhurt creature")
	gob.hp = int(gob.max_hp) - 1
	check(eng.attack_advantage(q2, gob, true) > 0, "Blood Frenzy: advantage against a hurt one")

func board_far_from_water(wiz: Dictionary) -> void:
	wiz.pos = Vector2i(4, 20)
func _touch() -> void:
	print("== touch spells through the familiar")
	board(40, 14)
	var wiz := add_pc(wizard_sheet(), Vector2i(2, 4))
	var ally := add_pc(premade("Grukka"), Vector2i(14, 4))
	ally.hp = 5
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(3, 4), "opts": {"form": "owl"}})
	var owl := familiar_of(wiz)
	var gob := add_mon("goblin", "enemy", Vector2i(14, 6))
	gob.hp = 300
	gob.max_hp = 300
	owl.init_bonus = 100
	eng.start_combat()
	give_turn(wiz)
	var cure := act(wiz, "sp:cure_wounds")
	check(not cure.is_empty() and int(cure.range) == 5, "Cure Wounds is a touch spell")
	check(eng.touch_courier(wiz, cure, ally).is_empty(), "with the owl beside the wizard, it can't reach the fighter 60 ft away")
	check(not eng.execute(wiz.id, "sp:cure_wounds", {"targets": [ally.id], "slot": 1}) and int(ally.hp) == 5, "so the touch is out of range")
	owl.pos = Vector2i(14, 5)
	check(str(eng.touch_courier(wiz, cure, ally).get("id", "")) == str(owl.id), "with the owl beside the fighter, it can deliver the touch")
	var used: int = int(wiz.slots_used[0])
	check(eng.execute(wiz.id, "sp:cure_wounds", {"targets": [ally.id], "slot": 1}), "Cure Wounds is cast through the familiar")
	check(int(ally.hp) > 5 and int(wiz.slots_used[0]) == used + 1, "the fighter is healed and the slot is spent")
	check(not owl.turn.get("reaction", true), "the familiar used its reaction")
	check(st.log.any(func(l): return "delivers the touch" in str(l)), "the log says who delivered it")
	# No reaction left: no second delivery this round.
	give_turn(wiz)
	check(eng.touch_courier(wiz, cure, ally).is_empty(), "its reaction is spent, so it can't deliver another this round")
	# A touch attack: Shocking Grasp at the goblin beside the owl, with the wizard's own attack bonus.
	give_turn(owl)
	give_turn(wiz)
	var grasp := act(wiz, "sp:shocking_grasp")
	check(str(eng.touch_courier(wiz, grasp, gob).get("id", "")) == str(owl.id), "Shocking Grasp can go through the familiar too")
	gob.ac = -50
	wiz.tags["halfling_lucky"] = true   # a natural 1 is rerolled, so the attack all but always lands
	var hp0: int = int(gob.hp)
	check(eng.execute(wiz.id, "sp:shocking_grasp", {"targets": [gob.id]}) and int(gob.hp) < hp0, "the goblin takes the shock")
	# Not a ranged spell, not beyond 100 ft, and not with the familiar out of reach of the target.
	give_turn(owl)
	give_turn(wiz)
	check(eng.touch_courier(wiz, act(wiz, "sp:magic_missile"), gob).is_empty(), "a ranged spell isn't delivered by the familiar")
	owl.pos = Vector2i(16, 9)
	check(eng.touch_courier(wiz, cure, ally).is_empty(), "the familiar must be within 5 ft of the target")
	owl.pos = Vector2i(14, 5)
	wiz.pos = Vector2i(38, 12)
	check(eng.dist(wiz, owl) > 100 and eng.touch_courier(wiz, cure, ally).is_empty(), "and within 100 ft of the caster")
	# Someone else's familiar won't do.
	wiz.pos = Vector2i(2, 4)
	check(eng.touch_courier(ally, cure, gob).is_empty(), "only the caster's own familiar delivers its spells")

func _dismiss_recall() -> void:
	print("== dismissing and recalling the familiar")
	board()
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4), ANN)
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "weasel", "spirit": "fey"}})
	var fam := familiar_of(wiz)
	check(act(wiz, "recall_familiar").is_empty(), "nothing to recall while the familiar is out")
	check(eng.execute(wiz.id, "dismiss:" + str(fam.id), {}), "the wizard dismisses the familiar")
	check(not st.combatants.has(fam.id) and familiar_of(wiz).is_empty(), "it is gone from the map")
	var pf = wiz.get("pocket_familiar", null)
	check(pf is Dictionary and str(pf.get("monster_id", "")) == "weasel" and str(pf.get("type", "")) == "fey", "and waits in its pocket dimension, on the wizard's own record")
	var ra := act(wiz, "recall_familiar")
	check(not ra.is_empty() and ra.enabled and ra.target == "point" and int(ra.range) == 30 and "Weasel" in str(ra.name), "the wizard can recall it to a point within 30 ft")
	check(not eng.execute(wiz.id, "recall_familiar", {"cell": Vector2i(20, 4)}), "not further than 30 ft")
	check(eng.execute(wiz.id, "recall_familiar", {"cell": Vector2i(9, 4)}), "the familiar is recalled")
	var back := familiar_of(wiz)
	check(not back.is_empty() and back.pos == Vector2i(9, 4) and back.monster_id == "weasel" and int(back.owner) == ANN and not wiz.has("pocket_familiar"), "it reappears there, the same weasel")
	check(not back.dead and not back.get("gone", false) and eng.alive(back), "alive and well")
	# In a fight: dismissing and recalling each take the wizard's action; the recalled familiar rolls initiative.
	var gob := add_mon("goblin", "enemy", Vector2i(20, 8))
	eng.start_combat()
	give_turn(wiz)
	check(eng.execute(wiz.id, "dismiss:" + str(back.id), {}) and int(wiz.turn.action) == 0, "dismissing takes the action")
	check(not st.combatants.has(back.id) and not back.id in st.order, "the familiar leaves the fight")
	check(not eng.execute(wiz.id, "recall_familiar", {"cell": Vector2i(5, 4)}), "no action left to recall it this turn")
	give_turn(wiz)
	check(eng.execute(wiz.id, "recall_familiar", {"cell": Vector2i(5, 4)}), "next turn the wizard recalls it")
	var again := familiar_of(wiz)
	check(not again.is_empty() and again.id in st.order and eng.current().id == wiz.id, "it joins the initiative, and it is still the wizard's turn")
	check(st.order.size() == 3, "three in the order")
	# Casting the spell while one waits in the pocket replaces that one.
	eng.end_combat()
	eng.execute(wiz.id, "dismiss:" + str(again.id), {})
	wiz.coins = {"gp": 20}
	eng.execute(wiz.id, "rit:find_familiar", {"cell": Vector2i(5, 4), "opts": {"form": "bat"}})
	check(familiar_of(wiz).monster_id == "bat" and not wiz.has("pocket_familiar"), "casting again replaces a familiar waiting in its pocket")
	gob.hp = 1

func _steed() -> void:
	print("== find steed")
	board()
	var pal := add_pc(paladin_sheet(), Vector2i(4, 4), ANN)
	var a := act(pal, "sp:find_steed")
	check(not a.is_empty() and a.enabled and a.target == "point" and int(a.range) == 30, "Find Steed is cast at a point within 30 ft")
	check(a.get("choices", []).size() == 5 and a.choices.any(func(r): return r[0] == "warhorse") and a.choices.any(func(r): return r[0] == "mastiff"), "five steeds to choose from")
	check(CombatEngine.action_cast_seconds(a, Data.spell("find_steed")) == 600, "it takes 10 minutes")
	var used: int = int(pal.slots_used[1])
	var gold: int = wealth(pal)
	check(eng.execute(pal.id, "sp:find_steed", {"cell": Vector2i(7, 4), "slot": 2, "opts": {"form": "warhorse", "spirit": "celestial"}}), "the paladin casts Find Steed")
	var steed: Dictionary = eng.companions_of(pal, "steed")[0] if not eng.companions_of(pal, "steed").is_empty() else {}
	check(not steed.is_empty() and steed.monster_id == "warhorse" and int(steed.sz) == 2, "a Large warhorse appears")
	check(int(pal.slots_used[1]) == used + 1 and wealth(pal) == gold, "for a 2nd-level slot and no gold")
	check(str(steed.type) == "celestial" and int(steed.scores["int"]) == 6 and int(steed.mods["int"]) == -2, "it is a celestial with Intelligence 6")
	check(int(Data.monster("warhorse").scores["int"]) == 2, "(the bestiary warhorse still has Intelligence 2)")
	check(int(steed.owner) == ANN and str(steed.summoner) == str(pal.id) and steed.get("vanishes", false) and not steed.get("own_init", false) and not steed.get("no_attack", false), "the paladin's player runs it; it can attack and acts with the paladin")
	check(eng.find_action(steed, "atk:m0").get("name", "") == "Hooves", "it has its hooves")
	# Unridden in a fight it acts right after the paladin.
	var gob := add_mon("goblin", "enemy", Vector2i(20, 8))
	eng.start_combat()
	check(st.order.find(steed.id) == st.order.find(pal.id) + 1, "an unridden steed takes its turn right after the paladin")
	check(not act(pal, "sp:find_steed").enabled, "Find Steed can't be cast in a fight")
	# 0 HP: it disappears.
	eng.apply_damage(steed, [{"amount": 99, "type": "fire"}], gob)
	eng.purge_gone()
	check(not st.combatants.has(steed.id), "at 0 HP the steed disappears, leaving nothing behind")
	eng.end_combat()
	# Cast again: back, whole. Cast once more: still one steed.
	eng.execute(pal.id, "sp:find_steed", {"cell": Vector2i(7, 4), "slot": 2, "opts": {"form": "warhorse"}})
	steed = eng.companions_of(pal, "steed")[0]
	check(int(steed.hp) == 19, "cast again, the steed is back at full hit points")
	steed.hp = 3
	pal.slots_used = [0, 0]
	eng.execute(pal.id, "sp:find_steed", {"cell": Vector2i(7, 7), "slot": 2, "opts": {"form": "elk"}})
	var steeds: Array = eng.companions_of(pal, "steed")
	check(steeds.size() == 1 and steeds[0].monster_id == "elk" and int(steeds[0].hp) == 13, "one bonded steed at a time: the new one replaces the old")
	# Dismissed with an action.
	check(eng.execute(pal.id, "dismiss:" + str(steeds[0].id), {}) and eng.companions_of(pal, "steed").is_empty(), "the paladin can dismiss the steed")
	check(not pal.has("pocket_steed") and act(pal, "recall_familiar").is_empty(), "a dismissed steed is called back by casting the spell, not recalled")
	# Find Greater Steed offers what the bestiary has.
	check(eng.summon_forms(Data.spell("find_greater_steed")) == ["griffon", "dire_wolf"], "Find Greater Steed offers a griffon or a dire wolf")
	gob.hp = 1

func _phantom() -> void:
	print("== phantom steed")
	board()
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4), ANN)
	var a := act(wiz, "sp:phantom_steed")
	var ar := act(wiz, "rit:phantom_steed")
	check(not a.is_empty() and a.enabled and not ar.is_empty() and ar.enabled, "Phantom Steed can be cast with a slot or as a ritual")
	check(a.target == "point" and int(a.range) == 30 and a.get("choices", []).is_empty(), "at a point within 30 ft, with nothing to choose")
	check(CombatEngine.action_cast_seconds(a, Data.spell("phantom_steed")) == 60 and CombatEngine.action_cast_seconds(ar, Data.spell("phantom_steed")) == 660, "1 minute, or 11 as a ritual")
	check(not str(a.desc).contains("Not automated"), "it is no longer marked as not automated")
	var used: int = int(wiz.slots_used[2])
	check(eng.execute(wiz.id, "sp:phantom_steed", {"cell": Vector2i(7, 4), "slot": 3}), "the wizard casts Phantom Steed")
	var ps: Dictionary = eng.companions_of(wiz, "phantom")[0] if not eng.companions_of(wiz, "phantom").is_empty() else {}
	check(not ps.is_empty() and ps.name == "Phantom Steed" and ps.monster_id == "riding_horse", "a Phantom Steed appears, with a riding horse's statistics")
	check(int(wiz.slots_used[2]) == used + 1, "a 3rd-level slot is spent")
	check(int(ps.sz) == 2 and ps.size == "large" and ps.pos == Vector2i(7, 4), "it is Large and stands where it was called")
	check(int(ps.speed) == 100 and eng.eff_speed(ps) == 100, "its speed is 100 ft")
	check(int(ps.max_hp) == 13 and int(ps.ac) == 10 and int(ps.scores["str"]) == 16, "13 HP, AC 10, Strength 16")
	check(int(ps.owner) == ANN and str(ps.summoner) == str(wiz.id) and ps.team == "party" and ps.get("vanishes", false), "it is the wizard's player's to run")
	var marks: Array = wiz.effects.filter(func(e): return str(e.get("spell", "")) == "phantom_steed")
	check(marks.size() == 1 and int(marks[0].rounds) == 600 and str(marks[0].get("summon_group", "")) == str(ps.get("summon_group", "?")), "the wizard carries a one-hour marker for it")
	check(wiz.conc.is_empty(), "no concentration needed")
	# Ridden by the caster or by anyone the caster chooses.
	var friend := add_pc(premade("Grukka"), Vector2i(9, 6))
	check(eng.mount_candidates(wiz).any(func(o): return o.id == ps.id) or eng.dist(wiz, ps) > 5, "the wizard can mount it (when beside it)")
	check(eng.mount_candidates(friend).any(func(o): return o.id == ps.id), "and so can a friend standing next to it")
	check(eng.mount_up(friend, ps) and str(friend.get("mount", "")) == str(ps.id), "the fighter rides the wizard's Phantom Steed")
	check(friend.pos == ps.pos, "sharing its space")
	# Out of a fight, any damage ends the spell: the rider is set down on their feet and the steed is gone.
	eng.apply_damage(ps, [{"amount": 1, "type": "piercing"}], {})
	eng.purge_gone()
	check(not st.combatants.has(ps.id), "one point of damage ends the spell and the steed fades")
	check(not friend.has("mount") and not eng.has_cond(friend, "prone") and eng.creature_at(friend.pos).get("id", "") == friend.id, "the rider is set down beside where it stood, on their feet")
	check(wiz.effects.filter(func(e): return str(e.get("spell", "")) == "phantom_steed").is_empty(), "and the wizard's marker is gone")
	# Cast as a ritual: no slot. Casting again replaces the first.
	wiz.slots_used = [0, 0, 0]
	check(eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(7, 4)}) and wiz.slots_used == [0, 0, 0], "as a ritual it costs no slot")
	var first: Dictionary = eng.companions_of(wiz, "phantom")[0]
	eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(8, 7)})
	var all_ps: Array = eng.companions_of(wiz, "phantom")
	check(all_ps.size() == 1 and all_ps[0].id != first.id and all_ps[0].name == "Phantom Steed", "a second casting replaces the first steed")
	check(wiz.effects.filter(func(e): return str(e.get("spell", "")) == "phantom_steed").size() == 1, "with one marker")
	ps = all_ps[0]
	# In a fight, a ridden steed that is hurt fades over a minute: ten rounds to get down.
	friend.pos = Vector2i(7, 7)
	eng.mount_up(friend, ps)
	var gob := add_mon("goblin", "enemy", Vector2i(25, 3))
	gob.hp = 500
	gob.max_hp = 500
	eng.start_combat()
	check(not ps.id in st.order, "ridden, it has no turn of its own")
	eng.apply_damage(ps, [{"amount": 2, "type": "piercing"}], gob)
	check(not ps.dead and ps.get("fading", false) and eng.has_tag(ps, "fading"), "hurt in a fight with a rider up, it begins to fade instead of vanishing")
	check(str(friend.get("mount", "")) == str(ps.id), "the rider is still in the saddle")
	check(act(wiz, "dismiss:" + str(ps.id)).is_empty(), "a fading steed can't be dismissed again")
	give_turn(friend)
	check(eng.move_left(friend) == 100, "and it still carries its rider 100 ft a turn")
	for i in 9:
		eng.tick_effects(friend.id, "end")
	check(not ps.dead, "nine rounds on it is still there")
	eng.tick_effects(friend.id, "end")
	eng.purge_gone()
	check(not st.combatants.has(ps.id) and not friend.has("mount") and not eng.has_cond(friend, "prone"), "after a minute it is gone, and the rider is on their feet")
	eng.end_combat()
	# The fight ending early takes a fading steed with it.
	eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(7, 4)})
	ps = eng.companions_of(wiz, "phantom")[0]
	wiz.pos = Vector2i(6, 4)
	eng.mount_up(wiz, ps)
	eng.start_combat()
	eng.apply_damage(ps, [{"amount": 1, "type": "fire"}], gob)
	check(ps.get("fading", false), "fading again")
	eng.end_combat()
	check(not st.combatants.has(ps.id) and not wiz.has("mount"), "when the fight ends the fading steed is gone")
	# Dismissing it (an action) ends the spell.
	eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(7, 4)})
	ps = eng.companions_of(wiz, "phantom")[0]
	check(eng.execute(wiz.id, "dismiss:" + str(ps.id), {}) and not st.combatants.has(ps.id), "the wizard can dismiss it")
	# Its hour runs out on a short rest; the rider is set down.
	eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(7, 4)})
	ps = eng.companions_of(wiz, "phantom")[0]
	eng.mount_up(wiz, ps)
	eng.short_rest()
	check(not st.combatants.has(ps.id) and not wiz.has("mount"), "an hour later (a short rest) the Phantom Steed has faded")
	# Not in a fight: a minute to cast.
	eng.start_combat()
	give_turn(wiz)
	check(not act(wiz, "sp:phantom_steed").enabled, "Phantom Steed can't be cast in a fight")
	gob.hp = 1

# ---------------------------------------------------------------- the session: who runs it, travel, saving

func ann_pc() -> Dictionary:
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) == ANN:
			return c
	return {}

func _session() -> void:
	print("== session: owners, scenes, saved games")
	CharacterStore.delete_campaign(GAME)
	Session.start_offline("DM", 30, 14)
	Session.auto_monsters = false
	Session.open_campaign(GAME)
	var sheet := wizard_sheet()
	sheet.id = "zz_companion_test_wiz"
	var quiet := {}
	for fid in EngineBase.FIX_NAMES:
		quiet[fid] = true
	sheet["auto_fix"] = quiet
	Session.players[ANN] = {"name": "Ann", "cids": []}
	var cid: String = Session._join_character(sheet, ANN, "Ann")
	var wiz: Dictionary = Session.engine.C(cid)
	wiz.coins = {"gp": 40}
	wiz.pos = Vector2i(4, 4)
	# The player casts through the session, and runs what she summoned.
	Session._handle(ANN, {"type": "action", "cid": cid, "aid": "rit:find_familiar", "params": {"cell": Vector2i(5, 4), "opts": {"form": "owl", "spirit": "fey"}}})
	await get_tree().process_frame
	var owl: Dictionary = {}
	for o in Session.engine.companions_of(wiz, "familiar"):
		owl = o
	check(not owl.is_empty() and int(owl.owner) == ANN, "a player's Find Familiar gives her an owl she owns")
	check(Session.can_control(ANN, owl) and not Session.can_control(3, owl), "she controls it; another player doesn't")
	Session._handle(ANN, {"type": "move", "cid": owl.id, "to": Vector2i(10, 6)})
	check(owl.pos == Vector2i(10, 6), "and moves it herself")
	check(int(Session.sheets[cid].get("coins", {}).get("gp", 0)) == 30, "the 10 gp left her sheet's purse (%s)" % str(Session.sheets[cid].get("coins", {})))
	Session._handle(ANN, {"type": "action", "cid": cid, "aid": "rit:phantom_steed", "params": {"cell": Vector2i(5, 5)}})
	var ps: Dictionary = {}
	for o in Session.engine.companions_of(wiz, "phantom"):
		ps = o
	check(not ps.is_empty() and int(ps.owner) == ANN and int(ps.speed) == 100, "her Phantom Steed appears through the session too")
	Session._handle(ANN, {"type": "action", "cid": cid, "aid": "mount:" + str(ps.id), "params": {}})
	check(str(wiz.get("mount", "")) == str(ps.id) and wiz.pos == ps.pos, "she mounts it")
	Session._handle(ANN, {"type": "move", "cid": cid, "to": Vector2i(14, 8)})
	check(ps.pos == Vector2i(14, 8) and wiz.pos == Vector2i(14, 8), "moving her character rides the steed there")
	# The DM hands any creature to a player (the owner picker), not only characters.
	Session.request({"type": "dm_place_monster", "mid": "mastiff", "at": Vector2i(8, 9), "team": "party"})
	var dog: Dictionary = {}
	for o in Session.engine.all_combatants():
		if str(o.get("monster_id", "")) == "mastiff":
			dog = o
	check(not dog.is_empty() and int(dog.owner) == 1 and not Session.can_control(ANN, dog), "a mastiff the DM placed is the DM's")
	Session.request({"type": "dm_owner", "cid": dog.id, "owner": ANN})
	check(int(dog.owner) == ANN and Session.can_control(ANN, dog), "the DM hands it to the player")
	Session._handle(ANN, {"type": "move", "cid": dog.id, "to": Vector2i(9, 10)})
	check(dog.pos == Vector2i(9, 10), "who now moves it")
	# The DM lets a dull mount act for itself.
	check(str(ps.get("mount_mode", "")) == "controlled", "the Phantom Steed is a controlled mount")
	Session._handle(ANN, {"type": "dm_mount_mode", "cid": cid, "mode": "independent"})
	check(str(ps.get("mount_mode", "")) == "controlled", "a player can't use the DM's switch")
	Session.request({"type": "dm_mount_mode", "cid": cid, "mode": "independent"})
	check(str(ps.get("mount_mode", "")) == "independent", "the DM can make it independent")
	Session.request({"type": "dm_mount_mode", "cid": cid, "mode": "controlled"})
	check(str(ps.get("mount_mode", "")) == "controlled", "and controlled again")
	# Travel: her familiar, her steed (with her on it) and her dog go with her to the next scene.
	Session.request({"type": "dm_scene_blank", "name": "Second place", "w": 24, "h": 12})
	var other := ""
	for id in Session.scene_order:
		if id != Session.active_scene:
			other = id
	check(other != "", "a second scene exists")
	var travel: Dictionary = Session._travelers()
	check(travel.has(cid) and travel.has(owl.id) and travel.has(ps.id) and travel.has(dog.id), "the travellers: the wizard, her familiar, her steed and her dog")
	Session.request({"type": "dm_scene_go", "id": other})
	wiz = ann_pc()
	var e: CombatEngine = Session.engine
	var owl2: Array = e.companions_of(wiz, "familiar")
	var ps2: Array = e.companions_of(wiz, "phantom")
	check(owl2.size() == 1 and ps2.size() == 1, "familiar and Phantom Steed arrive with her")
	check(not ps2.is_empty() and str(e.mount_of(wiz).get("id", "")) == str(ps2[0].id) and wiz.pos == ps2[0].pos, "she is still in the saddle")
	check(e.all_combatants().any(func(o): return str(o.get("monster_id", "")) == "mastiff" and int(o.owner) == ANN), "and so does the dog")
	check(wiz.effects.any(func(x): return str(x.get("spell", "")) == "phantom_steed"), "the steed's hour is still running")
	# Saved and loaded: dismiss the familiar to its pocket first, so that is saved too.
	Session._handle(ANN, {"type": "action", "cid": wiz.id, "aid": "dismiss:" + str(owl2[0].id), "params": {}})
	check(wiz.get("pocket_familiar", null) is Dictionary, "the familiar waits in its pocket")
	check(Session._save_campaign(), "the game is saved")
	var keeps: Dictionary = Session._roster_keeps()
	check(keeps.get(str(ps2[0].id), "") == "zz_companion_test_wiz", "the roster keeps the steed with her character")
	Session.leave()
	Session.start_offline("DM", 30, 14)
	Session.auto_monsters = false
	Session.open_campaign(GAME)
	check(ann_pc().is_empty() and Session.roster.has("zz_companion_test_wiz"), "after a restart she is on the away list")
	check(Session.roster["zz_companion_test_wiz"].get("companions", []).size() == 2, "with two companions kept: the steed and the dog")
	Session.players[ANN] = {"name": "Ann", "cids": []}
	var cid2: String = Session._join_character(sheet, ANN, "Ann")
	e = Session.engine
	wiz = e.C(cid2)
	var back: Array = e.companions_of(wiz, "phantom")
	check(back.size() == 1 and int(back[0].owner) == ANN and int(back[0].speed) == 100, "she rejoins and her Phantom Steed is back, hers again")
	e.settle_mounts()
	check(not back.is_empty() and str(e.mount_of(wiz).get("id", "")) == str(back[0].id) and wiz.pos == back[0].pos, "with her still riding it")
	check(wiz.get("pocket_familiar", null) is Dictionary and str(wiz.pocket_familiar.get("monster_id", "")) == "owl", "her familiar still waits in its pocket")
	Session._handle(ANN, {"type": "action", "cid": cid2, "aid": "recall_familiar", "params": {"cell": wiz.pos + Vector2i(3, 0)}})
	var owl3: Array = e.companions_of(wiz, "familiar")
	check(owl3.size() == 1 and int(owl3[0].owner) == ANN and str(owl3[0].summoner) == cid2, "she recalls it and it is hers")
	# A player who leaves: her creatures go to the DM, and come back when she does.
	Session._on_peer_disconnected(ANN)
	check(int(wiz.owner) == 1 and int(owl3[0].owner) == 1 and int(back[0].owner) == 1, "when she drops, the DM holds her character, familiar and steed")
	Session.players[ANN] = {"name": "Ann", "cids": []}
	Session._join_character(sheet, ANN, "Ann")
	check(int(wiz.owner) == ANN and int(owl3[0].owner) == ANN and int(back[0].owner) == ANN, "and they are all hers again when she is back")
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	# A campaign join saves the sheet on the "player's" machine: tidy it away.
	CharacterStore.delete_character("zz_companion_test_wiz")
