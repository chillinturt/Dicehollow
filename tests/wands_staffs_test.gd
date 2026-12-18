extends Node
## Wands and staffs (armory chat 10): every DMG wand and staff, the Wand of Wonder's d100 table, last charges,
## Retributive Strike, the Staff of the Magi's absorption, the Staff of Charming, the Python and the Adder.
## Run: Godot --headless --path . res://tests/wands_staffs_test.tscn   (exit code 1 on failure)

const WS := preload("res://scripts/core/wands_staffs.gd")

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

## A sheet holding only `id`, equipped and attuned.
func armed(id: String, who := "Tamsin") -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	if id != "":
		Inventory.add(ch, id, 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(item: String, who := "Tamsin", w := 30, h := 20) -> Array:
	var state := EngineBase.new_state(w, h)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(item, who), 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _frail(m: Dictionary) -> void:
	m.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}

func _tough(m: Dictionary) -> void:
	m.save_bonus = {"str": 50, "dex": 50, "con": 50, "int": 50, "wis": 50, "cha": 50}

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _ws(uid: String, kind: String) -> String:
	return "inv:ws:%s:%s" % [uid, kind]

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _chg(c: Dictionary, uid: String) -> int:
	return int(Inventory.find(c, uid).get("charges", -1))

func _ready() -> void:
	_data()
	_charges_and_dawn()
	_last_charges()
	_wands()
	_binding()
	_detection_and_secrets()
	_wonder()
	_war_mage()
	_staff_spells()
	_power_and_striking()
	_thunder_and_withering()
	_retributive()
	_magi()
	_charming()
	_python_and_adder()
	_swarm_and_woodlands()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

const WANDS := ["wand_of_binding", "wand_of_enemy_detection", "wand_of_fear", "wand_of_fireballs", "wand_of_lightning_bolts", "wand_of_magic_detection",
	"wand_of_magic_missiles", "wand_of_paralysis", "wand_of_polymorph", "wand_of_secrets", "wand_of_web", "wand_of_wonder", "wand_of_the_war_mage_1",
	"wand_of_the_war_mage_2", "wand_of_the_war_mage_3"]
const STAFFS := ["staff_of_charming", "staff_of_fire", "staff_of_frost", "staff_of_healing", "staff_of_power", "staff_of_striking", "staff_of_swarming_insects",
	"staff_of_the_magi", "staff_of_the_python", "staff_of_the_adder", "staff_of_thunder_and_lightning", "staff_of_withering", "staff_of_the_woodlands"]

func _data() -> void:
	print("== data")
	for id in WANDS + STAFFS:
		check(not Data.item(id).is_empty(), "item exists: " + id)
	var bad := 0
	for id in WANDS + STAFFS + ["rod_of_resurrection"]:
		var fx: Dictionary = Data.item(id).get("effects", {})
		var all: Array = fx.get("casts", []).duplicate()
		if fx.get("cast", null) is Dictionary:
			all.append(fx.cast)
		for cs in all:
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
				print("    missing spell ", cs.spell, " on ", id)
		if Data.item(id).has("charges") and Data.item(id).has("recharge"):
			if str(Data.item(id).recharge) != "full" and Dice.roll(str(Data.item(id).recharge)).total <= 0:
				bad += 1
	check(bad == 0, "every spell the wands and staffs cast exists, and every recharge rolls")
	check(not Data.monster("rhinoceros").is_empty() and not Data.monster("elephant").is_empty() and not Data.monster("rat").is_empty(), "Wand of Wonder's animals exist")
	check(not Data.monster("giant_constrictor_snake").is_empty(), "the Python's snake exists")
	check(WS.last_kind(Data.item("wand_of_web")) == "ash" and WS.last_kind(Data.item("ring_of_animal_influence")) == "none", "wands crumble, rings don't")
	check(str(Data.item("staff_of_healing").attune) == "bard|cleric|druid", "Staff of Healing: bards, clerics, druids")
	var e := {"id": "staff_of_power", "uid": "x1"}
	check(Inventory.attune_problem({"inventory": []}, e, {"class_levels": {"wizard": 5}}) == "", "a wizard can attune to the Staff of Power")
	check(Inventory.attune_problem({"inventory": []}, e, {"class_levels": {"cleric": 5}}) != "", "...a cleric can't")

# ================================================================ charges and dawn

func _charges_and_dawn() -> void:
	print("== charges and dawn")
	var f := _fight("wand_of_lightning_bolts")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "wand_of_lightning_bolts")
	var a := _act(eng, hero, "inv:cast:" + uid)
	check(not a.is_empty() and bool(a.enabled), "Lightning Bolt from the wand")
	check(a.slots == [3, 4, 5, 6, 7, 8, 9], "each extra charge raises it a level (7 charges: up to 9th)")
	var g := _foe(eng, "m1", "ogre", 9, 8)
	_frail(g)
	var hp0: int = int(g.hp)
	check(eng.execute(hero.id, "inv:cast:" + uid, {"cell": Vector2i(10, 8), "slot": 5}), "cast at 5th level")
	check(_chg(hero, uid) == 4, "3 charges spent")
	check(int(g.hp) < hp0, "the ogre is struck")
	# Dawn: 1d6 + 1 back, never past 7.
	var ok := true
	for i in 40:
		Inventory.find(hero, uid).charges = 0
		Inventory.dawn(hero)
		var n := _chg(hero, uid)
		if n < 2 or n > 7:
			ok = false
	check(ok, "dawn brings back 1d6 + 1 charges (2-7)")
	Inventory.find(hero, uid).charges = 6
	Inventory.dawn(hero)
	check(_chg(hero, uid) == 7, "...never more than 7")
	var f2 := _fight("staff_of_power")
	var hero2: Dictionary = f2[1]
	var u2 := uid_of(hero2, "staff_of_power")
	var lo := 99
	var hi := 0
	for i in 60:
		Inventory.find(hero2, u2).charges = 0
		Inventory.dawn(hero2)
		lo = mini(lo, _chg(hero2, u2))
		hi = maxi(hi, _chg(hero2, u2))
	check(lo >= 6 and hi <= 20 and hi > lo, "Staff of Power: 2d8 + 4 a dawn (%d-%d)" % [lo, hi])

