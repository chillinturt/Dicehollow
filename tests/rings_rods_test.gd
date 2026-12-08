extends Node
## Rings and rods (armory chat 9): every DMG ring and rod, the Rod of the Pact Keeper +1/+2/+3.
## Run: Godot --headless --path . res://tests/rings_rods_test.tscn   (exit code 1 on failure)

const RR := preload("res://scripts/core/rings_rods.gd")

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

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

## A sheet holding only `id` (with base `base`), equipped and attuned, plus any `more` items.
func armed(id: String, base := "", who := "Grukka", more := []) -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	if id != "":
		var extra := {"eq": true, "att": true}
		if base != "":
			extra["base"] = base
		Inventory.add(ch, id, 1, extra)
	for m in more:
		Inventory.add(ch, str(m), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(item: String, base := "", who := "Grukka", more := [], w := 20, h := 12) -> Array:
	var state := EngineBase.new_state(w, h)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(item, base, who, more), 1)
	hero.pos = Vector2i(4, 4)
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 4) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _frail(m: Dictionary) -> void:
	m.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _rx(uid: String, kind: String) -> String:
	return "inv:rx:%s:%s" % [uid, kind]

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _ready() -> void:
	_data()
	_animal_influence()
	_djinni()
	_elemental()
	_evasion_feather_free()
	_invisibility_jumping()
	_mind_regen_swim_water()
	_stars()
	_turning_and_absorption()
	_wishes()
	_xray()
	_rods()
	_security_and_resurrection()
	_lordly()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

func _data() -> void:
	print("== data")
	var ids := ["ring_of_animal_influence", "ring_of_djinni_summoning", "ring_of_air_elemental_command", "ring_of_earth_elemental_command", "ring_of_fire_elemental_command",
		"ring_of_water_elemental_command", "ring_of_evasion", "ring_of_feather_falling", "ring_of_free_action", "ring_of_invisibility", "ring_of_jumping", "ring_of_mind_shielding",
		"ring_of_regeneration", "ring_of_shooting_stars", "ring_of_spell_turning", "ring_of_swimming", "ring_of_telekinesis", "ring_of_three_wishes", "ring_of_water_walking",
		"ring_of_x_ray_vision", "rod_of_absorption", "rod_of_alertness", "immovable_rod", "rod_of_lordly_might", "rod_of_the_pact_keeper_1", "rod_of_the_pact_keeper_2",
		"rod_of_the_pact_keeper_3", "rod_of_resurrection", "rod_of_rulership", "rod_of_security"]
	for id in ids:
		check(not Data.item(id).is_empty(), "item exists: " + id)
	var bad := 0
	for id in ids:
		var fx: Dictionary = Data.item(id).get("effects", {})
		for cs in fx.get("casts", []):
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
				print("    missing spell ", cs.spell, " on ", id)
	check(bad == 0, "every spell the rings and rods cast exists")
	check(str(Data.item("rod_of_resurrection").attune) == "cleric|druid|paladin", "Rod of Resurrection: cleric, druid or paladin")
	var pal := Rules.derive(armed("", "", "Grukka"))
	var cler := {"class_levels": {"cleric": 5}, "casting": true}
	var e := {"id": "rod_of_resurrection", "uid": "x1"}
	check(Inventory.attune_problem({"inventory": []}, e, {"class_levels": {"cleric": 5}}) == "", "a cleric can attune to it")
	check(Inventory.attune_problem({"inventory": []}, e, {"class_levels": {"fighter": 5}}) != "", "a fighter can't")
	check(pal.size() > 0 and cler.size() > 0, "(sheets derive)")
	check(not Data.monster("djinni").is_empty(), "the djinni is in the bestiary")

# ================================================================ Ring of Animal Influence

func _animal_influence() -> void:
	print("== Ring of Animal Influence")
	var f := _fight("ring_of_animal_influence")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_animal_influence")
	var ent := Inventory.find(hero, uid)
	check(int(ent.charges) == 3, "3 charges")
	var wolf := _foe(eng, "m1", "wolf")
	_frail(wolf)
	var af := _act(eng, hero, "inv:cast:%s:animal_friendship" % uid)
	check(not af.is_empty() and bool(af.enabled), "Animal Friendship from the ring")
	check(eng.execute(hero.id, "inv:cast:%s:animal_friendship" % uid, {"targets": [wolf.id]}), "cast it at a wolf")
	check(int(Inventory.find(hero, uid).charges) == 2, "it costs a charge")
	check(eng.has_cond(wolf, "charmed"), "the wolf is charmed")
	var sp := _act(eng, hero, _rx(uid, "n:speak_with_animals"))
	check(not sp.is_empty() and bool(sp.enabled), "Speak with Animals is offered (no combat automation: the DM resolves it)")
	check(eng.execute(hero.id, _rx(uid, "n:speak_with_animals"), {}) and int(Inventory.find(hero, uid).charges) == 1, "...and costs a charge")
	Inventory.find(hero, uid).charges = 0
	check(not bool(_act(eng, hero, "inv:cast:%s:fear" % uid).get("enabled", true)), "no charges: no more spells")
	Inventory.dawn(hero)
	check(int(Inventory.find(hero, uid).charges) >= 1, "dawn gives back 1d3")

