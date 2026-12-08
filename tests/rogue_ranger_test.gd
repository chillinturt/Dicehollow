extends Node
## Rogue and ranger features automated in the 2026-12 rogue/ranger audit: Blindsense; Thief (Fast Hands, Second-Story
## Work, Supreme Sneak, Use Magic Device, Thief's Reflexes); Arcane Trickster (Mage Hand Legerdemain, Magical Ambush,
## Versatile Trickster, Spell Thief); Swashbuckler (Panache, Elegant Maneuver); Scout (Skirmisher, Survivalist,
## Ambush Master, Sudden Strike); Phantom (Whispers of the Dead, Tokens of the Departed, Ghost Walk, Death's Friend);
## Soulknife (Psi-Bolstered Knack, Homing Strikes, Psychic Teleportation); Gloom Stalker (Stalker's Flurry); Horizon
## Walker (Ethereal Step, Distant Strike); Fey Wanderer (Otherworldly Glamour, Beguiling Twist); Swarmkeeper (Mighty
## Swarm), plus AI fights of every rogue and ranger subclass.
## Run: Godot --headless --path . res://tests/rogue_ranger_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

## Board with characters [[character, cell], ...] and monsters [[id, team, cell], ...].
func board(pcs: Array, mons: Array, fight := true) -> Array:
	var st = EngineBase.new_state(30, 16)
	eng = CombatEngine.new(st)
	var out: Array = []
	for row in pcs:
		var c = CombatantFactory.from_character(eng.new_id("p"), row[0], 1)
		c.pos = row[1]
		st.combatants[c.id] = c
		out.append(c)
	for row in mons:
		var m = CombatantFactory.from_monster(eng.new_id("m"), row[0])
		m.team = row[1]
		m.pos = row[2]
		st.combatants[m.id] = m
		out.append(m)
	if fight:
		eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func log_text() -> String:
	return "\n".join(eng.s.get("log", []))

func clear_log() -> void:
	eng.s.log = []

func rogue(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Rogue %s" % sub, "race": "human", "background": "criminal",
		"base_scores": {"str": 10, "dex": 18, "con": 14, "int": 14, "wis": 12, "cha": 14},
		"classes": [{"id": "rogue", "level": level, "subclass": sub}],
		"skills": ["stealth", "perception", "persuasion", "athletics"],
		"equipment": {"armor": "", "shield": false, "weapons": ["rapier", "shortbow"]}}, true)
	c.merge(extra, true)
	return c

func ranger(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Ranger %s" % sub, "race": "human", "background": "outlander",
		"base_scores": {"str": 12, "dex": 18, "con": 14, "int": 10, "wis": 14, "cha": 10},
		"classes": [{"id": "ranger", "level": level, "subclass": sub}],
		"skills": ["perception", "stealth", "survival"],
		"equipment": {"armor": "", "shield": false, "weapons": ["shortsword", "longbow"]}}, true)
	c.merge(extra, true)
	return c

func buddy() -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Buddy", "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": 5, "subclass": "champion"}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	return c

func land_hit(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	eng._attack_hit(a, t, atk, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})

func beef(c: Dictionary, hp := 300) -> void:
	c.max_hp = hp
	c.hp = hp

func fail_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = -40

func pass_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = 40