# ================================================================ last charges

func _last_charges() -> void:
	print("== the last charge")
	var f := _fight("wand_of_web")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "wand_of_web")
	Inventory.find(hero, uid).charges = 1
	WS.last_next = 2
	eng.execute(hero.id, "inv:cast:" + uid, {"cell": Vector2i(10, 8)})
	check(not Inventory.find(hero, uid).is_empty() and _chg(hero, uid) == 0, "a wand survives its last charge on a 2")
	Inventory.find(hero, uid).charges = 1
	WS.last_next = 1
	eng.end_concentration(hero, true)
	eng.execute(hero.id, "inv:cast:" + uid, {"cell": Vector2i(10, 8)})
	check(Inventory.find(hero, uid).is_empty() and _log_has(eng, "crumbles to ash"), "...and crumbles to ash on a 1")
	# Staff of Charming: a plain quarterstaff on a 1.
	var f2 := _fight("staff_of_charming", "Brannoc")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_charming")
	Inventory.find(h2, u2).charges = 1
	WS.last_next = 1
	WS.spend(e2, h2, Inventory.find(h2, u2), 1)
	check(uid_of(h2, "staff_of_charming") == "" and uid_of(h2, "quarterstaff") != "", "Staff of Charming: a plain quarterstaff is left")
	# Staff of Fire: destroyed.
	var f3 := _fight("staff_of_fire")
	var h3: Dictionary = f3[1]
	var u3 := uid_of(h3, "staff_of_fire")
	Inventory.find(h3, u3).charges = 1
	WS.last_next = 1
	WS.spend(f3[0], h3, Inventory.find(h3, u3), 1)
	check(Inventory.find(h3, u3).is_empty() and uid_of(h3, "quarterstaff") == "" and _log_has(f3[0], "cinders"), "Staff of Fire: burnt to cinders")
	# Staff of Power: 1 = only the +2; 20 = 1d8 + 2 back.
	var f4 := _fight("staff_of_power")
	var e4: CombatEngine = f4[0]
	var h4: Dictionary = f4[1]
	var u4 := uid_of(h4, "staff_of_power")
	var st: Dictionary = Inventory.find(h4, u4)
	st.charges = 1
	WS.last_next = 20
	WS.spend(e4, h4, st, 1)
	check(_chg(h4, u4) >= 3 and _chg(h4, u4) <= 10, "Staff of Power: a 20 brings back 1d8 + 2")
	st.charges = 1
	WS.last_next = 1
	WS.spend(e4, h4, st, 1)
	check(st.get("drained", false) and Inventory.effects(st) == {"bonus": 2}, "...a 1 leaves only the +2")
	check(not eng.get_actions(h4).any(func(x): return str(x.id).begins_with("inv:cast:" + u4)), "...no spells any more")
	# Staff of the Magi: a 20 brings back 1d12 + 1.
	var f5 := _fight("staff_of_the_magi")
	var h5: Dictionary = f5[1]
	var u5 := uid_of(h5, "staff_of_the_magi")
	Inventory.find(h5, u5).charges = 1
	WS.last_next = 20
	WS.spend(f5[0], h5, Inventory.find(h5, u5), 1)
	check(_chg(h5, u5) >= 2 and _chg(h5, u5) <= 13, "Staff of the Magi: a 20 brings back 1d12 + 1")
	# A ring doesn't crumble any more (the DMG gives rings nothing of the kind).
	var f6 := _fight("ring_of_animal_influence")
	var e6: CombatEngine = f6[0]
	var h6: Dictionary = f6[1]
	var u6 := uid_of(h6, "ring_of_animal_influence")
	Inventory.find(h6, u6).charges = 1
	WS.last_next = 1
	e6.execute(h6.id, "inv:rx:%s:n:speak_with_animals" % u6, {})
	check(not Inventory.find(h6, u6).is_empty(), "a Ring of Animal Influence survives its last charge")
	WS.last_next = 0
	# Rod of Resurrection: may vanish.
	var f7 := _fight("rod_of_resurrection", "Brannoc")
	var e7: CombatEngine = f7[0]
	var h7: Dictionary = f7[1]
	var u7 := uid_of(h7, "rod_of_resurrection")
	var friend := CombatantFactory.from_character("p2", premade("Grukka"), 2)
	friend.pos = Vector2i(5, 8)
	friend.team = h7.team
	e7.s.combatants[friend.id] = friend
	friend.hp = 0
	friend.death = {"s": 0, "f": 3, "stable": false, "dead": true}
	Inventory.find(h7, u7).charges = 2
	WS.last_next = 1
	check(e7.execute(h7.id, "inv:rx:%s:raise" % u7, {"targets": [friend.id]}), "Rod of Resurrection raises a friend with its last charges")
	check(Inventory.find(h7, u7).is_empty() and _log_has(e7, "flash of light"), "...and on a 1 it vanishes")