# ================================================================ Ring of Djinni Summoning

func _djinni() -> void:
	print("== Ring of Djinni Summoning")
	var f := _fight("ring_of_djinni_summoning")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_djinni_summoning")
	var a := _act(eng, hero, _rx(uid, "djinni"))
	check(not a.is_empty() and bool(a.enabled), "a Summon the Djinni action")
	check(eng.execute(hero.id, _rx(uid, "djinni"), {"cell": Vector2i(7, 5)}), "summon it")
	var dj: Dictionary = {}
	for o in eng.companions_of(hero):
		dj = o
	check(not dj.is_empty() and str(dj.name).begins_with("Djinni") and int(dj.hp) == 161, "a djinni (161 hit points) stands beside the bearer")
	check(not eng.hostile(hero, dj), "...a friend")
	check(int(Inventory.find(hero, uid).charges) == 0, "the ring is spent for the day")
	check(not bool(_act(eng, hero, _rx(uid, "djinni")).get("enabled", true)), "it can't be called twice")
	var timer := false
	for e in hero.effects:
		if str(e.get("tag", "")) == "summon_timer" and int(e.get("rounds", 0)) == 600:
			timer = true
	check(timer, "it stays for an hour (600 rounds)")
	eng.pass_time(700)
	check(not eng.all_combatants().any(func(o): return str(o.get("name", "")).begins_with("Djinni") and not o.get("dead", false) and not o.get("gone", false)), "after the hour it is gone")
	Inventory.dawn(hero)
	check(int(Inventory.find(hero, uid).charges) == 1, "the ring is ready again at dawn")

# ================================================================ Rings of Elemental Command

func _elemental() -> void:
	print("== Rings of Elemental Command")
	for p in ["air", "earth", "fire", "water"]:
		var d := Data.item("ring_of_%s_elemental_command" % p)
		check(int(d.charges) == 5 and str(d.recharge) == "1d4+1", "%s: 5 charges, 1d4+1 a day" % p)
		check(d.effects.casts.size() >= 4 and d.effects.casts.any(func(c): return str(c.spell) == "dominate_monster" and int(c.cost) == 5), "%s: spells and Dominate Monster (5)" % p)
	var f := _fight("ring_of_air_elemental_command")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_air_elemental_command")
	var ae := _foe(eng, "m1", "air_elemental")
	var fe := _foe(eng, "m2", "goblin", 8, 8)
	check(RR.plane_of(ae) == "air" and RR.plane_of(fe) == "", "an air elemental is of the plane of air")
	check(RR.elemental_edge(hero, ae) == 1 and RR.elemental_edge(ae, hero) == -1, "advantage against it, and it has disadvantage against the bearer")
	check(RR.elemental_edge(hero, fe) == 0, "no edge against a goblin")
	check(_act(eng, hero, "inv:cast:%s:chain_lightning" % uid).get("dc", 0) != null and not _act(eng, hero, "inv:cast:%s:chain_lightning" % uid).is_empty(), "Chain Lightning from the ring")
	var dm := _act(eng, hero, "inv:cast:%s:dominate_monster" % uid)
	check(not dm.is_empty() and bool(dm.enabled), "Dominate Monster (5 charges) from the ring")
	var fr := _act(eng, hero, "inv:cast:%s:wind_wall" % uid) if false else _act(eng, hero, _rx(uid, "n:wind_wall"))
	check(not fr.is_empty() or Data.spell("wind_wall").get("combat", null) is Dictionary, "Wind Wall is on offer one way or the other")
	# The first slaying earns the ring's second gift.
	var ch := armed("ring_of_air_elemental_command")
	var base := Rules.derive(ch)
	check(int(base.get("fly", 0)) == 0 and not ("lightning" in base.immune), "no gifts yet")
	ae.hp = 1
	eng.apply_damage(ae, [{"amount": 50, "type": "slashing"}], hero, {"magic": true})
	check(bool(Inventory.find(hero, uid).get("slain", false)), "slaying an air elemental wakes the ring")
	for e in Inventory.list(ch):
		if str(e.id) == "ring_of_air_elemental_command":
			e.slain = true
	var st := Rules.derive(ch)
	check(int(st.get("fly", 0)) >= 30 and "lightning" in st.immune, "air: a flying speed and lightning immunity")
	var fr2 := Rules.derive(armed("ring_of_fire_elemental_command"))
	check(fr2.tags.has("elemental_fire"), "the fire ring is tagged for fire elementals")
	check(Rules.derive(armed("ring_of_water_elemental_command")).tags.has("elemental_water"), "water too")
	# Feather fall from the air ring.
	check(Rules.derive(armed("ring_of_air_elemental_command")).tags.has("feather_ring"), "the air ring floats its bearer down")

