extends Node
## Potions, oils & dusts (armory chat 8): every DMG consumable, and identifying found magic items (DMG p.136): unknown
## until a taste, a short rest's study or the identify spell; the Potion of Poison's and Dust of Sneezing's disguises.
## Run: Godot --headless --path . res://tests/consumables_test.tscn   (exit code 1 on failure)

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

## A fresh engine with one hero (the Grukka premade, pack emptied) at (4, 4).
func _world(w := 20, h := 14, who := "Grukka") -> Array:
	var state := EngineBase.new_state(w, h)
	var eng := CombatEngine.new(state)
	var ch := premade(who)
	ch.inventory = []
	var hero := CombatantFactory.from_character("p1", ch, 1)
	hero.pos = Vector2i(4, 4)
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 4) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

## Always fails (or, strong, always passes) its saves, so DC checks are deterministic.
func _frail(m: Dictionary, strong := false) -> void:
	var b := 50 if strong else -50
	m.save_bonus = {"str": b, "dex": b, "con": b, "int": b, "wis": b, "cha": b}

func _give(h: Dictionary, id: String, qty := 1, extra := {}) -> Dictionary:
	return Inventory.add(h, id, qty, extra)

func _has_action(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in Inventory.actions(eng, c):
		if str(a.id) == aid:
			return a
	return {}

func _fx(c: Dictionary, tag: String) -> Dictionary:
	for e in c.get("effects", []):
		if str(e.get("tag", "")) == tag:
			return e
	return {}

func _drink(eng: CombatEngine, c: Dictionary, id: String, t: Dictionary = {}) -> void:
	var e := {"id": id, "qty": 1}
	Inventory._drink(eng, c, c if t.is_empty() else t, e, Data.item(id))

func _ready() -> void:
	Inventory.identify_on = true
	_data()
	_unknown_names()
	_learning()
	_identify_spell()
	_disguises()
	_loot()
	_potions()
	_poison()
	_oils()
	_dusts()
	_ointment_bead()
	_pigments()
	_glue()
	_tokens()
	_switch()
	Inventory.identify_on = true
	print("== %d passed, %d failed" % [passes, fails])
	print("CONSUMABLES DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

const NEW_IDS := ["potion_animal_friendship", "potion_clairvoyance", "potion_diminution", "potion_flying", "potion_gaseous_form",
	"potion_frost_giant_strength", "potion_stone_giant_strength", "potion_fire_giant_strength", "potion_cloud_giant_strength", "potion_storm_giant_strength",
	"potion_growth", "potion_longevity", "potion_mind_reading", "potion_poison", "potion_vitality", "potion_water_breathing", "philter_of_love",
	"oil_of_etherealness", "oil_of_slipperiness", "dust_of_disappearance", "dust_of_dryness", "dust_of_sneezing_and_choking", "keoghtoms_ointment",
	"bead_of_force", "nolzurs_marvelous_pigments", "sovereign_glue", "universal_solvent", "quaals_feather_token_anchor", "quaals_feather_token_bird",
	"quaals_feather_token_fan", "quaals_feather_token_swan_boat", "quaals_feather_token_tree", "quaals_feather_token_whip"]

func _data() -> void:
	print("== data")
	var bad: Array = NEW_IDS.filter(func(id): return Data.item(id).is_empty() or not Inventory.is_magic(Data.item(id)) or not str(Data.item(id).get("rarity", "")) in Inventory.RARITIES)
	check(bad.is_empty(), "all %d new consumables exist with a DMG rarity %s" % [NEW_IDS.size(), str(bad)])
	var shop := Inventory.shop_stock("magic", "legendary")
	check(not "potion_poison" in shop and not "dust_of_sneezing_and_choking" in shop and not "dryness_pellet" in shop, "no shop sells the Potion of Poison, sneezing dust or a pellet of water")
	check("potion_flying" in shop and "bead_of_force" in shop and "quaals_feather_token_whip" in shop, "a legendary magic shop sells the rest")
	check(not shop.any(func(id): return Data.item(id).get("cursed", false)), "and nothing cursed (Demon Armor and the like)")
	check(not Inventory.lootable(Data.item("dryness_pellet")) and Inventory.lootable(Data.item("potion_vitality")), "a pellet of water is never treasure")
	check(Data.spell("identify").get("combat", null) is Dictionary, "identify now does something in the game")
	check(not Data.monster("quaal_roc").is_empty() and "quaal_roc" in EncounterBuilder.NOT_WILD, "the feather token's roc exists and never turns up wild")

func _unknown_names() -> void:
	print("== unknown items")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ring := Inventory.make_magic(rng, "ring_of_protection")
	check(ring.get("unid", false), "a ring found as treasure is unknown")
	check(Inventory.display_name(ring) == "Unknown ring", "...and reads 'Unknown ring' (%s)" % Inventory.display_name(ring))
	check(Inventory.display_name(ring, true) == "Ring of Protection", "...though its true name is still there for the DM")
	check(Inventory.rarity_color(ring) == Inventory.UNKNOWN_COLOR, "its rarity colour is hidden")
	var dsc := Inventory.describe(ring)
	check(dsc.contains("not identified") and not dsc.contains("Protection"), "its description gives nothing away")
	check(Inventory.describe(ring, true).contains("Ring of Protection"), "the DM's tooltip names it")
	var sword := {"id": "weapon_plus_1", "base": "longsword", "qty": 1, "unid": true}
	check(Inventory.display_name(sword) == "Longsword (unknown magic)", "a magic weapon shows its base (%s)" % Inventory.display_name(sword))
	var cloak := {"id": "cloak_of_protection", "qty": 1, "unid": true}
	check(Inventory.display_name(cloak) == "Unknown cloak", "a worn item shows what it looks like (%s)" % Inventory.display_name(cloak))
	check(Inventory.display_name({"id": "potion_speed", "qty": 1, "unid": true}) == "Unknown potion", "a potion is an unknown potion")
	check(Inventory.display_name({"id": "bead_of_force", "qty": 1, "unid": true}) == "Unknown small black bead", "a bead looks like a bead")
	var scroll := Inventory.make_magic(rng, "spell_scroll_1")
	check(not scroll.get("unid", false), "a spell scroll is read, so never unknown")
	var reward := Inventory.make_magic(rng, "ring_of_protection", false)
	check(not reward.get("unid", false), "a reward handed over is known")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var r := Inventory.add_entry(hero, ring)
	check(r.get("unid", false), "the mark survives going into a pack (add_entry)")
	check(Inventory.attune_problem(hero, r, Inventory.combatant_info(hero)).contains("don't know"), "an unknown item can't be attuned")
	var wand := Inventory.add(hero, "wand_of_magic_missiles", 1, {"unid": true})
	check(Inventory.actions(eng, hero).all(func(a): return not str(a.id).contains(str(wand.uid))), "an unknown wand's spells can't be used")
	var pot := Inventory.add(hero, "potion_healing", 1, {"unid": true})
	check(not _has_action(eng, hero, "inv:taste:" + str(pot.uid)).is_empty() and not _has_action(eng, hero, "inv:drink:" + str(pot.uid)).is_empty(), "an unknown potion can be tasted, or drunk anyway")
	var known := Inventory.add(hero, "potion_healing", 1)
	check(known != pot, "an unknown potion doesn't stack with a known one")

func _learning() -> void:
	print("== tasting and studying")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var known := _give(hero, "potion_healing", 2)
	var pot := _give(hero, "potion_healing", 1, {"unid": true})
	check(Inventory.apply_op(hero, {"op": "taste", "uid": pot.uid}) == "", "a taste is allowed")
	check(Inventory.count(hero, "potion_healing") == 3 and int(known.qty) == 3 and Inventory.unknown_items(hero).is_empty(), "the tasted potion joins the known stack")
	var ring := _give(hero, "ring_of_protection", 1, {"unid": true})
	check(Inventory.apply_op(hero, {"op": "taste", "uid": ring.uid}) != "", "a ring can't be tasted")
	var cloak := _give(hero, "cloak_of_protection", 1, {"unid": true})
	_give(hero, "potion_speed", 1, {"unid": true})
	check(Inventory.apply_op(hero, {"op": "study", "uid": cloak.uid, "on": true}) == "" and cloak.get("study", false), "the cloak is queued for the next rest")
	Inventory.rest_attunements(eng)
	check(not Inventory.unknown(cloak) and Inventory.unknown(ring), "a rest studies the queued cloak, and only that")
	Inventory.rest_attunements(eng)
	check(not Inventory.unknown(ring), "the next rest picks the ring (not the potion: a taste does that)")
	Inventory.rest_attunements(eng)
	check(Inventory.unknown_items(hero).is_empty(), "the one after that, the potion")
	# A rest spent attuning isn't spent studying.
	var amulet := _give(hero, "amulet_of_health", 1)
	var boots := _give(hero, "boots_of_elvenkind", 1, {"unid": true})
	Inventory.apply_op(hero, {"op": "attune", "uid": amulet.uid, "on": true}, {"info": Inventory.combatant_info(hero)})
	Inventory.rest_attunements(eng)
	check(amulet.get("att", false) and Inventory.unknown(boots), "a rest that attunes the amulet leaves the boots unknown")
	# The engine action: taste in a fight is the free object interaction.
	var p2 := _give(hero, "potion_climbing", 1, {"unid": true})
	_foe(eng, "m1", "goblin", 12, 4)
	eng.start_combat()
	for i in 6:
		if eng.current().id == hero.id:
			break
		eng.end_turn()
	hero.turn = eng.new_turn(hero)
	check(eng.execute(hero.id, "inv:taste:" + str(p2.uid), {}), "tasting in a fight works")
	check(hero.turn.get("obj_used", false) and bool(hero.turn.get("action", true)), "...and costs the object interaction, not the action")
	check(Inventory.find(hero, str(p2.uid)).is_empty() or not Inventory.unknown(Inventory.find(hero, str(p2.uid))), "it's a known Potion of Climbing now")
	eng.s.in_combat = false

func _identify_spell() -> void:
	print("== identify")
	var f := _world(20, 14, "Tamsin")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var ring := _give(hero, "ring_of_protection", 1, {"unid": true})
	var wand := _give(hero, "wand_of_magic_missiles", 1, {"unid": true})
	wand.charges = 4
	var ally := CombatantFactory.from_character("p2", premade("Grukka"), 1)
	ally.inventory = []
	ally.pos = Vector2i(5, 4)
	eng.s.combatants[ally.id] = ally
	var helm := _give(ally, "headband_of_intellect", 1, {"unid": true})
	var ch := eng.identify_choices(hero)
	check(ch.size() >= 3 and str(ch[0][0]).begins_with("p1|") and ch.slice(0, 3).any(func(x): return str(x[0]) == "p2|" + str(helm.uid)), "identify lists the unknown items, an adjacent ally's too")
	eng._sp_identify(hero, Data.spell("identify"), {}, [], {"opts": {"item": "p1|" + str(wand.uid)}})
	check(not Inventory.unknown(wand) and Inventory.unknown(ring), "identify names the chosen wand only")
	check(eng.s.log.any(func(l): return str(l).contains("4 charges left")), "...and tells its charges")
	eng._sp_identify(hero, Data.spell("identify"), {}, [], {"opts": {"item": "p2|" + str(helm.uid)}})
	check(not Inventory.unknown(helm), "an ally's headband within reach can be identified")
	ally.pos = Vector2i(12, 4)
	check(not eng.identify_choices(hero).any(func(x): return str(x[0]).begins_with("p2|")), "an ally out of reach can't")

func _disguises() -> void:
	print("== disguises")
	var f := _world(20, 14, "Tamsin")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var pz := Inventory.add_entry(hero, Inventory.found({"id": "potion_poison", "qty": 1}))
	check(Inventory.display_name(pz) == "Unknown potion", "a found Potion of Poison is an unknown potion")
	Inventory.apply_op(hero, {"op": "taste", "uid": pz.uid})
	pz = Inventory.find(hero, str(pz.uid))
	check(Inventory.display_name(pz) == "Potion of Healing", "tasted, it passes for a potion of healing (%s)" % Inventory.display_name(pz))
	check(Inventory.describe(pz).contains("2d4 + 2") and not Inventory.describe(pz).contains("poison masked"), "...and its description is the healing potion's")
	check(Inventory.describe(pz, true).contains("Potion of Poison"), "the DM sees through it")
	var rng := RandomNumberGenerator.new()
	var looks := {}
	for i in 60:
		rng.seed = i
		looks[str(Inventory.found({"id": "potion_poison", "qty": 1}, rng).disguise)] = true
	check(looks.size() >= 3, "found ones pass for different helpful potions (%s)" % str(looks.keys()))
	eng._sp_identify(hero, Data.spell("identify"), {}, [], {"opts": {"item": "p1|" + str(pz.uid)}})
	check(Inventory.display_name(Inventory.find(hero, str(pz.uid))) == "Potion of Poison", "identify reveals the poison")
	var dust := Inventory.add_entry(hero, Inventory.found({"id": "dust_of_sneezing_and_choking", "qty": 1}))
	eng._sp_identify(hero, Data.spell("identify"), {}, [], {"opts": {"item": "p1|" + str(dust.uid)}})
	check(Inventory.display_name(Inventory.find(hero, str(dust.uid))) == "Dust of Disappearance", "identify shows sneezing dust as dust of disappearance (RAW)")
	# Off, the names show at once, but the disguises are the items' own magic and stay.
	Inventory.identify_on = false
	var r2 := {"id": "ring_of_protection", "qty": 1, "unid": true}
	check(Inventory.display_name(r2) == "Ring of Protection", "with the DM's switch off a found ring shows its name")
	check(Inventory.display_name({"id": "potion_poison", "qty": 1, "disguise": "potion_climbing"}) == "Potion of Climbing", "...but a Potion of Poison still looks helpful")
	Inventory.identify_on = true

func _loot() -> void:
	print("== loot")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	Inventory.receive_loot(eng, hero, {"potion_healing": 2})
	check(Inventory.list(hero).any(func(e): return str(e.id) == "potion_healing" and Inventory.unknown(e)), "healing potions found in a chest are unknown until tasted")
	var rng := RandomNumberGenerator.new()
	var seen := {}
	var all_unid := true
	for i in 400:
		rng.seed = 1000 + i
		for e in Inventory.roll_magic(rng, 2, true):
			seen[str(e.id)] = true
			if Inventory.identifiable(Data.item(str(e.id))) and not e.get("unid", false):
				all_unid = false
	check(all_unid, "every magic item a chest rolls is unknown (%d kinds seen)" % seen.size())
	check(NEW_IDS.any(func(id): return seen.has(id)), "the new consumables turn up in treasure")
	var lq := 0
	for i in 40:
		rng.seed = i
		lq = maxi(lq, int(Inventory.make_magic(rng, "bead_of_force").qty))
	check(lq >= 5 and lq <= 8, "beads of force come 1d4 + 4 together (up to %d)" % lq)
	rng.seed = 3
	var dd := Inventory.make_magic(rng, "dust_of_dryness")
	check(int(dd.charges) >= 5 and int(dd.charges) <= 10, "a found packet of dust of dryness holds 1d6 + 4 pinches (%d)" % int(dd.charges))
	var stored := MapObjects.clean_store({"inventory": [{"id": "ring_of_protection", "qty": 1, "unid": true, "uid": "i1"}, {"id": "nolzurs_marvelous_pigments", "qty": 1, "charges": 900, "uid": "i2"}], "coins": {}})
	check(stored.inventory.any(func(e): return str(e.id) == "ring_of_protection" and e.get("unid", false)), "a chest keeps an unknown item unknown through a save")
	check(stored.inventory.any(func(e): return str(e.id) == "nolzurs_marvelous_pigments" and int(e.charges) == 900), "...and a pot's 900 sq ft of paint")
	var rw := Quests.reward_items(5, rng)
	check(rw.all(func(e): return not e.get("unid", false)), "quest rewards are known")

func _potions() -> void:
	print("== potions")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	_drink(eng, hero, "potion_animal_friendship")
	var af := {}
	for e in hero.effects:
		if e.get("grant_cast", null) is Dictionary:
			af = e
	check(not af.is_empty() and int(af.rounds) == 600, "Animal Friendship: an hour of at-will casting")
	var aa := _has_action(eng, hero, "inv:fxcast:" + str(af.get("eid", "")))
	check(not aa.is_empty() and aa.get("enabled", true) and int(aa.dc) == 13, "...an at-will Animal Friendship action at DC 13")
	var wolf := _foe(eng, "m1", "wolf", 5, 4)
	_frail(wolf)
	var slots0: Array = hero.get("slots_used", []).duplicate()
	check(eng.execute(hero.id, "inv:fxcast:" + str(af.eid), {"targets": [wolf.id]}), "...cast at a wolf")
	check(hero.get("slots_used", []) == slots0, "...without a spell slot")
	check(eng.has_cond(wolf, "charmed"), "...and the wolf is charmed")
	_drink(eng, hero, "potion_clairvoyance")
	check(not _fx(hero, "clairvoyance_(potion)").is_empty() or hero.effects.any(func(e): return str(e.name) == "Clairvoyance (potion)" and int(e.rounds) == 100), "Clairvoyance: 10 minutes")
	_drink(eng, hero, "potion_mind_reading")
	check(hero.effects.any(func(e): return str(e.name) == "Mind Reading (potion)"), "Mind Reading: its effect")
	_drink(eng, hero, "potion_growth")
	var gr := _fx(hero, "potion_growth")
	check(not gr.is_empty() and int(gr.rounds) >= 600 and int(gr.rounds) <= 2400 and gr.mods.has("extra_damage") and not gr.get("conc", false), "Growth: enlarged for 1d4 hours, no concentration (%d rounds)" % int(gr.get("rounds", 0)))
	_drink(eng, hero, "potion_diminution")
	var dm := _fx(hero, "potion_diminution")
	check(not dm.is_empty() and str(dm.mods.get("weapon_damage_penalty", "")) == "1d4" and "str" in dm.mods.get("save_dis", []), "Diminution: reduced (-1d4 weapon damage, Strength saves at disadvantage)")
	_drink(eng, hero, "potion_flying")
	var fl := _fx(hero, "potion_flying")
	check(not fl.is_empty() and int(fl.mods.fly) == int(hero.speed), "Flying: fly at walking speed (%d ft)" % int(fl.get("mods", {}).get("fly", 0)))
	for pair in [["potion_frost_giant_strength", 23], ["potion_stone_giant_strength", 23], ["potion_fire_giant_strength", 25], ["potion_cloud_giant_strength", 27], ["potion_storm_giant_strength", 29]]:
		var f2 := _world()
		_drink(f2[0], f2[1], str(pair[0]))
		var se: Array = (f2[1] as Dictionary).effects.filter(func(e): return int(e.get("set_str", 0)) == int(pair[1]))
		check(not se.is_empty() and str(se[0].name).contains(str(Data.item(str(pair[0])).name).trim_prefix("Potion of ")), "%s: Strength %d (%s)" % [str(Data.item(str(pair[0])).name), int(pair[1]), str(se[0].name) if not se.is_empty() else "-"])
	# Gaseous Form: no attacks or spells, nonmagical damage halved, ended with a bonus action.
	var g := _world()
	var ge: CombatEngine = g[0]
	var gh: Dictionary = g[1]
	_drink(ge, gh, "potion_gaseous_form")
	check(ge.attacks_of(gh).is_empty() and ge.mod_any(gh, "no_spells"), "Gaseous Form: no attacks, no spells")
	var hp0 := int(gh.hp)
	ge.apply_damage(gh, [{"amount": 10, "type": "slashing"}], {}, {})
	check(hp0 - int(gh.hp) == 5, "...half damage from a nonmagical blade (%d)" % (hp0 - int(gh.hp)))
	var gx := _fx(gh, "gaseous")
	check(not _has_action(ge, gh, "inv:dismiss:" + str(gx.get("eid", ""))).is_empty(), "...and an End action")
	ge.execute(gh.id, "inv:dismiss:" + str(gx.eid), {})
	check(_fx(gh, "gaseous").is_empty() and not ge.attacks_of(gh).is_empty(), "ending it brings the attacks back")
	# Longevity.
	var l := _world()
	_drink(l[0], l[1], "potion_longevity")
	check(int(l[1].get("age_shift", 0)) <= -7 and int(l[1].longevity_n) == 1, "Longevity: 1d6 + 6 years younger (%d)" % int(l[1].get("age_shift", 0)))
	l[1].longevity_n = 10
	l[1].age_shift = 0
	_drink(l[0], l[1], "potion_longevity")
	check(int(l[1].age_shift) >= 7, "...after ten doses it ages the drinker instead (%d)" % int(l[1].age_shift))
	# Vitality.
	var v := _world()
	var ve: CombatEngine = v[0]
	var vh: Dictionary = v[1]
	ve.add_effect(vh, {"name": "Exhaustion", "src": vh.id, "mods": {"exhaustion": 1}, "rounds": 9999})
	ve.add_effect(vh, {"name": "Poisoned", "cond": "poisoned", "src": vh.id, "rounds": 9999})
	_drink(ve, vh, "potion_vitality")
	check(ve.exhaustion(vh) == 0 and not ve.has_cond(vh, "poisoned"), "Vitality: exhaustion and poison gone")
	vh.hp = 1
	var die: int = 0
	for k in ve.hit_dice_left(vh):
		die = maxi(die, int(k))
	var gained := ve.spend_hit_dice(vh, 1)
	check(gained == mini(die + int(vh.mods.con), int(vh.max_hp) - 1), "...and a Hit Die heals its most (%d from a d%d)" % [gained, die])
	_drink(eng, hero, "potion_water_breathing")
	check(not _fx(hero, "water_breathing").is_empty(), "Water Breathing: its effect")
	# Philter of Love: charmed by the nearest creature in sight.
	var p := _world()
	var gob := _foe(p[0], "m2", "goblin", 6, 4)
	_drink(p[0], p[1], "philter_of_love")
	check((p[0] as CombatEngine).charm_blocks(p[1], gob), "Philter of Love: charmed by the goblin it sees")
	# Drinking an unknown potion shows what it was.
	var u := _world()
	var ue: CombatEngine = u[0]
	var uh: Dictionary = u[1]
	var up := _give(uh, "potion_heroism", 1, {"unid": true})
	ue.execute(uh.id, "inv:drink:" + str(up.uid), {"targets": [uh.id]})
	check(ue.s.log.any(func(x): return str(x).contains("It was a Potion of Heroism")), "drinking an unknown potion names it")

func _poison() -> void:
	print("== Potion of Poison")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	hero.max_hp = 400
	hero.hp = 400
	_frail(hero)
	_foe(eng, "m1", "goblin", 15, 10)
	_drink(eng, hero, "potion_poison")
	check(int(hero.hp) < 400 and int(hero.hp) >= 382, "3d6 poison on drinking (%d)" % (400 - int(hero.hp)))
	var pe: Dictionary = {}
	for e in hero.effects:
		if e.get("potion_poison", null) is Dictionary:
			pe = e
	check(not pe.is_empty() and eng.has_cond(hero, "poisoned") and str(pe.tick_damage.dice) == "3d6", "a failed save: poisoned, 3d6 at the start of each turn")
	eng.start_combat()
	for i in 6:
		if eng.current().id == hero.id:
			break
		eng.end_turn()
	_frail(hero, true)
	eng.end_turn()
	check(int(pe.potion_poison.n) == 2 and str(pe.tick_damage.dice) == "2d6", "a successful save takes it down to 2d6")
	for i in 8:
		if eng.current().id == hero.id:
			eng.end_turn()
			if not hero.effects.has(pe):
				break
		else:
			eng.end_turn()
	check(not hero.effects.has(pe), "two more successes and it ends")
	var f2 := _world()
	_frail(f2[1], true)
	_drink(f2[0], f2[1], "potion_poison")
	check(not (f2[0] as CombatEngine).has_cond(f2[1], "poisoned"), "a made save: just the damage")

func _oils() -> void:
	print("== oils")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var oe := _give(hero, "oil_of_etherealness")
	var c0 := int(eng.s.get("clock", 0))
	check(eng.execute(hero.id, "inv:apply:" + str(oe.uid), {"targets": [hero.id]}), "Oil of Etherealness applied")
	check(not _fx(hero, "ethereal").is_empty() and int(_fx(hero, "ethereal").rounds) == 600 and eng.has_cond(hero, "invisible"), "...an hour in the Border Ethereal")
	check(int(eng.s.clock) - c0 == 100, "...after ten minutes' work")
	var os := _give(hero, "oil_of_slipperiness", 2)
	eng.execute(hero.id, "inv:apply:" + str(os.uid), {"targets": [hero.id]})
	eng.add_effect(hero, {"name": "Grabbed", "cond": "restrained", "src": hero.id, "rounds": 10})
	check(not _fx(hero, "freedom").is_empty() and not eng.has_cond(hero, "restrained"), "Oil of Slipperiness: freedom of movement (no restraining for 8 hours)")
	var z0: int = eng.s.zones.size()
	os = _give(hero, "oil_of_slipperiness")
	eng.execute(hero.id, "inv:pour:" + str(os.uid), {"cell": Vector2i(5, 4)})
	check(eng.s.zones.size() == z0 + 1 and eng.s.zones[-1].data.get("difficult", false) and int(eng.s.zones[-1].rounds) == 4800, "...or poured out: a grease-slick 10-ft square for 8 hours")
	var o3 := _give(hero, "oil_of_etherealness")
	_foe(eng, "m1", "goblin", 12, 4)
	eng.start_combat()
	var ap := _has_action(eng, hero, "inv:apply:" + str(o3.uid))
	check(not ap.is_empty() and not ap.enabled, "applying an oil takes 10 minutes: not in a fight")
	eng.s.in_combat = false

func _dusts() -> void:
	print("== dusts")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var near := CombatantFactory.from_character("p2", premade("Grukka"), 1)
	near.pos = Vector2i(6, 4)
	eng.s.combatants[near.id] = near
	var far := _foe(eng, "m1", "goblin", 12, 4)
	var dd := _give(hero, "dust_of_disappearance")
	eng.execute(hero.id, "inv:dust:" + str(dd.uid), {})
	check(eng.has_cond(hero, "invisible") and eng.has_cond(near, "invisible") and not eng.has_cond(far, "invisible"), "Dust of Disappearance: everyone within 10 ft vanishes, not the goblin 40 ft off")
	var inv: Dictionary = hero.effects.filter(func(e): return str(e.get("cond", "")) == "invisible")[0]
	check(inv.get("breaks", false) and int(inv.rounds) >= 20 and int(inv.rounds) <= 80, "...for 2d4 minutes, until they attack or cast (%d rounds)" % int(inv.rounds))
	# Sneezing dust: disguised as disappearance, it catches everyone within 30 ft, the thrower too.
	var s := _world()
	var se: CombatEngine = s[0]
	var sh: Dictionary = s[1]
	_frail(sh)
	var g1 := _foe(se, "m1", "goblin", 9, 4)
	var g2 := _foe(se, "m2", "goblin", 16, 4)
	_frail(g1)
	_frail(g2)
	var skel := _foe(se, "m3", "skeleton", 5, 5)
	_frail(skel)
	var sd := Inventory.add_entry(sh, Inventory.found({"id": "dust_of_sneezing_and_choking", "qty": 1}))
	Inventory.apply_op(sh, {"op": "study", "uid": sd.uid})
	Inventory.rest_study(sh)
	check(Inventory.display_name(sd) == "Dust of Disappearance", "studied, sneezing dust passes for dust of disappearance")
	var sa := _has_action(se, sh, "inv:dust:" + str(sd.uid))
	check(not sa.is_empty() and str(sa.name).contains("Disappearance"), "...and the action reads 'Throw Dust of Disappearance'")
	se.execute(sh.id, "inv:dust:" + str(sd.uid), {})
	check(se.has_cond(sh, "incapacitated") and se.has_cond(g1, "incapacitated") and not se.has_cond(g2, "incapacitated"), "thrown: the thrower and a goblin within 30 ft sneeze helplessly; one 60 ft off doesn't")
	check(not se.has_cond(skel, "incapacitated"), "a skeleton doesn't breathe")
	check(se.s.log.any(func(l): return str(l).contains("Dust of Sneezing and Choking")), "the log says what it really was")
	var sn := _fx(g1, "sneezing")
	check(sn.get("save_ends", null) is Dictionary and int(sn.save_ends.dc) == 15, "...a DC 15 Constitution save at the end of each turn ends it")
	# As a trap.
	var t := _world()
	var te: CombatEngine = t[0]
	var th: Dictionary = t[1]
	_frail(th)
	var tg := _foe(te, "m1", "goblin", 8, 4)
	_frail(tg)
	var trap := MapObjects.place(te, MapObjects.make_trap("sneezing_dust", Vector2i(4, 5)))
	MapObjects.spring(te, trap, th)
	check(te.has_cond(th, "incapacitated") and te.has_cond(tg, "incapacitated"), "a sneezing-dust trap catches whoever sets it off and those within 30 ft")
	# Dust of Dryness.
	var w := _world()
	var we: CombatEngine = w[0]
	var wh: Dictionary = w[1]
	for x in range(8, 11):
		for y in range(3, 6):
			we.set_cell(Vector2i(x, y), EngineBase.WATER)
	var dry := _give(wh, "dust_of_dryness", 1, {"charges": 6})
	check(we.execute(wh.id, "inv:dry:" + str(dry.uid), {"cell": Vector2i(8, 4)}), "Dust of Dryness sprinkled over a pool")
	check(we.cell(Vector2i(8, 4)) == EngineBase.FLOOR and we.cell(Vector2i(9, 3)) == EngineBase.FLOOR, "...the 15-ft cube of water is gone")
	check(Inventory.count(wh, "dryness_pellet") == 1 and int(dry.charges) == 5, "...into a marble kept in the pack, one pinch used")
	var pel: Dictionary = Inventory.list(wh).filter(func(e): return str(e.id) == "dryness_pellet")[0]
	we.execute(wh.id, "inv:pellet:" + str(pel.uid), {"cell": Vector2i(4, 7)})
	check(we.cell(Vector2i(4, 7)) == EngineBase.WATER and Inventory.count(wh, "dryness_pellet") == 0, "smashing the marble floods the water back out")
	var el := _foe(we, "m1", "water_elemental", 6, 4)
	_frail(el)
	var ehp := int(el.hp)
	we.execute(wh.id, "inv:drythrow:" + str(dry.uid), {"targets": [el.id]})
	check(ehp - int(el.hp) >= 10, "thrown at a water elemental: 10d6 necrotic (%d)" % (ehp - int(el.hp)))
	var gob := _foe(we, "m2", "goblin", 4, 6)
	var ghp := int(gob.hp)
	we.execute(wh.id, "inv:drythrow:" + str(dry.uid), {"targets": [gob.id]})
	check(int(gob.hp) == ghp, "a goblin is no water creature: nothing happens")
	dry.charges = 1
	we.execute(wh.id, "inv:drythrow:" + str(dry.uid), {"targets": [gob.id]})
	check(Inventory.count(wh, "dust_of_dryness") == 0, "the last pinch used, the packet is gone")

func _ointment_bead() -> void:
	print("== Keoghtom's Ointment, Bead of Force")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var ally := CombatantFactory.from_character("p2", premade("Grukka"), 1)
	ally.pos = Vector2i(5, 4)
	ally.hp = 3
	eng.s.combatants[ally.id] = ally
	eng.add_effect(ally, {"name": "Poisoned", "cond": "poisoned", "src": ally.id, "rounds": 999})
	var jar := _give(hero, "keoghtoms_ointment", 1, {"charges": 2})
	eng.execute(hero.id, "inv:ointment:" + str(jar.uid), {"targets": [ally.id]})
	check(int(ally.hp) >= 7 and not eng.has_cond(ally, "poisoned"), "the ointment heals 2d8 + 2 and cures poison (%d hp)" % int(ally.hp))
	check(int(jar.charges) == 1, "...one dose used")
	eng.execute(hero.id, "inv:ointment:" + str(jar.uid), {"targets": [ally.id]})
	check(Inventory.count(hero, "keoghtoms_ointment") == 0, "the empty jar is thrown away")
	# Bead of Force.
	var b := _world(24, 16)
	var be: CombatEngine = b[0]
	var bh: Dictionary = b[1]
	var g1 := _foe(be, "m1", "goblin", 12, 8)
	g1.hp = 200
	g1.max_hp = 200
	_frail(g1)
	var g2 := _foe(be, "m2", "goblin", 13, 8)
	_frail(g2, true)
	var beads := _give(bh, "bead_of_force", 3)
	check(int(beads.qty) == 3, "beads of force stack")
	be.execute(bh.id, "inv:bead:" + str(beads.uid), {"cell": Vector2i(12, 8)})
	check(int(beads.qty) == 2, "a thrown bead is gone")
	check(int(g1.hp) < 200 and be.sphere_of(g1) != "", "a goblin that failed its save takes 5d4 force and is shut in a sphere (%d)" % (200 - int(g1.hp)))
	check(be.sphere_of(g2) == "" and not g2.pos in be.area_cells(bh, {"shape": "sphere", "size": 10}, Vector2i(12, 8), false), "one that saved is pushed out of it (now at %s)" % str(g2.pos))
	check(be.sanctuary_blocks(bh, g1), "nothing gets in: an attack on the trapped goblin is stopped")
	var hp1 := int(g1.hp)
	be.apply_damage(g1, [{"amount": 20, "type": "fire"}], bh, {"spell": true})
	check(int(g1.hp) == hp1, "...nor a spell's damage from outside")
	check(be.sanctuary_blocks(g1, bh), "and the goblin can't strike out")
	check(float(_fx(g1, "force_sphere").mods.speed_mult) == 0.5 and int(_fx(g1, "force_sphere").rounds) == 10, "it rolls the sphere at half speed, for a minute")

func _pigments() -> void:
	print("== Nolzur's Marvelous Pigments")
	var f := _world(20, 14)
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var pot := _give(hero, "nolzurs_marvelous_pigments")
	check(int(pot.charges) == 1000, "a pot holds 1,000 sq ft of paint")
	var pa := _has_action(eng, hero, "inv:paint:" + str(pot.uid))
	check(pa.get("choices", []).size() == 5, "the menu: door, wall, bridge, ladder, pit")
	eng.set_cell(Vector2i(5, 4), EngineBase.WALL)
	check(eng.execute(hero.id, "inv:paint:" + str(pot.uid), {"cell": Vector2i(5, 4), "opts": {"shape": "door"}}), "paint a door on a wall")
	check(MapObjects.is_door(MapObjects.door_at(eng.s, Vector2i(5, 4))) and int(pot.charges) == 960, "...a real door (40 sq ft used)")
	eng.execute(hero.id, "inv:paint:" + str(pot.uid), {"cell": Vector2i(4, 5), "opts": {"shape": "wall"}})
	check(eng.cell(Vector2i(4, 5)) == EngineBase.WALL, "a stretch of wall")
	eng.set_cell(Vector2i(3, 4), EngineBase.WATER)
	eng.set_cell(Vector2i(2, 4), EngineBase.WATER)
	eng.execute(hero.id, "inv:paint:" + str(pot.uid), {"cell": Vector2i(3, 4), "opts": {"shape": "bridge"}})
	check(eng.cell(Vector2i(3, 4)) == EngineBase.FLOOR and eng.cell(Vector2i(2, 4)) == EngineBase.FLOOR, "a 10-ft bridge over water")
	eng.execute(hero.id, "inv:paint:" + str(pot.uid), {"cell": Vector2i(4, 3), "opts": {"shape": "pit"}})
	check(eng.cell(Vector2i(4, 3)) == EngineBase.PIT, "a pit")
	eng.execute(hero.id, "inv:paint:" + str(pot.uid), {"cell": Vector2i(4, 3), "opts": {"shape": "ladder"}})
	check(eng.cell(Vector2i(4, 3)) == EngineBase.DIFFICULT, "a ladder down into it")
	var before := int(pot.charges)
	check(eng.execute(hero.id, "inv:paintitem:" + str(pot.uid), {"opts": {"item": "rope_hempen"}}) and Inventory.count(hero, "rope_hempen") == 1, "an ordinary object: a coil of rope")
	check(int(pot.charges) == before - 25, "...25 sq ft of paint")
	check(not eng.execute(hero.id, "inv:paintitem:" + str(pot.uid), {"opts": {"item": "plate"}}), "nothing worth more than 25 gp (plate armour)")
	check(not Inventory.pigment_items().any(func(it): return Inventory.is_magic(it)), "and nothing magic")
	_foe(eng, "m1", "goblin", 15, 10)
	eng.start_combat()
	check(not _has_action(eng, hero, "inv:paint:" + str(pot.uid)).enabled, "no painting in a fight")
	eng.s.in_combat = false

func _glue() -> void:
	print("== Sovereign Glue, Universal Solvent")
	var f := _world()
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var door := MapObjects.place(eng, MapObjects.make("door", Vector2i(5, 4), EngineBase.FLOOR, {"open": false, "found": true}))
	var glue := _give(hero, "sovereign_glue", 1, {"charges": 2})
	check(eng.execute(hero.id, "inv:glue:" + str(glue.uid), {"cell": Vector2i(5, 4)}) and door.get("glued", false), "a door glued shut")
	check(int(glue.charges) == 1, "...one ounce used")
	var orc := _foe(eng, "m1", "orc", 6, 4)
	check(not MapObjects.door_passable(eng, orc, Vector2i(5, 4)), "a monster can't open it")
	eng.execute(hero.id, "obj_door", {"cell": Vector2i(5, 4)})
	check(not door.get("open", false), "nor can the hero")
	door.locked = true
	eng.execute(hero.id, "obj_force", {"cell": Vector2i(5, 4)})
	check(not door.get("open", false) and door.get("locked", false), "and forcing it does nothing")
	door.locked = false
	var sol := _give(hero, "universal_solvent")
	check(eng.execute(hero.id, "inv:solvent:" + str(sol.uid), {"cell": Vector2i(5, 4)}) and not door.get("glued", false), "universal solvent dissolves the glue")
	check(Inventory.count(hero, "universal_solvent") == 0, "...and the tube is used up")
	var ally := CombatantFactory.from_character("p2", premade("Grukka"), 1)
	ally.pos = Vector2i(4, 5)
	eng.s.combatants[ally.id] = ally
	eng.add_effect(ally, {"name": "Netted", "cond": "restrained", "net": true, "src": ally.id, "rounds": 9999})
	var sol2 := _give(hero, "universal_solvent")
	eng.execute(hero.id, "inv:solvent:" + str(sol2.uid), {"cell": Vector2i(4, 5)})
	check(not eng.has_cond(ally, "restrained"), "it frees a netted ally too")

func _tokens() -> void:
	print("== Quaal's Feather Tokens")
	var f := _world(24, 16)
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var tr := _give(hero, "quaals_feather_token_tree")
	check(eng.execute(hero.id, "inv:token:" + str(tr.uid), {"cell": Vector2i(5, 5)}), "Tree: touched to the ground")
	check(eng.cell(Vector2i(5, 5)) == EngineBase.WALL and eng.s.props.any(func(p): return str(p.k) == "tree" and int(p.x) == 5 and int(p.y) == 5), "...a great oak stands there")
	check(Inventory.count(hero, "quaals_feather_token_tree") == 0, "...and the token is gone")
	var wh := _give(hero, "quaals_feather_token_whip")
	eng.execute(hero.id, "inv:token:" + str(wh.uid), {})
	var wa: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "spiritual_weapon_attack":
			wa = a
	check(not wa.is_empty() and str(wa.name) == "Feather Token Whip" and int(wa.atk.to_hit) == 9 and str(wa.atk.damage[0].dice) == "1d6+5", "Whip: a bonus-action attack, +9, 1d6 + 5 force")
	check(int(_fx(hero, "spiritual_weapon").rounds) == 600, "...for an hour")
	var bd := _give(hero, "quaals_feather_token_bird")
	eng.execute(hero.id, "inv:token:" + str(bd.uid), {})
	var roc: Dictionary = {}
	for o in eng.all_combatants():
		if str(o.get("monster_id", "")) == "quaal_roc":
			roc = o
	check(not roc.is_empty() and roc.get("owned", false) and roc.get("no_attack", false) and eng.attacks_of(roc).is_empty(), "Bird: a roc that obeys and can't attack")
	check(int(roc.get("fly", 0)) == 120 or int(roc.get("speeds", {}).get("fly", 0)) == 120 or str(roc.get("size", "")) == "gargantuan", "...gargantuan, flying")
	eng.s.clock = int(eng.s.get("clock", 0)) + 14400
	Hauling.tick(eng)
	check(eng.C(str(roc.get("id", ""))).is_empty(), "...gone after a day")
	# Boats: a lake to sail on.
	var b := _world(30, 20)
	var be: CombatEngine = b[0]
	var bh: Dictionary = b[1]
	for x in range(8, 28):
		for y in range(2, 18):
			be.set_cell(Vector2i(x, y), EngineBase.WATER)
	bh.pos = Vector2i(7, 8)
	var sw := _give(bh, "quaals_feather_token_swan_boat")
	check(be.execute(bh.id, "inv:token:" + str(sw.uid), {}), "Swan Boat: touched to the water")
	var boat: Dictionary = {}
	for o in MapObjects.list(be.s):
		if str(o.get("k", "")) == "ship" and o.get("swan", false):
			boat = o
	check(not boat.is_empty() and str(boat.veh) == "swan_boat" and float(Hauling.info(boat).mph) == 6.0, "...a self-propelled swan boat, 6 mph")
	var decks := MapObjects.list(be.s).filter(func(o): return str(o.get("of", "")) == str(boat.get("id", "")))
	check(decks.size() + 1 == 40, "...50 by 20 ft (%d squares)" % (decks.size() + 1))
	# Board it, anchor it, then a fan.
	bh.pos = boat.pos
	var an := _give(bh, "quaals_feather_token_anchor")
	check(not _has_action(be, bh, "inv:token:" + str(an.uid)).is_empty() and _has_action(be, bh, "inv:token:" + str(an.uid)).enabled, "Anchor: usable aboard")
	be.execute(bh.id, "inv:token:" + str(an.uid), {})
	var p0: Vector2i = boat.pos
	Hauling.sail_request(be, bh, Vector2i(20, 14))
	check(boat.pos == p0, "...the anchored boat won't move")
	boat.anchored = 0
	var fan := _give(bh, "quaals_feather_token_fan")
	be.execute(bh.id, "inv:token:" + str(fan.uid), {})
	check(Hauling.ship_mph(be, boat) == 11.0, "Fan: +5 mph (now %s)" % str(Hauling.ship_mph(be, boat)))
	bh.pos = Vector2i(4, 4)
	be.set_cell(Vector2i(4, 4), EngineBase.FLOOR)
	be.s.clock = int(be.s.get("clock", 0)) + 14401
	Hauling.tick(be)
	check(not MapObjects.list(be.s).any(func(o): return o.get("swan", false) or str(o.get("of", "")) == str(boat.get("id", ""))), "the swan boat is gone after 24 hours")
	var away := _give(bh, "quaals_feather_token_fan")
	check(not _has_action(be, bh, "inv:token:" + str(away.uid)).enabled, "a fan needs a ship to stand on")

func _switch() -> void:
	print("== the DM's switch")
	var st := EngineBase.new_state(10, 10)
	Session._set_state(st)
	check(Inventory.identify_on, "a new game hides found magic items")
	st.unknown_items = false
	Session._set_state(st)
	check(not Inventory.identify_on, "...unless the DM turns it off")
	check("unknown_items" in Session.SAVED_STATE, "the switch is saved with the game")
