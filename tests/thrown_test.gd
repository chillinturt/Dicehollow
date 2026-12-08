extends Node
## Headless checks for thrown weapons by the 2014 rules (PHB p.147-148, 190): a dagger, javelin or dart thrown
## from the sheet leaves the hand and lands by the target as a weapon on the ground; another is drawn only with the
## turn's free object interaction; picking one up is an object interaction and puts it back in hand; weapons still
## lying on the map go back to their throwers when the fight ends; a pair of light weapons keeps the other one in
## hand; Returning Weapon (and the Dwarven Thrower) come back; a +1 dagger stays a +1 dagger on the ground.
## Run: Godot --headless --path . res://tests/thrown_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func eng() -> CombatEngine:
	return Session.engine

func atk_ids(c: Dictionary) -> Array:
	return c.get("attacks", []).map(func(a): return str(a.id))

func count_of(c: Dictionary, wid: String) -> int:
	var n := 0
	for e in Inventory.list(c):
		if str(Inventory.weapon_def(e).get("id", "")) == wid:
			n += int(e.get("qty", 1))
	return n

func on_ground(wid: String) -> Array:
	return MapObjects.list(eng().s).filter(func(o): return str(o.get("k", "")) == "item" and str(o.get("item", "")) == wid and o.get("entry", null) is Dictionary)