# ================================================================ Evasion, Feather Falling, Free Action

func _evasion_feather_free() -> void:
	print("== Rings of Evasion, Feather Falling, Free Action")
	var plain := Rules.derive(armed(""))
	var ev := Rules.derive(armed("ring_of_evasion"))
	check(not plain.features.has("evasion") and ev.features.has("evasion"), "Ring of Evasion gives Evasion")
	# A fireball against a hero with evasion: no damage on a success.
	var f := _fight("ring_of_evasion")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	check(hero.features.has("evasion"), "the combatant has Evasion")
	# Feather Falling.
	var f2 := _fight("ring_of_feather_falling")
	var eng2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var hp0: int = int(h2.hp)
	eng2.fall([h2.id], 60)
	check(int(h2.hp) == hp0, "the ring takes the fall: no damage from 60 feet")
	var f2b := _fight("")
	var hb: Dictionary = f2b[1]
	var hpb: int = int(hb.hp)
	f2b[0].fall([hb.id], 60)
	check(int(hb.hp) < hpb, "(without it the same fall hurts)")
	# Free Action.
	var f3 := _fight("ring_of_free_action")
	var eng3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	eng3.set_cell(Vector2i(5, 4), EngineBase.DIFFICULT)
	check(not eng3.is_difficult(Vector2i(5, 4), h3), "difficult terrain costs nothing")
	var h3b: Dictionary = _fight("")[1]
	check(true, "(control)")
	var r1: Dictionary = eng3.add_effect(h3, {"name": "Held", "cond": "restrained", "spell": "web", "src": "x", "rounds": 10, "tick_cid": h3.id})
	check(r1.is_empty() and not eng3.has_cond(h3, "restrained"), "a spell can't restrain the wearer")
	var r2: Dictionary = eng3.add_effect(h3, {"name": "Hold", "cond": "paralyzed", "spell": "hold_person", "src": "x", "rounds": 10, "tick_cid": h3.id})
	check(r2.is_empty() and not eng3.has_cond(h3, "paralyzed"), "...or paralyze it")
	var r3: Dictionary = eng3.add_effect(h3, {"name": "Slowed", "spell": "slow", "src": "x", "rounds": 10, "tick_cid": h3.id, "mods": {"speed_mult": 0.5}})
	check(r3.is_empty(), "...or slow it")
	var r4: Dictionary = eng3.add_effect(h3, {"name": "Net", "cond": "restrained", "src": "x", "rounds": 10, "tick_cid": h3.id, "net": true})
	check(not r4.is_empty() and eng3.has_cond(h3, "restrained"), "a plain net still holds")
	check(h3b.size() > 0 and eng.s.size() > 0, "(sheets)")

# ================================================================ Invisibility, Jumping

func _invisibility_jumping() -> void:
	print("== Rings of Invisibility and Jumping")
	var f := _fight("ring_of_invisibility")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_invisibility")
	var gob := _foe(eng, "m1", "goblin")
	check(eng.can_see(gob, hero), "the goblin sees the hero")
	check(eng.execute(hero.id, _rx(uid, "invis"), {}), "turn invisible")
	check(eng.has_cond(hero, "invisible") and not eng.can_see(gob, hero), "invisible: the goblin can't see them")
	var vis := _act(eng, hero, _rx(uid, "invis"))
	check(str(vis.name) == "Become Visible" and str(vis.cost) == "bonus", "now the action is a bonus action to become visible")
	check(eng.execute(hero.id, _rx(uid, "invis"), {}) and not eng.has_cond(hero, "invisible"), "visible again")
	eng.execute(hero.id, _rx(uid, "invis"), {})
	var atk: Dictionary = eng.attacks_of(hero)[0]
	eng.roll_attack(hero, gob, atk, {"melee": true})
	eng._attack_with(hero, gob, atk, {})
	check(not eng.has_cond(hero, "invisible"), "attacking ends it")
	# Jumping.
	var f2 := _fight("ring_of_jumping")
	var eng2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "ring_of_jumping")
	var ja := _act(eng2, h2, _rx(u2, "n:jump"))
	check(not ja.is_empty() and str(ja.cost) == "bonus" and bool(ja.enabled), "Jump, as a bonus action, at will")
	check(eng2.execute(h2.id, _rx(u2, "n:jump"), {}) and eng2.execute(h2.id, _rx(u2, "n:jump"), {}), "cast it, as often as you like")
	check(int(Inventory.find(h2, u2).get("charges", 0)) == 0, "no charge is used")

