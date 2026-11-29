extends Node
## Every Paladin feature and Sacred Oath feature against the 2014 rules (PHB, Xanathar's, Tasha's).
## Run: Godot --headless --path . res://tests/paladin_test.tscn   (exit code 1 on failure)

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

## A paladin with STR 17 and CHA 17 (+3 each, after the human's +1).
func paladin(sub: String, level := 20, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Paladin", "race": "human", "background": "acolyte",
		"base_scores": {"str": 16, "dex": 10, "con": 14, "int": 8, "wis": 10, "cha": 16},
		"classes": [{"id": "paladin", "level": level, "subclass": sub}], "fighting_styles": ["defense"],
		"spells": {"paladin": ["bless", "cure_wounds", "shield_of_faith", "divine_favor"]},
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword"]}}, true)
	c.merge(extra, true)
	return c

func fighter(level := 5) -> Dictionary:
	var f = Rules.new_character()
	f.merge({"name": "Fighter", "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 8, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": level, "subclass": "champion"}], "fighting_styles": ["defense"],
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword"]}}, true)
	return f

func res(c: Dictionary, id: String) -> int:
	return eng.res_left(c, id)

## A hit that lands without a roll (the damage and riders still roll).
func land_hit(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	eng._attack_hit(a, t, atk, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})

## A weapon that always deals exactly `n` damage of `typ`.
func flat_weapon(c: Dictionary, n: int, typ := "slashing") -> Dictionary:
	var atk: Dictionary = eng.best_melee(c).duplicate(true)
	atk.damage = [{"dice": str(n), "type": typ}]
	return atk

func beef(c: Dictionary, hp := 200) -> void:
	c.max_hp = hp
	c.hp = hp

## Average radiant damage over `n` smites at slot `lv` against `t` (the slot is refunded each time).
func smite_avg(p: Dictionary, t: Dictionary, lv: int, n := 400) -> float:
	var atk: Dictionary = eng.best_melee(p)
	var sum := 0
	for i in n:
		for j in p.slots_used.size():
			p.slots_used[j] = 0
		p.toggles.smite = lv
		for part in eng.weapon_damage(p, t, atk, {"crit": false}, {}):
			if part.type == "radiant":
				sum += int(part.amount)
	return float(sum) / n

func _ready() -> void:
	_base()
	_smite()
	_auras()
	_devotion()
	_ancients()
	_vengeance()
	_conquest()
	_glory()
	_redemption()
	print("PALADIN TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ base class

func _base() -> void:
	var st = Rules.derive(paladin("devotion", 5))
	check(int(st.resources.lay_on_hands.max) == 25, "Lay on Hands: a pool of 5 x paladin level")
	check(int(st.resources.divine_sense.max) == 4, "Divine Sense: 1 + CHA modifier uses")
	check(int(st.resources.channel_divinity.max) == 1, "Channel Divinity: one use at 5th level")
	check(str(st.resources.channel_divinity.reset) == "short", "Channel Divinity comes back on a short rest")
	check(int(Rules.derive(paladin("devotion", 18)).resources.channel_divinity.max) == 1, "a paladin never gets a second Channel Divinity use")
	check(int(Rules.derive(paladin("devotion", 2)).resources.get("channel_divinity", {}).get("max", 0)) == 0, "no Channel Divinity before 3rd level")
	check(int(st.vals.attacks) == 2, "Extra Attack at 5th level")
	check(int(st.vals.cd_dc_cha) == 14, "Channel Divinity DC = 8 + proficiency + CHA (14)")
	check(int(st.casting[0].counts.spells) == 5, "prepares CHA modifier + half the paladin level spells (3 + 2)")
	check(st.casting[0].dc == 14 and st.casting[0].ability == "cha", "paladin spells use Charisma (DC 14)")
	var oath: Array = st.casting[0].bonus_spells
	check("protection_from_evil_and_good" in oath and "sanctuary" in oath and "lesser_restoration" in oath and "zone_of_truth" in oath, "Oath spells of 3rd and 5th level are always prepared")
	check(not "beacon_of_hope" in oath, "9th-level oath spells wait for 9th level")
	check(int(Rules.derive(paladin("devotion", 1)).casting[0].counts.spells) == 0, "no spellcasting at 1st level")
	check(int(Rules.derive(paladin("devotion", 14)).resources.cleansing_touch.max) == 3, "Cleansing Touch: CHA modifier uses")
	# Fighting Style: the paladin's list only.
	var opts: Dictionary = Progression.style_options(paladin("devotion", 2), {"paladin": 2}, [])
	check(opts.has("defense") and opts.has("dueling") and opts.has("great_weapon_fighting") and opts.has("protection"), "paladin fighting styles: Defense, Dueling, Great Weapon Fighting, Protection")
	check(not opts.has("archery") and not opts.has("two_weapon_fighting") and not opts.has("thrown_weapon_fighting"), "a paladin can't take Archery, Two-Weapon or Thrown Weapon Fighting")
	check(Progression.style_options(fighter(1), {"fighter": 1}, []).has("archery"), "a fighter still has every style")

	# Lay on Hands: chosen amount, poison, disease.
	var cs = board([[paladin("devotion", 5), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["zombie", "enemy", Vector2i(12, 6)]])
	var pal = cs[0]
	var ally = cs[1]
	var zom = cs[2]
	ally.hp = 5
	give_turn(pal)
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"amount": 10}}), "Lay on Hands can be used on an ally")
	check(ally.hp == 15 and res(pal, "lay_on_hands") == 15, "Lay on Hands heals the amount chosen from the pool (15 left)")
	eng.add_effect(ally, {"name": "Poisoned", "cond": "poisoned", "src": zom.id, "rounds": 10, "tick_cid": zom.id})
	give_turn(pal)
	eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"cure": true}})
	check(not eng.has_cond(ally, "poisoned") and res(pal, "lay_on_hands") == 10, "5 points neutralize a poison")
	var csp: Dictionary = Data.spell("contagion")
	eng.add_effect(ally, eng._make_effect(zom, csp, csp.combat.effect, 13, ""))
	check(ally.effects.any(func(e): return e.get("disease", false)), "Contagion is a disease")
	give_turn(pal)
	eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"cure": true}})
	check(not ally.effects.any(func(e): return e.get("disease", false)) and res(pal, "lay_on_hands") == 5, "5 points cure a disease")
	give_turn(pal)
	zom.pos = Vector2i(4, 7)
	check(not eng.execute(pal.id, "lay_on_hands", {"targets": [zom.id], "opts": {"amount": 5}}) or zom.hp == zom.max_hp, "Lay on Hands doesn't heal undead")
	# Divine Health.
	eng.add_effect(pal, eng._make_effect(zom, csp, csp.combat.effect, 13, ""))
	check(not pal.effects.any(func(e): return e.get("disease", false)), "Divine Health: immune to disease")

	# Divine Sense.
	cs = board([[paladin("devotion", 5), Vector2i(4, 6)]], [["imp", "enemy", Vector2i(10, 6)], ["orc", "enemy", Vector2i(9, 6)], ["skeleton", "enemy", Vector2i(25, 6)]])
	pal = cs[0]
	give_turn(pal)
	check(eng.execute(pal.id, "divine_sense", {"targets": [pal.id]}), "Divine Sense can be used")
	check(eng.has_tag(cs[1], "divine_sensed") and not eng.has_tag(cs[2], "divine_sensed"), "Divine Sense finds the fiend, not the orc")
	check(not eng.has_tag(cs[3], "divine_sensed"), "Divine Sense reaches 60 ft only")
	check(res(pal, "divine_sense") == 3, "Divine Sense spends a use")

	# Cleansing Touch.
	cs = board([[paladin("devotion", 14), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(12, 6)]])
	pal = cs[0]
	ally = cs[1]
	eng.add_effect(ally, {"name": "Hold Person", "spell": "hold_person", "cond": "paralyzed", "src": cs[2].id, "rounds": 10, "tick_cid": cs[2].id})
	give_turn(pal)
	check(eng.execute(pal.id, "cleansing_touch", {"targets": [ally.id]}), "Cleansing Touch can be used on an ally")
	check(not eng.has_cond(ally, "paralyzed") and res(pal, "cleansing_touch") == 2, "Cleansing Touch ends a spell an enemy cast")
	give_turn(pal)
	check(not eng.execute(pal.id, "cleansing_touch", {"targets": [ally.id]}) and res(pal, "cleansing_touch") == 2, "no use is spent when there is no spell to end")

