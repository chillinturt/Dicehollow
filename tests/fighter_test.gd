extends Node
## Fighter archetype features automated in the 2026-12 fighter audit: Eldritch Knight (Weapon Bond, Eldritch Strike,
## Arcane Charge, Improved War Magic), Echo Knight (Manifest Echo, Unleash Incarnation, Shadow Martyr, Reclaim
## Potential, Legion of One), Rune Knight (the six runes, Runic Shield, Great Stature, Master of Runes, Runic
## Juggernaut), Cavalier (Born to the Saddle, Hold the Line, Ferocious Charger, Vigilant Defender), Samurai
## (Elegant Courtier, Rapid Strike, Strength before Death) and Psi Warrior (Telekinetic Adept, Guarded Mind, Bulwark
## of Force, Telekinetic Master), plus AI fights of those archetypes.
## Run: Godot --headless --path . res://tests/fighter_test.tscn   (exit code 1 on failure)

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

func pc(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Fighter %s" % sub, "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 14, "con": 16, "int": 14, "wis": 12, "cha": 10},
		"classes": [{"id": "fighter", "level": level, "subclass": sub}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	c.merge(extra, true)
	return c

func ally_pc(level := 5) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Ally Rogue", "race": "human", "background": "soldier",
		"base_scores": {"str": 10, "dex": 16, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": "rogue", "level": level, "subclass": "thief"}],
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	return c

func land_hit(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	eng._attack_hit(a, t, atk, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})

func flat_weapon(c: Dictionary, n: int, typ := "slashing") -> Dictionary:
	var atk: Dictionary = eng.best_melee(c).duplicate(true)
	atk.damage = [{"dice": str(n), "type": typ}]
	return atk

## Every attack `c` has always hits (barring a natural 1).
func sure_hit(c: Dictionary) -> void:
	for a in c.attacks:
		a.to_hit = 60

func beef(c: Dictionary, hp := 200) -> void:
	c.max_hp = hp
	c.hp = hp

func fail_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = -40

func pass_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = 40

func has_action(c: Dictionary, id: String) -> bool:
	for a in eng.get_actions(c):
		if a.id == id:
			return true
	return false

func action(c: Dictionary, id: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == id:
			return a
	return {}

func _ready() -> void:
	_rules()
	_eldritch_knight()
	_echo_knight()
	_rune_knight()
	_cavalier()
	_samurai()
	_psi_warrior()
	_brawl()
	print("FIGHTER TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet values

func _rules() -> void:
	var st = Rules.derive(pc("rune_knight", 3))
	check(Rules.runes_known(st.features, {}) == ["fire", "stone"], "Rune Carver: two default runes at 3rd")
	check(st.resources.has("rune_fire") and int(st.resources.rune_fire.max) == 1, "Rune Carver: a Fire Rune use per short rest")
	check(Rules.runes_known(st.features, {"rune_1": "hill", "rune_2": "cloud"}) == ["fire", "cloud"], "Rune Carver: Hill isn't open before 7th")
	st = Rules.derive(pc("rune_knight", 7, {"choices": {"rune_1": "cloud", "rune_2": "cloud", "rune_3": "hill"}}))
	check(Rules.runes_known(st.features, st.get("choices", {"rune_1": "cloud", "rune_2": "cloud", "rune_3": "hill"})).size() == 3, "Rune Carver: three runes at 7th")
	check("poison" in st.resist, "Hill Rune: poison resistance")
	check(st.resources.has("runic_shield") and int(st.resources.runic_shield.max) == int(st.prof), "Runic Shield: PB uses")
	var choices: Array = Progression.feature_choices(st.features.keys())
	check(choices.any(func(q): return q.key == "rune_3") and not choices.any(func(q): return q.key == "rune_4"), "Rune choices on the sheet: three at 7th")
	st = Rules.derive(pc("rune_knight", 15))
	check(int(st.resources.get("rune_fire", {}).get("max", 0)) == 2 and Rules.runes_known(st.features, {}).size() == 5, "Master of Runes: five runes, two uses each")
	st = Rules.derive(pc("samurai", 7))
	check("wis" in st.saves, "Elegant Courtier: WIS save proficiency")
	st = Rules.derive(pc("psi_warrior", 10))
	check("psychic" in st.resist, "Guarded Mind: psychic resistance")
	st = Rules.derive(pc("echo_knight", 3))
	check(int(st.resources.get("unleash_incarnation", {}).get("max", 0)) == 3, "Unleash Incarnation: CON modifier uses")
	st = Rules.derive(pc("psi_warrior", 18))
	check(st.casting.any(func(e): return "telekinesis" in e.get("spells", [])) and st.resources.has("innate_telekinesis"), "Telekinetic Master: Telekinesis without a slot")

# ------------------------------------------------------------------ Eldritch Knight

func _eldritch_knight() -> void:
	var b = board([[pc("eldritch_knight", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var f: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	give_turn(f)
	land_hit(f, orc, flat_weapon(f, 1))
	check(eng.has_tag(orc, "eldritch_strike"), "Eldritch Strike: marks the creature hit")
	pass_saves(orc)
	orc.save_bonus.wis = 0
	var saw_dis := false
	for i in 30:
		clear_log()
		if not eng.has_tag(orc, "eldritch_strike"):
			land_hit(f, orc, flat_weapon(f, 1))
		eng.saving_throw(orc, "wis", 10, f, {"spell": true})
		if log_text().contains("Eldritch Strike"):
			saw_dis = true
			break
	check(saw_dis and not eng.has_tag(orc, "eldritch_strike"), "Eldritch Strike: disadvantage on the next save against the knight's spell, then spent")
	b = board([[pc("eldritch_knight", 15), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]])
	f = b[0]
	give_turn(f)
	check(not has_action(f, "arcane_charge"), "Arcane Charge: only with Action Surge")
	check(eng.execute(f.id, "action_surge", {}), "Action Surge")
	check(has_action(f, "arcane_charge"), "Arcane Charge: offered after Action Surge")
	check(eng.execute(f.id, "arcane_charge", {"cell": Vector2i(10, 5)}) and f.pos == Vector2i(10, 5), "Arcane Charge: teleports up to 30 ft")
	check(not has_action(f, "arcane_charge"), "Arcane Charge: once per surge")
	b = board([[pc("eldritch_knight", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	f = b[0]
	give_turn(f)
	check(not has_action(f, "war_magic"), "Improved War Magic: nothing before a spell")
	f.turn.cast_leveled_action = true
	check(has_action(f, "war_magic"), "Improved War Magic: bonus attack after a leveled spell")
	check(Data.feature("weapon_bond").get("auto", false), "Weapon Bond: marked automated")

# ------------------------------------------------------------------ Echo Knight

func _echo_knight() -> void:
	var b = board([[pc("echo_knight", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)], ["orc", "enemy", Vector2i(20, 12)]])
	var f: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	sure_hit(f)
	give_turn(f)
	check(eng.execute(f.id, "manifest_echo", {"cell": Vector2i(8, 5)}), "Manifest Echo: within 15 ft")
	var echo: Dictionary = eng.echo_of(f)
	check(not echo.is_empty() and echo.pos == Vector2i(8, 5) and int(echo.hp) == 1 and int(echo.ac) == 14 + int(f.prof), "Manifest Echo: AC 14 + PB, 1 HP")
	check(not echo.id in eng.s.order, "Manifest Echo: the echo takes no turns")
	check(not eng.execute(f.id, "move_echo", {"cell": Vector2i(18, 5)}), "Move Echo: no further than 30 ft")
	f.turn.bonus = 1
	check(eng.execute(f.id, "move_echo", {"cell": Vector2i(11, 5)}) and echo.pos == Vector2i(11, 5), "Move Echo: 30 ft")
	clear_log()
	var hp0: int = orc.hp
	check(eng.execute(f.id, "echo:" + str(f.attacks[0].id), {"targets": [orc.id]}), "Attack from the echo's space")
	check(log_text().contains("→ %s" % eng.nm(orc)), "Attack from echo: the attack is made")
	check(f.pos == Vector2i(5, 5), "Attack from echo: the knight stays put")
	check(has_action(f, "unleash_incarnation") and action(f, "unleash_incarnation").enabled, "Unleash Incarnation: after the Attack action")
	clear_log()
	check(eng.execute(f.id, "unleash_incarnation", {"targets": [orc.id]}), "Unleash Incarnation: extra attack from the echo")
	check(log_text().contains("→ %s" % eng.nm(orc)) and eng.res_left(f, "unleash_incarnation") == 2, "Unleash Incarnation: spends a use")
	check(not action(f, "unleash_incarnation").get("enabled", true), "Unleash Incarnation: once a turn")
	check(orc.hp < hp0 or log_text().contains("MISS"), "Echo attacks deal damage")
	# The echo provokes: a creature leaving its reach draws an attack from the knight.
	var b2 = board([[pc("echo_knight", 3), Vector2i(2, 2)]], [["orc", "enemy", Vector2i(10, 5)]])
	f = b2[0]
	orc = b2[1]
	beef(orc)
	sure_hit(f)
	give_turn(f)
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(2, 4)})
	echo = eng.echo_of(f)
	echo.pos = Vector2i(9, 5)
	give_turn(orc)
	clear_log()
	eng.move(orc, Vector2i(13, 5))
	check(log_text().contains("from its echo"), "Echo: opportunity attack from the echo's space")
	check(not eng.can_react(f), "Echo: the opportunity attack uses the knight's reaction")
	# Leash: too far at the end of the knight's turn.
	give_turn(f)
	echo.pos = Vector2i(20, 5)
	eng.end_turn()
	check(eng.echoes_of(f).is_empty(), "Manifest Echo: fades more than 30 ft away at the end of the turn")
	# Swap places.
	b2 = board([[pc("echo_knight", 3), Vector2i(2, 2)]], [["orc", "enemy", Vector2i(20, 12)]])
	f = b2[0]
	give_turn(f)
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(4, 2)})
	f.turn.bonus = 1
	check(eng.execute(f.id, "swap_echo", {"cell": Vector2i(4, 2)}) and f.pos == Vector2i(4, 2) and eng.echo_of(f).pos == Vector2i(2, 2), "Swap with Echo")
	check(int(f.turn.moved) >= 15, "Swap with Echo: costs 15 ft of movement")
	check(eng.execute(f.id, "dismiss_echo", {"cell": Vector2i(2, 2)}) and eng.echoes_of(f).is_empty(), "Dismiss Echo")
	# Shadow Martyr and Reclaim Potential.
	b2 = board([[pc("echo_knight", 15), Vector2i(5, 5)], [ally_pc(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(7, 5)]])
	f = b2[0]
	var ally: Dictionary = b2[1]
	var ogre: Dictionary = b2[2]
	ally.hp = 5
	give_turn(f)
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(5, 8)})
	echo = eng.echo_of(f)
	f.temp_hp = 0
	var res: Dictionary = eng.roll_attack(ogre, ally, ogre.attacks[0], {"melee": true})
	check(str(res.get("target", {}).get("id", "")) == echo.id, "Shadow Martyr: the attack targets the echo")
	check(eng.cheb(echo.pos, ally.pos) <= 1 and eng.res_left(f, "shadow_martyr") == 0, "Shadow Martyr: the echo teleports beside the ally, once per short rest")
	eng.apply_damage(echo, [{"amount": 5, "type": "bludgeoning"}], ogre, {"attack": true})
	check(f.temp_hp > 0, "Reclaim Potential: temp HP when the echo is destroyed")
	check(eng.echoes_of(f).is_empty(), "The destroyed echo is gone")
	# Legion of One.
	b2 = board([[pc("echo_knight", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 12)]], false)
	f = b2[0]
	f.resources.unleash_incarnation.cur = 0
	eng.start_combat()
	check(eng.res_left(f, "unleash_incarnation") == 1, "Legion of One: a use of Unleash Incarnation back at initiative")
	give_turn(f)
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(6, 5)})
	f.turn.bonus = 1
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(4, 5)})
	check(eng.echoes_of(f).size() == 2, "Legion of One: two echoes")
	f.turn.bonus = 1
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(5, 6)})
	check(eng.echoes_of(f).size() == 2, "Legion of One: still at most two")
	eng.end_combat()
	check(eng.echoes_of(f).is_empty(), "Echoes fade when the fight ends")

# ------------------------------------------------------------------ Rune Knight

func _rune_knight() -> void:
	# Fire Rune.
	var b = board([[pc("rune_knight", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var f: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	fail_saves(orc)
	give_turn(f)
	land_hit(f, orc, flat_weapon(f, 1))
	check(orc.hp <= 200 - 3 and eng.res_left(f, "rune_fire") == 0, "Fire Rune: +2d6 fire, once per short rest")
	check(eng.has_cond(orc, "restrained"), "Fire Rune: a failed STR save restrains")
	var hp1: int = orc.hp
	give_turn(orc)
	check(orc.hp < hp1, "Fire Rune: the shackles burn at the start of its turn")
	# Stone Rune: an enemy ending its turn within 30 ft.
	b = board([[pc("rune_knight", 3), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(9, 5)]])
	f = b[0]
	var ogre: Dictionary = b[1]
	fail_saves(ogre)
	give_turn(ogre)
	eng.end_turn()
	check(eng.has_cond(ogre, "charmed") and eng.is_incapacitated(ogre), "Stone Rune: charmed and incapacitated")
	check(eng.eff_speed(ogre) == 0, "Stone Rune: speed 0")
	check(eng.res_left(f, "rune_stone") == 0, "Stone Rune: spends the rune")
	# Cloud Rune: a hit on an ally turns on another enemy.
	var ck = pc("rune_knight", 3, {"choices": {"rune_1": "cloud", "rune_2": "stone"}})
	b = board([[ck, Vector2i(5, 5)], [ally_pc(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(7, 5)], ["orc", "enemy", Vector2i(7, 6)]])
	f = b[0]
	var ally: Dictionary = b[1]
	ogre = b[2]
	orc = b[3]
	beef(ally)
	beef(orc)
	var redirected := false
	for i in 20:
		f.resources.rune_cloud.cur = 1
		f.turn.reaction = true
		var r: Dictionary = eng.roll_attack(ogre, ally, ogre.attacks[0], {"melee": true})
		if r.hit or str(r.get("target", {}).get("id", "")) == orc.id:
			redirected = str(r.get("target", {}).get("id", "")) == orc.id
			break
	check(redirected, "Cloud Rune: the hit goes to another creature")
	# Frost, Hill and Storm.
	var fk = pc("rune_knight", 7, {"choices": {"rune_1": "frost", "rune_2": "fire", "rune_3": "storm"}})
	b = board([[fk, Vector2i(5, 5)], [ally_pc(), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	f = b[0]
	ally = b[1]
	orc = b[2]
	give_turn(f)
	check(eng.execute(f.id, "frost_rune", {}) and eng.has_tag(f, "frost_rune"), "Frost Rune: invoked")
	# STR save bonus -1: a roll of 1 makes 0, short of DC 1, unless the rune's +2 is counted.
	f.save_bonus.str = -1
	var all_pass := true
	for i in 60:
		if not eng.saving_throw(f, "str", 1, {}, {}):
			all_pass = false
	check(all_pass, "Frost Rune: +2 on STR saves")
	f.save_bonus.str = int(f.mods.str)
	check(eng.plain_check_bonus(f, "str") == int(f.mods.str) + 2, "Frost Rune: +2 to STR checks")
	var sb: int = 0
	for v in eng.mod_list(f, "save_flat"):
		sb += int(v.get("con", 0))
	check(sb == 2, "Frost Rune: +2 to CON saves")
	f.turn.bonus = 1
	check(eng.execute(f.id, "storm_rune", {}) and eng.has_tag(f, "storm_rune"), "Storm Rune: invoked")
	clear_log()
	f.turn.reaction = true
	eng.roll_attack(ally, orc, ally.attacks[0] if not ally.attacks.is_empty() else eng.best_melee(ally), {"melee": true})
	check(log_text().contains("Storm Rune flashes"), "Storm Rune: the knight's reaction on an ally's attack")
	var b3 = board([[pc("rune_knight", 7, {"choices": {"rune_1": "hill", "rune_2": "fire", "rune_3": "frost"}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	f = b3[0]
	beef(f)
	give_turn(f)
	check(eng.execute(f.id, "hill_rune", {}), "Hill Rune: invoked")
	var lost: int = eng.apply_damage(f, [{"amount": 20, "type": "slashing"}], b3[1], {})
	check(lost == 10, "Hill Rune: resistance to slashing")
	# Storm Rune known: not surprised.
	b3 = board([[pc("rune_knight", 7, {"choices": {"rune_1": "storm", "rune_2": "fire", "rune_3": "frost"}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]], false)
	f = b3[0]
	eng.start_combat([f.id])
	check(not f.get("surprised", false), "Storm Rune: can't be surprised")
	# Runic Shield.
	b3 = board([[pc("rune_knight", 7), Vector2i(5, 5)], [ally_pc(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(7, 5)]])
	f = b3[0]
	ally = b3[1]
	ogre = b3[2]
	beef(ally)
	var shielded := false
	for i in 30:
		f.turn.reaction = true
		clear_log()
		eng.roll_attack(ogre, ally, ogre.attacks[0], {"melee": true})
		if log_text().contains("Runic Shield"):
			shielded = true
			break
	check(shielded, "Runic Shield: the attacker rerolls")
	# Great Stature, Runic Juggernaut.
	b3 = board([[pc("rune_knight", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	f = b3[0]
	give_turn(f)
	var r0: int = int(eng.best_melee(f).reach)
	eng.execute(f.id, "giants_might", {})
	check(int(eng.best_melee(f).reach) == r0 + 5, "Runic Juggernaut: +5 ft reach with Giant's Might")
	check(eng.skill_adv(f, "insight"), "Stone Rune known: advantage on Insight")

# ------------------------------------------------------------------ Cavalier

func _cavalier() -> void:
	# Hold the Line: moving within reach provokes; a hit stops the creature.
	var b = board([[pc("cavalier", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var f: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	sure_hit(f)
	give_turn(orc)
	check(eng.opportunity_threats(orc, [Vector2i(6, 6)]).size() == 1, "Hold the Line: moving within reach provokes")
	clear_log()
	eng.move(orc, Vector2i(6, 6))
	check(log_text().contains("opportunity attack"), "Hold the Line: the opportunity attack happens")
	check(orc.turn.get("speed_zero", false) or log_text().contains("MISS"), "Hold the Line: a hit drops its speed to 0")
	# Vigilant Defender: a second opportunity attack in the round, on another creature's turn.
	b = board([[pc("cavalier", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(4, 5)]])
	f = b[0]
	var o1: Dictionary = b[1]
	var o2: Dictionary = b[2]
	beef(o1)
	beef(o2)
	give_turn(o1)
	eng.move(o1, Vector2i(10, 5))
	check(eng.can_react(f), "Vigilant Defender: the special reaction goes first")
	give_turn(o2)
	clear_log()
	eng.move(o2, Vector2i(1, 5))
	check(log_text().contains("opportunity attack"), "Vigilant Defender: an opportunity attack on the next creature's turn")
	# Ferocious Charger.
	b = board([[pc("cavalier", 15), Vector2i(2, 5)]], [["ogre", "enemy", Vector2i(8, 5)]])
	f = b[0]
	var ogre: Dictionary = b[1]
	beef(ogre)
	fail_saves(ogre)
	give_turn(f)
	eng.move(f, Vector2i(6, 5))
	land_hit(f, ogre, flat_weapon(f, 1))
	check(eng.has_cond(ogre, "prone"), "Ferocious Charger: knocked prone after a straight charge")
	b = board([[pc("cavalier", 15), Vector2i(7, 5)]], [["ogre", "enemy", Vector2i(8, 5)]])
	f = b[0]
	ogre = b[1]
	beef(ogre)
	fail_saves(ogre)
	give_turn(f)
	land_hit(f, ogre, flat_weapon(f, 1))
	check(not eng.has_cond(ogre, "prone"), "Ferocious Charger: not without the charge")
	# Born to the Saddle.
	b = board([[pc("cavalier", 3), Vector2i(5, 5)]], [], false)
	check(eng.mount_cost(b[0]) == 5, "Born to the Saddle: mounting costs 5 ft")
	check(eng._lands_on_feet(b[0]), "Born to the Saddle: lands on its feet")

# ------------------------------------------------------------------ Samurai

func _samurai() -> void:
	var b = board([[pc("samurai", 15), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	var f: Dictionary = b[0]
	var ogre: Dictionary = b[1]
	beef(ogre, 400)
	give_turn(f)
	eng.add_effect(ogre, {"name": "Marked", "src": f.id, "mods": {"grants_advantage": true}, "rounds": 10, "tick_cid": f.id})
	clear_log()
	eng.execute(f.id, "atk:" + str(f.attacks[0].id), {"targets": [ogre.id]})
	var n := log_text().count("→ %s" % eng.nm(ogre))
	check(log_text().contains("Rapid Strike") and n == 2, "Rapid Strike: advantage traded for a second attack (%d attacks)" % n)
	clear_log()
	eng.execute(f.id, "atk:" + str(f.attacks[0].id), {"targets": [ogre.id]})
	check(not log_text().contains("Rapid Strike"), "Rapid Strike: once a turn")
	# Strength before Death: an extra turn at 0 HP, then unconscious.
	b = board([[pc("samurai", 18), Vector2i(5, 5)], [ally_pc(), Vector2i(2, 10)]], [["ogre", "enemy", Vector2i(6, 5)]])
	f = b[0]
	ogre = b[2]
	give_turn(ogre)
	eng.apply_damage(f, [{"amount": f.hp + 5, "type": "bludgeoning"}], ogre, {"attack": true})
	check(f.hp == 0 and eng.conscious(f), "Strength before Death: at 0 HP but still up")
	check(eng.res_left(f, "strength_before_death") == 0, "Strength before Death: once per long rest")
	eng.end_turn()
	check(eng.current().get("id", "") == f.id and f.get("extra_turn", false), "Strength before Death: the extra turn comes right after")
	check(eng.can_pay(f, "action"), "Strength before Death: the samurai can act on it")
	eng.end_turn()
	check(not eng.conscious(f), "Strength before Death: unconscious after the extra turn at 0 HP")
	# The order picks up after the ogre (that can be the samurai's own regular turn, depending on initiative).
	var after_ogre: String = str(eng.s.order[(eng.s.order.find(ogre.id) + 1) % eng.s.order.size()])
	check(eng.current().get("id", "") == after_ogre and not f.get("extra_turn", false), "Strength before Death: the order carries on")

# ------------------------------------------------------------------ Psi Warrior

func _psi_warrior() -> void:
	var b = board([[pc("psi_warrior", 7), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var f: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	fail_saves(orc)
	give_turn(f)
	check(eng.execute(f.id, "psi_leap", {}) and int(eng.mod_sum(f, "fly")) == 2 * int(f.speed), "Psi-Powered Leap: fly twice the speed")
	check(eng.res_left(f, "psi_leap") == 0, "Psi-Powered Leap: the free use")
	land_hit(f, orc, flat_weapon(f, 1))
	check(eng.has_cond(orc, "prone"), "Telekinetic Thrust: Psionic Strike knocks the creature prone")
	b = board([[pc("psi_warrior", 15), Vector2i(5, 5)], [ally_pc(), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	f = b[0]
	var ally: Dictionary = b[1]
	give_turn(f)
	check(eng.execute(f.id, "bulwark_of_force", {}), "Bulwark of Force: used")
	check(eng.cover_bonus(f) == 2 and eng.cover_bonus(ally) == 2, "Bulwark of Force: half cover")
	b = board([[pc("psi_warrior", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	f = b[0]
	eng.add_effect(f, {"name": "Scared", "cond": "frightened", "src": b[1].id, "rounds": 10, "tick_cid": b[1].id})
	var dice0: int = eng.res_left(f, "psi_dice")
	give_turn(f)
	check(not eng.has_cond(f, "frightened") and eng.res_left(f, "psi_dice") == dice0 - 1, "Guarded Mind: a Psionic die ends the fear")
	b = board([[pc("psi_warrior", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	f = b[0]
	give_turn(f)
	check(not has_action(f, "telekinetic_master_strike"), "Telekinetic Master: no bonus attack without Telekinesis")
	f.conc = {"spell": "telekinesis"}
	check(has_action(f, "telekinetic_master_strike"), "Telekinetic Master: bonus attack while concentrating on Telekinesis")

# ------------------------------------------------------------------ AI fights

## Each archetype at 3rd, 7th, 11th and 18th level fights under the AI: nothing may crash, every fight must end.
func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [3, 7, 11, 18]:
		var st = EngineBase.new_state(24, 14)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		for sub in ["echo_knight", "rune_knight", "cavalier", "samurai", "psi_warrior", "eldritch_knight"]:
			var c = CombatantFactory.from_character(eng.new_id("p"), pc(sub, lv), 1)
			c.pos = Vector2i(2 + (k % 2) * 2, 1 + k * 2)
			c.ai = true
			st.combatants[c.id] = c
			k += 1
		var foes: Array = ["orc", "ogre", "dire_wolf", "orc"] if lv < 11 else ["young_red_dragon", "ogre", "mage", "wight"]
		for j in foes.size():
			if Data.monsters.has(foes[j]):
				var m = CombatantFactory.from_monster(eng.new_id("m"), foes[j])
				m.pos = Vector2i(18 + (j % 2) * 2, 2 + j * 3)
				m.team = "enemy"
				m.ai = true
				st.combatants[m.id] = m
		eng.start_combat()
		fights += 1
		var steps := 0
		while eng.s.in_combat and steps < 600:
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