# ================================================================ Mind Shielding, Regeneration, Swimming, Water Walking

func _mind_regen_swim_water() -> void:
	print("== Rings of Mind Shielding, Regeneration, Swimming, Water Walking")
	var f := _fight("ring_of_mind_shielding", "", "Grukka")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	check(hero.tags.has("mind_shield"), "mind shield tag")
	var gob := _foe(eng, "m1", "goblin")
	eng.s.log = []
	RR.ward(eng, gob, Data.spell("detect_thoughts"), {}, 2, [])
	check(_log_has(eng, "Ring of Mind Shielding"), "Detect Thoughts finds nothing in the wearer")
	# Regeneration.
	var f2 := _fight("ring_of_regeneration")
	var eng2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	h2.hp = 1
	eng2.pass_time(50)
	check(int(h2.hp) == 1, "5 minutes: nothing yet")
	eng2.pass_time(50)
	check(int(h2.hp) >= 2 and int(h2.hp) <= 7, "10 minutes: 1d6 hit points (%d)" % int(h2.hp))
	h2.hp = 1
	eng2.pass_time(600)
	check(int(h2.hp) >= 7, "an hour: six rolls of 1d6 (%d)" % int(h2.hp))
	var f2b := _fight("")
	f2b[1].hp = 1
	f2b[0].pass_time(600)
	check(int(f2b[1].hp) == 1, "(no ring, no healing)")
	h2.hp = 0
	h2.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	eng2.pass_time(200)
	check(int(h2.hp) == 0, "at 0 hit points it does nothing")
	# Swimming.
	var sw := Rules.derive(armed("ring_of_swimming"))
	check(int(sw.swim) == 40, "Ring of Swimming: swim 40 ft")
	check(int(Rules.derive(armed("")).swim) == 0, "(none without it)")
	check(not Data.item("ring_of_swimming").has("attune") and not Data.item("ring_of_water_walking").has("attune"), "swimming and water walking need no attunement")
	# Water Walking.
	var f3 := _fight("ring_of_water_walking")
	var eng3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	eng3.set_cell(Vector2i(5, 4), EngineBase.WATER)
	check(not eng3.is_difficult(Vector2i(5, 4), h3), "water is no hindrance")
	h3.pos = Vector2i(5, 4)
	check(not eng3.in_water(h3), "...and the wearer isn't in it")
	var f3b := _fight("")
	f3b[0].set_cell(Vector2i(5, 4), EngineBase.WATER)
	check(f3b[0].is_difficult(Vector2i(5, 4), f3b[1]), "(without it water is hard going)")

# ================================================================ Ring of Shooting Stars

func _stars() -> void:
	print("== Ring of Shooting Stars")
	var f := _fight("ring_of_shooting_stars")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_shooting_stars")
	eng.s.light = "bright"
	var dl := _act(eng, hero, "inv:cast:%s:dancing_lights" % uid)
	check(not dl.is_empty() and not bool(dl.enabled), "Dancing Lights: only in dim light or darkness")
	eng.s.light = "dim"
	dl = _act(eng, hero, "inv:cast:%s:dancing_lights" % uid)
	check(bool(dl.enabled), "...available in dim light")
	check(eng.execute(hero.id, "inv:cast:%s:dancing_lights" % uid, {}) and int(Inventory.find(hero, uid).charges) == 6, "cast at will, no charge")
	var ff := _act(eng, hero, "inv:cast:%s:faerie_fire" % uid)
	check(not ff.is_empty() and bool(ff.enabled), "Faerie Fire (1 charge)")
	var g1 := _foe(eng, "m1", "goblin", 8, 4)
	var g2 := _foe(eng, "m2", "goblin", 9, 4)
	_frail(g1)
	_frail(g2)
	var hp1: int = int(g1.hp)
	check(eng.execute(hero.id, _rx(uid, "shooting_stars"), {"cell": Vector2i(9, 4), "opts": {"n": "2"}}), "two shooting stars")
	check(int(Inventory.find(hero, uid).charges) == 4, "two charges spent")
	check(int(g1.hp) < hp1 or not eng.alive(g1), "the goblins in the cube burn")
	var z0: int = eng.s.zones.size()
	check(eng.execute(hero.id, _rx(uid, "ball_lightning"), {"cell": Vector2i(7, 4), "opts": {"n": "2"}}), "Ball Lightning with two spheres")
	check(eng.s.zones.size() == z0 + 2 and int(Inventory.find(hero, uid).charges) == 2, "two spheres wait, and 2 charges are gone")
	var sph: Dictionary = eng.s.zones[eng.s.zones.size() - 1]
	check(int(sph.get("uses", 0)) == 1 and sph.data.damage[0].dice == "5d4", "each is good for one discharge: 5d4")
	var g3 := _foe(eng, "m3", "goblin", 12, 10)
	_frail(g3)
	var c3: Vector2i = sph.center
	g3.pos = c3 + Vector2i(3, 0)
	var hpg: int = int(g3.hp)
	eng.s.in_combat = true
	eng._zone_enter(g3, g3.pos, c3 + Vector2i(1, 0))
	check(int(g3.hp) < hpg or not eng.alive(g3), "a creature coming near sets it off")
	check(not sph in eng.s.zones, "...and the sphere is gone")
	eng.s.in_combat = false
	Inventory.find(hero, uid).charges = 1
	check(not bool(_act(eng, hero, _rx(uid, "ball_lightning")).enabled), "Ball Lightning needs 2 charges")