func action(c: Dictionary, id: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == id:
			return a
	return {}

func _ready() -> void:
	_rules()
	_thief()
	_blindsense()
	_arcane_trickster()
	_swashbuckler()
	_scout()
	_phantom()
	_soulknife()
	_rangers()
	_brawl()
	print("ROGUE RANGER TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet values

func _rules() -> void:
	var st = Rules.derive(rogue("scout", 3))
	check("nature" in st.skill_prof and "survival" in st.skill_prof, "Survivalist: Nature and Survival proficiency")
	check(int(st.skills.survival) == int(st.mods.wis) + 2 * int(st.prof), "Survivalist: expertise in Survival")
	st = Rules.derive(ranger("fey_wanderer", 3))
	check("persuasion" in st.skill_prof, "Otherworldly Glamour: Persuasion by default")
	check(int(st.skills.deception) == int(st.mods.cha) + int(st.mods.wis), "Otherworldly Glamour: WIS added to Charisma skills")
	st = Rules.derive(ranger("fey_wanderer", 3, {"choices": {"glamour_skill": "performance"}}))
	check("performance" in st.skill_prof, "Otherworldly Glamour: the picked skill")
	check(Progression.feature_choices(st.features.keys()).any(func(q): return q.key == "glamour_skill"), "Otherworldly Glamour: choice on the sheet")
	st = Rules.derive(rogue("phantom", 3, {"choices": {"whispers_skill": "arcana"}}))
	check("arcana" in st.skill_prof, "Whispers of the Dead: the borrowed skill")
	check(Progression.feature_choices(st.features.keys()).any(func(q): return q.key == "whispers_skill"), "Whispers of the Dead: choice on the sheet")
	st = Rules.derive(rogue("thief", 3))
	check(int(st.climb) >= int(st.speed), "Second-Story Work: climbing costs no extra movement")
	var thief13: Dictionary = rogue("thief", 13)
	var staff := {"id": "staff_of_the_woodlands", "uid": "t1"}
	check(Inventory.attune_problem({}, staff, Inventory.sheet_info(thief13)) == "", "Use Magic Device: attune to a druid's staff")
	check(Inventory.attune_problem({}, staff, Inventory.sheet_info(rogue("thief", 11))) != "", "No Use Magic Device before 13th")
	st = Rules.derive(rogue("phantom", 13))
	check(st.resources.has("ghost_walk"), "Ghost Walk: a use per long rest")
	st = Rules.derive(ranger("horizon_walker", 7))
	check(st.resources.has("ethereal_step") and str(st.resources.ethereal_step.reset) == "short", "Ethereal Step: once per short rest")
	st = Rules.derive(rogue("arcane_trickster", 17))
	check(st.resources.has("spell_thief"), "Spell Thief: once per long rest")

# ------------------------------------------------------------------ Thief

func _thief() -> void:
	# Thief's Reflexes: a second turn in round 1 at initiative - 10.
	var b = board([[rogue("thief", 17), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)]])
	var th: Dictionary = b[0]
	var orc: Dictionary = b[1]
	th.init = 25
	orc.init = 5
	eng.s.order = [th.id, orc.id]
	eng.s.round = 1
	th.reflex_turn = true
	give_turn(th)
	clear_log()
	eng.end_turn()
	check(eng.current().get("id", "") == th.id and log_text().contains("Thief's Reflexes"), "Thief's Reflexes: a second turn in the first round")
	eng.end_turn()
	check(eng.current().get("id", "") == orc.id, "Thief's Reflexes: then the order carries on")
	eng.end_turn()
	check(eng.current().get("id", "") == th.id and int(eng.s.round) == 2, "Thief's Reflexes: round 2 starts normally")
	eng.end_turn()
	check(eng.current().get("id", "") == orc.id, "Thief's Reflexes: only in the first round")
	# Between creatures: initiative 25 - 10 = 15 comes after an initiative-18 orc but before an initiative-12 one.
	b = board([[rogue("thief", 17), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)], ["orc", "enemy", Vector2i(22, 10)]])
	th = b[0]
	th.init = 25
	b[1].init = 18
	b[2].init = 12
	eng.s.order = [th.id, b[1].id, b[2].id]
	eng.s.round = 1
	th.reflex_turn = true
	give_turn(th)
	eng.end_turn()
	check(eng.current().get("id", "") == b[1].id, "Thief's Reflexes: not before a creature above initiative - 10")
	eng.end_turn()
	check(eng.current().get("id", "") == th.id, "Thief's Reflexes: the extra turn at initiative 15")
	eng.end_turn()
	check(eng.current().get("id", "") == b[2].id, "Thief's Reflexes: back to the order after it")
	# Surprised: no extra turn.
	b = board([[rogue("thief", 17), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)]], false)
	eng.start_combat([b[0].id])
	check(not b[0].get("reflex_turn", false), "Thief's Reflexes: not when surprised")
	b = board([[rogue("thief", 17), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)]], false)
	eng.start_combat()
	check(b[0].get("reflex_turn", false), "Thief's Reflexes: armed at the start of a fight")
	# Supreme Sneak.
	b = board([[rogue("thief", 9), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)]])
	th = b[0]
	give_turn(th)
	check(eng.skill_adv(th, "stealth"), "Supreme Sneak: advantage on Stealth after a short move")
	th.turn.moved = 25
	check(not eng.skill_adv(th, "stealth"), "Supreme Sneak: not after moving more than half your speed")
	# Fast Hands: pick a lock with a bonus action.
	b = board([[rogue("thief", 3), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 10)]])
	th = b[0]
	Inventory.add(th, "thieves_tools", 1)
	var chest = MapObjects.place(eng, MapObjects.make("chest", Vector2i(4, 3), EngineBase.FLOOR, {"locked": true, "dc": 1}))
	give_turn(th)
	var fa: Dictionary = action(th, "fh:obj_picklock")
	check(not fa.is_empty() and fa.cost == "bonus" and fa.enabled, "Fast Hands: Pick Lock as a bonus action")
	check(eng.execute(th.id, "fh:obj_picklock", {"cell": Vector2i(4, 3)}), "Fast Hands: the lock is tried")
	check(int(th.turn.bonus) == 0 and int(th.turn.action) == 1, "Fast Hands: spends the bonus action, not the action")
	check(not chest.get("locked", true) or log_text().contains("pick"), "Fast Hands: the lock picked")
	check(action(th, "fh:obj_open").is_empty() or action(th, "fh:obj_open").cost == "bonus", "Fast Hands: Use an Object copies cost a bonus action")