# ================================================================ wands

func _wands() -> void:
	print("== wands")
	var f := _fight("wand_of_paralysis")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "wand_of_paralysis")
	var g := _foe(eng, "m1", "goblin", 10, 8)
	_frail(g)
	check(bool(_act(eng, hero, _ws(uid, "paralysis_ray")).enabled), "Paralysis Ray on the hotbar")
	check(eng.execute(hero.id, _ws(uid, "paralysis_ray"), {"targets": [g.id]}) and eng.has_cond(g, "paralyzed"), "the goblin is paralyzed")
	check(_chg(hero, uid) == 6, "1 charge")
	var far := _foe(eng, "m9", "goblin", 25, 8)
	check(not eng.execute(hero.id, _ws(uid, "paralysis_ray"), {"targets": [far.id]}), "not past 60 feet")
	# Fear: a 60-foot cone.
	var f2 := _fight("wand_of_fear")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "wand_of_fear")
	var a := _foe(e2, "m1", "goblin", 8, 8)
	var b := _foe(e2, "m2", "goblin", 12, 9)
	var behind := _foe(e2, "m3", "goblin", 1, 8)
	for m in [a, b, behind]:
		_frail(m)
	check(e2.execute(h2.id, _ws(u2, "fear_cone"), {"cell": Vector2i(14, 8)}), "a cone of fear")
	check(e2.has_cond(a, "frightened") and e2.has_cond(b, "frightened") and not e2.has_cond(behind, "frightened"), "the two in the cone are frightened, the one behind isn't")
	check(_chg(h2, u2) == 5, "2 charges")
	Inventory.find(h2, u2).charges = 1
	check(not bool(_act(e2, h2, _ws(u2, "fear_cone")).enabled), "the cone needs 2 charges")
	check(bool(_act(e2, h2, "inv:cast:%s:command" % u2).enabled), "command for 1 charge")
	# Polymorph and Magic Detection.
	var f3 := _fight("wand_of_polymorph")
	var h3: Dictionary = f3[1]
	var u3 := uid_of(h3, "wand_of_polymorph")
	var pa := _act(f3[0], h3, "inv:cast:%s:polymorph" % u3)
	check(not pa.is_empty() and int(pa.dc) == 15, "Wand of Polymorph: polymorph, DC 15")
	var f4 := _fight("wand_of_magic_detection")
	var e4: CombatEngine = f4[0]
	var h4: Dictionary = f4[1]
	var u4 := uid_of(h4, "wand_of_magic_detection")
	check(not _act(e4, h4, "inv:rx:%s:n:detect_magic" % u4).is_empty(), "Wand of Magic Detection: detect magic on the hotbar")
	check(e4.execute(h4.id, "inv:rx:%s:n:detect_magic" % u4, {}) and _chg(h4, u4) == 2, "...1 of its 3 charges")

func _binding() -> void:
	print("== Wand of Binding")
	var f := _fight("wand_of_binding")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "wand_of_binding")
	var hp := _act(eng, hero, "inv:cast:%s:hold_person" % uid)
	check(not hp.is_empty() and int(hp.dc) == 17 and int(hp.item_cost) == 2, "hold person: DC 17, 2 charges")
	var hm := _act(eng, hero, "inv:cast:%s:hold_monster" % uid)
	check(not hm.is_empty() and int(hm.item_cost) == 5, "hold monster: 5 charges")
	var bandit := _foe(eng, "m1", "bandit", 6, 8)
	_frail(bandit)
	check(eng.execute(hero.id, "inv:cast:%s:hold_person" % uid, {"targets": [bandit.id]}) and eng.has_cond(bandit, "paralyzed"), "the bandit is held")
	check(_chg(hero, uid) == 5, "...for 2 charges")
	# Assisted escape: advantage on a save against being paralyzed.
	eng.s.in_combat = true
	hero.turn = {"reaction": true}
	var before := _chg(hero, uid)
	var ogre := _foe(eng, "m2", "ogre", 7, 8)
	eng.saving_throw(hero, "str", 15, ogre, {"magic": true, "cond": "paralyzed"})
	check(_chg(hero, uid) == before - 1 and _log_has(eng, "(adv)"), "a save against paralysis: reaction + 1 charge for advantage")
	eng.s.in_combat = false
	# Escaping a grapple.
	eng.add_effect(hero, {"name": "Grappled", "cond": "grappled", "src": ogre.id, "escape_dc": 1, "rounds": 99, "tick_cid": "none"})
	var esc := _act(eng, hero, _ws(uid, "binding_escape"))
	check(not esc.is_empty(), "grappled: Assisted Escape shows")
	var b2 := _chg(hero, uid)
	check(eng.execute(hero.id, _ws(uid, "binding_escape"), {}) and _chg(hero, uid) == b2 - 1, "...it spends a charge on the escape")
	check(not eng.has_cond(hero, "grappled"), "...and breaks free")