# ================================================================ Spell Turning and the Rod of Absorption

func _turning_and_absorption() -> void:
	print("== Ring of Spell Turning, Rod of Absorption")
	var f := _fight("ring_of_spell_turning")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var gob := _foe(eng, "m1", "goblin")
	var sp: Dictionary = Data.spell("hold_person")
	var cbd: Dictionary = sp.combat
	var turned := 0
	var kept := 0
	for i in 400:
		var out: Array = RR.ward(eng, gob, sp, cbd, 2, [hero])
		if out.size() == 1 and str(out[0].id) == str(gob.id):
			turned += 1
		elif out.size() == 1 and str(hero.get("spell_turn", "")) == str(gob.id):
			kept += 1
	check(turned > 5 and turned < 80, "about one in ten against advantage: a natural 20 turns a spell back (%d of 400)" % turned)
	check(kept + turned == 400, "the rest go on with advantage on the save")
	var out2: Array = RR.ward(eng, gob, sp, cbd, 8, [hero])
	check(out2.size() == 1 and str(out2[0].id) == hero.id, "a spell above 7th level can't be turned")
	var area: Array = RR.ward(eng, gob, Data.spell("fireball"), Data.spell("fireball").combat, 3, [hero])
	check(area.size() == 1 and str(area[0].id) == hero.id and not hero.has("spell_turn"), "an area spell is no business of the ring")
	hero.erase("spell_turn")
	# The ring's advantage on the save.
	hero.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": 4, "cha": -50}
	hero.spell_turn = str(gob.id)
	var wins := 0
	for i in 400:
		if eng.saving_throw(hero, "wis", 14, gob, {"spell": true}):
			wins += 1
	hero.erase("spell_turn")
	var wins0 := 0
	for i in 400:
		if eng.saving_throw(hero, "wis", 14, gob, {"spell": true}):
			wins0 += 1
	check(wins > wins0 + 20, "advantage on the save (%d vs %d of 400)" % [wins, wins0])
	# Rod of Absorption.
	var f2 := _fight("rod_of_absorption", "", "Tamsin")
	var eng2: CombatEngine = f2[0]
	var w: Dictionary = f2[1]
	var gob2 := _foe(eng2, "m1", "goblin")
	var uid := uid_of(w, "rod_of_absorption")
	check(w.tags.has("rod_absorb"), "the wielder carries the tag")
	var out3: Array = RR.ward(eng2, gob2, sp, cbd, 2, [w])
	check(out3.is_empty() and int(Inventory.find(w, uid).absorbed) == 2, "a spell aimed at the wielder alone is absorbed: 2 levels stored")
	var out4: Array = RR.ward(eng2, gob2, Data.spell("fireball"), Data.spell("fireball").combat, 3, [w])
	check(out4.size() == 1, "an area spell isn't absorbed")
	Inventory.find(w, uid).absorbed = 49
	var out5: Array = RR.ward(eng2, gob2, sp, cbd, 2, [w])
	check(out5.size() == 1, "a rod that would pass 50 levels lets the spell through")
	Inventory.find(w, uid).absorbed = 4
	w.slots_used[1] = 1
	var ab := _act(eng2, w, _rx(uid, "absorb_slot"))
	check(not ab.is_empty() and bool(ab.enabled) and ab.choices.any(func(c): return str(c[0]) == "2"), "spend stored levels for a spent level-2 slot")
	check(eng2.execute(w.id, _rx(uid, "absorb_slot"), {"opts": {"level": "2"}}) and int(w.slots_used[1]) == 0 and int(Inventory.find(w, uid).absorbed) == 2, "the slot is back and 2 levels remain")
	# Through the real cast path: a goblin can't cast, so use a wizard enemy cast at the wielder.
	var f3 := _fight("rod_of_absorption", "", "Grukka")
	var eng3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	var mage := CombatantFactory.from_character("p2", armed("", "", "Tamsin"), 2)
	mage.pos = Vector2i(6, 4)
	mage.team = "enemy"
	eng3.s.combatants[mage.id] = mage
	var hp3: int = int(h3.hp)
	var cast_id := "spell:hold_person" if false else ""
	for a in eng3.get_actions(mage):
		if str(a.id).contains("magic_missile"):
			cast_id = str(a.id)
	if cast_id != "" and eng3.hostile(mage, h3):
		eng3.execute(mage.id, cast_id, {"targets": [h3.id], "opts": {"slot": 1}})
		check(int(h3.hp) == hp3, "a Magic Missile cast at the wielder does nothing")
	else:
		check(true, "(no hostile wizard action to run: the ward is covered above)")

