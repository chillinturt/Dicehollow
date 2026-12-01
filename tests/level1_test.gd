extends Node
## Level-1 audit: every race, subrace, class and 1st-level subclass gets everything the 2014 rules give at 1st level.
## Run: Godot --headless --path . res://tests/level1_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func board(pcs: Array, mons: Array) -> Array:
	var st = EngineBase.new_state(24, 14)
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
	eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func pc(race: String, sub := "", cls := "fighter", level := 1, subclass := "", extra := {}) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Test", "race": race, "subrace": sub, "background": "soldier",
		"base_scores": {"str": 14, "dex": 14, "con": 14, "int": 12, "wis": 12, "cha": 14},
		"classes": [{"id": cls, "level": level, "subclass": subclass}],
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	ch.merge(extra, true)
	return ch

func action(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == aid:
			return a
	return {}

func race_entry(st: Dictionary) -> Dictionary:
	for e in st.casting:
		if e["class"] == "race":
			return e
	return {}

func _ready() -> void:
	# ------------------------------------------------------------ data: every 1st-level feature has text
	for c in Data.classes.values():
		for fid in c.get("features", {}).get("1", []):
			check(not Data.feature(fid).is_empty(), "%s 1st-level feature %s has an entry" % [c.id, fid])
		if int(c.get("subclass_level", 3)) == 1:
			for s in c.get("subclasses", []):
				for fid in s.get("features", {}).get("1", []):
					check(not Data.feature(fid).is_empty(), "%s/%s 1st-level feature %s has an entry" % [c.id, s.id, fid])

	# ------------------------------------------------------------ racial weapon and armor training
	var dw := Rules.derive(pc("dwarf", "hill", "wizard"))
	check(["battleaxe", "handaxe", "light_hammer", "warhammer"].all(func(w): return w in dw.weapon_prof), "dwarves know the dwarven weapons")
	check("smiths_tools" in dw.tools, "dwarves have an artisan's tool")
	var he := Rules.derive(pc("elf", "high", "wizard"))
	check(["longsword", "shortsword", "shortbow", "longbow"].all(func(w): return w in he.weapon_prof), "high elves have Elf Weapon Training")
	check(["longsword", "longbow"].all(func(w): return w in Rules.derive(pc("elf", "wood", "wizard")).weapon_prof), "wood elves have Elf Weapon Training")
	var drow := Rules.derive(pc("elf", "drow", "wizard"))
	check(["rapier", "shortsword", "hand_crossbow"].all(func(w): return w in drow.weapon_prof), "drow have Drow Weapon Training")
	var sea := Rules.derive(pc("elf", "sea", "wizard"))
	check("trident" in sea.weapon_prof and "net" in sea.weapon_prof and int(sea.swim) >= 30, "sea elves: Sea Elf Training and a 30 ft swim speed")
	var hob := Rules.derive(pc("hobgoblin", "", "wizard", 1, "", {"choices": {"hobgoblin_weapon_a": "glaive", "hobgoblin_weapon_b": "rapier"}}))
	check("light" in hob.armor_prof and "glaive" in hob.weapon_prof and "rapier" in hob.weapon_prof, "hobgoblins: light armor and two chosen martial weapons")
	var hob2 := Rules.derive(pc("hobgoblin", "", "wizard", 1, "", {"choices": {"hobgoblin_weapon_a": "dagger"}}))
	check(Rules.race_martial_weapons(pc("hobgoblin", "", "wizard", 1, "", {"choices": {"hobgoblin_weapon_a": "dagger"}})) == ["longsword", "longbow"] and "longsword" in hob2.weapon_prof, "a non-martial pick falls back to the default")
	check(Progression.feature_choices(Rules.derive(pc("hobgoblin", "", "wizard")).tags.keys()).any(func(r): return r.key == "hobgoblin_weapon_a"), "the sheet asks for the hobgoblin's weapons")

	# ------------------------------------------------------------ racial skills, tools, speeds, resistances
	check("intimidation" in Rules.derive(pc("orc")).skill_prof, "orcs are proficient in Intimidation (Menacing)")
	check("survival" in Rules.derive(pc("tortle")).skill_prof, "tortles are proficient in Survival")
	var lz := Rules.derive(pc("lizardfolk", "", "fighter", 1, "", {"choices": {"lore_skill_a": "nature", "lore_skill_b": "stealth"}}))
	check("nature" in lz.skill_prof and "stealth" in lz.skill_prof and int(lz.swim) == 30, "lizardfolk: Hunter's Lore skills and a 30 ft swim speed")
	check("nature" in Progression.auto_skills(pc("lizardfolk", "", "fighter", 1, "", {"choices": {"lore_skill_a": "nature"}})), "Hunter's Lore skills don't use up class picks")
	check(int(Rules.derive(pc("tabaxi")).climb) == 20, "tabaxi climb 20 ft")
	check(int(Rules.derive(pc("genasi", "water")).swim) == 30, "water genasi swim 30 ft")
	check("cold" in Rules.derive(pc("goliath")).resist, "goliaths resist cold (Mountain Born)")
	for r in ["goliath", "firbolg", "bugbear", "orc"]:
		check(Rules.derive(pc(r)).carry_mult >= 2.0, "%s Powerful Build doubles carrying" % r)
	var wf := pc("warforged")
	check(Progression.skill_pools(wf).any(func(p): return str(p.source) == "Warforged" and int(p.count) == 1), "warforged pick one extra skill")
	check(Rules.derive(wf).tools.size() > Rules.derive(pc("human")).tools.size(), "warforged pick a tool")
	check(bool(Rules.derive(wf).disease_immune), "warforged are immune to disease")

	# ------------------------------------------------------------ racial spells
	var tf := Rules.derive(pc("tiefling", "asmodeus", "fighter"))
	var te := race_entry(tf)
	check("thaumaturgy" in te.get("spells", []) and te.get("ability", "") == "cha", "tieflings know Thaumaturgy (Charisma) at 1st level")
	check(not "hellish_rebuke" in te.get("spells", []), "Hellish Rebuke waits for 3rd level")
	var tf3 := Rules.derive(pc("tiefling", "asmodeus", "fighter", 3))
	check("hellish_rebuke" in race_entry(tf3).spells and tf3.resources.has("innate_hellish_rebuke") and int(race_entry(tf3).innate_slot.hellish_rebuke) == 2, "3rd-level tiefling: Hellish Rebuke once a day as a 2nd-level spell")
	check("minor_illusion" in race_entry(Rules.derive(pc("gnome", "forest"))).spells, "forest gnomes know Minor Illusion")
	check("dancing_lights" in race_entry(drow).spells, "drow know Dancing Lights")
	check("light" in race_entry(Rules.derive(pc("aasimar", "protector"))).spells, "aasimar know Light")
	check("produce_flame" in race_entry(Rules.derive(pc("genasi", "fire"))).spells, "fire genasi know Produce Flame")
	check("shape_water" in race_entry(Rules.derive(pc("genasi", "water"))).spells, "water genasi know Shape Water")
	check(Rules.derive(pc("genasi", "air")).resources.has("innate_levitate"), "air genasi cast Levitate once a day")
	check(Rules.derive(pc("genasi", "earth")).resources.has("innate_pass_without_trace"), "earth genasi cast Pass without Trace once a day")
	var fb := Rules.derive(pc("firbolg"))
	check(str(fb.resources.get("innate_detect_magic", {}).get("reset", "")) == "short" and fb.resources.has("innate_disguise_self"), "firbolg cast Detect Magic and Disguise Self once per short rest")
	var yt := race_entry(Rules.derive(pc("yuan_ti")))
	check("poison_spray" in yt.spells and "animal_friendship" in yt.at_will, "yuan-ti: Poison Spray and Animal Friendship at will")
	var hi := pc("elf", "high", "fighter", 1, "", {"spells": {"race": ["fire_bolt"]}})
	var hie := race_entry(Rules.derive(hi))
	check("fire_bolt" in hie.get("spells", []) and hie.ability == "int", "high elf cantrip still uses Intelligence")

	# Racial casting in play: a fighter (no slots) casts the innate spell, once.
	var cs = board([[pc("genasi", "air", "fighter"), Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(10, 6)]])
	give_turn(cs[0])
	var lev := action(cs[0], "sp:levitate")
	check(not lev.is_empty() and lev.enabled, "a fighter can cast the air genasi's Levitate without slots")
	eng.execute(cs[0].id, "sp:levitate", {"targets": [cs[0].id]})
	check(eng.res_left(cs[0], "innate_levitate") == 0, "Levitate spends the daily use")
	cs[0].turn = eng.new_turn(cs[0])
	check(not action(cs[0], "sp:levitate").enabled, "and can't be cast again before a long rest")
	# Snakes only.
	cs = board([[pc("yuan_ti"), Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(5, 6)], ["constrictor_snake", "enemy", Vector2i(3, 8)]])
	give_turn(cs[0])
	check(not eng.execute(cs[0].id, "sp:animal_friendship", {"targets": [cs[1].id]}), "yuan-ti Animal Friendship refuses a goblin")
	# Tiefling warlock: the racial Hellish Rebuke is a separate action from the warlock's own.
	var tw := pc("tiefling", "asmodeus", "warlock", 3, "fiend", {"spells": {"warlock": ["eldritch_blast", "hellish_rebuke"]}})
	cs = board([[tw, Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(5, 6)]])
	check(eng.find_action(cs[0], "spr:hellish_rebuke").size() > 0, "a tiefling warlock gets a separate racial Hellish Rebuke")

	# ------------------------------------------------------------ racial actions
	cs = board([[pc("lizardfolk"), Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(4, 6)]])
	give_turn(cs[0])
	var hits := false
	for i in 20:
		cs[0].resources.hungry_jaws.cur = 1
		cs[0].temp_hp = 0
		cs[0].turn = eng.new_turn(cs[0])
		cs[1].hp = cs[1].max_hp
		eng.execute(cs[0].id, "hungry_jaws", {"targets": [cs[1].id]})
		if cs[0].temp_hp > 0:
			hits = true
			break
	check(hits, "Hungry Jaws gives temporary HP on a hit")
	cs = board([[pc("tortle"), Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(4, 6)]])
	give_turn(cs[0])
	var ac0: int = eng.eff_ac(cs[0])
	eng.execute(cs[0].id, "shell_defense", {})
	check(eng.eff_ac(cs[0]) == ac0 + 4 and eng.has_cond(cs[0], "prone"), "Shell Defense: +4 AC and prone")
	check(eng.get_actions(cs[0]).size() == 1 and eng.get_actions(cs[0])[0].id == "emerge_shell", "inside the shell the only action is to emerge")
	eng.execute(cs[0].id, "emerge_shell", {})
	check(eng.eff_ac(cs[0]) == ac0 and not eng.has_cond(cs[0], "prone"), "emerging ends Shell Defense")
	cs = board([[pc("kobold"), Vector2i(3, 6)], [pc("human"), Vector2i(3, 7)]], [["goblin", "enemy", Vector2i(4, 6)]])
	give_turn(cs[0])
	eng.execute(cs[0].id, "grovel", {})
	check(eng.attack_advantage(cs[1], cs[2], true) > 0, "Grovel, Cower, and Beg gives allies advantage")

	# ------------------------------------------------------------ warlock and sorcerer 1st-level subclass features
	var und := Rules.derive(pc("human", "", "warlock", 1, "undying"))
	check("spare_the_dying" in und.casting[0].spells, "Undying warlocks know Spare the Dying")
	var gen := Rules.derive(pc("human", "", "warlock", 1, "genie", {"choices": {"genie_kind": "marid"}}))
	# 2014 Expanded Spell List: the patron's spells widen the warlock list; they are not known for free.
	check(not "fog_cloud" in gen.casting[0].spells and not "detect_evil_and_good" in gen.casting[0].spells, "a genie warlock doesn't know its expanded spells for free")
	check("fog_cloud" in gen.casting[0].expanded and "detect_evil_and_good" in gen.casting[0].expanded, "a marid genie's expanded list has Fog Cloud and Detect Evil and Good")
	var gpool: Array = Rules.class_spell_pool(pc("human", "", "warlock", 1, "genie", {"choices": {"genie_kind": "marid"}}), {"id": "warlock", "level": 1, "subclass": "genie"}, 1).map(func(s): return s.id)
	check("fog_cloud" in gpool and "detect_evil_and_good" in gpool and not "blur" in gpool, "the expanded spells join the pool up to the warlock's level (no Blur at 1st)")
	var fi := Rules.derive(pc("human", "", "warlock", 1, "fiend"))
	check(not "burning_hands" in fi.casting[0].spells and fi.casting[0].bonus_spells.is_empty(), "a fiend warlock doesn't get Burning Hands free")
	var fi2 := Rules.derive(pc("human", "", "warlock", 1, "fiend", {"spells": {"warlock": ["eldritch_blast", "burning_hands", "command"]}}))
	check("burning_hands" in fi2.casting[0].spells and "command" in fi2.casting[0].spells, "a fiend warlock can learn Burning Hands and Command as warlock spells")
	var fpool: Array = Rules.class_spell_pool(pc("human"), {"id": "warlock", "level": 1, "subclass": "fiend"}, 1).map(func(s): return s.id)
	check("burning_hands" in fpool and "command" in fpool, "Burning Hands and Command are on the fiend warlock's list")
	check(not "burning_hands" in Rules.class_spell_pool(pc("human"), {"id": "warlock", "level": 1, "subclass": "archfey"}, 1).map(func(s): return s.id), "but not on an archfey's")
	var cel := Rules.derive(pc("human", "", "warlock", 1, "celestial"))
	check("light" in cel.casting[0].spells and "sacred_flame" in cel.casting[0].spells and not "cure_wounds" in cel.casting[0].spells, "Celestial bonus cantrips stay free; Cure Wounds is only on the list")
	check(int(Rules.derive(pc("human", "", "warlock", 1, "fathomless")).swim) == 40, "Gift of the Sea: swim 40 ft")
	var ds := Rules.derive(pc("human", "", "sorcerer", 1, "divine_soul", {"choices": {"divine_affinity": "law"}}))
	check("bless" in ds.casting[0].bonus_spells, "Divine Soul affinity grants its spell")
	check(Progression.feature_choices(ds.features.keys()).any(func(r): return r.key == "divine_affinity"), "the sheet asks for the Divine Soul affinity")
	# Among the Dead: an undead must pass a save to attack the warlock.
	var turned := false
	for i in 30:
		cs = board([[pc("human", "", "warlock", 1, "undying", {"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 18}}), Vector2i(3, 6)]], [["zombie", "enemy", Vector2i(4, 6)]])
		if eng.sanctuary_blocks(cs[1], cs[0]):
			turned = true
			break
	check(turned, "Among the Dead can turn an undead attacker away")
	# Tentacle of the Deeps.
	cs = board([[pc("human", "", "warlock", 1, "fathomless"), Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(12, 6)]])
	give_turn(cs[0])
	eng.execute(cs[0].id, "tentacle_of_the_deeps", {"targets": [cs[1].id]})
	check(not eng._tentacle_of(cs[0]).is_empty() and eng.res_left(cs[0], "tentacle_of_the_deeps") == int(cs[0].prof) - 1, "Tentacle of the Deeps summons a tentacle and spends a use")
	cs[0].turn = eng.new_turn(cs[0])
	check(not eng.find_action(cs[0], "tentacle_strike").is_empty(), "the tentacle can strike again with a bonus action")
	# Wild Magic Surge: every table result runs without errors.
	var wm := pc("human", "", "sorcerer", 1, "wild_magic", {"spells": {"sorcerer": ["fire_bolt", "magic_missile", "shield"]}})
	for roll in range(1, 101, 2):
		cs = board([[wm, Vector2i(6, 6)], [pc("human"), Vector2i(7, 7)]], [["goblin", "enemy", Vector2i(9, 6)], ["goblin", "enemy", Vector2i(10, 8)]])
		give_turn(cs[0])
		eng.wild_magic_surge(cs[0], roll)
		check(not cs[0].get("_surging", false), "surge %02d finishes" % roll)
	# Tides of Chaos spent: the next sorcerer spell surges and gives it back.
	cs = board([[wm, Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(10, 6)]])
	give_turn(cs[0])
	cs[0].resources.tides_of_chaos.cur = 0
	eng.s.log = []
	eng.execute(cs[0].id, "sp:magic_missile", {"targets": [cs[1].id], "slot": 1})
	check(eng.res_left(cs[0], "tides_of_chaos") == 1 and "Wild Magic Surge" in "\n".join(eng.s.log), "a spell after Tides of Chaos surges and restores it")

	_feat_spells()
	print("LEVEL1 TEST DONE passed=%d failed=%d" % [passes, fails])

func feat_entry(st: Dictionary, fid: String) -> Dictionary:
	for e in st.casting:
		if e["class"] == "feat_" + fid:
			return e
	return {}

## Feats that grant spells (Rules.SPELL_FEATS).
func _feat_spells() -> void:
	# Magic Initiate (cleric) on a variant human fighter: two cantrips and Bless once per long rest, Wisdom.
	var mi := pc("variant_human", "", "fighter", 1, "", {"feats": ["magic_initiate"], "feat_spells": {"magic_initiate": {"class": "cleric", "spells": ["sacred_flame", "guidance", "bless"]}}})
	var st := Rules.derive(mi)
	var e := feat_entry(st, "magic_initiate")
	check(not e.is_empty() and e.ability == "wis" and "sacred_flame" in e.spells and "guidance" in e.spells and "bless" in e.spells, "Magic Initiate (cleric): two cantrips and Bless, with Wisdom")
	check(st.resources.has("innate_bless") and str(st.resources.innate_bless.reset) == "long", "Bless is free once per long rest")
	check(Rules.feat_spells(mi)[0].missing == "", "nothing left to pick")
	var cs := board([[mi, Vector2i(3, 6)], [pc("human"), Vector2i(4, 7)]], [["goblin", "enemy", Vector2i(9, 6)]])
	give_turn(cs[0])
	check(action(cs[0], "sp:sacred_flame").enabled, "the cantrip is in the hotbar")
	check(eng.execute(cs[0].id, "sp:bless", {"targets": [cs[0].id, cs[1].id]}), "Bless is cast without a slot")
	check(eng.res_left(cs[0], "innate_bless") == 0, "and spends the daily use")
	cs[0].turn = eng.new_turn(cs[0])
	check(not action(cs[0], "sp:bless").enabled, "Magic Initiate can't cast it again (no slots)")
	# Wrong picks are ignored: a wizard spell under the cleric list, too many cantrips.
	var bad := pc("variant_human", "", "fighter", 1, "", {"feats": ["magic_initiate"], "feat_spells": {"magic_initiate": {"class": "cleric", "spells": ["fire_bolt", "guidance", "light", "sacred_flame", "magic_missile"]}}})
	var be := feat_entry(Rules.derive(bad), "magic_initiate")
	check(not "fire_bolt" in be.spells and not "magic_missile" in be.spells and not "sacred_flame" in be.spells and be.spells.size() == 2, "picks off the class list and extra cantrips are ignored")
	check("1st-level" in Rules.feat_spells(bad)[0].missing, "the missing 1st-level spell is reported")
	check(not Rules.feat_spells(pc("variant_human", "", "fighter", 1, "", {"feats": ["magic_initiate"]})).is_empty(), "a feat with nothing picked yet still shows up to pick")
	# Fey Touched: Misty Step + a divination/enchantment spell, the +1 ability, slots allowed after the free use.
	var ft := pc("human", "", "sorcerer", 3, "draconic", {"feats": ["fey_touched"], "feat_choices": {"fey_touched": "cha"},
		"feat_spells": {"fey_touched": {"spells": ["command", "fireball"]}}, "spells": {"sorcerer": ["fire_bolt", "light", "mage_hand", "prestidigitation", "magic_missile", "shield", "chromatic_orb", "scorching_ray"]}})
	st = Rules.derive(ft)
	e = feat_entry(st, "fey_touched")
	check(e.ability == "cha" and "misty_step" in e.spells and "command" in e.spells and not "fireball" in e.spells, "Fey Touched: Misty Step and Command (not Fireball), with Charisma")
	check(Rules.feat_spell_pool(ft, "fey_touched", "first").all(func(s): return s.school in ["divination", "enchantment"] and int(s.level) == 1), "its pick list is 1st-level divination and enchantment")
	cs = board([[ft, Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(12, 6)]])
	give_turn(cs[0])
	var slots2: int = eng.slots_free(cs[0], 2)
	check(eng.execute(cs[0].id, "sp:misty_step", {"cell": Vector2i(6, 6)}), "free Misty Step")
	check(eng.res_left(cs[0], "innate_misty_step") == 0 and eng.slots_free(cs[0], 2) == slots2, "it spends the free use, not a slot")
	cs[0].turn = eng.new_turn(cs[0])
	var ms := action(cs[0], "sp:misty_step")
	check(ms.enabled and 2 in ms.slots, "afterwards Fey Touched still casts it with a 2nd-level slot")
	eng.execute(cs[0].id, "sp:misty_step", {"cell": Vector2i(8, 6), "slot": 2})
	check(eng.slots_free(cs[0], 2) == slots2 - 1, "which spends the slot")
	# A wizard who already knows Misty Step gets the free feat casting as its own action.
	var fw := pc("human", "", "wizard", 3, "evocation", {"feats": ["fey_touched"], "feat_choices": {"fey_touched": "int"},
		"spells": {"wizard": ["fire_bolt", "misty_step"]}, "spellbook": ["misty_step", "shield"]})
	cs = board([[fw, Vector2i(3, 6)]], [["goblin", "enemy", Vector2i(12, 6)]])
	check(not eng.find_action(cs[0], "spf:misty_step").is_empty(), "a wizard with Misty Step gets a separate Fey Touched casting")
	# Shadow Touched, Telekinetic, Gift of the Metallic Dragon, Artificer Initiate, Spell Sniper.
	e = feat_entry(Rules.derive(pc("human", "", "fighter", 1, "", {"feats": ["shadow_touched"], "feat_spells": {"shadow_touched": {"spells": ["cause_fear", "command"]}}})), "shadow_touched")
	check("invisibility" in e.spells and not "command" in e.spells, "Shadow Touched: Invisibility, and an enchantment spell is refused")
	e = feat_entry(Rules.derive(pc("human", "", "fighter", 1, "", {"feats": ["telekinetic"], "feat_choices": {"telekinetic": "wis"}})), "telekinetic")
	check("mage_hand" in e.spells and e.ability == "wis", "Telekinetic: Mage Hand with the raised ability")
	st = Rules.derive(pc("human", "", "fighter", 1, "", {"feats": ["gift_of_the_metallic_dragon"], "feat_spells": {"gift_of_the_metallic_dragon": {"ability": "wis"}}}))
	e = feat_entry(st, "gift_of_the_metallic_dragon")
	check("cure_wounds" in e.spells and e.ability == "wis" and st.resources.has("innate_cure_wounds"), "Gift of the Metallic Dragon: Cure Wounds once per long rest, chosen ability")
	e = feat_entry(Rules.derive(pc("human", "", "fighter", 1, "", {"feats": ["artificer_initiate"], "feat_spells": {"artificer_initiate": {"spells": ["guidance", "cure_wounds"]}}})), "artificer_initiate")
	check(e.ability == "int" and "guidance" in e.spells and "cure_wounds" in e.spells, "Artificer Initiate: an artificer cantrip and 1st-level spell, Intelligence")
	var sn := pc("human", "", "wizard", 1, "", {"feats": ["spell_sniper"], "feat_spells": {"spell_sniper": {"class": "warlock", "spells": ["eldritch_blast"]}}})
	check(Rules.feat_spell_pool(sn, "spell_sniper", "cantrip").all(func(s): return s.combat is Dictionary and s.combat.get("attack", null) != null), "Spell Sniper offers only attack-roll cantrips")
	e = feat_entry(Rules.derive(sn), "spell_sniper")
	check("eldritch_blast" in e.spells and e.ability == "cha", "Spell Sniper (warlock): Eldritch Blast with Charisma")
	# Ritual Caster: a ritual book, cast only as rituals.
	var rc := pc("human", "", "fighter", 3, "champion", {"base_scores": {"str": 14, "dex": 14, "con": 14, "int": 13, "wis": 12, "cha": 8}, "feats": ["ritual_caster"],
		"feat_spells": {"ritual_caster": {"class": "wizard", "rituals": ["find_familiar", "detect_magic", "fireball"]}}})
	e = feat_entry(Rules.derive(rc), "ritual_caster")
	check(e.spells.is_empty() and "find_familiar" in e.rituals and "detect_magic" in e.rituals and not "fireball" in e.rituals, "Ritual Caster: a book of wizard rituals, nothing cast normally")
	cs = board([[rc, Vector2i(3, 6)]], [])
	check(eng.ritual_spells(e).has("detect_magic"), "the book's rituals can be cast as rituals")
	# A feat taken at a level-up keeps its spell picks.
	var lv := Progression.apply_level(pc("human", "", "fighter", 3, "champion"), {"class": "fighter", "asi": {"type": "feat", "feat": "fey_touched", "feat_choice": "wis", "feat_spells": {"spells": ["bless"]}}})
	check(str(lv.get("feat_spells", {}).get("fey_touched", {}).get("spells", [""])[0]) == "bless", "a level-up saves the feat's spell picks")
	get_tree().quit(1 if fails > 0 else 0)
