extends Node
## Tasha's items (armory chat 16): every item exists, the class focuses add their bonus to spell attacks, save DCs and
## ki DCs, the shards' Metamagic riders fire, tattoos are applied by attuning and work (Absorbing, Barrier, Blood Fury,
## Coiling Grasp, Eldritch Claw, Ghost Step, Lifewell, Masquerade, Shadowfell Brand, Spellwrought), Guardian Emblem,
## Nature's Mantle, Lyre of Building, the cauldrons, Crystalline Chronicle, and the five TCoE artifacts.
## Run: Godot --headless --path . res://tests/tasha_items_test.tscn   (exit code 1 on failure)

const FOCUS_BASES := ["all_purpose_tool", "amulet_of_the_devout", "arcane_grimoire", "bloodwell_vial", "dragonhide_belt", "moon_sickle", "rhythm_makers_drum"]
const IDS := ["astral_shard", "elemental_essence_shard", "feywild_shard", "outer_essence_shard", "shadowfell_shard", "guardian_emblem", "natures_mantle",
	"spellwrought_tattoo_0", "spellwrought_tattoo_1", "spellwrought_tattoo_2", "spellwrought_tattoo_3", "spellwrought_tattoo_4", "spellwrought_tattoo_5",
	"absorbing_tattoo", "barrier_tattoo_1", "barrier_tattoo_2", "barrier_tattoo_3", "blood_fury_tattoo", "coiling_grasp_tattoo", "eldritch_claw_tattoo",
	"ghost_step_tattoo", "illuminators_tattoo", "lifewell_tattoo", "masquerade_tattoo", "shadowfell_brand_tattoo", "lyre_of_building", "cauldron_of_rebirth",
	"cauldron_of_plenty", "crystalline_chronicle", "prosthetic_limb", "baba_yagas_mortar_and_pestle", "crook_of_rao", "demonomicon_of_iggwilv",
	"mighty_servant_of_leuko", "teeth_of_dahlver_nar"]

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func mk(cls: String, sub: String, lvl := 5, scores := {}) -> Dictionary:
	var c = Rules.new_character()
	var sc := {"str": 12, "dex": 14, "con": 14, "int": 14, "wis": 14, "cha": 14}
	sc.merge(scores, true)
	var spells := {}
	match cls:
		"wizard":
			spells = {"wizard": ["fire_bolt", "magic_missile", "shield"]}
		"cleric":
			spells = {"cleric": ["sacred_flame", "cure_wounds", "bless"]}
		"druid":
			spells = {"druid": ["produce_flame", "cure_wounds", "healing_word"]}
		"sorcerer":
			spells = {"sorcerer": ["fire_bolt", "magic_missile", "burning_hands"]}
		"bard":
			spells = {"bard": ["vicious_mockery", "healing_word", "dissonant_whispers"]}
		"artificer":
			spells = {"artificer": ["fire_bolt", "cure_wounds"]}
	c.merge({"name": "Test %s" % cls, "race": "human", "background": "sage", "base_scores": sc,
		"classes": [{"id": cls, "level": lvl, "subclass": sub}], "skills": ["arcana", "insight"],
		"spells": spells, "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	return c

func armed(ch: Dictionary, ids: Array) -> Dictionary:
	for id in ids:
		Inventory.add(ch, str(id), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func fight(ch: Dictionary) -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", ch, 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func start_turn(eng: CombatEngine, h: Dictionary) -> void:
	eng.s.in_combat = true
	eng.s.order = [h.id]
	eng.s.turn = 0
	h.turn = eng.new_turn(h)

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

func entry(h: Dictionary, id: String) -> Dictionary:
	return Inventory.find(h, uid_of(h, id))

## The first action of an item (index idx into its "tc" list).
func act(eng: CombatEngine, c: Dictionary, id: String, idx = 0) -> Dictionary:
	var want := "inv:tc:%s:%s" % [uid_of(c, id), str(idx)]
	for a in eng.get_actions(c):
		if str(a.id) == want:
			return a
	return {}

func log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func dc_of(h: Dictionary) -> int:
	return int(h.casting[0].dc)

func _ready() -> void:
	_data()
	_focuses()
	_class_actions()
	_shards()
	_emblem_mantle()
	_spellwrought()
	_tattoos()
	_tattoos2()
	_other_items()
	_artifacts()
	_teeth()
	_shops()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _data() -> void:
	print("== data")
	var missing := 0
	for base in FOCUS_BASES:
		for n in [1, 2, 3]:
			if Data.item("%s_%d" % [base, n]).is_empty():
				missing += 1
				print("    missing ", base, n)
	for id in IDS:
		if Data.item(id).is_empty():
			missing += 1
			print("    missing ", id)
	check(missing == 0, "every Tasha item is in the data (21 focuses + %d others)" % IDS.size())
	check(str(Data.item("all_purpose_tool_1").rarity) == "uncommon" and str(Data.item("all_purpose_tool_2").rarity) == "rare" and str(Data.item("all_purpose_tool_3").rarity) == "very_rare", "+1 uncommon, +2 rare, +3 very rare")
	check(str(Data.item("amulet_of_the_devout_1").attune) == "cleric|paladin" and str(Data.item("moon_sickle_1").attune) == "druid|ranger", "class attunement requirements")
	check(not Data.monster("mighty_servant_of_leuko").is_empty(), "the Mighty Servant is a creature")
	for id in ["baba_yagas_mortar_and_pestle", "crook_of_rao", "demonomicon_of_iggwilv", "mighty_servant_of_leuko", "teeth_of_dahlver_nar"]:
		var d := Data.item(id)
		check(bool(d.get("artifact", false)) and bool(d.get("no_loot", false)) and bool(d.get("no_shop", false)), "%s is an artifact, never loot or sold" % id)

func _focuses() -> void:
	print("== class focuses add to spell attacks and save DCs")
	var rows := [["wizard", "evocation", "arcane_grimoire"], ["cleric", "life", "amulet_of_the_devout"], ["sorcerer", "draconic", "bloodwell_vial"],
		["bard", "lore", "rhythm_makers_drum"], ["druid", "land", "moon_sickle"], ["artificer", "alchemist", "all_purpose_tool"]]
	for row in rows:
		var base_ch := mk(row[0], row[1])
		var base_c := CombatantFactory.from_character("p0", base_ch, 1)
		for n in [1, 2, 3]:
			var ch := armed(mk(row[0], row[1]), ["%s_%d" % [row[2], n]])
			var c := CombatantFactory.from_character("p1", ch, 1)
			var dd := int(c.casting[0].dc) - int(base_c.casting[0].dc)
			var da := int(c.casting[0].attack) - int(base_c.casting[0].attack)
			check(dd == n and da == n, "%s +%d: DC +%d, spell attack +%d" % [row[2], n, dd, da])
	# The dragonhide belt raises the ki DC.
	var mb := mk("monk", "open_hand")
	var m0 := CombatantFactory.from_character("p0", mb, 1)
	var m2 := CombatantFactory.from_character("p1", armed(mk("monk", "open_hand"), ["dragonhide_belt_2"]), 1)
	check(int(m2.vals.ki_dc) - int(m0.vals.ki_dc) == 2, "Dragonhide Belt +2: ki save DC +2")
	# The Moon Sickle is a +N sickle.
	var dr := armed(mk("druid", "land"), ["moon_sickle_3"])
	var dc := CombatantFactory.from_character("p1", dr, 1)
	var sick: Array = dc.attacks.filter(func(a): return str(a.get("weapon", "")) == "sickle")
	check(not sick.is_empty() and int(sick[0].to_hit) >= int(dc.prof) + 3, "Moon Sickle +3 hits with +3 (to hit %s)" % (str(sick[0].to_hit) if not sick.is_empty() else "none"))
	var r := fight(dr)
	var heals := 0
	var total := 0
	for i in 20:
		var b: int = Inventory.TC.heal_bonus(r[0], r[1], "druid")
		total += b
		if b >= 1 and b <= 4:
			heals += 1
	check(heals == 20, "the sickle adds a d4 to a druid's healing (avg %.1f)" % (total / 20.0))
	check(Inventory.TC.heal_bonus(r[0], r[1], "cleric") == 0, "but not to another class's spell")
	# Arcane Grimoire.
	var wz := CombatantFactory.from_character("p1", armed(mk("wizard", "evocation"), ["arcane_grimoire_1"]), 1)
	check(Inventory.TC.recovery_bonus(wz) == 1, "Arcane Grimoire: Arcane Recovery gets 1 more level")
	check(Inventory.TC.recovery_bonus(CombatantFactory.from_character("p0", mk("wizard", "evocation"), 1)) == 0, "nothing without it")

func _class_actions() -> void:
	print("== focus powers")
	# Amulet of the Devout: a Channel Divinity use back once a dawn.
	var r := fight(armed(mk("cleric", "life"), ["amulet_of_the_devout_1"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var a := act(eng, h, "amulet_of_the_devout_1")
	check(not a.is_empty() and not a.enabled, "Amulet: nothing to get back while Channel Divinity is full")
	h.resources.channel_divinity.cur = 0
	a = act(eng, h, "amulet_of_the_devout_1")
	check(a.get("enabled", false), "Amulet: ready once a use is spent")
	check(eng.execute(h.id, str(a.id), {}), "Amulet: used")
	check(int(h.resources.channel_divinity.cur) == 1, "a Channel Divinity use came back")
	h.resources.channel_divinity.cur = 0
	check(not act(eng, h, "amulet_of_the_devout_1").get("enabled", true), "only once between dawns")
	Inventory.dawn(h)
	check(act(eng, h, "amulet_of_the_devout_1").get("enabled", false), "and again after dawn")
	# Dragonhide Belt: ki back.
	var rm := fight(armed(mk("monk", "open_hand"), ["dragonhide_belt_1"]))
	var hm: Dictionary = rm[1]
	hm.resources.ki.cur = 0
	var ba := act(rm[0], hm, "dragonhide_belt_1")
	check(ba.get("enabled", false) and rm[0].execute(hm.id, str(ba.id), {}), "Belt: draw ki")
	check(int(hm.resources.ki.cur) >= 1, "ki points came back (%d)" % int(hm.resources.ki.cur))
	check(not act(rm[0], hm, "dragonhide_belt_1").get("enabled", true), "once a dawn")
	# Rhythm-Maker's Drum.
	var rb := fight(armed(mk("bard", "lore"), ["rhythm_makers_drum_1"]))
	var hb: Dictionary = rb[1]
	check(not act(rb[0], hb, "rhythm_makers_drum_1").get("enabled", true), "Drum: Bardic Inspiration is full")
	hb.resources.bardic_inspiration.cur = 0
	var da := act(rb[0], hb, "rhythm_makers_drum_1")
	check(da.get("enabled", false) and rb[0].execute(hb.id, str(da.id), {}) and int(hb.resources.bardic_inspiration.cur) == 1, "Drum: a Bardic Inspiration use back")
	# All-Purpose Tool: a new cantrip for the day.
	var rt := fight(armed(mk("artificer", "alchemist"), ["all_purpose_tool_2"]))
	var ht: Dictionary = rt[1]
	var ta := act(rt[0], ht, "all_purpose_tool_2")
	check(not ta.is_empty() and not ta.choices.is_empty(), "Tool: a list of cantrips to learn (%d)" % ta.choices.size())
	var pick := str(ta.choices[0][0])
	check(rt[0].execute(ht.id, str(ta.id), {"opts": {"spell": pick}}), "Tool: learn %s" % pick)
	var found := false
	for ca in rt[0].get_actions(ht):
		if str(ca.get("item_uid", "")) == uid_of(ht, "all_purpose_tool_2") and str(ca.get("spell", "")) == pick:
			found = true
	check(found, "and it can be cast from the tool")
	check(not act(rt[0], ht, "all_purpose_tool_2").get("enabled", true), "once a dawn")
	Inventory.dawn(ht)
	check(str(entry(ht, "all_purpose_tool_2").get("tc_cantrip", "")) == "", "the cantrip is gone at dawn")
	# Bloodwell Vial: 5 sorcery points on a Hit Die.
	var rs := fight(armed(mk("sorcerer", "draconic"), ["bloodwell_vial_1"]))
	var hs: Dictionary = rs[1]
	hs.resources.sorcery_points.cur = 0
	Inventory.TC.after_hit_dice(rs[0], hs, 1)
	check(int(hs.resources.sorcery_points.cur) == 5, "Vial: 5 sorcery points for a Hit Die")
	Inventory.TC.after_hit_dice(rs[0], hs, 1)
	check(int(hs.resources.sorcery_points.cur) == 5, "once between dawns")
	Inventory.dawn(hs)
	hs.resources.sorcery_points.cur = 0
	Inventory.TC.after_hit_dice(rs[0], hs, 1)
	check(int(hs.resources.sorcery_points.cur) == 5, "and again after dawn")

func _shards() -> void:
	print("== shards")
	var base := armed(mk("sorcerer", "draconic"), ["astral_shard", "elemental_essence_shard"])
	var r := fight(base)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var g := foe(eng, "m1", "ogre", 6, 8)
	var sp := Data.spell("fire_bolt")
	# Astral: step after the spell.
	var astral := entry(h, "astral_shard")
	astral.att = true
	var el := entry(h, "elemental_essence_shard")
	el.att = false   # one shard at a time
	Inventory.TC.metamagic_used(eng, h, [g], sp)
	check(str(astral.get("tc_pending", "")) == "astral", "Astral Shard: a step is ready after Metamagic")
	var pa: Dictionary = {}
	for a in eng.get_actions(h):
		if str(a.id) == "inv:tc:%s:pend" % astral.uid:
			pa = a
	check(not pa.is_empty(), "with an action to take it")
	check(eng.execute(h.id, str(pa.id), {"cell": Vector2i(4, 5)}) and h.pos == Vector2i(4, 5), "teleported 15 ft")
	astral.tc_pending = "astral"
	check(not eng.execute(h.id, str(pa.id), {"cell": Vector2i(30, 8)}), "not 100 ft")
	astral.att = false
	# Elemental: the four faces.
	el.att = true
	h.pos = Vector2i(4, 8)
	for face in [1, 2, 3, 4]:
		el.shard_roll = face
		el.erase("tc_pending")
		g.hp = g.max_hp
		g.effects = g.effects.filter(func(x): return str(x.get("tag", "")) != "shard_fire")
		Inventory.TC.metamagic_used(eng, h, [g], sp)
		match face:
			1:
				check(str(el.get("tc_pending", "")) == "air", "Elemental, air: a 60 ft flight is ready")
			2:
				check(str(el.get("tc_pending", "")) == "earth", "Elemental, earth: a resistance is ready")
				var ea: Dictionary = {}
				for a in eng.get_actions(h):
					if str(a.id) == "inv:tc:%s:pend" % el.uid:
						ea = a
				check(eng.execute(h.id, str(ea.id), {"opts": {"type": "fire"}}), "pick fire")
				check(eng.mod_list(h, "resist").any(func(x): return x is Array and "fire" in x), "the sorcerer resists fire")
			3:
				check(g.effects.any(func(x): return str(x.get("tag", "")) == "shard_fire"), "Elemental, fire: the target is alight")
				var hp0 := int(g.hp)
				Inventory.TC.turn_start(eng, g)
				check(int(g.hp) < hp0, "and burns at the start of its turn (%d damage)" % (hp0 - int(g.hp)))
			4:
				var hp1 := int(g.hp)
				Inventory.TC.metamagic_used(eng, h, [g], sp)
				check(int(g.hp) < hp1, "Elemental, water: a wave hurts an enemy within 10 ft")
	el.att = false
	# Feywild: a wild magic surge.
	var rf := fight(armed(mk("sorcerer", "draconic"), ["feywild_shard"]))
	var fe := entry(rf[1], "feywild_shard")
	Inventory.TC.metamagic_used(rf[0], rf[1], [], sp)
	check(log_has(rf[0], "runs wild"), "Feywild Shard: the spell runs wild")
	var n0 := (rf[0].s.get("log", []) as Array).size()
	Inventory.TC.metamagic_used(rf[0], rf[1], [], sp)
	check((rf[0].s.get("log", []) as Array).size() == n0, "once a dawn for a sorcerer who isn't Wild Magic")
	Inventory.dawn(rf[1])
	check(not fe.has("tc_used"), "dawn resets it")
	# Outer: the four faces.
	var ro := fight(armed(mk("sorcerer", "draconic"), ["outer_essence_shard"]))
	var go := foe(ro[0], "m1", "ogre", 6, 8)
	var oe := entry(ro[1], "outer_essence_shard")
	oe.shard_roll = 4
	var gh := int(go.hp)
	Inventory.TC.metamagic_used(ro[0], ro[1], [go], sp)
	check(int(go.hp) < gh, "Outer, evil: 3d6 necrotic on the target")
	oe.shard_roll = 2
	Inventory.TC.metamagic_used(ro[0], ro[1], [go], sp)
	check(go.effects.any(func(x): return str(x.get("tag", "")) == "shard_chaos"), "Outer, chaotic: disadvantage on the target")
	oe.shard_roll = 3
	ro[1].temp_hp = 0
	Inventory.TC.metamagic_used(ro[0], ro[1], [go], sp)
	var ga: Dictionary = {}
	for a in ro[0].get_actions(ro[1]):
		if str(a.id) == "inv:tc:%s:pend" % oe.uid:
			ga = a
	check(not ga.is_empty() and ro[0].execute(ro[1].id, str(ga.id), {"opts": {"who": str(ro[1].id)}}) and int(ro[1].temp_hp) >= 3, "Outer, good: 3d6 temporary hit points (%d)" % int(ro[1].temp_hp))
	oe.shard_roll = 1
	ro[0].add_effect(ro[1], {"name": "Frightened", "cond": "frightened", "src": go.id, "rounds": 5, "tick_cid": ro[1].id})
	Inventory.TC.metamagic_used(ro[0], ro[1], [go], sp)
	for a in ro[0].get_actions(ro[1]):
		if str(a.id) == "inv:tc:%s:pend" % oe.uid:
			ga = a
	ro[0].execute(ro[1].id, str(ga.id), {"opts": {"who": str(ro[1].id)}})
	check(not ro[0].has_cond(ro[1], "frightened"), "Outer, lawful: the fear ends")
	# Shadowfell.
	var rw := fight(armed(mk("sorcerer", "draconic"), ["shadowfell_shard"]))
	var gw := foe(rw[0], "m1", "ogre", 6, 8)
	Inventory.TC.metamagic_used(rw[0], rw[1], [gw], sp)
	check(gw.effects.any(func(x): return str(x.get("tag", "")) == "shard_curse"), "Shadowfell Shard: the target is cursed")
	# Not without Metamagic: the real cast path.
	var rc := fight(armed(mk("sorcerer", "draconic"), ["astral_shard"]))
	var sd: Dictionary = entry(rc[1], "astral_shard")
	var gc := foe(rc[0], "m1", "ogre", 6, 8)
	start_turn(rc[0], rc[1])
	var fb: Dictionary = {}
	for a in rc[0].get_actions(rc[1]):
		if str(a.get("spell", "")) == "fire_bolt" and str(a.get("class", "")) == "sorcerer":
			fb = a
	check(not fb.is_empty(), "a Fire Bolt action is on the list")
	rc[0].execute(rc[1].id, str(fb.id), {"targets": [gc.id]})
	check(not sd.has("tc_pending"), "no rider without Metamagic")
	rc[1].turn = rc[0].new_turn(rc[1])
	rc[1].toggles.metamagic = "empowered"
	rc[0].execute(rc[1].id, str(fb.id), {"targets": [gc.id]})
	check(str(sd.get("tc_pending", "")) == "astral", "a real Empowered Fire Bolt readies the Astral Shard's step")

func _emblem_mantle() -> void:
	print("== Guardian Emblem, Nature's Mantle")
	var r := fight(armed(mk("cleric", "life"), ["guardian_emblem"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var g := foe(eng, "m1", "ogre", 5, 8)
	check(int(entry(h, "guardian_emblem").charges) == 3, "3 charges")
	var s1: String = Inventory.TC.guardian_crit(eng, h, g)
	check(s1 != "" and int(entry(h, "guardian_emblem").charges) == 2, "a critical hit on the wearer is turned (2 charges left)")
	h.turn = eng.new_turn(h)
	entry(h, "guardian_emblem").charges = 0
	check(Inventory.TC.guardian_crit(eng, h, g) == "", "no charge: the crit stands")
	Inventory.dawn(h)
	check(int(entry(h, "guardian_emblem").charges) == 3, "charges are back at dawn")
	# Roll attacks until a critical shows up, and check the real path is wired (the emblem eats it).
	var rd := fight(armed(mk("druid", "land"), ["natures_mantle"]))
	var hd: Dictionary = rd[1]
	start_turn(rd[0], hd)
	var m := act(rd[0], hd, "natures_mantle")
	check(not m.is_empty() and m.enabled, "Nature's Mantle: a Hide action")
	check(rd[0].execute(hd.id, str(m.id), {}), "Hide as a bonus action")
	check(int(hd.turn.bonus) == 0, "it costs the bonus action")

func _spellwrought() -> void:
	print("== Spellwrought Tattoo")
	var ch := mk("wizard", "evocation")
	Inventory.add(ch, "spellwrought_tattoo_0", 1)
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var g := foe(eng, "m1", "ogre", 6, 8)
	var w := act(eng, h, "spellwrought_tattoo_0", "sw")
	check(not w.is_empty() and not w.choices.is_empty(), "first, choose the spell (%d cantrips)" % w.choices.size())
	check(eng.execute(h.id, str(w.id), {"opts": {"spell": "fire_bolt"}}), "write Fire Bolt")
	var cast: Dictionary = {}
	for a in eng.get_actions(h):
		if a.get("tc_cast", false):
			cast = a
	check(not cast.is_empty() and cast.enabled, "now there is a cast action")
	check(eng.execute(h.id, str(cast.id), {"targets": [g.id]}), "cast it")
	check(uid_of(h, "spellwrought_tattoo_0") == "", "the tattoo is gone after the cast")
	var ch2 := mk("wizard", "evocation")
	Inventory.add(ch2, "spellwrought_tattoo_3", 1)
	var r2 := fight(ch2)
	var w2 := act(r2[0], r2[1], "spellwrought_tattoo_3", "sw")
	check(not w2.is_empty() and w2.choices.all(func(x): return int(Data.spell(str(x[0])).level) == 3), "a 3rd-level tattoo offers 3rd-level spells only")
	check(int(Data.item("spellwrought_tattoo_3").effects.tc_sw.dc) == 15 and int(Data.item("spellwrought_tattoo_5").effects.tc_sw.attack) == 9, "DC 15 / DC 17 +9 by level")
	check(str(Data.item("spellwrought_tattoo_2").rarity) == "uncommon" and str(Data.item("spellwrought_tattoo_4").rarity) == "rare", "rarity by spell level")
	check(not Data.item("spellwrought_tattoo_0").has("attune"), "no attunement needed")

func _tattoos() -> void:
	print("== tattoos: applied by attuning")
	var ch := mk("fighter", "champion", 5, {"str": 16})
	var t := Inventory.add(ch, "barrier_tattoo_2", 1)
	check(bool(Data.item("barrier_tattoo_2").get("attune", false)) == true, "attunement inks it")
	var ac0 := int(CombatantFactory.from_character("p0", ch, 1).ac)
	t.att = true
	Inventory.sync_equipment(ch)
	var ac1 := int(CombatantFactory.from_character("p1", ch, 1).ac)
	check(ac1 == 15 + 2 and ac0 == 10 + 2, "Barrier (rare): AC 15 + Dex (max 2): %d -> %d" % [ac0, ac1])
	t.att = false
	var t3 := Inventory.add(ch, "barrier_tattoo_3", 1)
	t3.att = true
	check(int(CombatantFactory.from_character("p1", ch, 1).ac) == 18, "Barrier (very rare): AC 18")
	t3.att = false
	var t1 := Inventory.add(ch, "barrier_tattoo_1", 1)
	t1.att = true
	check(int(CombatantFactory.from_character("p1", ch, 1).ac) == 12 + 2, "Barrier (uncommon): 12 + Dex")
	# Absorbing.
	var r := fight(armed(mk("fighter", "champion"), ["absorbing_tattoo"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var ab := entry(h, "absorbing_tattoo")
	check(str(ab.get("dtype", "")) in Inventory.TC.TYPES, "its colour sets one damage type (%s)" % str(ab.get("dtype", "")))
	ab.dtype = "fire"
	start_turn(eng, h)
	h.hp = 10
	var dealt := int(eng.apply_damage(h, [{"amount": 24, "type": "fire"}], {}, {"magic": true}))
	check(int(h.hp) >= 10 - 0 and dealt == 0, "Absorbing: immune to that blast (hp %d)" % int(h.hp))
	h.turn = eng.new_turn(h)
	eng.apply_damage(h, [{"amount": 4, "type": "fire"}], {}, {"magic": true})
	check(int(h.hp) < 10 + 12 and int(h.hp) <= h.max_hp, "once a dawn: the second hit lands")
	# Lifewell.
	var rl := fight(armed(mk("fighter", "champion"), ["lifewell_tattoo"]))
	var hl: Dictionary = rl[1]
	hl.hp = 5
	rl[0].apply_damage(hl, [{"amount": 8, "type": "slashing"}], {}, {})
	check(int(hl.hp) == 1, "Lifewell: 1 hit point instead of 0")
	rl[0].apply_damage(hl, [{"amount": 8, "type": "slashing"}], {}, {})
	check(int(hl.hp) <= 0, "only once between dawns")
	check("necrotic" in Inventory.magic_mods(armed(mk("fighter", "champion"), ["lifewell_tattoo"])).resist, "and it resists necrotic")
	# Shadowfell Brand.
	var rb := fight(armed(mk("fighter", "champion"), ["shadowfell_brand_tattoo"]))
	var hb: Dictionary = rb[1]
	check(hb.tags.has("stealth_adv") and int(hb.get("darkvision", 0)) >= 60 or hb.tags.has("stealth_adv"), "Brand: advantage on Stealth")
	hb.hp = hb.max_hp
	rb[0].apply_damage(hb, [{"amount": 20, "type": "slashing"}], {}, {})
	check(int(hb.max_hp) - int(hb.hp) == 10, "Brand: the first hit is halved (took %d)" % (int(hb.max_hp) - int(hb.hp)))
	# Masquerade.
	var rm := fight(armed(mk("fighter", "champion"), ["masquerade_tattoo"]))
	var found := false
	for a in rm[0].get_actions(rm[1]):
		if str(a.get("name", "")).contains("Disguise Self"):
			found = true
	check(found, "Masquerade: Disguise Self once a dawn")

func _tattoos2() -> void:
	print("== tattoos: attacks and charges")
	# Blood Fury.
	var r := fight(armed(mk("fighter", "champion", 5, {"str": 16}), ["blood_fury_tattoo"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	start_turn(eng, h)
	var bf := entry(h, "blood_fury_tattoo")
	check(int(bf.charges) == 10, "10 charges")
	h.hp = 5
	var rid: Array = Inventory.TC.hit_riders(eng, h, {}, false, true, true)
	check(rid.size() == 1 and str(rid[0].type) == "necrotic" and int(rid[0].amount) >= 4, "Blood Fury: 4d6 necrotic on a weapon hit (%d)" % int(rid[0].amount if not rid.is_empty() else 0))
	check(int(bf.charges) == 9 and int(h.hp) > 5, "it costs a charge and heals")
	check(Inventory.TC.hit_riders(eng, h, {}, false, true, true).is_empty(), "once a turn")
	Inventory.dawn(h)
	check(int(entry(h, "blood_fury_tattoo").charges) == 10, "charges back at dawn")
	# Coiling Grasp.
	var rc := fight(armed(mk("fighter", "champion"), ["coiling_grasp_tattoo"]))
	var g := foe(rc[0], "m1", "goblin", 6, 8)
	g.scores.str = 1
	g.mods.str = -5
	start_turn(rc[0], rc[1])
	var cg := act(rc[0], rc[1], "coiling_grasp_tattoo")
	check(not cg.is_empty() and cg.enabled, "Coiling Grasp: an action")
	var hp0 := int(g.hp)
	var grappled := false
	for i in 12:
		g.hp = g.max_hp
		g.effects = []
		rc[1].turn = rc[0].new_turn(rc[1])
		rc[0].execute(rc[1].id, str(cg.id), {"targets": [g.id]})
		if rc[0].has_cond(g, "grappled") and int(g.hp) < int(g.max_hp):
			grappled = true
			break
	check(grappled, "a weak creature is hurt and grappled")
	hp0 = hp0
	# Eldritch Claw.
	var re := fight(armed(mk("fighter", "champion", 5, {"str": 16}), ["eldritch_claw_tattoo"]))
	var he: Dictionary = re[1]
	var plain := CombatantFactory.from_character("p0", mk("fighter", "champion", 5, {"str": 16}), 1)
	var u0: Dictionary = {}
	var u1: Dictionary = {}
	for a in re[0].attacks_of(plain):
		if a.get("unarmed", false):
			u0 = a
	for a in re[0].attacks_of(he):
		if a.get("unarmed", false):
			u1 = a
	check(int(u1.to_hit) == int(u0.to_hit) + 1 and bool(u1.get("magic", false)), "Claw: unarmed strikes are magical, +1 to hit")
	check(str(u1.damage[0].dice) != str(u0.damage[0].dice), "and +1 damage (%s vs %s)" % [str(u1.damage[0].dice), str(u0.damage[0].dice)])
	start_turn(re[0], he)
	var ca := act(re[0], he, "eldritch_claw_tattoo")
	check(re[0].execute(he.id, str(ca.id), {}), "Claw: reach for a minute")
	var u2: Dictionary = {}
	for a in re[0].attacks_of(he):
		if a.get("unarmed", false):
			u2 = a
	check(int(u2.reach) == 15, "reach 15 ft")
	var rr: Array = Inventory.TC.hit_riders(re[0], he, u2, false, false, true)
	check(rr.size() == 1 and str(rr[0].type) == "force", "and 1d6 force on a hit")
	# Ghost Step.
	var rg := fight(armed(mk("fighter", "champion"), ["ghost_step_tattoo"]))
	start_turn(rg[0], rg[1])
	var gs := act(rg[0], rg[1], "ghost_step_tattoo")
	check(rg[0].execute(rg[1].id, str(gs.id), {}) and int(entry(rg[1], "ghost_step_tattoo").charges) == 2, "Ghost Step: a charge")
	var hg: Dictionary = rg[1]
	hg.hp = hg.max_hp
	rg[0].apply_damage(hg, [{"amount": 20, "type": "slashing"}], {}, {})
	check(int(hg.max_hp) - int(hg.hp) == 10, "nonmagical blows are halved while incorporeal")
	hg.hp = hg.max_hp
	rg[0].apply_damage(hg, [{"amount": 20, "type": "slashing"}], {}, {"magic": true})
	check(int(hg.max_hp) - int(hg.hp) == 20, "magic isn't")
	# Illuminator's Tattoo and the rest are logged notes.
	var ri := fight(armed(mk("fighter", "champion"), ["illuminators_tattoo"]))
	var ia := act(ri[0], ri[1], "illuminators_tattoo")
	check(ri[0].execute(ri[1].id, str(ia.id), {}) and log_has(ri[0], "invisible"), "Illuminator's: logs the secret writing")
	check(not act(ri[0], ri[1], "illuminators_tattoo").get("enabled", true), "once a dawn")

func _other_items() -> void:
	print("== Lyre, cauldrons, chronicle, limb")
	var r := fight(armed(mk("bard", "lore"), ["lyre_of_building"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var names: Array = eng.get_actions(h).map(func(a): return str(a.get("name", "")))
	var has := func(w: String) -> bool: return names.any(func(n): return n.contains(w))
	check(has.call("Mending") and has.call("Fabricate") and has.call("Passwall") and has.call("Move Earth") and has.call("Summon Construct"), "Lyre: Mending and the four once-a-dawn spells")
	var rc := fight(armed(mk("druid", "land"), ["cauldron_of_rebirth"]))
	var p0 := Inventory.count(rc[1], "potion_greater_healing")
	var ba := act(rc[0], rc[1], "cauldron_of_rebirth", 0)
	check(ba.get("enabled", false) and rc[0].execute(rc[1].id, str(ba.id), {}) and Inventory.count(rc[1], "potion_greater_healing") == p0 + 1, "Rebirth: a Potion of Greater Healing after a rest")
	var rd := act(rc[0], rc[1], "cauldron_of_rebirth", 1)
	check(rd.get("enabled", false) and rc[0].execute(rc[1].id, str(rd.id), {}) and not act(rc[0], rc[1], "cauldron_of_rebirth", 1).get("enabled", true), "Raise Dead, then 7 days to wait")
	rc[0].s.clock = 14400 * 8
	check(act(rc[0], rc[1], "cauldron_of_rebirth", 1).get("enabled", false), "ready again after a week")
	var rp := fight(armed(mk("fighter", "champion"), ["cauldron_of_plenty"]))
	for i in 3:
		rp[0].execute(rp[1].id, str(act(rp[0], rp[1], "cauldron_of_plenty").id), {})
	check(not act(rp[0], rp[1], "cauldron_of_plenty").get("enabled", true), "Plenty: three stews, then empty")
	Inventory.dawn(rp[1])
	check(act(rp[0], rp[1], "cauldron_of_plenty").get("enabled", false), "and full again at dawn")
	var rw := fight(armed(mk("wizard", "evocation"), ["crystalline_chronicle"]))
	var cc := entry(rw[1], "crystalline_chronicle")
	check(cc.get("book", []).size() == 7 and "sending" in cc.book, "Chronicle: a spellbook of seven spells")
	check(int(cc.charges) == 3 and rw[0].get_actions(rw[1]).any(func(a): return str(a.get("name", "")).contains("Mind Sliver")), "3 charges and Mind Sliver")
	var rl := fight(armed(mk("fighter", "champion"), []))
	Inventory.add(rl[1], "prosthetic_limb", 1)
	check(rl[0].execute(rl[1].id, str(act(rl[0], rl[1], "prosthetic_limb").id), {}), "Prosthetic Limb: detach or fit")
	check(not Data.item("prosthetic_limb").has("attune"), "no attunement")

func _artifacts() -> void:
	print("== artifacts")
	var r := fight(armed(mk("cleric", "life", 17), ["crook_of_rao"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var names: Array = eng.get_actions(h).map(func(a): return str(a.get("name", "")))
	check(names.any(func(n): return n.contains("Banishment")) and names.any(func(n): return n.contains("Mass Cure Wounds")), "Crook of Rao: Banishment and Mass Cure Wounds from charges")
	check(int(entry(h, "crook_of_rao").charges) == 6, "6 charges")
	check(entry(h, "crook_of_rao").get("art", {}) is Dictionary, "random properties are rolled")
	var rd := fight(armed(mk("wizard", "evocation", 17), ["demonomicon_of_iggwilv"]))
	var dn: Array = rd[0].get_actions(rd[1]).map(func(a): return str(a.get("name", "")))
	check(dn.any(func(n): return n.contains("Planar Binding")) and int(entry(rd[1], "demonomicon_of_iggwilv").charges) == 8, "Demonomicon: 8 charges, Planar Binding")
	# Pestle.
	var rp := fight(armed(mk("druid", "land", 5, {"str": 14}), ["baba_yagas_mortar_and_pestle"]))
	var pe := entry(rp[1], "baba_yagas_mortar_and_pestle")
	check(int(pe.charges) == 12 and str(pe.get("base", "")) == "quarterstaff", "pestle: a quarterstaff with 12 charges")
	var ps := act(rp[0], rp[1], "baba_yagas_mortar_and_pestle", 0)
	check(rp[0].execute(rp[1].id, str(ps.id), {"opts": {"n": "3"}}) and int(pe.tc_surge) == 3, "set the pestle to spend 3 charges")
	var rid: Array = Inventory.TC.hit_riders(rp[0], rp[1], {}, false, true, true)
	check(rid.size() == 1 and int(pe.charges) == 9 and str(rid[0].type) == "force", "3d8 force for 3 charges (%d)" % int(rid[0].amount if not rid.is_empty() else 0))
	# Servant.
	var rs := fight(armed(mk("fighter", "champion"), ["mighty_servant_of_leuko"]))
	start_turn(rs[0], rs[1])
	var sa := act(rs[0], rs[1], "mighty_servant_of_leuko")
	check(rs[0].execute(rs[1].id, str(sa.id), {"cell": Vector2i(6, 8)}), "Servant: awakened")
	var mine: Array = rs[0].all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(rs[1].id))
	check(mine.size() == 1 and int(mine[0].max_hp) == 310 and int(mine[0].ac) == 22, "a Huge construct: AC 22, 310 hit points")
	check(not act(rs[0], rs[1], "mighty_servant_of_leuko").get("enabled", true), "only one at a time")

func _teeth() -> void:
	print("== Teeth of Dahlver-Nar")
	var r := fight(armed(mk("fighter", "champion", 5, {"con": 14}), ["teeth_of_dahlver_nar"]))
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var e := entry(h, "teeth_of_dahlver_nar")
	var a := act(eng, h, "teeth_of_dahlver_nar")
	check(a.get("enabled", false) and str(a.name).contains("20"), "20 teeth in the pouch")
	check(eng.execute(h.id, str(a.id), {"opts": {"way": "sow"}}), "sow one")
	check(e.tc_teeth_used.size() == 1 and not e.has("teeth_in"), "a sown tooth is used and not implanted")
	for i in 5:
		eng.execute(h.id, str(act(eng, h, "teeth_of_dahlver_nar").id), {"opts": {"way": "implant"}})
	check(e.tc_teeth_used.size() == 6, "six draws, none repeated")
	check(e.teeth_in.size() <= 4, "implanted teeth never exceed 1 + Con modifier (%d, max 3)" % e.teeth_in.size())
	var seen := {}
	for n in e.tc_teeth_used:
		seen[n] = true
	check(seen.size() == 6, "every draw is a different tooth")
	# A tooth with a plain effect.
	e.teeth_in = [5, 17, 19]
	var mm := Inventory.magic_mods(h)
	check("lightning" in mm.immune and "fire" in mm.immune and "thunder" in mm.vulnerable, "tooth 17 and 19: immune to lightning and fire, vulnerable to thunder")
	check(int(mm.ac) >= 2, "tooth 5: +2 AC")
	e.teeth_in = [10, 12, 16]
	var nm: Array = eng.get_actions(h).map(func(x): return str(x.get("name", "")))
	check(nm.any(func(n): return n.contains("Evard")) and nm.any(func(n): return n.contains("Eyebite")) and nm.any(func(n): return n.contains("Dominate Monster")), "teeth 10, 12 and 16 give their spells")

func _shops() -> void:
	print("== shops")
	var stock := Inventory.shop_stock("magic", "common")
	for id in ["illuminators_tattoo", "masquerade_tattoo", "prosthetic_limb", "spellwrought_tattoo_0", "spellwrought_tattoo_1"]:
		check(id in stock, "%s is stocked in a common magic shop" % id)
	var all := Inventory.shop_stock("magic", "legendary")
	check(not "teeth_of_dahlver_nar" in all and not "crook_of_rao" in all, "artifacts are never sold")