# ------------------------------------------------------------------ Divine Smite

func _smite() -> void:
	var cs = board([[paladin("devotion", 9), Vector2i(4, 6)]], [["orc", "enemy", Vector2i(5, 6)], ["zombie", "enemy", Vector2i(5, 7)]])
	var pal = cs[0]
	var avg1 := smite_avg(pal, cs[1], 1)
	check(avg1 > 8.0 and avg1 < 10.0, "Divine Smite with a 1st-level slot: 2d8 (avg %.1f)" % avg1)
	var avg3 := smite_avg(pal, cs[1], 3)
	check(avg3 > 16.5 and avg3 < 19.5, "a 3rd-level slot: 4d8 (avg %.1f)" % avg3)
	var avgu := smite_avg(pal, cs[2], 1)
	check(avgu > 12.5 and avgu < 14.5, "+1d8 against undead (avg %.1f)" % avgu)
	# 17th level: Improved Divine Smite adds 1d8 to every melee weapon hit; the slot dice stop at 5d8.
	cs = board([[paladin("devotion", 17), Vector2i(4, 6)]], [["orc", "enemy", Vector2i(5, 6)], ["zombie", "enemy", Vector2i(5, 7)]])
	pal = cs[0]
	var avg0 := smite_avg(pal, cs[1], 0)
	check(avg0 > 3.8 and avg0 < 5.2, "Improved Divine Smite: +1d8 radiant on every melee hit (avg %.1f)" % avg0)
	var avg5 := smite_avg(pal, cs[1], 5)
	check(avg5 > 25.5 and avg5 < 28.5, "a 5th-level slot: 5d8 (the cap) + 1d8 improved (avg %.1f)" % avg5)
	var avg4u := smite_avg(pal, cs[2], 4)
	check(avg4u > 29.5 and avg4u < 33.5, "a 4th-level slot against undead: 5d8 + 1d8 + 1d8 improved (avg %.1f)" % avg4u)
	pal.slots_used[0] = 0
	pal.toggles.smite = 1
	var used_before: int = int(pal.slots_used[0])
	eng.weapon_damage(pal, cs[1], eng.best_melee(pal), {"crit": false}, {})
	check(int(pal.slots_used[0]) == used_before + 1 and int(pal.toggles.smite) == 0, "a smite spends the slot and disarms")
	# Not on ranged attacks.
	var bow: Dictionary = {"id": "bow", "name": "Longbow", "melee": false, "to_hit": 5, "damage": [{"dice": "1d8", "type": "piercing"}], "range": 150, "long_range": 600}
	pal.toggles.smite = 1
	var radiant := 0
	for part in eng.weapon_damage(pal, cs[1], bow, {"crit": false}, {}):
		if part.type == "radiant":
			radiant += int(part.amount)
	check(radiant == 0, "no smite (or Improved Divine Smite) on a ranged attack")
	pal.toggles.smite = 0
	check(eng.hit_choices(pal, bow).is_empty() and eng.hit_choices(pal, eng.best_melee(pal)).has("smite"), "smite is offered after melee hits only")