func _detection_and_secrets() -> void:
	print("== Enemy Detection and Secrets")
	var f := _fight("wand_of_enemy_detection")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "wand_of_enemy_detection")
	var g := _foe(eng, "m1", "goblin", 4, 2)
	g.hidden = true
	check(eng.execute(hero.id, _ws(uid, "enemy_detect"), {}) and _log_has(eng, "tugs north"), "the wand tugs north toward a hidden goblin")
	check(eng.has_tag(hero, "enemy_sense") and _chg(hero, uid) == 6, "for a minute, 1 charge")
	check(WS.compass(Vector2i(0, 0), Vector2i(3, 3)) == "south-east" and WS.compass(Vector2i(0, 0), Vector2i(-4, 0)) == "west", "compass words")
	var f2 := _fight("wand_of_secrets")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "wand_of_secrets")
	var tr: Dictionary = MapObjects.place(e2, MapObjects.make("trap", Vector2i(8, 8)))
	var far: Dictionary = MapObjects.place(e2, MapObjects.make("trap", Vector2i(25, 8)))
	check(MapObjects.hidden(tr), "a hidden trap 20 feet away")
	check(e2.execute(h2.id, _ws(u2, "secrets"), {}) and not MapObjects.hidden(tr) and MapObjects.hidden(far), "the wand points at it and it's found; the far one stays hidden")
	check(_chg(h2, u2) == 2, "1 of 3 charges")

# ================================================================ Wand of Wonder

func _wonder_fight() -> Array:
	var f := _fight("wand_of_wonder")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var g := _foe(eng, "m1", "ogre", 14, 8)
	_frail(g)
	g.hp = 500
	g.max_hp = 500
	return [eng, hero, g, uid_of(hero, "wand_of_wonder")]

func _wave(roll: int, at_creature := true, cell := Vector2i(14, 8)) -> Array:
	var w := _wonder_fight()
	var eng: CombatEngine = w[0]
	var hero: Dictionary = w[1]
	var g: Dictionary = w[2]
	WS.wonder_next = roll
	var params := {"cell": cell}
	if at_creature:
		params.targets = [g.id]
	var ok := eng.execute(hero.id, _ws(str(w[3]), "wonder"), params)
	if not ok:
		print("    (wonder %d did not run)" % roll)
	return w

func _wonder() -> void:
	print("== Wand of Wonder")
	var w := _wave(3)
	check(w[2].effects.any(func(x): return str(x.get("name", "")) == "Slowed"), "01-05: slow")
	check(_chg(w[1], w[3]) == 6, "...1 charge")
	w = _wave(8)
	check(w[2].effects.any(func(x): return str(x.get("name", "")).contains("Outlined")), "06-10: faerie fire")
	w = _wave(12)
	check(w[0].has_cond(w[1], "stunned"), "11-15: the wielder is stunned")
	w = _wave(18)
	check(w[0].s.zones.any(func(z): return str(z.get("spell", "")) == "gust_of_wind") or _log_has(w[0], "Gust of Wind"), "16-20: gust of wind")
	w = _wave(22, false, Vector2i(14, 2))
	check(int(w[1].hp) < int(w[1].max_hp), "21-25 at a point: psychic backlash")
	w = _wave(23)
	check(_log_has(w[0], "detect thoughts"), "21-25 at a creature: detect thoughts")
	w = _wave(28)
	check(w[0].s.zones.any(func(z): return str(z.get("spell", "")) == "stinking_cloud"), "26-30: stinking cloud")
	w = _wave(32)
	check(w[0].s.zones.any(func(z): return str(z.get("name", "")) == "Heavy rain" and int(z.rounds) == 1), "31-33: heavy rain until the next turn")
	w = _wave(35)
	check(w[0].all_combatants().any(func(o): return o.get("wild", false) and str(o.team) == "wild"), "34-36: an animal appears, no one's friend")
	w = _wave(40)
	check(int(w[2].hp) < 500, "37-46: lightning bolt")
	w = _wave(48)
	check(w[0].s.zones.any(func(z): return str(z.get("name", "")) == "Butterflies" and str(z.data.get("obscure", "")) == "fog"), "47-49: butterflies heavily obscure")
	w = _wave(51)
	check(w[2].effects.any(func(x): return str(x.get("name", "")).begins_with("Enlarged")), "50-53: the target grows")
	w = _wave(52, false, Vector2i(14, 2))
	check(w[1].effects.any(func(x): return str(x.get("name", "")).begins_with("Enlarged")), "...at a point, the wielder grows")
	w = _wave(56)
	check(w[0].s.zones.any(func(z): return str(z.get("data", {}).get("obscure", "")) == "darkness"), "54-58: darkness")
	w = _wave(60)
	check(_log_has(w[0], "Grass sprouts"), "59-62: grass")
	w = _wave(64)
	check(_log_has(w[0], "Ethereal Plane"), "63-65: an object vanishes into the Ethereal")
	w = _wave(67)
	check(w[1].effects.any(func(x): return str(x.get("name", "")).begins_with("Reduced")), "66-69: the wielder shrinks")
	w = _wave(75)
	check(int(w[2].hp) < 500, "70-79: fireball")
	w = _wave(82)
	check(w[0].has_cond(w[1], "invisible"), "80-84: the wielder turns invisible")
	w = _wave(86)
	check(w[2].effects.any(func(x): return str(x.get("name", "")) == "Sprouting leaves"), "85-87: leaves")
	w = _wave(89, false, Vector2i(9, 8))
	var piles: Array = MapObjects.list(w[0].s).filter(func(o): return str(o.k) == "pile")
	check(not piles.is_empty() and int(piles[0].loot.gp) >= 10, "88-90: a stream of gems scatters %d gp" % (int(piles[0].loot.gp) if not piles.is_empty() else 0))
	var wg := _wonder_fight()
	wg[2].pos = Vector2i(7, 8)
	WS.wonder_next = 89
	wg[0].execute(wg[1].id, _ws(str(wg[3]), "wonder"), {"cell": Vector2i(9, 8)})
	check(int(wg[2].hp) < 500, "...and the gems hurt a creature in the line")
	w = _wave(93)
	check(_log_has(w[0], "shimmering"), "91-95: shimmering light")
	var w2 := _wonder_fight()
	w2[2].pos = Vector2i(8, 8)
	_frail(w2[2])
	_tough(w2[1])
	WS.wonder_next = 94
	w2[0].execute(w2[1].id, _ws(str(w2[3]), "wonder"), {"cell": w2[2].pos, "targets": [w2[2].id]})
	check(w2[0].has_cond(w2[2], "blinded") and not w2[0].has_cond(w2[1], "blinded"), "...blinds a creature within 30 feet that fails")
	w = _wave(97)
	check(w[2].effects.any(func(x): return str(x.get("name", "")) == "Bright blue skin"), "96-97: blue skin")
	w = _wave(99)
	check(w[0].has_cond(w[2], "petrified"), "98-100: a creature failing by 5 or more is petrified")
	if not w[0].has_cond(w[2], "petrified"):
		for l in w[0].s.log.slice(-6):
			print("    | ", l)
	var w3 := _wonder_fight()
	w3[2].save_bonus = {"con": -2}
	var hits := 0
	for i in 40:
		w3[2].effects = []
		w3[2].save_bonus = {"con": -1}
		WS.wonder_next = 100
		Inventory.find(w3[1], w3[3]).charges = 7
		w3[0].execute(w3[1].id, _ws(str(w3[3]), "wonder"), {"cell": w3[2].pos, "targets": [w3[2].id]})
		if w3[2].effects.any(func(x): return str(x.get("tag", "")) == "turning_to_stone"):
			hits += 1
			var x: Dictionary = w3[2].effects.filter(func(x): return str(x.get("tag", "")) == "turning_to_stone")[0]
			w3[2].save_bonus = {"con": -50}
			w3[0].tick_effects(w3[2].id, "end")
			check(w3[0].has_cond(w3[2], "petrified"), "...a narrower failure: restrained, then petrified on the next failed save")
			break
	check(hits > 0, "...turning to stone happens on a close failure")