# ------------------------------------------------------------------ Blindsense

func _blindsense() -> void:
	var b = board([[rogue("thief", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(7, 5)], ["orc", "enemy", Vector2i(15, 5)]])
	var r: Dictionary = b[0]
	b[1].hidden = true
	b[2].hidden = true
	var foes: Array = eng.enemies_of(r)
	check(foes.any(func(o): return o.id == b[1].id), "Blindsense: a hidden creature within 10 ft is located")
	check(not foes.any(func(o): return o.id == b[2].id), "Blindsense: not beyond 10 ft")
	b[1].hidden = false
	b[1].cover = 5   # out of the rogue's clear sight, so only Blindsense gives it away
	give_turn(b[1])
	clear_log()
	eng.execute(b[1].id, "hide", {})
	check(not b[1].get("hidden", false) and log_text().contains("Blindsense"), "Blindsense: can't hide within 10 ft of the rogue")

# ------------------------------------------------------------------ Arcane Trickster

func _arcane_trickster() -> void:
	var b = board([[rogue("arcane_trickster", 13), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(8, 3)]])
	var at: Dictionary = b[0]
	var orc: Dictionary = b[1]
	Inventory.add(at, "thieves_tools", 1)
	MapObjects.place(eng, MapObjects.make("chest", Vector2i(3, 8), EngineBase.FLOOR, {"locked": true, "dc": 1}))
	give_turn(at)
	var mh: Dictionary = action(at, "mh:obj_picklock")
	check(not mh.is_empty() and int(mh.range) == 30 and mh.cost == "bonus", "Mage Hand Legerdemain: pick a lock 30 ft away")
	check(eng.execute(at.id, "mh:obj_picklock", {"cell": Vector2i(3, 8)}), "Mage Hand Legerdemain: the hand works the lock from afar")
	at.turn.bonus = 1
	check(eng.execute(at.id, "versatile_trickster", {"targets": [orc.id]}), "Versatile Trickster: distract a creature")
	check(eng.attack_advantage(at, orc, true) > 0, "Versatile Trickster: advantage against it")
	# Magical Ambush: saves at disadvantage against a spell cast from hiding.
	at.turn.ambush_cast = true
	clear_log()
	eng.saving_throw(orc, "wis", 10, at, {"spell": true})
	check(log_text().contains("(dis)"), "Magical Ambush: disadvantage on the save")
	at.turn.erase("ambush_cast")
	clear_log()
	eng.saving_throw(orc, "wis", 10, at, {"spell": true})
	check(not log_text().contains("(dis)"), "Magical Ambush: only from hiding")
	# Spell Thief.
	b = board([[rogue("arcane_trickster", 17), Vector2i(3, 3)]], [["mage", "enemy", Vector2i(8, 3)]])
	at = b[0]
	var mage: Dictionary = b[1]
	for k in ["int", "wis", "cha"]:
		mage.mods[k] = -30
	var left: Array = eng._spell_thief(mage, Data.spell("witch_bolt"), [at])
	check(left.is_empty(), "Spell Thief: the spell has no effect on the trickster")
	check(eng.res_left(at, "spell_thief") == 0 and not eng.can_react(at), "Spell Thief: a use and the reaction")
	check(at.casting.any(func(e): return str(e.get("class", "")) == "rogue" and "witch_bolt" in e.spells), "Spell Thief: the trickster can cast the stolen spell")
	eng._finish_long_rest([at.id])
	check(not at.casting.any(func(e): return str(e.get("class", "")) == "rogue" and "witch_bolt" in e.spells), "Spell Thief: the stolen spell fades after a long rest")

# ------------------------------------------------------------------ Swashbuckler

func _swashbuckler() -> void:
	var b = board([[rogue("swashbuckler", 13), Vector2i(3, 3)], [buddy(), Vector2i(5, 4)]], [["orc", "enemy", Vector2i(4, 3)]])
	var sw: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var orc: Dictionary = b[2]
	sw.skills.persuasion = 60
	give_turn(sw)
	check(eng.execute(sw.id, "panache", {"targets": [orc.id]}), "Panache: used")
	check(eng.has_tag(orc, "panache"), "Panache: the creature is goaded")
	check(eng.attack_advantage(orc, ally, true) < 0, "Panache: disadvantage attacking anyone else")
	check(not eng._provokes(orc, ally, ally.pos, Vector2i(9, 9)), "Panache: no opportunity attacks on others")
	eng.apply_damage(orc, [{"amount": 1, "type": "slashing"}], ally, {"attack": true})
	check(not eng.has_tag(orc, "panache"), "Panache: ends when an ally strikes the creature")
	check(eng.execute(sw.id, "elegant_maneuver", {}), "Elegant Maneuver: used")
	var r: Dictionary = eng.ability_check(sw, {"skill": "athletics", "log": false})
	check(int(r.adv) > 0, "Elegant Maneuver: advantage on the Athletics check")
	r = eng.ability_check(sw, {"skill": "athletics", "log": false})
	check(int(r.adv) <= 0, "Elegant Maneuver: only the next check")

# ------------------------------------------------------------------ Scout

func _scout() -> void:
	# Skirmisher.
	var b = board([[rogue("scout", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var sc: Dictionary = b[0]
	var orc: Dictionary = b[1]
	give_turn(orc)
	clear_log()
	eng.end_turn()
	check(eng.dist(sc, orc) > 5 and log_text().contains("skirmishes away"), "Skirmisher: the scout slips away with its reaction")
	check(eng.dist(sc, orc) <= 5 + 15, "Skirmisher: no further than half its speed")
	# Ambush Master: the first creature hit in round 1 is marked.
	b = board([[rogue("scout", 13), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(6, 6)]])
	sc = b[0]
	beef(b[1])
	beef(b[2])
	give_turn(sc)
	eng._attack_with(sc, b[1], eng.best_melee(sc), {})
	var marked := eng.has_tag(b[1], "distracted")
	var tries := 0
	while not marked and tries < 30 and not sc.get("ambush_marked", false):
		tries += 1
		eng._attack_with(sc, b[1], eng.best_melee(sc), {})
		marked = eng.has_tag(b[1], "distracted")
	check(marked, "Ambush Master: the first creature hit is marked")
	eng._attack_with(sc, b[2], eng.best_melee(sc), {})
	check(not eng.has_tag(b[2], "distracted"), "Ambush Master: only the first")
	# Sudden Strike.
	b = board([[rogue("scout", 17), Vector2i(5, 5)], [buddy(), Vector2i(7, 4)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(6, 4)]])
	sc = b[0]
	beef(b[2])
	beef(b[3])
	give_turn(sc)
	check(not action(sc, "sudden_strike").get("enabled", true), "Sudden Strike: needs the Attack action first")
	sc.turn.attacked = true
	check(action(sc, "sudden_strike").get("enabled", false), "Sudden Strike: offered after the Attack action")
	var w: Dictionary = eng.best_melee(sc)
	clear_log()
	land_hit(sc, b[2], w)
	var sw2: Dictionary = w.duplicate(true)
	sw2.sudden_strike = true
	land_hit(sc, b[3], sw2)
	check(log_text().count("Sneak Attack") >= 2, "Sudden Strike: a second Sneak Attack on another creature")
	clear_log()
	land_hit(sc, b[2], sw2)
	check(not log_text().contains("Sneak Attack"), "Sudden Strike: not twice on the same creature")

# ------------------------------------------------------------------ Phantom

func _phantom() -> void:
	var b = board([[rogue("phantom", 17), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(7, 5)], ["orc", "enemy", Vector2i(8, 8)]])
	var ph: Dictionary = b[0]
	var orc: Dictionary = b[1]
	give_turn(ph)
	eng.apply_damage(orc, [{"amount": 999, "type": "slashing"}], ph, {"attack": true})
	check(int(ph.get("soul_trinkets", 0)) == 1 and not eng.can_react(ph), "Tokens of the Departed: a soul trinket, with the reaction")
	clear_log()
	eng.saving_throw(ph, "con", 10, {}, {})
	check(log_text().contains("(adv)"), "Tokens of the Departed: advantage on CON saves")
	check(eng.execute(ph.id, "ghost_walk", {}), "Ghost Walk: used")
	check(eng.mod_sum(ph, "fly") >= 10 and eng.mod_any(ph, "pass_creatures"), "Ghost Walk: fly 10 ft, through creatures")
	check(eng.attack_advantage(b[2], ph, true) < 0, "Ghost Walk: attacks against the phantom have disadvantage")
	ph.resources.wails_from_the_grave.cur = 0
	ph.soul_trinkets = 1
	ph.effects = ph.effects.filter(func(e): return e.get("tag", "") != "ghost_walk")
	var b2 = board([[rogue("phantom", 17), Vector2i(5, 5)], [buddy(), Vector2i(7, 4)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(8, 8)]])
	ph = b2[0]
	beef(b2[2])
	beef(b2[3])
	ph.resources.wails_from_the_grave.cur = 0
	ph.soul_trinkets = 1
	give_turn(ph)
	var hp1: int = b2[2].hp
	var hp2: int = b2[3].hp
	clear_log()
	land_hit(ph, b2[2], eng.best_melee(ph))
	check(int(ph.soul_trinkets) == 0 and b2[3].hp < hp2, "Tokens of the Departed: a trinket pays for Wails from the Grave")
	check(log_text().contains("Death's Friend") and b2[2].hp < hp1, "Death's Friend: the wail hits the first creature too")
	eng._finish_long_rest([ph.id])
	check(int(ph.get("soul_trinkets", 0)) == 1, "Death's Friend: a trinket after a long rest")

# ------------------------------------------------------------------ Soulknife

func _soulknife() -> void:
	var b = board([[rogue("soulknife", 9), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var sk: Dictionary = b[0]
	var orc: Dictionary = b[1]
	# Psi-Bolstered Knack: a failed proficient check is rescued by a Psionic die.
	var dice0: int = eng.res_left(sk, "psi_dice")
	var knack := false
	for i in 40:
		var bonus: int = eng.skill_bonus(sk, "perception")
		var r: Dictionary = eng.ability_check(sk, {"skill": "perception", "dc": bonus + 21, "log": false})
		if "Psi-Bolstered Knack" in ", ".join(r.notes):
			knack = true
			break
		r = eng.ability_check(sk, {"skill": "perception", "dc": bonus + 4, "log": false})
		if "Psi-Bolstered Knack" in ", ".join(r.notes):
			knack = r.ok
			break
	check(knack and eng.res_left(sk, "psi_dice") == dice0 - 1, "Psi-Bolstered Knack: turns a failed check into a success")
	# Homing Strikes.
	var blade: Dictionary = {}
	for a in sk.attacks:
		if a.get("psychic_blade", false):
			blade = a
	if blade.is_empty():
		for act in eng.get_actions(sk):
			if act.has("atk") and act.atk.get("psychic_blade", false):
				blade = act.atk
	check(not blade.is_empty(), "Soulknife: has a psychic blade")
	if not blade.is_empty():
		var homing := false
		sk.resources.psi_dice.cur = 10
		for i in 60:
			var b2: Dictionary = blade.duplicate(true)
			b2.to_hit = int(orc.ac) - 21 + 3   # misses unless a die lands
			clear_log()
			var res: Dictionary = eng.roll_attack(sk, orc, b2, {"melee": true})
			if log_text().contains("Homing Strikes") and res.hit:
				homing = true
				break
		check(homing, "Homing Strikes: a missed psychic blade hits with a Psionic die")
	sk.resources.psi_dice.cur = 3
	give_turn(sk)
	check(eng.execute(sk.id, "psychic_teleport", {"cell": Vector2i(5, 7)}) and sk.pos == Vector2i(5, 7), "Psychic Teleportation: 10 ft is always in reach")
	check(eng.res_left(sk, "psi_dice") == 2, "Psychic Teleportation: spends a die")

# ------------------------------------------------------------------ Rangers

func _rangers() -> void:
	# Stalker's Flurry.
	var b = board([[ranger("gloom_stalker", 11), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var g: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	give_turn(g)
	var w: Dictionary = eng.best_melee(g).duplicate(true)
	w.to_hit = -60
	eng.pay(g, "attack")
	var a0: int = int(g.turn.attacks)
	eng._attack_with(g, orc, w, {})
	check(int(g.turn.attacks) == a0 + 1, "Stalker's Flurry: a miss gives one more attack")
	eng._attack_with(g, orc, w, {})
	check(int(g.turn.attacks) == a0 + 1, "Stalker's Flurry: once a turn")
	# Ethereal Step.
	b = board([[ranger("horizon_walker", 7), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var hw: Dictionary = b[0]
	orc = b[1]
	give_turn(hw)
	check(eng.execute(hw.id, "ethereal_step", {}), "Ethereal Step: used")
	check(not eng.same_space(hw, orc) and eng.enemies_of(orc).is_empty(), "Ethereal Step: out of reach of creatures on the map")
	check(not eng._provokes(orc, hw, hw.pos, Vector2i(9, 5)), "Ethereal Step: leaving reach provokes nothing")
	eng.end_turn()
	check(eng.same_space(hw, orc), "Ethereal Step: back at the end of the turn")
	# Distant Strike.
	b = board([[ranger("horizon_walker", 11), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(9, 5)], ["orc", "enemy", Vector2i(9, 7)], ["orc", "enemy", Vector2i(12, 12)]])
	hw = b[0]
	for o in [b[1], b[2], b[3]]:
		beef(o)
	give_turn(hw)
	check(eng.execute(hw.id, "distant_step", {"cell": Vector2i(7, 5)}) and hw.pos == Vector2i(7, 5), "Distant Strike: teleport 10 ft")
	check(not action(hw, "distant_step").get("enabled", true), "Distant Strike: one teleport per attack")
	var mw: Dictionary = eng.best_melee(hw)
	hw.pos = Vector2i(8, 6)
	eng.pay(hw, "attack")
	eng._attack_with(hw, b[1], mw, {})
	check(action(hw, "distant_step").get("enabled", false), "Distant Strike: another teleport after an attack")
	var before: int = int(hw.turn.attacks)
	eng.pay(hw, "attack")
	eng._attack_with(hw, b[2], mw, {})
	check(int(hw.turn.attacks) == before, "Distant Strike: a third attack after hitting at two creatures")
	# Beguiling Twist.
	b = board([[ranger("fey_wanderer", 7), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(9, 5)], ["ogre", "enemy", Vector2i(12, 5)]])
	var fw: Dictionary = b[0]
	pass_saves(b[1])
	fail_saves(b[2])
	eng.saving_throw(b[1], "wis", 10, fw, {"cond": "frightened", "magic": true})
	check(eng.has_cond(b[2], "frightened") and not eng.can_react(fw), "Beguiling Twist: the resisted fear turns on another creature")
	clear_log()
	fail_saves(fw)
	eng.saving_throw(fw, "wis", 30, b[1], {"cond": "charmed", "magic": true})
	check(log_text().contains("(adv)"), "Beguiling Twist: advantage on saves against charm")
	# Mighty Swarm.
	b = board([[ranger("swarmkeeper", 11), Vector2i(5, 5)], [buddy(), Vector2i(7, 6)]], [["orc", "enemy", Vector2i(6, 5)]])
	var swk: Dictionary = b[0]
	orc = b[2]
	beef(orc)
	fail_saves(orc)
	give_turn(swk)
	land_hit(swk, orc, eng.best_melee(swk))
	check(eng.has_cond(orc, "prone"), "Mighty Swarm: trips a foe allies are fighting")
	b = board([[ranger("swarmkeeper", 11), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	swk = b[0]
	orc = b[1]
	beef(orc)
	fail_saves(orc)
	give_turn(swk)
	clear_log()
	land_hit(swk, orc, eng.best_melee(swk))
	check(not eng.has_cond(orc, "prone") and log_text().contains("Gathered Swarm"), "Mighty Swarm: otherwise d8 damage")

# ------------------------------------------------------------------ AI fights

func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [3, 9, 13, 17]:
		var st = EngineBase.new_state(24, 14)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		var subs: Array = [["rogue", "thief"], ["rogue", "arcane_trickster"], ["rogue", "swashbuckler"], ["rogue", "scout"], ["rogue", "phantom"], ["rogue", "soulknife"],
			["ranger", "gloom_stalker"], ["ranger", "horizon_walker"], ["ranger", "fey_wanderer"], ["ranger", "swarmkeeper"]]
		for row in subs:
			var ch: Dictionary = rogue(row[1], lv) if row[0] == "rogue" else ranger(row[1], lv)
			var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
			c.pos = Vector2i(1 + (k % 3) * 2, 1 + (k / 3) * 3)
			c.ai = true
			st.combatants[c.id] = c
			k += 1
		var foes: Array = ["orc", "ogre", "dire_wolf", "orc", "orc"] if lv < 13 else ["young_red_dragon", "ogre", "mage", "wight", "ogre"]
		for j in foes.size():
			if Data.monsters.has(foes[j]):
				var m = CombatantFactory.from_monster(eng.new_id("m"), foes[j])
				m.pos = Vector2i(18 + (j % 2) * 2, 1 + j * 2)
				m.team = "enemy"
				m.ai = true
				st.combatants[m.id] = m
		eng.start_combat()
		fights += 1
		var steps := 0
		while eng.s.in_combat and steps < 800:
			steps += 1
			var cur: Dictionary = eng.current()
			if cur.is_empty():
				break
			ai.run_turn(cur)
			if eng.s.in_combat and eng.current().get("id", "") == cur.id:
				eng.end_turn()
			if eng.side_defeated() != "":
				eng.end_combat()
		if not eng.s.in_combat:
			finished += 1
		else:
			print("  brawl at level %d still running after %d turns" % [lv, steps])
	check(finished == fights, "AI brawls finish (%d/%d)" % [finished, fights])
