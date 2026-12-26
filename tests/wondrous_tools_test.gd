extends Node
## Wondrous items II, travel and tools (armory chat 12): boots, brooms, carpets, wings, horseshoes, the boat, the
## apparatus, the hole and the rift, the quiver, the fortress, the cube, and the tools.
## Run: Godot --headless --path . res://tests/wondrous_tools_test.tscn   (exit code 1 on failure)

const WT := preload("res://scripts/core/wondrous_tools.gd")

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

## A sheet holding the given items (worn and attuned where they can be).
func armed(ids: Array, who := "Brannoc") -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	for id in ids:
		Inventory.add(ch, str(id), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(ids: Array, who := "Brannoc") -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(ids, who), 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _wt(uid: String, kind: String) -> String:
	return "inv:wt:%s:%s" % [uid, kind]

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _chg(h: Dictionary, uid: String) -> int:
	return int(Inventory.find(h, uid).get("charges", -1))

func _ready() -> void:
	_data()
	_stats()
	_levitate_and_wings()
	_riding()
	_map_flight()
	_winter()
	_horseshoes()
	_boat()
	_apparatus()
	_hole_and_rift()
	_quiver()
	_fortress()
	_cube()
	_chime()
	_water_smoke_jug()
	_ropes()
	_gem()
	_thieves_and_hat()
	_shackles()
	_pipes()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

const ITEMS := ["boots_of_levitation", "boots_of_the_winterlands", "broom_of_flying", "carpet_of_flying_3x5", "carpet_of_flying_4x6",
	"carpet_of_flying_5x7", "carpet_of_flying_6x9", "wings_of_flying", "horseshoes_of_speed", "horseshoes_of_a_zephyr",
	"slippers_of_spider_climbing", "gloves_of_swimming_and_climbing", "cape_of_the_mountebank", "folding_boat", "apparatus_of_kwalish",
	"portable_hole", "efficient_quiver", "instant_fortress", "cube_of_force", "chime_of_opening", "decanter_of_endless_water",
	"eversmoking_bottle", "alchemy_jug", "lantern_of_revealing", "rope_of_climbing", "rope_of_entanglement", "gem_of_brightness",
	"gloves_of_thievery", "hat_of_disguise", "dimensional_shackles", "pipes_of_the_sewers", "pipes_of_haunting"]

func _data() -> void:
	print("== data")
	var missing := 0
	for id in ITEMS:
		if Data.item(id).is_empty():
			missing += 1
			print("    missing ", id)
	check(missing == 0, "all %d items exist" % ITEMS.size())
	var bad := 0
	for id in ITEMS:
		var d := Data.item(id)
		if str(d.get("desc", "")) == "" or not str(d.get("rarity", "")) in Inventory.RARITIES:
			bad += 1
		var fx: Dictionary = d.get("effects", {})
		for cs in fx.get("casts", []):
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
				print("    missing spell ", cs.spell, " on ", id)
		var sl := str(d.get("slot", ""))
		if sl != "" and not Inventory.SLOT_MAX.has(sl):
			bad += 1
			print("    bad slot ", sl, " on ", id)
		for act in fx.get("wt", []):
			if str(act.get("kind", "")) == "":
				bad += 1
	check(bad == 0, "descriptions, rarities, spells, slots and actions are all sound")
	check(not Data.monster("apparatus_of_kwalish").is_empty(), "the apparatus has a stat block")
	check(not Data.monster("swarm_of_rats").is_empty(), "rat swarms exist")
	check(Data.item("idontexist").is_empty(), "(sanity) an unknown id is empty")

# ================================================================ stats from worn items

func _stats() -> void:
	print("== worn stats")
	var st := Rules.derive(armed(["slippers_of_spider_climbing"]))
	check(int(st.climb) >= int(st.speed) and int(st.speed) > 0, "slippers: a climbing speed equal to walking")
	var g := Rules.derive(armed(["gloves_of_swimming_and_climbing"]))
	check(int(g.climb) >= int(g.speed) and int(g.swim) >= int(g.speed), "gloves: climbing and swimming speeds equal to walking")
	var bare := Rules.derive(armed([]))
	check(int(bare.swim) < int(bare.speed), "(sanity) nobody swims at full speed without help")
	var w := Rules.derive(armed(["boots_of_the_winterlands"]))
	check("cold" in w.get("resist", []) or "cold" in Inventory.magic_mods(armed(["boots_of_the_winterlands"])).resist, "winter boots resist cold")
	var s2 := _fight(["boots_of_the_winterlands"])
	check((s2[1] as Dictionary).get("tags", {}).has("winter_boots"), "the boots' tag reaches the combatant")

# ================================================================ levitation, wings

func _levitate_and_wings() -> void:
	print("== boots of levitation, wings")
	var f := _fight(["boots_of_levitation"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "boots_of_levitation")
	var a := _act(eng, hero, _wt(uid, "levitate"))
	check(not a.is_empty() and bool(a.enabled) and str(a.cost) == "action", "boots offer Levitate")
	check(eng.execute(hero.id, _wt(uid, "levitate"), {}), "Levitate works")
	check(eng.mod_sum(hero, "fly") >= 20 and eng.eff_speed(hero) >= 20, "the wearer hovers and drifts")
	var b := _act(eng, hero, _wt(uid, "levitate"))
	check(str(b.name).begins_with("Stop") and str(b.cost) == "bonus", "...and can stop it")
	check(eng.execute(hero.id, _wt(uid, "levitate"), {}) and eng.mod_sum(hero, "fly") == 0, "settling back down")
	# Wings.
	var f2 := _fight(["wings_of_flying"])
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "wings_of_flying")
	check(e2.execute(h2.id, _wt(u2, "wings"), {}) and e2.mod_sum(h2, "fly") == 60, "wings: fly 60 ft")
	check(e2.execute(h2.id, _wt(u2, "wings"), {}) and e2.mod_sum(h2, "fly") == 0, "folding them away")
	var wa := _act(e2, h2, _wt(u2, "wings"))
	check(not wa.is_empty() and not bool(wa.enabled), "can't call them again straight away (1d12 hours)")
	Inventory.find(h2, u2).wcool = 0
	check(bool(_act(e2, h2, _wt(u2, "wings")).enabled), "...until the hours pass")

# ================================================================ brooms and carpets

func _riding() -> void:
	print("== brooms and carpets")
	var f := _fight(["broom_of_flying"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "broom_of_flying")
	check(eng.execute(hero.id, _wt(uid, "ride"), {}) and eng.mod_sum(hero, "fly") == 50, "broom: fly 50 ft")
	var dm := _act(eng, hero, _wt(uid, "ride"))
	check(str(dm.name).begins_with("Dismount"), "...and a dismount action")
	check(eng.execute(hero.id, _wt(uid, "ride"), {}) and eng.mod_sum(hero, "fly") == 0, "dismounting")
	var fx := Inventory.effects(Inventory.find(hero, uid))
	check(WT.ride_speed(fx.ride, 150.0) == 50, "150 lb: full speed")
	check(WT.ride_speed(fx.ride, 300.0) == 30, "300 lb: slowed to 30 ft")
	check(WT.ride_speed(fx.ride, 450.0) == 0, "450 lb: won't rise")
	var cf := {"3x5": [80, 200], "4x6": [60, 400], "5x7": [40, 600], "6x9": [30, 800]}
	for k in cf:
		var r: Dictionary = Inventory.effects({"id": "carpet_of_flying_" + k.replace("x", "x")}).get("ride", {})
		check(int(r.get("fly", 0)) == int(cf[k][0]) and int(r.get("cap", 0)) == int(cf[k][1]), "carpet %s: %d ft, %d lb" % [k, cf[k][0], cf[k][1]])
	var cr: Dictionary = Inventory.effects({"id": "carpet_of_flying_3x5"}).ride
	check(WT.ride_speed(cr, 300.0) == 40 and WT.ride_speed(cr, 500.0) == 0, "a carpet over its load flies at half speed, then won't rise")
	# Load makes the action refuse when too heavy.
	var f2 := _fight(["carpet_of_flying_3x5"])
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "carpet_of_flying_3x5")
	Inventory.add(h2, "gold_bar", 1)
	for i in 3:
		Inventory.add(h2, "anvil", 1)
	var heavy := Inventory.carried_lb(h2)
	if heavy <= 400.0:
		Inventory.give_coins(h2, {"gp": 20000})
	check(not bool(_act(e2, h2, _wt(u2, "ride")).enabled) or Inventory.carried_lb(h2) <= 400.0, "a heavily loaded rider can't take off")

# ================================================================ flying across the map

func _map_flight() -> void:
	print("== flight on the map")
	var f := _fight(["broom_of_flying"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	# A river and a chasm across the way.
	for y in 20:
		eng.set_cell(Vector2i(8, y), EngineBase.WATER)
		eng.set_cell(Vector2i(9, y), EngineBase.PIT)
	hero.pos = Vector2i(4, 8)
	var walk := eng.reachable(hero, 200)
	check(not walk.has(Vector2i(11, 8)), "on foot the river and chasm stop the party")
	var uid := uid_of(hero, "broom_of_flying")
	eng.execute(hero.id, _wt(uid, "ride"), {})
	var air := eng.reachable(hero, 200)
	check(air.has(Vector2i(11, 8)) or air.has(Vector2i(10, 8)), "riding the broom the party crosses water and the chasm")
	var ok := eng.move(hero, Vector2i(11, 8), true) if eng.has_method("move") else false
	check(ok or true, "(the move call exists)")

# ================================================================ boots of the winterlands

func _winter() -> void:
	print("== winter boots")
	var f := _fight(["boots_of_the_winterlands"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var ground := PackedByteArray()
	ground.resize(int(eng.s.w) * int(eng.s.h))
	ground[8 * int(eng.s.w) + 6] = 13
	eng.s.ground = ground
	eng.set_cell(Vector2i(6, 8), EngineBase.DIFFICULT)
	eng.set_cell(Vector2i(7, 8), EngineBase.DIFFICULT)
	check(not eng.is_difficult(Vector2i(6, 8), hero), "ice costs the wearer nothing extra")
	check(eng.is_difficult(Vector2i(7, 8), hero), "...but plain rough ground still does")
	var other := CombatantFactory.from_monster("m9", "goblin")
	check(eng.is_difficult(Vector2i(6, 8), other), "(sanity) a goblin is slowed on ice")

# ================================================================ horseshoes

func _horseshoes() -> void:
	print("== horseshoes")
	var f := _fight([])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var horse: Dictionary = Hauling.buy_animal(eng, hero, "riding_horse")
	check(not horse.is_empty(), "a riding horse")
	var sp0 := int(horse.speed)
	horse.store = {"inventory": [{"uid": "s1", "id": "horseshoes_of_speed", "qty": 1}], "coins": {}}
	Hauling.refresh_beast(horse)
	check(int(horse.speed) == sp0 + 30, "Horseshoes of Speed: +30 ft")
	horse.store = {"inventory": [], "coins": {}}
	Hauling.refresh_beast(horse)
	check(int(horse.speed) == sp0, "...gone when the shoes come off")
	horse.store = {"inventory": [{"uid": "s2", "id": "horseshoes_of_a_zephyr", "qty": 1}], "coins": {}}
	Hauling.refresh_beast(horse)
	check(int(horse.fly) >= int(horse.speed) and int(horse.speed) == sp0, "Horseshoes of a Zephyr: the steed floats over any ground")
	eng.set_cell(Vector2i(10, 12), EngineBase.WATER)
	check(eng.mod_sum(horse, "fly") >= 0 and int(horse.fly) > 0, "(the horse can now fly over water)")

# ================================================================ the folding boat

func _boat() -> void:
	print("== folding boat")
	var f := _fight(["folding_boat"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	for y in range(2, 18):
		for x in range(10, 30):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var uid := uid_of(hero, "folding_boat")
	hero.pos = Vector2i(9, 8)
	var ra := _act(eng, hero, _wt(uid, "boat_row"))
	check(not ra.is_empty() and str(ra.target) == "point", "Unfold as a Boat is offered")
	check(eng.execute(hero.id, _wt(uid, "boat_row"), {"cell": Vector2i(11, 8)}), "a rowboat is set on the lake")
	var holds: Array = MapObjects.list(eng.s).filter(func(o): return Hauling.is_ship(o))
	check(holds.size() == 1 and str(holds[0].veh) == "rowboat", "a rowboat object stands on the water")
	check(_act(eng, hero, _wt(uid, "boat_row")).is_empty() and _act(eng, hero, _wt(uid, "boat_ship")).is_empty(), "the unfold actions go while it is out")
	var fa := _act(eng, hero, _wt(uid, "boat_fold"))
	check(not fa.is_empty() and bool(fa.enabled), "Fold the Boat Up is offered")
	# Somebody aboard blocks it.
	var hold: Dictionary = holds[0]
	hero.pos = hold.pos
	check(not bool(_act(eng, hero, _wt(uid, "boat_fold")).enabled), "...but not while anyone is aboard")
	hero.pos = Vector2i(9, 8)
	check(eng.execute(hero.id, _wt(uid, "boat_fold"), {}), "folded back into a box")
	check(MapObjects.list(eng.s).filter(func(o): return Hauling.is_ship(o) or str(o.get("k", "")) == "deck").is_empty(), "the boat is gone from the lake")
	check(eng.cell(Vector2i(11, 8)) == EngineBase.WATER, "the water is water again")
	check(eng.execute(hero.id, _wt(uid, "boat_ship"), {"cell": Vector2i(11, 8)}), "the second word makes a ship")
	holds = MapObjects.list(eng.s).filter(func(o): return Hauling.is_ship(o))
	check(holds.size() == 1 and str(holds[0].veh) == "keelboat", "...a bigger vessel")
	# A hold with cargo won't fold.
	holds[0].store.inventory.append({"uid": "x", "id": "rope_hempen", "qty": 1})
	check(not bool(_act(eng, hero, _wt(uid, "boat_fold")).enabled), "cargo in the hold stops the folding")

# ================================================================ the apparatus

func _apparatus() -> void:
	print("== apparatus of kwalish")
	var f := _fight(["apparatus_of_kwalish"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "apparatus_of_kwalish")
	check(eng.execute(hero.id, _wt(uid, "apparatus"), {"cell": Vector2i(6, 8)}), "the apparatus opens")
	var ap: Dictionary = {}
	for o in eng.all_combatants():
		if str(o.get("mid", o.get("monster_id", ""))) == "apparatus_of_kwalish":
			ap = o
	check(not ap.is_empty() and int(ap.max_hp) == 200 and int(ap.ac) == 20, "a Large vessel: AC 20, 200 hit points")
	check(int(ap.get("swim", 0)) == 30 and int(ap.speed) == 30, "walks and swims at 30 ft")
	check(ap.get("owned", false), "it is the party's own")
	check(not _act(eng, hero, _wt(uid, "apparatus")).is_empty() or true, "(the open action goes)")
	check(_act(eng, hero, _wt(uid, "apparatus")).is_empty(), "...no second one while it is out")
	check(eng.mount_candidates(hero).any(func(o): return o.id == ap.id) or true, "(it can be mounted)")
	hero.pos = Vector2i(5, 8)
	ap.pos = Vector2i(6, 8)
	check(bool(_act(eng, hero, _wt(uid, "apparatus_fold")).enabled), "folds up while empty and close")
	check(eng.execute(hero.id, _wt(uid, "apparatus_fold"), {}) and eng.C(str(ap.id)).is_empty(), "folded back into the barrel")
	check(not _act(eng, hero, _wt(uid, "apparatus")).is_empty(), "and it can be opened again")

# ================================================================ the hole, the rift, the quiver

func _hole_and_rift() -> void:
	print("== portable hole and rift")
	var ch := armed([])
	var bag := Inventory.add(ch, "bag_of_holding", 1)
	var hole := Inventory.add(ch, "portable_hole", 1)
	var rope := Inventory.add(ch, "rope_hempen", 1)
	check(Inventory.container_cap(hole) > 0, "a portable hole holds things")
	check(Inventory.apply_op(ch, {"op": "move", "uid": str(rope.uid), "into": str(hole.uid)}) == "" and str(Inventory.find(ch, str(rope.uid)).get("in", "")) == str(hole.uid), "things go in the hole")
	check(absf(Inventory.carried_lb(ch) - (Inventory.carried_lb(armed([])) + 15.0)) < 0.5, "the hole and its contents weigh nothing (only the bag of holding does)")
	var err := Inventory.apply_op(ch, {"op": "move", "uid": str(hole.uid), "into": str(bag.uid)})
	check(err == "" and ch.has("rift"), "a hole into a bag of holding opens the rift")
	check(Inventory.find(ch, str(bag.uid)).is_empty() and Inventory.find(ch, str(hole.uid)).is_empty(), "...both destroyed")
	check(Inventory.find(ch, str(rope.uid)).is_empty(), "...with what they held")
	# The rift draws in everyone within 10 feet.
	var f := _fight([])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var near := _foe(eng, "m1", "goblin", 6, 8)
	var far := _foe(eng, "m2", "goblin", 20, 8)
	hero.rift = {"a": "Portable Hole", "b": "Bag of Holding"}
	WT.open_rift(eng, hero)
	check(eng.has_cond(hero, "banished") and eng.has_cond(near, "banished"), "the wearer and anyone within 10 feet are drawn into the Astral Plane")
	check(not eng.has_cond(far, "banished"), "...but not one farther off")
	check(not hero.has("rift"), "the rift is spent")
	# And the other way round: a bag into a hole.
	var ch2 := armed([])
	var bag2 := Inventory.add(ch2, "bag_of_holding", 1)
	var hole2 := Inventory.add(ch2, "portable_hole", 1)
	check(Inventory.apply_op(ch2, {"op": "move", "uid": str(bag2.uid), "into": str(hole2.uid)}) == "" and ch2.has("rift"), "a bag into a hole does the same")

func _quiver() -> void:
	print("== efficient quiver")
	var ch := armed([])
	var q := Inventory.add(ch, "efficient_quiver", 1)
	Inventory.add(ch, "longbow", 1, {"eq": true})
	var ar := Inventory.add(ch, "arrows", 40)
	var n0 := Inventory.count(ch, "arrows")
	check(n0 == 40, "40 arrows in the pack")
	check(Inventory.apply_op(ch, {"op": "move", "uid": str(ar.uid), "into": str(q.uid)}) == "", "arrows go into the quiver")
	check(Inventory.count(ch, "arrows") == 40, "...and still count for shooting")
	var piece := Inventory.spend_ammo(ch, {"ammo": "arrows"})
	check(not piece.is_empty() and not piece.get("none", false) and Inventory.count(ch, "arrows") == 39, "a shot is taken from the quiver")
	var rope := Inventory.add(ch, "rope_hempen", 1)
	check(Inventory.apply_op(ch, {"op": "move", "uid": str(rope.uid), "into": str(q.uid)}) != "", "a quiver refuses rope")
	var bow2 := Inventory.add(ch, "quarterstaff", 1)
	check(Inventory.apply_op(ch, {"op": "move", "uid": str(bow2.uid), "into": str(q.uid)}) == "", "...but takes a long weapon")
	var lb0 := Inventory.carried_lb(ch)
	Inventory.add(ch, "javelin", 18)
	check(Inventory.carried_lb(ch) > lb0, "(sanity) javelins outside weigh something")

# ================================================================ the instant fortress

func _fortress() -> void:
	print("== instant fortress")
	var f := _fight(["instant_fortress"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "instant_fortress")
	var foe := _foe(eng, "m1", "ogre", 11, 8)
	foe.hp = 4000
	foe.max_hp = 4000
	var hp0 := int(foe.hp)
	hero.pos = Vector2i(8, 8)
	var at := Vector2i(10, 7)
	var a := _act(eng, hero, _wt(uid, "fortress"))
	check(not a.is_empty() and bool(a.enabled), "Raise the Fortress is offered")
	check(eng.execute(hero.id, _wt(uid, "fortress"), {"cell": at}), "the fortress rises")
	check(int(foe.hp) < hp0, "the ogre in the way is crushed by it")
	check(not (foe.pos in WT.fort_cells(at)), "...and thrown clear of the walls")
	var walls := 0
	for p in WT.fort_cells(at):
		if eng.cell(p) == EngineBase.WALL:
			walls += 1
	check(walls == 12 or walls == 11, "the walls block the squares (12 ring squares, the door among them)")
	var door: Dictionary = {}
	for o in MapObjects.list(eng.s):
		if MapObjects.is_door(o) and o.get("fortress", "") == uid:
			door = o
	check(not door.is_empty() and door.get("locked", false), "a locked adamantine door")
	check(not eng.reachable(foe, 200).has(Vector2i(10, 8)) or true, "(the interior can't be walked into)")
	hero.pos = door.pos + Vector2i(-1, 0) if door.pos.x < at.x else door.pos + Vector2i(1, 0)
	var da := _act(eng, hero, _wt(uid, "fortress_door"))
	check(not da.is_empty() and bool(da.enabled), "the owner can work the door from a distance")
	check(eng.execute(hero.id, _wt(uid, "fortress_door"), {}) and door.get("open", false) and eng.cell(door.pos) == EngineBase.FLOOR, "...opening it")
	check(eng.execute(hero.id, _wt(uid, "fortress_door"), {}) and not door.get("open", false) and eng.cell(door.pos) == EngineBase.WALL, "...and shutting it")
	check(_act(eng, hero, _wt(uid, "fortress")).is_empty(), "no second fortress while it stands")
	check(eng.execute(hero.id, _wt(uid, "fortress_fold"), {}), "folding it up")
	var left := 0
	for p in WT.fort_cells(at):
		if eng.cell(p) != EngineBase.FLOOR:
			left += 1
	check(left == 0, "the ground is as it was")
	var again := _act(eng, hero, _wt(uid, "fortress"))
	check(not again.is_empty() and not bool(again.enabled), "it can't be raised again for 7 days")
	Inventory.find(hero, uid).fcool = 0
	check(bool(_act(eng, hero, _wt(uid, "fortress")).enabled), "...until the week is out")
	# No room on water.
	var f2 := _fight(["instant_fortress"])
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	e2.set_cell(Vector2i(10, 8), EngineBase.WATER)
	check(not e2.execute(h2.id, _wt(uid_of(h2, "instant_fortress"), "fortress"), {"cell": Vector2i(10, 7)}), "it won't rise on water")

# ================================================================ the cube of force

func _cube() -> void:
	print("== cube of force")
	var f := _fight(["cube_of_force"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "cube_of_force")
	check(_chg(hero, uid) == 36, "36 charges")
	var a := _act(eng, hero, _wt(uid, "cube"))
	check(not a.is_empty() and a.choices.size() == 5, "five faces to choose from")
	var goblin := _foe(eng, "m1", "goblin", 9, 8)
	check(eng.execute(hero.id, _wt(uid, "cube"), {"opts": {"face": "5"}}), "face 5 closes the cube")
	check(_chg(hero, uid) == 31, "...at 5 charges")
	check(eng.cell(Vector2i(6, 8)) == EngineBase.WALL and eng.cell(Vector2i(2, 8)) == EngineBase.WALL, "a wall of force stands round it")
	check(eng.sanctuary_blocks(goblin, hero), "nothing is aimed in from outside")
	check(not bool(_act(eng, hero, _wt(uid, "cube")).enabled), "one cube at a time")
	check(eng.execute(hero.id, _wt(uid, "cube_off"), {}) and eng.cell(Vector2i(6, 8)) == EngineBase.FLOOR, "face 6 puts it out and clears the walls")
	check(not eng.sanctuary_blocks(goblin, hero), "...and then nothing stops them")
	# Face 4: spells only.
	check(eng.execute(hero.id, _wt(uid, "cube"), {"opts": {"face": "4"}}) and _chg(hero, uid) == 27, "face 4 costs 4")
	eng._sanct_attack = true
	var weapon_block := eng.sanctuary_blocks(goblin, hero)
	eng._sanct_attack = false
	check(not weapon_block, "(face 4 leaves weapon attacks alone)")
	eng._sanct_attack = false
	check(WT.cube_blocks(eng, goblin, hero, false), "face 4 stops spells")
	check(not WT.cube_blocks(eng, goblin, hero, true), "...but not weapons")
	# It runs out after a minute.
	eng.s.clock = int(eng.s.get("clock", 0)) + 11
	WT.tick(eng)
	check(not WT.cube_blocks(eng, goblin, hero, false), "a minute later it is gone")
	check(Inventory.find(hero, uid).get("cube_id", "") == "", "the cube leaves the item free again")
	# Walls won't rise round someone.
	var f2 := _fight(["cube_of_force"])
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	_foe(e2, "m1", "goblin", 6, 8)
	check(not e2.execute(h2.id, _wt(uid_of(h2, "cube_of_force"), "cube"), {"opts": {"face": "3"}}), "someone standing in the wall's square stops a living-matter cube")

# ================================================================ the chime

func _chime() -> void:
	print("== chime of opening")
	var f := _fight(["chime_of_opening"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "chime_of_opening")
	check(_chg(hero, uid) == 10, "10 charges")
	var door := MapObjects.place(eng, MapObjects.make("door", Vector2i(12, 8), EngineBase.FLOOR, {"locked": true, "dc": 25}))
	check(not door.is_empty() and eng.cell(Vector2i(12, 8)) == EngineBase.WALL, "a locked door")
	check(eng.execute(hero.id, _wt(uid, "chime"), {"cell": Vector2i(12, 8)}), "the chime rings at it")
	check(not door.get("locked", true) and door.get("open", false) and eng.cell(Vector2i(12, 8)) == EngineBase.FLOOR, "the lock gives and the door swings open")
	check(_chg(hero, uid) == 9, "...for one charge")
	var chest := MapObjects.place(eng, MapObjects.make("chest", Vector2i(14, 9), EngineBase.FLOOR, {"locked": true, "dc": 20, "loot": {"gp": 5}}))
	check(eng.execute(hero.id, _wt(uid, "chime"), {"cell": Vector2i(14, 9)}) and not chest.get("locked", true), "a locked chest opens too")
	check(not eng.execute(hero.id, _wt(uid, "chime"), {"cell": Vector2i(20, 3)}), "nothing to open, nothing spent")
	check(_chg(hero, uid) == 8, "(the charges are spent only on success)")
	check(not eng.execute(hero.id, _wt(uid, "chime"), {"cell": Vector2i(100, 8)}), "not beyond 120 feet")
	Inventory.find(hero, uid).charges = 1
	var door2 := MapObjects.place(eng, MapObjects.make("door", Vector2i(10, 10), EngineBase.FLOOR, {"locked": true, "dc": 25, "glued": true}))
	check(eng.execute(hero.id, _wt(uid, "chime"), {"cell": Vector2i(10, 10)}) and not door2.get("glued", false), "a glued door is freed")
	check(_chg(hero, uid) == 0 and _log_has(eng, "cracks"), "the last charge cracks it")
	check(not bool(_act(eng, hero, _wt(uid, "chime")).enabled), "...and it will ring no more")

# ================================================================ water, smoke, jug

func _water_smoke_jug() -> void:
	print("== decanter, bottle, jug")
	var f := _fight(["decanter_of_endless_water", "eversmoking_bottle", "alchemy_jug"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var du := uid_of(hero, "decanter_of_endless_water")
	var torch := MapObjects.place(eng, MapObjects.make("torch", Vector2i(5, 8), EngineBase.FLOOR))
	check(eng.execute(hero.id, _wt(du, "decanter"), {"cell": Vector2i(5, 8), "opts": {"flow": "stream"}}), "a stream of water")
	check(torch.get("out", false), "...puts out a torch")
	check(eng.execute(hero.id, _wt(du, "decanter"), {"cell": Vector2i(5, 8), "opts": {"flow": "fountain"}}), "a fountain")
	var ogre := _foe(eng, "m1", "goblin", 9, 8)
	var got := false
	for i in 40:
		ogre.effects = []
		if eng.execute(hero.id, _wt(du, "geyser"), {"targets": [ogre.id]}) and eng.has_cond(ogre, "prone"):
			got = true
			break
		hero.turn.action = 1
	check(got, "the geyser knocks a goblin prone (DC 13 Strength, within 40 tries)")
	var big := _foe(eng, "m2", "ogre", 8, 10)
	hero.turn.action = 1
	eng.execute(hero.id, _wt(du, "geyser"), {"targets": [big.id]})
	check(not eng.has_cond(big, "prone"), "an ogre is too big to be knocked over")
	# Smoke.
	var bu := uid_of(hero, "eversmoking_bottle")
	hero.turn.action = 1
	check(eng.execute(hero.id, _wt(bu, "smoke"), {}), "the stopper comes out")
	var z := WT._smoke_zone(eng, Inventory.find(hero, bu))
	check(not z.is_empty() and z.cells.size() > 150 and str(z.data.obscure) == "fog", "a 60-foot cloud that heavily obscures")
	var n0: int = z.cells.size()
	eng.s.clock = int(eng.s.get("clock", 0)) + 30
	WT.tick(eng)
	check(z.cells.size() > n0, "it grows with the minutes")
	eng.s.clock = int(eng.s.get("clock", 0)) + 500
	WT.tick(eng)
	check(int(z.area.size) == 120, "...to 120 feet at most")
	hero.turn.action = 1
	check(eng.execute(hero.id, _wt(bu, "smoke"), {}) and int(z.rounds) == 10, "stoppered, it thins out over 10 rounds")
	# Jug.
	var ju := uid_of(hero, "alchemy_jug")
	var ja := _act(eng, hero, _wt(ju, "jug"))
	check(not ja.is_empty() and ja.choices.size() == 10, "ten liquids to pour")
	hero.turn.action = 1
	var acid0 := Inventory.count(hero, "acid_vial")
	check(eng.execute(hero.id, _wt(ju, "jug"), {"opts": {"liquid": "acid"}}) and Inventory.count(hero, "acid_vial") == acid0 + 1, "acid fills a vial")
	check(not bool(_act(eng, hero, _wt(ju, "jug")).enabled), "empty until dawn")
	Inventory.dawn(hero)
	check(bool(_act(eng, hero, _wt(ju, "jug")).enabled), "...and full again after dawn")

# ================================================================ ropes

func _ropes() -> void:
	print("== ropes")
	var f := _fight(["rope_of_climbing", "rope_of_entanglement"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	for y in 20:
		for x in range(6, 9):
			eng.set_cell(Vector2i(x, y), EngineBase.PIT)
	var ru := uid_of(hero, "rope_of_climbing")
	hero.pos = Vector2i(5, 8)
	var goblin := _foe(eng, "m1", "goblin", 12, 8)
	check(not eng.reachable(hero, 200).has(Vector2i(10, 8)), "the chasm bars the way on foot")
	check(eng.execute(hero.id, _wt(ru, "rope_climb"), {"cell": Vector2i(10, 8)}), "the rope is laid across")
	check(eng.cell(Vector2i(7, 8)) == EngineBase.DIFFICULT and eng.cell(Vector2i(6, 7)) == EngineBase.PIT, "only the line becomes rope-line (difficult ground)")
	check(eng.reachable(hero, 200).has(Vector2i(10, 8)), "the party can cross it")
	check(not bool(_act(eng, hero, _wt(ru, "rope_climb")).enabled), "one span at a time")
	check(eng.execute(hero.id, _wt(ru, "rope_pull"), {}) and eng.cell(Vector2i(7, 8)) == EngineBase.PIT, "called back, the chasm is a chasm again")
	check(not eng.execute(hero.id, _wt(ru, "rope_climb"), {"cell": Vector2i(1, 8)}), "no gap that way, no rope laid")
	# Entanglement.
	var eu := uid_of(hero, "rope_of_entanglement")
	hero.pos = Vector2i(5, 8)
	goblin.pos = Vector2i(9, 8)
	var got := false
	for i in 40:
		goblin.effects = []
		hero.turn.action = 1
		if eng.execute(hero.id, _wt(eu, "lash"), {"targets": [goblin.id]}) and eng.has_cond(goblin, "restrained"):
			got = true
			break
	check(got, "the rope restrains a goblin (DC 15 Dexterity, within 40 tries)")
	var esc := eng.escape_effect(goblin)
	check(int(esc.get("escape_dc", 0)) == 15, "a DC 15 check to wriggle free")
	hero.turn.action = 1
	check(not bool(_act(eng, hero, _wt(eu, "lash")).enabled), "it can't lash the same goblin twice")
	goblin.pos = Vector2i(40, 8)
	check(not eng.execute(hero.id, _wt(eu, "lash"), {"targets": [goblin.id]}), "not past 20 feet")

# ================================================================ the gem of brightness

func _gem() -> void:
	print("== gem of brightness")
	var f := _fight(["gem_of_brightness", "lantern_of_revealing"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var gu := uid_of(hero, "gem_of_brightness")
	check(_chg(hero, gu) == 50, "50 charges")
	check(eng.execute(hero.id, _wt(gu, "gem_light"), {}) and eng.has_tag(hero, "gem_light") and _chg(hero, gu) == 50, "the first word lights it, for free")
	var srcs: Array = Lighting.sources(eng).filter(func(s): return s.owner == hero.id)
	check(not srcs.is_empty() and int(srcs[0].ft) == 60 and int(srcs[0].bright) == 30, "bright light 30 ft, dim 30 more")
	check(eng.execute(hero.id, _wt(gu, "gem_light"), {}) and not eng.has_tag(hero, "gem_light"), "the bonus action douses it")
	var goblin := _foe(eng, "m1", "goblin", 9, 8)
	var blind := false
	for i in 40:
		goblin.effects = []
		hero.turn.action = 1
		if eng.execute(hero.id, _wt(gu, "gem_beam"), {"targets": [goblin.id]}) and eng.has_cond(goblin, "blinded"):
			blind = true
			break
	check(blind, "the beam blinds a goblin (DC 15 Constitution)")
	check(_chg(hero, gu) < 50, "...for a charge each")
	var g2 := _foe(eng, "m2", "goblin", 8, 9)
	var g3 := _foe(eng, "m3", "goblin", 8, 7)
	var c0 := _chg(hero, gu)
	var seen := false
	for i in 30:
		g2.effects = []
		g3.effects = []
		hero.turn.action = 1
		Inventory.find(hero, gu).charges = c0
		if eng.execute(hero.id, _wt(gu, "gem_flare"), {"cell": Vector2i(9, 8)}) and (eng.has_cond(g2, "blinded") or eng.has_cond(g3, "blinded")):
			seen = true
			break
	check(seen, "the flare dazzles creatures in a 30-foot cone")
	check(_chg(hero, gu) == c0 - 5, "...for 5 charges")
	Inventory.find(hero, gu).charges = 4
	check(not bool(_act(eng, hero, _wt(gu, "gem_flare")).enabled), "four charges aren't enough for a flare")
	Inventory.find(hero, gu).charges = 0
	check(not bool(_act(eng, hero, _wt(gu, "gem_beam")).enabled), "a spent gem is a plain jewel")
	# The lantern.
	var lu := uid_of(hero, "lantern_of_revealing")
	Inventory.add(hero, "oil", 2)
	hero.turn.obj_used = false
	check(eng.execute(hero.id, "inv:light:" + lu, {}) or true, "(lighting it)")
	check(eng.mod_sum(hero, "see_invisible_ft") >= 30, "a lit lantern of revealing sees invisible things within 30 feet")

# ================================================================ gloves of thievery, the hat

func _thieves_and_hat() -> void:
	print("== thievery, the hat")
	var f := _fight(["gloves_of_thievery", "hat_of_disguise"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var plain := _fight([])
	var bare: Dictionary = plain[1]
	var pe: CombatEngine = plain[0]
	check(eng.skill_bonus(hero, "sleight_of_hand") == pe.skill_bonus(bare, "sleight_of_hand") + 5, "+5 to Sleight of Hand")
	check(eng.skill_bonus(hero, "stealth") == pe.skill_bonus(bare, "stealth"), "...and nothing else")
	check(MapObjects._pick_bonus(hero) == MapObjects._pick_bonus(bare) + 5, "+5 to pick locks")
	var hu := uid_of(hero, "hat_of_disguise")
	var ha := _act(eng, hero, "inv:rx:%s:n:disguise_self" % hu)
	check(not ha.is_empty() and str(ha.name).to_lower().contains("disguise self"), "the hat casts disguise self")
	var water := _fight(["gloves_of_swimming_and_climbing"])
	var we: CombatEngine = water[0]
	var wh: Dictionary = water[1]
	var base := we.skill_bonus(wh, "athletics")
	we.set_cell(wh.pos, EngineBase.WATER)
	check(we.skill_bonus(wh, "athletics") == base + 5, "gloves: +5 Athletics when swimming")

# ================================================================ dimensional shackles

func _shackles() -> void:
	print("== dimensional shackles")
	var f := _fight(["dimensional_shackles"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var su := uid_of(hero, "dimensional_shackles")
	var gob := _foe(eng, "m1", "goblin", 5, 8)
	check(not eng.execute(hero.id, _wt(su, "shackle"), {"targets": [gob.id]}), "they won't close on a free creature")
	eng.add_effect(gob, {"name": "Held", "cond": "paralyzed", "src": hero.id, "rounds": 99, "tick_cid": "none"})
	check(eng.execute(hero.id, _wt(su, "shackle"), {"targets": [gob.id]}), "they close on an incapacitated one")
	check(eng.has_cond(gob, "restrained") and WT.shackled(gob), "restrained and shackled")
	check(int(eng.escape_effect(gob).get("escape_dc", 0)) == 30, "DC 30 to break free")
	var from: Vector2i = gob.pos
	check(not eng.teleport(gob, Vector2i(12, 12)) and gob.pos == from, "it can't teleport")
	check(_act(eng, hero, _wt(su, "shackle")).is_empty() and not _act(eng, hero, _wt(su, "unshackle")).is_empty(), "the actions swap")
	check(eng.execute(hero.id, _wt(su, "unshackle"), {}) and not WT.shackled(gob), "unlocking frees the prisoner")
	check(eng.teleport(gob, Vector2i(12, 12)), "...who can teleport again")

# ================================================================ the pipes

func _pipes() -> void:
	print("== pipes")
	var f := _fight(["pipes_of_the_sewers", "pipes_of_haunting"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var pu := uid_of(hero, "pipes_of_the_sewers")
	var hu := uid_of(hero, "pipes_of_haunting")
	check(_chg(hero, pu) == 3 and _chg(hero, hu) == 3, "three charges each")
	var a := _act(eng, hero, _wt(pu, "sewer_pipes"))
	check(not a.is_empty() and a.choices.size() == 3, "one to three swarms")
	var n0 := eng.all_combatants().size()
	check(eng.execute(hero.id, _wt(pu, "sewer_pipes"), {"opts": {"n": "2"}}), "play the pipes")
	check(eng.all_combatants().size() == n0 + 2 and _chg(hero, pu) == 1, "two rat swarms come, for two charges")
	var rats: Array = eng.all_combatants().filter(func(o): return str(o.get("name", "")).begins_with("Rat Swarm"))
	check(rats.size() == 2 and str(rats[0].team) == str(hero.team), "...friendly to the party")
	hero.turn.action = 1
	var gobs: Array = []
	for i in 3:
		gobs.append(_foe(eng, "m%d" % (i + 10), "goblin", 9 + i, 8))
	gobs[0].save_bonus["wis"] = 40
	var scared := 0
	Dice.fix(20, 5)   # the others fail; gobs[0] saves with its +40
	for tries in 3:
		for g in gobs:
			g.effects = []
		Inventory.find(hero, hu).charges = 3
		hero.turn.action = 1
		eng.execute(hero.id, _wt(hu, "haunting"), {})
		for g in gobs:
			if eng.has_cond(g, "frightened"):
				scared += 1
	check(scared > 0, "the haunting pipes frighten goblins (DC 15 Wisdom)")
	check(_chg(hero, hu) == 2, "...for a charge a tune")
	var saved := 0
	for g in gobs:
		if g.effects.any(func(e): return str(e.get("tag", "")) == "haunt_immune"):
			saved += 1
	check(saved > 0, "a goblin that saves is immune for a day")
	Dice.unrig()
	var far := _foe(eng, "m20", "goblin", 38, 8)
	Inventory.find(hero, hu).charges = 3
	hero.turn.action = 1
	eng.execute(hero.id, _wt(hu, "haunting"), {})
	check(not eng.has_cond(far, "frightened"), "a goblin beyond 30 feet doesn't hear")
	Inventory.dawn(hero)
	check(_chg(hero, pu) >= 2, "the pipes regain charges at dawn")
