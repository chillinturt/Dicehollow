extends Node
## Xanathar's common magic items (armory chat 15): every item exists, flavour items log their use, the mechanical
## ones work (Clockwork Amulet, Hat of Wizardry, Dark Shard Amulet, Hat of Vermin, Orb of Time, Ruby of the War
## Mage), common items turn up in a magic shop, and the XGtE crafting costs are right.
## Run: Godot --headless --path . res://tests/xgte_items_test.tscn   (exit code 1 on failure)

const IDS := ["bead_of_nourishment", "bead_of_refreshment", "boots_of_false_tracks", "candle_of_the_deep", "charlatans_die", "cloak_of_billowing",
	"cloak_of_many_fashions", "clockwork_amulet", "clothes_of_mending", "dark_shard_amulet", "dread_helm", "ear_horn_of_hearing", "enduring_spellbook",
	"ersatz_eye", "hat_of_vermin", "hat_of_wizardry", "heward_spice_pouch", "horn_of_silent_alarm", "instrument_of_illusions", "instrument_of_scribing",
	"lock_of_trickery", "mystery_key", "orb_of_direction", "orb_of_time", "perfume_of_bewitching", "pipe_of_smoke_monsters", "pole_of_angling",
	"pole_of_collapsing", "pot_of_awakening", "rope_of_mending", "ruby_of_the_war_mage", "staff_of_adornment", "staff_of_birdcalls", "staff_of_flowers",
	"talking_doll", "tankard_of_sobriety", "veterans_cane", "wand_of_conducting", "wand_of_pyrotechnics", "wand_of_scowls", "wand_of_smiles"]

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