## A fighter (Extra Attack at 5th) carrying `inv`, with an ogre 20 ft away, in a fight, on the fighter's turn.
func setup(inv: Array, cls := "fighter") -> Array:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var ch = Rules.new_character()
	ch.merge({"name": "Thrower", "race": "human", "background": "soldier",
		"base_scores": {"str": 14, "dex": 16, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": cls, "level": 5, "subclass": ""}], "skills": ["athletics", "perception"],
		"equipment": {"armor": "", "shield": false, "weapons": []}}, true)
	ch.inventory = inv.duplicate(true)
	ch.coins = {}
	var cid := Session.add_character(ch, 1, Vector2i(5, 5))
	Session.add_monster("ogre", Vector2i(9, 5))
	Session.request({"type": "dm_start_combat"})
	var guard := 0
	while eng().current().get("id", "") != cid and guard < 20:
		eng().end_turn()
		guard += 1
	var c: Dictionary = eng().C(cid)
	var ogre: Dictionary = eng().all_combatants().filter(func(o): return o.kind == "monster")[0]
	ogre.hp = 500
	ogre.max_hp = 500
	return [c, ogre]

func throw(c: Dictionary, aid: String, t: Dictionary) -> void:
	Session.request({"type": "action", "cid": c.id, "aid": "atk:" + aid, "params": {"targets": [t.id]}})

func next_turn_of(cid: String) -> Dictionary:
	eng().end_turn()
	var guard := 0
	while eng().current().get("id", "") != cid and guard < 20:
		eng().end_turn()
		guard += 1
	return eng().C(cid)

func _ready() -> void:
	_daggers()
	_light_pair()
	_stack_no_draw()
	_returning()
	_darts_and_magic()
	_map_file()
	print("THROWN DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _daggers() -> void:
	print("== a dagger in hand and two in the pack")
	var r := setup([{"uid": "i1", "id": "dagger", "qty": 1, "eq": true}, {"uid": "i2", "id": "dagger", "qty": 2}])
	var c: Dictionary = r[0]
	var ogre: Dictionary = r[1]
	check("wt_dagger" in atk_ids(c), "the sheet has Throw Dagger")
	throw(c, "wt_dagger", ogre)
	c = eng().C(c.id)
	check(on_ground("dagger").size() == 1 and on_ground("dagger")[0].pos == ogre.pos, "the thrown dagger lands at the ogre's feet")
	check(count_of(c, "dagger") == 2, "it is no longer carried (3 → 2)")
	check(Inventory.wielding(c, "dagger") and c.turn.get("obj_used", false), "another dagger is drawn with the free object interaction")
	check("wt_dagger" in atk_ids(c), "so Throw Dagger is still there for the Extra Attack")
	throw(c, "wt_dagger", ogre)
	c = eng().C(c.id)
	check(on_ground("dagger").size() == 2 and count_of(c, "dagger") == 1, "the second throw: two on the ground, one carried")
	check(not Inventory.wielding(c, "dagger"), "no free object interaction left: the last dagger stays in the pack")
	check(not "wt_dagger" in atk_ids(c) and not "w_dagger" in atk_ids(c), "and the dagger attacks are gone until one is drawn")
	check(Session.sheets[c.id].inventory.filter(func(e): return str(e.id) == "dagger").map(func(e): return int(e.qty)).reduce(func(a, b): return a + b, 0) == 1, "the sheet is saved with one dagger")
	# Next turn: walk up and pick one up (the free object interaction), straight into the hand.
	c = next_turn_of(c.id)
	c.pos = ogre.pos + Vector2i(-1, 0)
	var pick := eng().find_action(c, "obj_lift")
	check(not pick.is_empty() and pick.enabled, "picking up a weapon within 5 ft is offered")
	Session.request({"type": "action", "cid": c.id, "aid": "obj_lift", "params": {"cell": ogre.pos}})
	c = eng().C(c.id)
	check(on_ground("dagger").size() == 1 and count_of(c, "dagger") == 2, "one dagger picked up")
	check(Inventory.wielding(c, "dagger") and c.turn.get("obj_used", false) and int(c.turn.action) == 1, "it goes into the hand for the object interaction, the action is still there")
	check("wt_dagger" in atk_ids(c), "Throw Dagger is back")
	# The fight ends: the last dagger on the ground goes back to its thrower.
	Session.request({"type": "dm_end_combat"})
	c = eng().C(c.id)
	check(on_ground("dagger").is_empty() and count_of(c, "dagger") == 3, "after the fight every thrown dagger is gathered up again")

func _light_pair() -> void:
	print("== a pair of daggers, one in each hand")
	var r := setup([{"uid": "i1", "id": "dagger", "qty": 2, "eq": true}])
	var c: Dictionary = r[0]
	throw(c, "wt_dagger", r[1])
	c = eng().C(c.id)
	check(count_of(c, "dagger") == 1 and Inventory.wielding(c, "dagger"), "one thrown, the other still in hand")
	check(not c.turn.get("obj_used", false), "nothing drawn, so the object interaction is still free")
	Session.request({"type": "dm_end_combat"})

func _stack_no_draw() -> void:
	print("== an equipped stack of javelins, interaction already used")
	var r := setup([{"uid": "i1", "id": "javelin", "qty": 3, "eq": true}])
	var c: Dictionary = r[0]
	c.turn.obj_used = true
	throw(c, "wt_javelin", r[1])
	c = eng().C(c.id)
	check(count_of(c, "javelin") == 2 and not Inventory.wielding(c, "javelin"), "the hand is empty: the other two are carried, not held")
	check(Inventory.list(c).all(func(e): return str(e.id) != "javelin" or not e.get("eq", false)), "no javelin is marked as in hand")
	Session.request({"type": "dm_end_combat"})
	c = eng().C(c.id)
	check(count_of(c, "javelin") == 3 and Inventory.wielding(c, "javelin"), "after the fight it is back in hand")

func _returning() -> void:
	print("== Returning Weapon")
	var r := setup([{"uid": "i1", "id": "javelin", "qty": 1, "eq": true, "infused": "returning_weapon"}])
	var c: Dictionary = r[0]
	throw(c, "wt_javelin", r[1])
	c = eng().C(c.id)
	check(count_of(c, "javelin") == 1 and Inventory.wielding(c, "javelin") and on_ground("javelin").is_empty(), "an infused javelin flies back to the hand")
	check(Inventory.returns_when_thrown({"id": "dwarven_thrower", "base": "warhammer"}), "a Dwarven Thrower returns too")
	check(not Inventory.returns_when_thrown({"id": "dagger"}), "a plain dagger doesn't")
	Session.request({"type": "dm_end_combat"})

func _darts_and_magic() -> void:
	print("== darts and a +1 dagger")
	var r := setup([{"uid": "i1", "id": "dart", "qty": 4, "eq": true}], "monk")
	var c: Dictionary = r[0]
	var dart_aid := "w_dart"
	check(dart_aid in atk_ids(c), "darts are on the sheet")
	throw(c, dart_aid, r[1])
	c = eng().C(c.id)
	check(count_of(c, "dart") == 3 and on_ground("dart").size() == 1, "a thrown dart leaves the stack and lands by the target")
	Session.request({"type": "dm_end_combat"})
	var r2 := setup([{"uid": "i1", "id": "weapon_plus_1", "base": "dagger", "qty": 1, "eq": true}])
	c = r2[0]
	var plus: Array = c.attacks.filter(func(a): return str(a.id) == "wt_dagger")
	check(not plus.is_empty() and plus[0].magic, "the +1 dagger's throw is magical")
	throw(c, "wt_dagger", r2[1])
	c = eng().C(c.id)
	var g: Array = on_ground("dagger")
	check(g.size() == 1 and str(g[0].entry.id) == "weapon_plus_1" and MapObjects.name_of(g[0]).contains("+1"), "on the ground it is still the +1 dagger")
	Session.request({"type": "dm_end_combat"})
	c = eng().C(c.id)
	check(Inventory.list(c).any(func(e): return str(e.id) == "weapon_plus_1" and e.get("eq", false)), "and it comes back as the +1 dagger, in hand")

func _map_file() -> void:
	print("== saved on a map")
	var r := setup([{"uid": "i1", "id": "dagger", "qty": 1, "eq": true}])
	throw(r[0], "wt_dagger", r[1])
	var saved: Array = MapObjects.to_map(on_ground("dagger"))
	check(saved.size() == 1 and saved[0].get("entry", null) is Dictionary, "a map file keeps the thrown weapon's item")
	var back: Dictionary = MapObjects.from_map(saved[0], Vector2i(int(saved[0].x), int(saved[0].y)))
	check(str(back.get("entry", {}).get("id", "")) == "dagger" and str(back.get("thrown_by", "")) == str(r[0].id), "and loads it again")
	Session.request({"type": "dm_end_combat"})