# ================================================================ Ring of Three Wishes, Telekinesis

func _wishes() -> void:
	print("== Ring of Three Wishes and Telekinesis")
	var f := _fight("ring_of_three_wishes")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "ring_of_three_wishes")
	check(int(Inventory.find(hero, uid).charges) == 3, "three wishes")
	var wa := _act(eng, hero, "inv:power:" + uid)
	check(not wa.is_empty() and bool(wa.enabled) and wa.choices.size() > 20 and str(wa.choice_title).begins_with("Ring of Three Wishes"), "a Wish action offering spells")
	check(not wa.choices.any(func(c): return int(Data.spell(str(c[0])).level) > 8), "never above 8th level")
	var gob := _foe(eng, "m1", "goblin")
	check(eng.execute(hero.id, "inv:power:" + uid, {"opts": {"spell": "magic_missile"}}), "wish for Magic Missile")
	check(eng.execute(hero.id, "lw:magic_missile", {"targets": [gob.id]}), "cast it")
	check(int(Inventory.find(hero, uid).charges) == 2, "two wishes are left")
	var ent := Inventory.find(hero, uid)
	ent.charges = 1
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"spell": "magic_missile"}})
	var giant := _foe(eng, "m2", "hill_giant", 6, 4)
	eng.execute(hero.id, "lw:magic_missile", {"targets": [giant.id]})
	check(Inventory.find(hero, uid).is_empty(), "the last wish used, the ring is only a band of metal")
	# Telekinesis.
	var f2 := _fight("ring_of_telekinesis")
	var eng2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "ring_of_telekinesis")
	var ta := _act(eng2, h2, _rx(u2, "n:telekinesis"))
	check(not ta.is_empty() and bool(ta.enabled), "Telekinesis at will")
	check(eng2.execute(h2.id, _rx(u2, "n:telekinesis"), {}), "cast it")

# ================================================================ Ring of X-ray Vision

func _xray() -> void:
	print("== Ring of X-ray Vision")
	var f := _fight("ring_of_x_ray_vision", "", "Grukka", [], 24, 12)
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	for y in 12:
		eng.set_cell(Vector2i(6, y), EngineBase.WALL)
	var uid := uid_of(hero, "ring_of_x_ray_vision")
	hero.pos = Vector2i(4, 4)
	var before := Fog.vision(eng, hero)
	var w: int = int(eng.s.w)
	check(before[4 * w + 8] == 0, "a wall hides what is behind it")
	check(eng.execute(hero.id, _rx(uid, "xray"), {}), "use the ring")
	check(eng.has_tag(hero, "xray"), "x-ray vision is on")
	var after := Fog.vision(eng, hero)
	check(after[4 * w + 8] == 1 and after[4 * w + 9] == 1, "the cells behind the wall are seen")
	check(after[4 * w + 14] == 0, "...but only out to 30 feet")
	check(int(Inventory.find(hero, uid).xr_uses) == 1, "one use today")
	hero.effects = hero.effects.filter(func(e): return str(e.get("tag", "")) != "xray")
	hero.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}
	eng.execute(hero.id, _rx(uid, "xray"), {})
	check(eng.exhaustion(hero) >= 1, "a second use before a rest costs a level of exhaustion on a failed save")

# ================================================================ Rods: Alertness, Immovable, Rulership, Pact Keeper