func _war_mage() -> void:
	print("== Wand of the War Mage")
	var f := _fight("wand_of_the_war_mage_3")
	var hero: Dictionary = f[1]
	check(hero.get("tags", {}).has("war_mage_wand"), "the war mage tag reaches the combatant")
	var f2 := _fight("wand_of_the_war_mage_1")
	check(f2[1].get("tags", {}).has("war_mage_wand"), "...from the +1 too")
	check(int(Inventory.magic_mods(armed("wand_of_the_war_mage_3")).spell_attack) == 3, "+3 to spell attacks")

# ================================================================ staffs

func _staff_spells() -> void:
	print("== staff spells")
	var f := _fight("staff_of_fire")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_fire")
	check("fire" in hero.get("resist", []) or "fire" in eng.mod_list(hero, "resist") or hero.get("resist", []).has("fire"), "Staff of Fire: resistance to fire")
	var fb := _act(eng, hero, "inv:cast:%s:fireball" % uid)
	check(not fb.is_empty() and int(fb.item_cost) == 3 and fb.slots == [3], "fireball for 3 charges")
	check(not _act(eng, hero, "inv:cast:%s:wall_of_fire" % uid).is_empty(), "wall of fire")
	var f2 := _fight("staff_of_frost")
	check("cold" in f2[1].get("resist", []), "Staff of Frost: resistance to cold")
	check(not _act(f2[0], f2[1], "inv:cast:%s:cone_of_cold" % uid_of(f2[1], "staff_of_frost")).is_empty(), "cone of cold")
	# Healing: cure wounds at 1 charge a level, up to 4th.
	var f3 := _fight("staff_of_healing", "Brannoc")
	var e3: CombatEngine = f3[0]
	var h3: Dictionary = f3[1]
	var u3 := uid_of(h3, "staff_of_healing")
	var cw := _act(e3, h3, "inv:cast:%s:cure_wounds" % u3)
	check(not cw.is_empty() and cw.slots == [1, 2, 3, 4], "cure wounds from 1st up to 4th level")
	h3.hp = 1
	check(e3.execute(h3.id, "inv:cast:%s:cure_wounds" % u3, {"targets": [h3.id], "slot": 3}) and _chg(h3, u3) == 7, "at 3rd level it costs 3 charges")
	check(int(h3.hp) >= 4, "...and heals")
	Inventory.find(h3, u3).charges = 2
	check(_act(e3, h3, "inv:cast:%s:cure_wounds" % u3).slots == [1, 2], "with 2 charges, up to 2nd level")
	check(not _act(e3, h3, "inv:cast:%s:mass_cure_wounds" % u3).enabled, "mass cure wounds needs 5")