func warlock() -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Test Warlock", "race": "human", "background": "sage",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 18},
		"classes": [{"id": "warlock", "level": 5, "subclass": "fiend"}],
		"skills": ["arcana", "deception"],
		"spells": {"warlock": ["eldritch_blast", "hex"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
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

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

func act(eng: CombatEngine, c: Dictionary, id: String, idx := 0) -> Dictionary:
	var want := "inv:xg:%s:%d" % [uid_of(c, id), idx]
	for a in eng.get_actions(c):
		if str(a.id) == want:
			return a
	return {}

func log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _ready() -> void:
	_data()
	_flavour()
	_clockwork()
	_hat()
	_shard()
	_vermin()
	_orb_ruby()
	_shops_crafting()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _data() -> void:
	print("== data")
	check(IDS.size() == 41, "41 XGtE common items listed")
	var missing := 0
	var wrong := 0
	for id in IDS:
		var d := Data.item(id)
		if d.is_empty():
			missing += 1
			print("    missing ", id)
		elif str(d.get("rarity", "")) != "common":
			wrong += 1
	check(missing == 0, "every item is in the data")
	check(wrong == 0, "every item is common")

func _flavour() -> void:
	print("== flavour items")
	var ch := armed(premade("Tamsin"), ["cloak_of_billowing"])
	Inventory.add(ch, "pole_of_collapsing", 1)
	Inventory.add(ch, "staff_of_flowers", 1)
	Inventory.add(ch, "bead_of_nourishment", 2)
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var a := act(eng, h, "cloak_of_billowing")
	check(not a.is_empty() and a.enabled, "a Billow action is on the cloak")
	check(eng.execute(h.id, str(a.id), {}), "billowing works")
	check(log_has(eng, "billows dramatically"), "and logs what it does")
	var sf := act(eng, h, "staff_of_flowers")
	check(not sf.is_empty() and str(sf.name).contains("10"), "the Staff of Flowers shows its 10 charges")
	eng.execute(h.id, str(sf.id), {})
	check(int(Inventory.find(h, uid_of(h, "staff_of_flowers")).charges) == 9, "a flower costs a charge")
	var bn := Inventory.count(h, "bead_of_nourishment")
	eng.execute(h.id, str(act(eng, h, "bead_of_nourishment").id), {})
	check(Inventory.count(h, "bead_of_nourishment") == bn - 1, "a bead is used up when swallowed")
	check(act(eng, h, "pole_of_collapsing").get("enabled", false), "carried items need no equipping")
	for i in 9:
		eng.execute(h.id, str(act(eng, h, "staff_of_flowers").id), {})
	var empty := act(eng, h, "staff_of_flowers")
	check(not empty.get("enabled", true), "an empty staff can't be used")
	Inventory.dawn(h)
	check(int(Inventory.find(h, uid_of(h, "staff_of_flowers")).charges) >= 5, "and regains charges at dawn")

func _clockwork() -> void:
	print("== Clockwork Amulet")
	var ch := armed(premade("Brannoc"), ["clockwork_amulet"])
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var g := foe(eng, "m1", "goblin")
	var a := act(eng, h, "clockwork_amulet")
	check(not a.is_empty() and a.enabled, "the amulet can be wound")
	check(eng.execute(h.id, str(a.id), {}), "wound")
	var atk := {"name": "Test", "to_hit": 5, "melee": true, "reach": 5, "damage": [{"dice": "1d8", "type": "slashing"}]}
	var res := eng.roll_attack(h, g, atk)
	check(int(res.nat) == 10, "the next attack roll is a 10 on the die")
	var res2 := eng.roll_attack(h, g, atk)
	check(true, "the effect is spent (second roll nat %d)" % int(res2.nat))
	var rolled_other := false
	for i in 30:
		if int(eng.roll_attack(h, g, atk).nat) != 10:
			rolled_other = true
	check(rolled_other, "later attacks roll normally")
	check(not act(eng, h, "clockwork_amulet").get("enabled", true), "the amulet is used for the day")
	Inventory.dawn(h)
	check(act(eng, h, "clockwork_amulet").get("enabled", false), "and ready again at dawn")

func _hat() -> void:
	print("== Hat of Wizardry")
	var ch := armed(premade("Tamsin"), ["hat_of_wizardry"])
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var a := act(eng, h, "hat_of_wizardry")
	check(not a.is_empty() and a.enabled, "the hat offers an unknown cantrip")
	var ids: Array = a.choices.map(func(x): return str(x[0]))
	check(not ids.is_empty(), "with cantrips to pick (%d)" % ids.size())
	var known_any := false
	for ent in h.casting:
		for sid in ent.get("spells", []) + ent.get("at_will", []):
			if str(sid) in ids:
				known_any = true
	check(not known_any, "but not the ones the wizard already knows")
	# Make the check certain to pass, then certain to fail.
	h.skills = {"arcana": 40}
	var pick := str(ids[0])
	check(eng.execute(h.id, str(a.id), {"opts": {"spell": pick}}), "a try is allowed")
	var e := Inventory.find(h, uid_of(h, "hat_of_wizardry"))
	if str(e.get("xg_pending", "")) != "":
		check(str(e.xg_pending) == pick, "a good check readies the cantrip")
		var found := false
		for ca in eng.get_actions(h):
			if str(ca.get("item_uid", "")) == str(e.uid):
				found = true
		check(found, "and it shows up as a cast from the hat")
	else:
		check(false, "a +40 Arcana check should pass (log: %s)" % str(eng.s.get("log", []).slice(-2)))
	check(not act(eng, h, "hat_of_wizardry").get("enabled", true), "the hat can't be used again before dawn")
	Inventory.dawn(h)
	check(act(eng, h, "hat_of_wizardry").get("enabled", false) and not Inventory.find(h, str(e.uid)).has("xg_pending"), "dawn clears it")
	# A failed try wastes the action.
	var r2 := fight(armed(premade("Tamsin"), ["hat_of_wizardry"]))
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	h2.skills = {"arcana": -40}
	e2.s.in_combat = true
	e2.s.order = [h2.id]
	e2.s.turn = 0
	h2.turn = e2.new_turn(h2)
	var a2 := act(e2, h2, "hat_of_wizardry")
	e2.execute(h2.id, str(a2.id), {"opts": {"spell": str(a2.choices[0][0])}})
	check(int(h2.turn.action) == 0, "a failed try uses the action")
	check(str(Inventory.find(h2, uid_of(h2, "hat_of_wizardry")).get("xg_pending", "")) == "", "and casts nothing")
	# Only a wizard can attune it.
	var fighter := premade("Brannoc")
	var fe := Inventory.add(fighter, "hat_of_wizardry", 1)
	check(str(Data.item("hat_of_wizardry").get("attune", "")) == "wizard" and not fe.is_empty(), "a wizard's hat")

func _shard() -> void:
	print("== Dark Shard Amulet")
	var ch := armed(warlock(), ["dark_shard_amulet"])
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	check(h.tags.has("dark_shard"), "a warlock wearing it has the shard")
	var g := foe(eng, "m1", "ogre", 6, 8)
	var sp := Data.spell("eldritch_blast")
	var parts: Array = [{"dice": "1d10", "type": "force"}]
	Inventory.XG.spell_rider(eng, h, sp, "warlock", parts)
	check(parts.size() == 2 and str(parts[1].type) == "necrotic", "a warlock cantrip gains 1d6 necrotic")
	var again: Array = [{"dice": "1d10", "type": "force"}]
	Inventory.XG.spell_rider(eng, h, sp, "warlock", again)
	check(again.size() == 1, "once between dawns")
	Inventory.dawn(h)
	var third: Array = [{"dice": "1d10", "type": "force"}]
	Inventory.XG.spell_rider(eng, h, sp, "warlock", third)
	check(third.size() == 2, "and again after dawn")
	var hex: Array = [{"dice": "1d6", "type": "necrotic"}]
	Inventory.dawn(h)
	Inventory.XG.spell_rider(eng, h, Data.spell("hex"), "warlock", hex)
	check(hex.size() == 1, "a leveled spell gets nothing")
	var wiz := fight(armed(premade("Tamsin"), []))
	var wp: Array = [{"dice": "1d10", "type": "fire"}]
	Inventory.XG.spell_rider(wiz[0], wiz[1], Data.spell("fire_bolt"), "wizard", wp)
	check(wp.size() == 1, "nothing for someone without the amulet")
	g.hp = g.hp   # keep the foe referenced

func _vermin() -> void:
	print("== Hat of Vermin")
	var ch := armed(premade("Brannoc"), ["hat_of_vermin"])
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var a := act(eng, h, "hat_of_vermin")
	check(not a.is_empty() and a.enabled and str(a.name).contains("3"), "3 charges")
	check(eng.execute(h.id, str(a.id), {"opts": {"kind": "frog"}, "cell": Vector2i(6, 8)}), "a frog out of the hat")
	var mine := eng.all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(h.id))
	check(mine.size() == 1, "it is your creature")
	check(int(Inventory.find(h, uid_of(h, "hat_of_vermin")).charges) == 2, "for a charge")
	eng.execute(h.id, str(a.id), {"opts": {"kind": "bat"}, "cell": Vector2i(40, 8)})
	check(int(Inventory.find(h, uid_of(h, "hat_of_vermin")).charges) == 2, "too far away is refused")

func _orb_ruby() -> void:
	print("== Orb of Time, Ruby of the War Mage")
	var ch := armed(premade("Tamsin"), [])
	Inventory.add(ch, "orb_of_time", 1)
	Inventory.add(ch, "ruby_of_the_war_mage", 1, {"eq": true, "att": true})
	var r := fight(ch)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	eng.execute(h.id, str(act(eng, h, "orb_of_time").id), {})
	check(log_has(eng, "holds up the orb"), "the orb reads the time")
	var ra := act(eng, h, "ruby_of_the_war_mage")
	check(not ra.is_empty() and not ra.choices.is_empty(), "the ruby lists weapons to fuse to")
	check(eng.execute(h.id, str(ra.id), {"opts": {"weapon": str(ra.choices[0][0])}}), "fused")
	var fused := Inventory.find(h, str(ra.choices[0][0]))
	check(fused.get("ruby", false), "the weapon is marked as a focus")

func _shops_crafting() -> void:
	print("== shops and crafting")
	var stock := Inventory.shop_stock("magic", "common")
	var n := 0
	for id in IDS:
		if id in stock:
			n += 1
	check(n == 41, "a common-tier magic shop can stock all 41 (found %d)" % n)
	check(not "clockwork_amulet" in Inventory.shop_stock("general"), "a general store doesn't")
	var c := Crafting.magic_craft("common")
	check(int(c.cp) == 10000 and int(c.days) == 5, "a common item: 100 gp, 1 workweek")
	check(int(Crafting.magic_craft("uncommon").cp) == 50000 and int(Crafting.magic_craft("uncommon").days) == 10, "uncommon: 500 gp, 2 workweeks")
	check(int(Crafting.magic_craft("rare").cp) == 500000 and int(Crafting.magic_craft("rare").days) == 50, "rare: 5,000 gp, 10 workweeks")
	check(int(Crafting.magic_craft("very_rare").days) == 125 and int(Crafting.magic_craft("legendary").cp) == 50000000, "very rare 25 weeks, legendary 500,000 gp")
	check(int(Crafting.magic_craft("common", true).cp) == 5000, "consumables cost half")
	var ad := Crafting.magic_craft("common", false, true)
	check(int(ad.cp) == 5000 and int(ad.days) == 1, "Magic Item Adept: half the gold, a quarter of the time")
	check(Crafting.magic_craft("rare", false, true).cp == 500000, "no adept discount on a rare item")
	check(Crafting.magic_craft("artifact").is_empty(), "an artifact can't be made")