# ------------------------------------------------------------------ auras

func _auras() -> void:
	var cs = board([[paladin("devotion", 10), Vector2i(4, 6)], [fighter(), Vector2i(6, 6)], [fighter(), Vector2i(8, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	var pal = cs[0]
	var near = cs[1]
	var far = cs[2]
	var orc = cs[3]
	check(eng._aura_of_protection(pal) == 3, "Aura of Protection: the paladin adds CHA to its own saves")
	check(eng._aura_of_protection(near) == 3, "Aura of Protection: allies within 10 ft add the paladin's CHA")
	check(eng._aura_of_protection(far) == 0, "Aura of Protection doesn't reach 20 ft before 18th level")
	check(eng._aura_of_protection(orc) == 0, "Aura of Protection doesn't help enemies")
	# Aura of Courage.
	eng.add_effect(near, {"name": "Frightened", "cond": "frightened", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(not eng.has_cond(near, "frightened"), "Aura of Courage: an ally within 10 ft can't be frightened")
	eng.add_effect(far, {"name": "Frightened", "cond": "frightened", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(eng.has_cond(far, "frightened"), "an ally 20 ft away can be frightened")
	pal.pos = Vector2i(7, 6)
	check(not eng.has_cond(far, "frightened"), "fear on a creature is suppressed while it is in the aura")
	pal.pos = Vector2i(4, 6)
	check(eng.has_cond(far, "frightened"), "the fear returns when it leaves the aura")
	pal.hp = 0
	check(eng._aura_of_protection(near) == 0, "no aura while the paladin is unconscious")
	pal.hp = pal.max_hp
	# 18th level: 30 ft.
	cs = board([[paladin("devotion", 18), Vector2i(4, 6)], [fighter(), Vector2i(10, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	check(eng._aura_of_protection(cs[1]) == 3, "the auras reach 30 ft at 18th level")

# ------------------------------------------------------------------ Devotion

func _devotion() -> void:
	var cs = board([[paladin("devotion", 3), Vector2i(4, 6)]], [["orc", "enemy", Vector2i(5, 6)]])
	var pal = cs[0]
	var orc = cs[1]
	beef(orc)
	orc.resist = ["slashing"]
	orc.mundane_resist = true
	var atk := flat_weapon(pal, 10)
	land_hit(pal, orc, atk)
	check(orc.hp == 195, "a nonmagical blade is resisted (5 of 10)")
	give_turn(pal)
	check(eng.execute(pal.id, "sacred_weapon", {"targets": [pal.id]}), "Sacred Weapon can be used")
	check(res(pal, "channel_divinity") == 0, "Sacred Weapon spends Channel Divinity")
	land_hit(pal, orc, atk)
	check(orc.hp == 185, "the sacred weapon counts as magical (10 of 10)")
	check(Lighting.sources(eng).any(func(l): return str(l.owner) == pal.id and int(l.ft) == 40 and int(l.bright) == 20), "the sacred weapon sheds bright light 20 ft, dim 20 ft more")
	var sword: Dictionary = eng.best_melee(pal)
	var ra: Dictionary = eng.roll_attack(pal, orc, sword, {"melee": true})
	check(int(ra.total) - int(ra.nat) == int(sword.to_hit) + 3, "Sacred Weapon adds CHA (+3) to weapon attack rolls (%d - %d vs +%d)" % [ra.total, ra.nat, int(sword.to_hit)])
	var fist: Dictionary = {"id": "unarmed", "name": "Unarmed Strike", "melee": true, "unarmed": true, "to_hit": 5, "reach": 5, "damage": [{"dice": "1", "type": "bludgeoning"}]}
	var ru: Dictionary = eng.roll_attack(pal, orc, fist, {"melee": true})
	check(int(ru.total) - int(ru.nat) == 5, "but not to unarmed strikes")
	eng.apply_damage(pal, [{"amount": pal.hp + 5, "type": "bludgeoning"}], orc, {})
	check(not eng.has_tag(pal, "sacred_weapon"), "Sacred Weapon ends when the paladin falls unconscious")

	cs = board([[paladin("devotion", 20), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["imp", "enemy", Vector2i(6, 6)], ["orc", "enemy", Vector2i(4, 8)]])
	pal = cs[0]
	var ally = cs[1]
	var imp = cs[2]
	orc = cs[3]
	beef(imp, 60)
	imp.save_bonus.wis = -30
	give_turn(pal)
	check(eng.execute(pal.id, "turn_the_unholy", {"targets": [pal.id]}), "Turn the Unholy can be used")
	check(eng.has_tag(imp, "turned"), "Turn the Unholy turns a fiend")
	# Aura of Devotion.
	eng.add_effect(ally, {"name": "Charmed", "cond": "charmed", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(not eng.has_cond(ally, "charmed"), "Aura of Devotion: an ally nearby can't be charmed")
	# Purity of Spirit: Protection from Evil and Good, always.
	check(eng.attack_advantage(imp, pal, true) < 0, "Purity of Spirit: fiends attack the paladin at disadvantage")
	check(eng.attack_advantage(orc, pal, true) == 0, "humanoids attack normally")
	check(eng.mod_list(pal, "cond_immune_vs").size() > 0, "Purity of Spirit: no charm or fear from those creature types")
	# Holy Nimbus.
	remove_turned(imp)
	give_turn(pal)
	check(eng.execute(pal.id, "holy_nimbus", {"targets": [pal.id]}), "Holy Nimbus can be used")
	check(res(pal, "holy_nimbus") == 0, "Holy Nimbus is once per long rest")
	check(Lighting.sources(eng).any(func(l): return str(l.owner) == pal.id and int(l.bright) == 30 and int(l.ft) == 60), "Holy Nimbus: bright light 30 ft, dim 30 ft more")
	give_turn(imp)
	check(imp.hp == 50, "an enemy starting its turn in the nimbus takes 10 radiant (hp %d)" % imp.hp)
	ally.hp = 30
	give_turn(ally)
	check(ally.hp == 30, "allies don't burn in the nimbus")
	clear_log()
	eng.saving_throw(pal, "wis", 10, imp, {"spell": true})
	check(log_text().contains("(adv)"), "Holy Nimbus: advantage on saves against spells cast by fiends")
	clear_log()
	eng.saving_throw(pal, "wis", 10, orc, {"spell": true})
	check(not log_text().contains("(adv)"), "no advantage against a humanoid's spell")

func remove_turned(c: Dictionary) -> void:
	eng.remove_effects_where(c, func(e): return e.get("tag", "") == "turned")

# ------------------------------------------------------------------ Ancients

func _ancients() -> void:
	var cs = board([[paladin("ancients", 20), Vector2i(4, 6)], [fighter(), Vector2i(4, 7)]], [["orc", "enemy", Vector2i(6, 6)], ["orc", "enemy", Vector2i(20, 6)], ["imp", "enemy", Vector2i(4, 4)]])
	var pal = cs[0]
	var ally = cs[1]
	var orc = cs[2]
	var far = cs[3]
	var imp = cs[4]
	beef(orc)
	orc.save_bonus.str = -30
	orc.save_bonus.dex = -20
	give_turn(pal)
	clear_log()
	check(eng.execute(pal.id, "natures_wrath", {"targets": [orc.id]}), "Nature's Wrath can be used")
	check(eng.has_cond(orc, "restrained"), "Nature's Wrath restrains on a failed save")
	check(log_text().contains("DEX save"), "the creature picks its better save (DEX here)")
	var nw: Array = orc.effects.filter(func(e): return e.get("cond", "") == "restrained")
	check(not nw.is_empty() and nw[0].save_ends.get("either", []) == ["str", "dex"], "it repeats a STR or DEX save each turn")
	eng.remove_effect(orc, nw[0].eid)
	# Turn the Faithless.
	imp.save_bonus.wis = -30
	refill(pal, "channel_divinity")
	give_turn(pal)
	eng.execute(pal.id, "turn_the_faithless", {"targets": [pal.id]})
	check(eng.has_tag(imp, "turned"), "Turn the Faithless turns a fiend")
	# Aura of Warding.
	beef(ally, 100)
	eng.apply_damage(ally, [{"amount": 20, "type": "fire"}], far, {"spell": true})
	check(ally.hp == 90, "Aura of Warding: an ally nearby resists spell damage (took %d)" % (100 - ally.hp))
	eng.apply_damage(ally, [{"amount": 20, "type": "fire"}], far, {"magic": true})
	check(ally.hp == 70, "but not damage that isn't from a spell")
	# Undying Sentinel.
	pal.hp = 5
	eng.apply_damage(pal, [{"amount": 30, "type": "bludgeoning"}], far, {})
	check(pal.hp == 1 and res(pal, "undying_sentinel") == 0, "Undying Sentinel: the paladin drops to 1 HP instead")
	eng.apply_damage(pal, [{"amount": 30, "type": "bludgeoning"}], far, {})
	check(pal.hp == 0, "only once per long rest")
	pal.hp = 1
	pal.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	eng.remove_effects_where(pal, func(e): return e.get("cond", "") == "prone")
	# Elder Champion.
	give_turn(pal)
	check(eng.execute(pal.id, "elder_champion", {"targets": [pal.id]}), "Elder Champion can be used")
	pal.hp = pal.max_hp - 30
	give_turn(pal)
	check(pal.hp == pal.max_hp - 20, "Elder Champion: 10 HP at the start of each turn")
	check(str(eng.find_action(pal, "sp:cure_wounds").cost) == "bonus", "Elder Champion: a paladin spell of one action takes a bonus action")
	clear_log()
	eng.saving_throw(orc, "wis", 10, pal, {"cd": true, "magic": true})
	check(log_text().contains("(dis)"), "an enemy within 10 ft saves at disadvantage against Channel Divinity")
	clear_log()
	eng.saving_throw(far, "wis", 10, pal, {"cd": true, "magic": true})
	check(not log_text().contains("(dis)"), "not an enemy farther away")

# ------------------------------------------------------------------ Vengeance

func _vengeance() -> void:
	var cs = board([[paladin("vengeance", 20), Vector2i(4, 6)], [fighter(), Vector2i(4, 7)]],
		[["orc", "enemy", Vector2i(8, 6)], ["orc", "enemy", Vector2i(9, 6)], ["orc", "enemy", Vector2i(10, 6)]])
	var pal = cs[0]
	var ally = cs[1]
	var o1 = cs[2]
	var o2 = cs[3]
	var o3 = cs[4]
	for o in [o1, o2, o3]:
		beef(o)
	o1.save_bonus.wis = -30
	give_turn(pal)
	check(eng.execute(pal.id, "abjure_enemy", {"targets": [o1.id]}), "Abjure Enemy can be used")
	check(eng.has_cond(o1, "frightened") and eng.eff_speed(o1) == 0, "Abjure Enemy: frightened with speed 0 on a failed save")
	eng.apply_damage(o1, [{"amount": 1, "type": "slashing"}], ally, {})
	check(not eng.has_cond(o1, "frightened"), "the abjuration ends when the creature takes damage")
	o2.save_bonus.wis = 30
	refill(pal, "channel_divinity")
	give_turn(pal)
	eng.execute(pal.id, "abjure_enemy", {"targets": [o2.id]})
	check(not eng.has_cond(o2, "frightened") and eng.eff_speed(o2) == int(o2.speed) / 2, "on a success its speed is halved")
	eng.apply_damage(o2, [{"amount": 1, "type": "slashing"}], ally, {})
	check(eng.eff_speed(o2) == int(o2.speed), "the slow ends when it takes damage too")
	o3.cond_immune = ["frightened"]
	refill(pal, "channel_divinity")
	give_turn(pal)
	eng.execute(pal.id, "abjure_enemy", {"targets": [o3.id]})
	check(eng.eff_speed(o3) == int(o3.speed), "a creature immune to fear isn't affected")
	# Vow of Enmity.
	o1.pos = Vector2i(6, 6)
	refill(pal, "channel_divinity")
	give_turn(pal)
	check(eng.execute(pal.id, "vow_of_enmity", {"targets": [o1.id]}), "Vow of Enmity can be used (10 ft)")
	check(eng.attack_advantage(pal, o1, true) > 0, "Vow of Enmity: advantage against the target")
	# Soul of Vengeance: the vowed creature attacks an ally next to the paladin.
	o1.pos = Vector2i(5, 7)
	pal.turn.reaction = true
	clear_log()
	eng._attack_with(o1, ally, eng.best_melee(o1), {})
	check(log_text().contains("Soul of Vengeance") and not eng.can_react(pal), "Soul of Vengeance: the paladin's reaction attacks the vowed creature")
	# Avenging Angel.
	pal.turn.reaction = true
	give_turn(pal)
	check(eng.execute(pal.id, "avenging_angel", {"targets": [pal.id]}), "Avenging Angel can be used")
	check(eng.eff_speed(pal) >= 60, "Avenging Angel: a flying speed of 60 ft")
	o3.cond_immune = []
	o3.save_bonus.wis = -30
	give_turn(o3)
	check(eng.has_cond(o3, "frightened") and eng.has_tag(o3, "angel_fear"), "an enemy starting its turn in the aura of menace is frightened")
	check(eng.attack_advantage(ally, o3, true) > 0, "attacks against a creature frightened by the aura have advantage")
	eng.remove_effects_where(o3, func(e): return e.get("tag", "") == "angel_fear")
	give_turn(o3)
	check(not eng.has_cond(o3, "frightened"), "each creature faces the aura once per battle")

	# Relentless Avenger: an opportunity attack that hits lets the paladin follow.
	var moved := false
	for attempt in 6:
		cs = board([[paladin("vengeance", 7), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(6, 6)]])
		pal = cs[0]
		var orc = cs[1]
		beef(orc)
		orc.ac = -100
		give_turn(orc)
		eng.move(orc, Vector2i(12, 6))
		if log_text().contains("opportunity attack") and log_text().contains("HIT"):
			moved = pal.pos != Vector2i(5, 6) and log_text().contains("relentlessly")
			break
	check(moved, "Relentless Avenger: after an opportunity attack hits, the paladin moves after the creature")

# ------------------------------------------------------------------ Conquest

func _conquest() -> void:
	var cs = board([[paladin("conquest", 20), Vector2i(4, 6)]], [["orc", "enemy", Vector2i(8, 6)], ["orc", "enemy", Vector2i(5, 6)]])
	var pal = cs[0]
	var o1 = cs[1]
	var o2 = cs[2]
	beef(o1)
	beef(o2)
	o1.save_bonus.wis = -30
	o2.save_bonus.wis = 30
	give_turn(pal)
	check(eng.execute(pal.id, "conquering_presence", {"targets": [pal.id]}), "Conquering Presence can be used")
	check(eng.has_cond(o1, "frightened") and eng.frightened_of(o1, pal), "Conquering Presence frightens a creature that fails")
	check(EngineBase.fix_owned(pal).has("guided_strike"), "Guided Strike (Channel Divinity +10 to hit) is available")
	# Aura of Conquest (30 ft at 18th level).
	check(eng.eff_speed(o1) == 0, "Aura of Conquest: a creature frightened of the paladin has speed 0 in the aura")
	give_turn(o1)
	check(o1.hp == 190, "and takes psychic damage equal to half the paladin level when it starts its turn there (took %d)" % (200 - o1.hp))
	# Scornful Rebuke.
	eng.apply_damage(pal, [{"amount": 5, "type": "slashing"}], o2, {"attack": true, "melee": true})
	check(o2.hp == 197, "Scornful Rebuke: an attacker that hits takes CHA psychic damage (took %d)" % (200 - o2.hp))
	# Invincible Conqueror.
	give_turn(pal)
	check(eng.execute(pal.id, "invincible_conqueror", {"targets": [pal.id]}), "Invincible Conqueror can be used")
	var hp0: int = pal.hp
	eng.apply_damage(pal, [{"amount": 20, "type": "fire"}], o2, {})
	check(pal.hp == hp0 - 10, "Invincible Conqueror: resistance to all damage")
	give_turn(pal)
	eng.pay(pal, "attack")
	check(int(pal.turn.attacks) == 2, "Invincible Conqueror: three attacks with the Attack action")
	var crits := 0
	for i in 1000:
		if eng.roll_attack(pal, o2, eng.best_melee(pal), {"melee": true}).crit:
			crits += 1
	check(crits > 75, "Invincible Conqueror: melee weapon crits on 19-20 (%d/1000)" % crits)

# ------------------------------------------------------------------ Glory

func _glory() -> void:
	var st = Rules.derive(paladin("glory", 7))
	check(int(st.speed) == 40, "Aura of Alacrity: +10 ft walking speed")
	var cs = board([[paladin("glory", 20), Vector2i(4, 6)], [fighter(), Vector2i(6, 6)]], [["orc", "enemy", Vector2i(5, 6)]])
	var pal = cs[0]
	var ally = cs[1]
	var orc = cs[2]
	beef(orc)
	give_turn(ally)
	check(int(ally.turn.speed_bonus) == 10, "Aura of Alacrity: an ally starting its turn within 10 ft (18th level) gets +10 ft")
	# Peerless Athlete.
	var cap0: int = int(Inventory.encumbrance_of(eng.s, pal).get("cap", 0))
	give_turn(pal)
	check(eng.execute(pal.id, "peerless_athlete", {"targets": [pal.id]}), "Peerless Athlete can be used")
	check(eng.skill_adv(pal, "athletics") and eng.skill_adv(pal, "acrobatics"), "Peerless Athlete: advantage on Athletics and Acrobatics")
	check(int(Inventory.encumbrance_of(eng.s, pal).get("cap", 0)) == cap0 * 2, "Peerless Athlete: twice the carrying capacity")
	# Inspiring Smite.
	refill(pal, "channel_divinity")
	give_turn(pal)
	pal.toggles.smite = 1
	land_hit(pal, orc, eng.best_melee(pal))
	check(res(pal, "channel_divinity") == 0 and (pal.temp_hp > 0 or ally.temp_hp > 0), "Inspiring Smite: temporary HP shared after a Divine Smite")
	check(int(pal.turn.bonus) == 0, "Inspiring Smite takes the bonus action")
	# Glorious Defense.
	ally.turn.reaction = true
	pal.turn.reaction = true
	var gd: Dictionary = eng._attack_hit_defense(orc, ally, 15, 14, 0, 5)
	check(not gd.hit and str(gd.get("counter", "")) == pal.id, "Glorious Defense: +CHA AC turns a hit into a miss")
	check(res(pal, "glorious_defense") == 2, "Glorious Defense spends one of its CHA uses")
	clear_log()
	eng._after_attack(orc, ally, gd)
	check(log_text().contains("Glorious Defense"), "and the paladin strikes back at the attacker")
	# Living Legend.
	give_turn(pal)
	check(eng.execute(pal.id, "living_legend", {"targets": [pal.id]}), "Living Legend can be used")
	check(eng.skill_adv(pal, "persuasion") and eng.check_adv(pal, "cha"), "Living Legend: advantage on Charisma checks")
	give_turn(pal)
	orc.ac = 100
	var r1: Dictionary = eng.roll_attack(pal, orc, eng.best_melee(pal), {"melee": true})
	# (A natural 20 hits on its own and leaves Living Legend unspent: swing again.)
	while r1.nat == 20:
		r1 = eng.roll_attack(pal, orc, eng.best_melee(pal), {"melee": true})
	check(r1.hit and pal.turn.once.get("living_legend", false), "Living Legend: a missed weapon attack hits instead")
	var r2: Dictionary = eng.roll_attack(pal, orc, eng.best_melee(pal), {"melee": true})
	check(not r2.hit or r2.nat == 20, "only once on each turn")
	pal.turn.reaction = true
	eng.saving_throw(pal, "wis", 100, orc, {})
	check(not eng.can_react(pal), "Living Legend: the reaction rerolls a failed save")
	eng.end_combat()
	eng.long_rest()
	pal.slots_used[4] = 0
	eng.start_combat()
	give_turn(pal)
	pal.resources.living_legend.cur = 0
	check(eng.execute(pal.id, "living_legend", {"targets": [pal.id]}) and int(pal.slots_used[4]) == 1, "Living Legend again by spending a 5th-level slot")

# ------------------------------------------------------------------ Redemption

func _redemption() -> void:
	var cs = board([[paladin("redemption", 20), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]],
		[["orc", "enemy", Vector2i(6, 6)], ["orc", "enemy", Vector2i(6, 7)], ["orc", "enemy", Vector2i(3, 6)]])
	var pal = cs[0]
	var ally = cs[1]
	var o1 = cs[2]
	var o2 = cs[3]
	var o3 = cs[4]
	for o in [o1, o2, o3]:
		beef(o)
	var per0: int = eng.skill_bonus(pal, "persuasion")
	give_turn(pal)
	check(eng.execute(pal.id, "emissary_of_peace", {"targets": [pal.id]}), "Emissary of Peace can be used")
	check(eng.skill_bonus(pal, "persuasion") == per0 + 5, "Emissary of Peace: +5 to Persuasion")
	# Rebuke the Violent.
	refill(pal, "channel_divinity")
	beef(ally, 100)
	o1.save_bonus.wis = -30
	pal.turn.reaction = true
	eng.apply_damage(ally, [{"amount": 12, "type": "slashing"}], o1, {"attack": true, "melee": true})
	check(ally.hp == 88 and o1.hp == 188, "Rebuke the Violent: the attacker takes the damage it dealt as radiant (took %d)" % (200 - o1.hp))
	check(res(pal, "channel_divinity") == 0, "Rebuke the Violent spends Channel Divinity")
	# Aura of the Guardian.
	pal.turn.reaction = true
	ally.hp = 5
	var php: int = pal.hp
	eng.apply_damage(ally, [{"amount": 12, "type": "slashing"}], o2, {"attack": true, "melee": true})
	check(ally.hp == 5 and pal.hp == php - 12, "Aura of the Guardian: the paladin takes the blow instead, unreduced")
	check(not eng.can_react(pal), "Aura of the Guardian uses the reaction")
	# Emissary of Redemption.
	pal.hp = pal.max_hp
	eng.apply_damage(pal, [{"amount": 20, "type": "slashing"}], o3, {"attack": true, "melee": true})
	check(pal.hp == pal.max_hp - 10, "Emissary of Redemption: resistance to damage from other creatures")
	check(o3.hp == 195, "a creature that hits the paladin takes half the damage dealt as radiant (took %d)" % (200 - o3.hp))
	give_turn(pal)
	eng._attack_with(pal, o3, eng.best_melee(pal), {})
	check(o3.id in pal.get("redeem_off", []), "attacking a creature ends Emissary of Redemption against it")
	pal.hp = pal.max_hp
	var o3hp: int = o3.hp
	eng.apply_damage(pal, [{"amount": 20, "type": "slashing"}], o3, {"attack": true, "melee": true})
	check(pal.hp == pal.max_hp - 20 and o3.hp == o3hp, "no resistance and no radiance against that creature now")
	eng.end_combat()
	eng.long_rest()
	check(pal.get("redeem_off", []).is_empty(), "a long rest restores Emissary of Redemption")
	# Protective Spirit.
	eng.start_combat()
	pal.hp = 20
	give_turn(pal)
	eng.end_turn()
	check(pal.hp > 20 and pal.hp <= 20 + 6 + 10, "Protective Spirit: below half HP, regain 1d6 + half the paladin level at the end of the turn")
	var full: int = int(eng.eff_max_hp(pal))
	pal.hp = full - 1
	give_turn(pal)
	eng.end_turn()
	check(pal.hp == full - 1, "not when above half HP")

func refill(c: Dictionary, id: String) -> void:
	c.resources[id].cur = c.resources[id].max