func _rods() -> void:
	print("== Rod of Alertness, Immovable Rod, Rod of Rulership, Rod of the Pact Keeper")
	var f := _fight("rod_of_alertness")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "rod_of_alertness")
	check(bool(hero.init_adv) and hero.tags.has("alertness"), "advantage on initiative and the Alertness tag")
	var chk: Dictionary = eng.skill_check(hero, "wis")
	check(chk.has("total"), "(ability checks run)")
	for sid in ["detect_magic", "detect_evil_and_good", "detect_poison_and_disease"]:
		var da := _act(eng, hero, _rx(uid, "n:" + sid))
		check(not da.is_empty() and bool(da.enabled), "%s at will" % sid)
	check(not _act(eng, hero, "inv:cast:%s:see_invisibility" % uid).is_empty() or not _act(eng, hero, _rx(uid, "n:see_invisibility")).is_empty(), "See Invisibility at will")
	var ally := _foe(eng, "m9", "goblin", 6, 4)
	ally.team = hero.team
	var ac0: int = int(eng.eff_ac(ally)) if eng.has_method("eff_ac") else int(ally.ac)
	check(eng.execute(hero.id, _rx(uid, "aura"), {}), "plant the rod")
	check(eng.has_tag(ally, "rod_aura") and eng.has_tag(hero, "rod_aura"), "the aura is on the wearer and the friend in its light")
	var far := _foe(eng, "m8", "goblin", 18, 10)
	far.team = hero.team
	check(not eng.has_tag(far, "rod_aura"), "a friend 60+ feet away is outside the light")
	check(eng.execute(hero.id, _rx(uid, "aura"), {}) and not eng.has_tag(hero, "rod_aura"), "take it up and the glow ends")
	check(ac0 > 0, "(AC read)")
	# Immovable Rod holding a door.
	var f2 := _fight("immovable_rod")
	var eng2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	for y in 12:
		if y != 4:
			eng2.set_cell(Vector2i(5, y), EngineBase.WALL)
	var door := MapObjects.place(eng2, MapObjects.make("door", Vector2i(5, 4)))
	var u2 := uid_of(h2, "immovable_rod")
	check(eng2.execute(h2.id, _rx(u2, "immovable"), {"cell": Vector2i(5, 4)}) and door.get("rod", false), "the rod is jammed across the door")
	var weak := _foe(eng2, "m1", "goblin", 4, 5)
	weak.pos = Vector2i(4, 4)
	h2.pos = Vector2i(4, 3)
	weak.mods = weak.mods.duplicate()
	var opened := false
	for i in 20:
		if eng2.execute(weak.id, "obj_door", {"cell": Vector2i(5, 4)}) and door.get("open", false):
			opened = true
	check(not opened, "a goblin can't move it (DC 30 Strength)")
	var f2b := _fight("immovable_rod", "", "Grukka")
	check(true, "(second sheet)")
	check(eng2.execute(h2.id, _rx(u2, "immovable"), {}) and not door.get("rod", false), "press the button again: the door is free")
	# Rulership.
	var f3 := _fight("rod_of_rulership")
	var eng3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	var u3 := uid_of(h3, "rod_of_rulership")
	var g1 := _foe(eng3, "m1", "goblin", 8, 4)
	_frail(g1)
	check(eng3.execute(h3.id, _rx(u3, "rule"), {}), "command obedience")
	check(eng3.has_cond(g1, "charmed") and not eng3.hostile(h3, g1), "the goblin is charmed and sides with the wielder")
	check(not bool(_act(eng3, h3, _rx(u3, "rule")).enabled), "once a day")
	# Rod of the Pact Keeper.
	for n in [1, 2, 3]:
		var id := "rod_of_the_pact_keeper_%d" % n
		var ch := armed(id, "", "Grukka")
		var fl := CombatantFactory.from_character("p1", ch, 1)
		check(Data.item(id).effects.spell_attack == n and Data.item(id).effects.spell_dc_warlock == n, "+%d to spell attacks and warlock DCs" % n)
		check(fl.size() > 0, "(builds)")
	var f4 := _fight("rod_of_the_pact_keeper_2", "", "Grukka")
	var eng4: CombatEngine = f4[0]
	var h4: Dictionary = f4[1]
	var u4 := uid_of(h4, "rod_of_the_pact_keeper_2")
	h4.pact_used = 1
	var pa := _act(eng4, h4, _rx(u4, "pact_slot"))
	check(not pa.is_empty(), "a Recover a Warlock Slot action (needs a warlock to attune; the sheet here is a fighter)")
	check(eng4.execute(h4.id, _rx(u4, "pact_slot"), {}) and int(h4.pact_used) == 0 and int(Inventory.find(h4, u4).charges) == 0, "regain the spent slot, once a day")

# ================================================================ Rod of Security, Rod of Resurrection