func _power_and_striking() -> void:
	print("== Staff of Power and Staff of Striking")
	var f := _fight("staff_of_power")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_power")
	var plain := CombatantFactory.from_character("p9", armed(""), 1)
	check(int(eng.eff_ac(hero)) == int(eng.eff_ac(plain)) + 2 or int(hero.ac) == int(plain.ac) + 2, "+2 AC")
	check(int(hero.save_bonus.wis) == int(plain.save_bonus.wis) + 2, "+2 to saving throws")
	var fb := _act(eng, hero, "inv:cast:%s:fireball" % uid)
	check(not fb.is_empty() and fb.slots == [5] and int(fb.item_cost) == 5, "fireball at 5th level for 5 charges")
	# Combat test chat 13: Globe of Invulnerability is automated now, cast like the staff's other spells.
	var gm := _act(eng, hero, "inv:cast:%s:globe_of_invulnerability" % uid)
	check(not gm.is_empty() and gm.slots == [6], "globe of invulnerability (6 charges)")
	var g := _foe(eng, "m1", "ogre", 5, 8)
	g.hp = 300
	g.max_hp = 300
	var atk: Dictionary = {}
	for x in eng.attacks_of(hero):
		if str(x.get("item_uid", "")) == uid:
			atk = x
	check(not atk.is_empty(), "the staff is a weapon")
	var c0 := _chg(hero, uid)
	var hp0: int = int(g.hp)
	Inventory.on_weapon_hit(eng, hero, g, atk, {"crit": false, "nat": 15})
	check(_chg(hero, uid) == c0 - 1 and int(g.hp) < hp0 and int(g.hp) >= hp0 - 6, "Power Strike: 1 charge, 1d6 force")
	check(eng.execute(hero.id, _ws(uid, "strike_set"), {"opts": {"n": "0"}}), "switch Power Strike off")
	Inventory.on_weapon_hit(eng, hero, g, atk, {"crit": false, "nat": 15})
	check(_chg(hero, uid) == c0 - 1, "...no charge spent")
	# Striking: up to 3 charges a hit.
	var f2 := _fight("staff_of_striking", "Grukka")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_striking")
	var g2 := _foe(e2, "m1", "ogre", 5, 8)
	g2.hp = 300
	var at2: Dictionary = {}
	for x in e2.attacks_of(h2):
		if str(x.get("item_uid", "")) == u2:
			at2 = x
	check(not at2.is_empty() and int(at2.get("to_hit", 0)) > 0, "a +3 quarterstaff")
	var sa := _act(e2, h2, _ws(u2, "strike_set"))
	check(sa.choices.size() == 4, "spend 0-3 charges a hit")
	e2.execute(h2.id, _ws(u2, "strike_set"), {"opts": {"n": "3"}})
	var hp2: int = int(g2.hp)
	Inventory.on_weapon_hit(e2, h2, g2, at2, {"crit": false, "nat": 15})
	check(_chg(h2, u2) == 7 and hp2 - int(g2.hp) >= 3 and hp2 - int(g2.hp) <= 18, "3 charges: 3d6 force")
	Inventory.find(h2, u2).charges = 2
	hp2 = int(g2.hp)
	WS.last_next = 2   # (the last charge's d20: not a 1 here)
	Inventory.on_weapon_hit(e2, h2, g2, at2, {"crit": true, "nat": 20})
	check(_chg(h2, u2) == 0 and hp2 - int(g2.hp) >= 4, "only what's left is spent (2), dice doubled on a crit")

func _thunder_and_withering() -> void:
	print("== Thunder and Lightning, Withering")
	var f := _fight("staff_of_thunder_and_lightning", "Grukka")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_thunder_and_lightning")
	var g := _foe(eng, "m1", "ogre", 5, 8)
	g.hp = 300
	_frail(g)
	var atk: Dictionary = {}
	for x in eng.attacks_of(hero):
		if str(x.get("item_uid", "")) == uid:
			atk = x
	check(eng.execute(hero.id, _ws(uid, "tl_lightning"), {}) and eng.execute(hero.id, _ws(uid, "tl_thunder"), {}), "ready Lightning and Thunder")
	var hp0: int = int(g.hp)
	Inventory.on_weapon_hit(eng, hero, g, atk, {"crit": false, "nat": 15})
	check(hp0 - int(g.hp) >= 2 and eng.has_cond(g, "stunned"), "the hit crackles (2d6 lightning) and booms (stunned)")
	check(not bool(_act(eng, hero, _ws(uid, "tl_lightning")).enabled), "...each once until dawn")
	var line := _foe(eng, "m2", "goblin", 12, 8)
	var near := _foe(eng, "m3", "goblin", 4, 10)
	for m in [line, near]:
		_frail(m)
		m.hp = 200
	check(eng.execute(hero.id, _ws(uid, "tl_strike"), {"cell": Vector2i(20, 8)}) and int(line.hp) < 200, "Lightning Strike: a 120-foot bolt")
	check(eng.execute(hero.id, _ws(uid, "tl_clap"), {}) and int(near.hp) < 200 and eng.has_cond(near, "deafened"), "Thunderclap: thunder and deafness")
	check(eng.execute(hero.id, _ws(uid, "tl_both"), {"cell": Vector2i(20, 8)}), "Thunder and Lightning: both at once, its own use")
	check(not bool(_act(eng, hero, _ws(uid, "tl_both")).enabled), "...once")
	Inventory.dawn(hero)
	check(bool(_act(eng, hero, _ws(uid, "tl_strike")).enabled) and bool(_act(eng, hero, _ws(uid, "tl_lightning")).enabled), "dawn brings them back")
	# Withering.
	var f2 := _fight("staff_of_withering", "Brannoc")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_withering")
	var g2 := _foe(e2, "m1", "ogre", 5, 8)
	g2.hp = 300
	_frail(g2)
	var at2: Dictionary = {}
	for x in e2.attacks_of(h2):
		if str(x.get("item_uid", "")) == u2:
			at2 = x
	var hp2: int = int(g2.hp)
	Inventory.on_weapon_hit(e2, h2, g2, at2, {"crit": false, "nat": 15})
	check(_chg(h2, u2) == 2 and hp2 - int(g2.hp) >= 2, "Withering: 1 charge, 2d10 necrotic")
	check(e2.has_tag(g2, "withered") and e2.mod_list(g2, "save_dis").any(func(v): return v is Array and "con" in v), "...and disadvantage on STR and CON saves for an hour")
	Inventory.find(h2, u2).charges = 1
	WS.last_next = 1
	Inventory.on_weapon_hit(e2, h2, g2, at2, {"crit": false, "nat": 15})
	check(not Inventory.find(h2, u2).is_empty(), "the Staff of Withering has no last-charge roll")
	WS.last_next = 0

func _retributive() -> void:
	print("== Retributive Strike")
	var f := _fight("staff_of_power", "Tamsin", 40, 20)
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_power")
	Inventory.find(hero, uid).charges = 10
	var near := _foe(eng, "m1", "ogre", 6, 8)      # 10 ft
	var mid := _foe(eng, "m2", "ogre", 8, 8)       # 20 ft
	var outer := _foe(eng, "m3", "ogre", 10, 8)    # 30 ft
	var gone := _foe(eng, "m4", "ogre", 14, 8)     # 50 ft
	for m in [near, mid, outer, gone]:
		_frail(m)
		m.hp = 500
		m.max_hp = 500
	hero.hp = 999
	hero.max_hp = 999
	WS.planes_next = 2
	check(eng.execute(hero.id, _ws(uid, "retribution"), {"opts": {"ok": "break"}}), "break the staff")
	check(Inventory.find(hero, uid).is_empty(), "the staff is gone")
	check(500 - int(near.hp) == 80 and 500 - int(mid.hp) == 60 and 500 - int(outer.hp) == 40 and int(gone.hp) == 500, "8x / 6x / 4x the charges by distance, nothing past 30 ft")
	check(999 - int(hero.hp) == 160, "the breaker takes 16x the charges")
	var f2 := _fight("staff_of_the_magi")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_the_magi")
	WS.planes_next = 1
	e2.execute(h2.id, _ws(u2, "retribution"), {"opts": {"ok": "break"}})
	check(e2.has_cond(h2, "banished") and int(h2.hp) == int(h2.max_hp), "a 50% chance to be flung to another plane, unhurt")
	check(not e2.execute(h2.id, _ws(u2, "retribution"), {}), "it needs the confirmation pick")

func _magi() -> void:
	print("== Staff of the Magi")
	var f := _fight("staff_of_the_magi")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_the_magi")
	check(hero.get("tags", {}).has("spellguard"), "advantage on saves against spells")
	check(not _act(eng, hero, "inv:cast:%s:light" % uid).is_empty() and int(_act(eng, hero, "inv:cast:%s:light" % uid).item_cost) == 0, "light at will")
	check(_act(eng, hero, "inv:cast:%s:fireball" % uid).slots == [7], "fireball at 7th level")
	check(not _act(eng, hero, "inv:cast:%s:passwall" % uid).is_empty(), "passwall (cast from the staff: armory chat 26 made it a real spell)")
	var mage := _foe(eng, "m1", "cult_fanatic", 8, 8)
	if mage.is_empty() or Data.monster("cult_fanatic").is_empty():
		mage = _foe(eng, "m1", "goblin", 8, 8)
	Inventory.find(hero, uid).charges = 40
	eng.s.in_combat = true
	hero.turn = {"reaction": true}
	var sp := Data.spell("hold_person")
	var left: Array = WS.ward(eng, mage, sp, sp.combat, 2, [hero])
	check(left.is_empty() and _chg(hero, uid) == 42, "a spell aimed at the holder alone is absorbed: +2 charges")
	check(not eng.can_react(hero), "...with the reaction")
	hero.turn = {"reaction": true}
	var fb := Data.spell("fireball")
	check(WS.ward(eng, mage, fb, fb.combat, 3, [hero]).size() == 1, "an area spell isn't absorbed")
	# Past 50: it explodes.
	Inventory.find(hero, uid).charges = 49
	hero.turn = {"reaction": true}
	hero.hp = 999
	hero.max_hp = 999
	WS.planes_next = 2
	WS.ward(eng, mage, sp, sp.combat, 2, [hero])
	check(Inventory.find(hero, uid).is_empty() and int(hero.hp) < 999, "overfilled, the staff explodes")
	eng.s.in_combat = false