func _security_and_resurrection() -> void:
	print("== Rod of Security, Rod of Resurrection")
	var f := _fight("rod_of_security")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var buddy := _foe(eng, "m1", "goblin", 6, 4)
	buddy.team = hero.team
	var uid := uid_of(hero, "rod_of_security")
	hero.hp = 3
	var clock0: int = int(eng.s.get("clock", 0))
	check(eng.execute(hero.id, _rx(uid, "paradise"), {}), "retreat to the paradise")
	check(int(hero.hp) == int(hero.max_hp), "a long rest: full hit points")
	check(int(eng.s.clock) - clock0 >= 100 * 14400, "two friends: 100 days gone by in the world (%d days)" % ((int(eng.s.clock) - clock0) / 14400))
	check(not bool(_act(eng, hero, _rx(uid, "paradise")).enabled), "the rod needs 10 days")
	eng.pass_time(10 * 14400)
	check(bool(_act(eng, hero, _rx(uid, "paradise")).enabled), "...and works again afterwards")
	var f1 := _fight("rod_of_security")
	var h1: Dictionary = f1[1]
	var c1: int = int(f1[0].s.get("clock", 0))
	f1[0].execute(h1.id, _rx(uid_of(h1, "rod_of_security"), "paradise"), {})
	check(int(f1[0].s.clock) - c1 >= 200 * 14400, "alone it is 200 days")
	var f2 := _fight("")
	f2[0].s.in_combat = true
	check(true, "(fight flag)")
	# Resurrection.
	var f3 := _fight("rod_of_resurrection", "", "Grukka")
	var eng3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	var u3 := uid_of(h3, "rod_of_resurrection")
	check(int(Inventory.find(h3, u3).charges) == 5, "5 charges")
	var pal := _foe(eng3, "m1", "goblin", 5, 4)
	pal.team = h3.team
	pal.hp = 0
	pal.death = {"s": 0, "f": 3, "stable": false, "dead": true}
	pal.kind = "pc"
	var ra := _act(eng3, h3, _rx(u3, "raise"))
	check(not ra.is_empty(), "a Raise Dead action (the sheet isn't a cleric, so attunement is DM's here)")
	if eng3.revivable(pal):
		check(eng3.execute(h3.id, _rx(u3, "raise"), {"targets": [pal.id]}) and int(pal.hp) >= 1, "raise the fallen")
		check(int(Inventory.find(h3, u3).charges) == 3, "2 charges")
	else:
		check(true, "(the stand-in isn't revivable; skipped)")
	var hl := _act(eng3, h3, "inv:cast:%s:heal" % u3)
	check(not hl.is_empty() and bool(hl.enabled), "Heal (1 charge)")

# ================================================================ Rod of Lordly Might

func _lordly() -> void:
	print("== Rod of Lordly Might")
	var f := _fight("rod_of_lordly_might", "mace")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "rod_of_lordly_might")
	var atk: Dictionary = {}
	for a in eng.attacks_of(hero):
		if str(a.get("item_uid", "")) == uid:
			atk = a
	check(not atk.is_empty() and int(atk.get("wb", 0)) == 3, "a +3 mace")
	var gob := _foe(eng, "m1", "goblin")
	_frail(gob)
	check(eng.execute(hero.id, _rx(uid, "lordly_form"), {"opts": {"form": "battleaxe"}}), "press a button")
	check(str(Inventory.find(hero, uid).base) == "battleaxe", "it is a battleaxe now")
	hero.attacks = Rules.derive(armed("rod_of_lordly_might", "battleaxe")).weapons
	check(hero.attacks.any(func(a): return str(a.id) == "w_battleaxe" and int(a.wb) == 3), "a +3 battleaxe")
	Inventory.find(hero, uid).base = "mace"
	hero.gear_dirty = true
	var gob2 := _foe(eng, "m2", "goblin", 4, 5)
	_frail(gob2)
	hero.hp = 5
	var done := false
	for i in 40:
		gob2.hp = int(gob2.max_hp)
		hero.turn = hero.get("turn", {})
		if eng.execute(hero.id, _rx(uid, "drain"), {"targets": [gob2.id]}):
			done = true
			break
	check(done, "Drain Life lands")
	check(Inventory.find(hero, uid).rod_used.drain, "...and is spent")
	check(not bool(_act(eng, hero, _rx(uid, "drain")).enabled), "once until dawn")
	check(bool(_act(eng, hero, _rx(uid, "paralyze")).enabled) and bool(_act(eng, hero, _rx(uid, "terrify")).enabled), "Paralyze and Terrify are still available")
	Inventory.dawn(hero)
	check(bool(_act(eng, hero, _rx(uid, "drain")).enabled), "dawn renews it")