func _charming() -> void:
	print("== Staff of Charming")
	var f := _fight("staff_of_charming", "Brannoc")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_charming")
	check(not _act(eng, hero, "inv:cast:%s:charm_person" % uid).is_empty() and not _act(eng, hero, "inv:rx:%s:n:comprehend_languages" % uid).is_empty(), "charm person, command, comprehend languages")
	var witch := _foe(eng, "m1", "bandit", 8, 8)
	witch.casting = []
	eng.s.in_combat = true
	hero.turn = {"reaction": true}
	hero.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}
	_frail(witch)
	witch.hp = 100
	WS.cast_spell(eng, witch, "charm_person", 1, 13, [hero], hero.pos, "test")
	WS.after_action(eng)   # (CombatEngine.execute runs this after every action)
	check(not eng.has_cond(hero, "charmed"), "a failed save against charm person becomes a success")
	check(Inventory.find(hero, uid).get("charm_saved", false), "...once a day")
	check(eng.has_cond(witch, "charmed") and _chg(hero, uid) == 9, "...and the spell turns back on its caster (reaction, 1 charge)")
	hero.turn = {"reaction": true}
	eng.remove_effects_where(witch, func(x): return true)
	eng.remove_effects_where(hero, func(x): return true)
	WS.cast_spell(eng, witch, "charm_person", 1, 13, [hero], hero.pos, "test")
	check(eng.has_cond(hero, "charmed"), "the second time today, the failure stands")
	Inventory.dawn(hero)
	check(not Inventory.find(hero, uid).get("charm_saved", false), "dawn restores it")
	eng.s.in_combat = false

func _python_and_adder() -> void:
	print("== Staff of the Python and Staff of the Adder")
	var f := _fight("staff_of_the_python", "Brannoc")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_the_python")
	check(not eng.execute(hero.id, _ws(uid, "python"), {"cell": Vector2i(12, 8)}), "not past 10 feet")
	check(eng.execute(hero.id, _ws(uid, "python"), {"cell": Vector2i(6, 8)}), "throw the staff")
	var snake: Dictionary = eng.C(str(Inventory.find(hero, uid).get("snake", "")))
	check(not snake.is_empty() and str(snake.get("monster_id", snake.get("mid", ""))) == "giant_constrictor_snake", "it becomes a giant constrictor snake")
	check(str(snake.get("summoner", "")) == str(hero.id) and snake.team == hero.team, "...on the thrower's side")
	check(_act(eng, hero, _ws(uid, "python")).name == "Call the Python Back", "Call the Python Back")
	snake.hp = 3
	check(eng.execute(hero.id, _ws(uid, "python"), {}) and eng.C(str(snake.id)).is_empty() and not Inventory.find(hero, uid).has("snake"), "...a staff again, whole")
	eng.execute(hero.id, _ws(uid, "python"), {"cell": Vector2i(6, 8)})
	var s2: Dictionary = eng.C(str(Inventory.find(hero, uid).get("snake", "")))
	eng.apply_damage(s2, [{"amount": 999, "type": "slashing"}], {}, {})
	check(Inventory.find(hero, uid).is_empty() and _log_has(eng, "crumbles away"), "killed, the snake turns back and the staff crumbles")
	# Adder.
	var f2 := _fight("staff_of_the_adder", "Brannoc")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_the_adder")
	check(_act(e2, h2, _ws(u2, "adder_bite")).is_empty(), "no bite until the head wakes")
	check(e2.execute(h2.id, _ws(u2, "adder"), {}) and not _act(e2, h2, _ws(u2, "adder_bite")).is_empty(), "the head wakes (bonus action): Adder Bite")
	var g := _foe(e2, "m1", "ogre", 5, 8)
	g.hp = 300
	g.ac = -50
	_frail(g)
	var hit := false
	for i in 5:
		var hp0: int = int(g.hp)
		e2.execute(h2.id, _ws(u2, "adder_bite"), {"targets": [g.id]})
		if int(g.hp) <= hp0 - 4:
			hit = true
			break
	check(hit, "the bite: 1d6 piercing and 3d6 poison on a failed save")
	check(e2.execute(h2.id, _ws(u2, "adder"), {}) and _act(e2, h2, _ws(u2, "adder_bite")).is_empty(), "...and back to wood")

func _swarm_and_woodlands() -> void:
	print("== Swarming Insects and Woodlands")
	var f := _fight("staff_of_swarming_insects", "Brannoc")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "staff_of_swarming_insects")
	check(eng.execute(hero.id, _ws(uid, "insect_cloud"), {}) and eng.s.zones.any(func(z): return str(z.get("name", "")) == "Insect swarm" and int(z.rounds) == 100), "an insect cloud for 10 minutes")
	check(_chg(hero, uid) == 9, "1 charge")
	check(not _act(eng, hero, "inv:cast:%s:insect_plague" % uid).is_empty(), "insect plague (5)")
	check(not _act(eng, hero, "inv:rx:%s:n:giant_insect" % uid).is_empty(), "giant insect (resolved by the DM)")
	var f2 := _fight("staff_of_the_woodlands", "Brannoc")
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "staff_of_the_woodlands")
	check(not _act(e2, h2, "inv:rx:%s:n:speak_with_plants" % u2).is_empty() and not _act(e2, h2, "inv:rx:%s:n:awaken" % u2).is_empty(), "Woodlands: speak with plants, awaken")
	check(int(_act(e2, h2, "inv:cast:%s:pass_without_trace" % u2).get("item_cost", -1)) == 0, "pass without trace at will")
	check(e2.execute(h2.id, _ws(u2, "tree_form"), {}) and Inventory.find(h2, u2).get("tree", false), "tree form")
	check(_act(e2, h2, _ws(u2, "tree_form")).name == "Take Back the Staff", "...and back")
