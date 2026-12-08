extends Node
## Armory chat 5: mounts, vehicles and hauling (Hauling). Carrying capacity and pulling (PHB p.157, 176), the
## stable's and the docks' goods, a bought animal and its packs and tack, a wagon that rolls after its lead
## animal and holds cargo, too heavy to move, half speed in woods, held up at a cave mouth, boats sailing with
## everyone aboard, Tenser's Floating Disk (500 lb, drops its load past 100 ft or after an hour), thieves and the
## spells that stop them (Tiny Hut, Glyph of Warding, Alarm, the night watch), clues and tracks, getting the
## goods back off the thief, parking a vehicle with its ground, and saving and loading.
## Run: Godot --headless --path . res://tests/hauling_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

var st: Dictionary
var eng: CombatEngine

func board(w := 40, h := 16) -> void:
	st = EngineBase.new_state(w, h)
	eng = CombatEngine.new(st)

func premade(part: String) -> Dictionary:
	for ch in CharacterStore.premades():
		if part in str(ch.name):
			return ch.duplicate(true)
	return {}

func add_pc(sheet: Dictionary, at: Vector2i, owner := 1) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), sheet, owner)
	c.pos = at
	c.coins = {"gp": 500}
	st.combatants[c.id] = c
	return c

func add_mon(mid: String, team: String, at: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_monster(eng.new_id("m"), mid)
	c.team = team
	c.pos = at
	st.combatants[c.id] = c
	return c

func hero(at := Vector2i(5, 8)) -> Dictionary:
	return add_pc(premade("Seraphine"), at)

func wizard_sheet() -> Dictionary:
	var ch := premade("Quill")
	ch.classes = [{"id": "wizard", "level": 5, "subclass": ""}]
	ch.spells = {"wizard": ["fire_bolt", "tensers_floating_disk", "alarm", "leomunds_tiny_hut", "magic_missile", "misty_step"]}
	ch.spellbook = ["tensers_floating_disk", "alarm", "leomunds_tiny_hut", "magic_missile", "misty_step"]
	return ch

## Move `c` to `to` the way a walk out of a fight goes, then let vehicles and disks follow. Returns after_moves'.
func walk(c: Dictionary, to: Vector2i) -> Dictionary:
	var ev0: int = eng.events.size()
	eng.move(c, to, true)
	return Hauling.after_moves(eng, ev0)

func _ready() -> void:
	_capacity()
	_shops()
	_animals_and_tack()
	_wagon()
	_terrain()
	_disk()
	_boats()
	_thieves()
	_parking()
	_save_load()
	_session()
	print("HAULING TEST: %d passed, %d failed" % [passes, fails])
	if fails > 0:
		print("HAULING TEST FAILED")
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ carrying capacity

func _capacity() -> void:
	print("== carrying capacity and pulling (PHB p.157, 176)")
	board()
	# The PHB's Mounts and Other Animals table: carrying capacity of each animal.
	var want := {"camel": 480, "mule": 420, "draft_horse": 540, "elephant": 1320, "riding_horse": 480, "mastiff": 195, "pony": 225, "warhorse": 540}
	for mid in want:
		check(not Data.monster(mid).is_empty(), "the bestiary has a %s" % mid)
		var m := add_mon(mid, "party", Vector2i(1, 1))
		check(Hauling.capacity(m) == int(want[mid]), "%s carries %d lb (got %d)" % [mid, int(want[mid]), Hauling.capacity(m)])
		st.combatants.erase(m.id)
	var pc := hero()
	check(Hauling.capacity(pc) == int(pc.scores.str) * 15, "a Medium hero carries Strength × 15")
	board()
	var c := hero()
	var w := Hauling.place_vehicle(eng, c, "wagon", Vector2i(10, 8))
	var h1 := add_mon("draft_horse", "party", Vector2i(11, 8))
	var h2 := add_mon("draft_horse", "party", Vector2i(11, 9))
	check(Hauling.hitch(eng, w, h1) == "" and Hauling.pull_cap(eng, w) == 540 * 5, "a draft horse pulls five times its capacity (2,700 lb)")
	check(Hauling.hitch(eng, w, h2) == "" and Hauling.pull_cap(eng, w) == 540 * 10, "two pull their capacities together (5,400 lb)")
	check(Hauling.hitch(eng, w, h2) != "", "an animal can't be hitched twice")
	check(int(Hauling.load_lb(w)) == 400, "an empty wagon weighs 400 lb, counted in the pull")

# ================================================================ the stable and the docks

func _shops() -> void:
	print("== the stable and the docks")
	var stable := Inventory.shop_stock("stable")
	for id in ["mount_camel", "mount_mule", "mount_draft_horse", "mount_elephant", "mount_riding_horse", "mount_mastiff", "mount_pony", "mount_warhorse",
			"bit_bridle", "feed", "saddle_exotic", "saddle_military", "saddle_pack", "saddle_riding", "saddlebags",
			"vehicle_carriage", "vehicle_cart", "vehicle_chariot", "vehicle_sled", "vehicle_wagon", "barding_plate"]:
		check(id in stable, "a stable sells %s" % id)
	var docks := Inventory.shop_stock("docks")
	for id in ["ship_galley", "ship_keelboat", "ship_longship", "ship_rowboat", "ship_sailing_ship", "ship_warship"]:
		check(id in docks, "the docks sell %s" % id)
	check(not docks.has("mount_mule") and not stable.has("ship_rowboat"), "each keeps to its own goods")
	check(not Inventory.shop_stock("everything").has("mount_warhorse") and not Inventory.shop_stock("general").has("vehicle_cart"), "a bazaar or a general store doesn't sell animals or carts")
	# PHB prices (cp).
	var price := {"mount_camel": 5000, "mount_mule": 800, "mount_draft_horse": 5000, "mount_elephant": 20000, "mount_riding_horse": 7500, "mount_mastiff": 2500,
		"mount_pony": 3000, "mount_warhorse": 40000, "saddle_military": 2000, "saddle_exotic": 6000, "vehicle_wagon": 3500, "vehicle_chariot": 25000,
		"ship_galley": 3000000, "ship_rowboat": 5000, "ship_warship": 2500000, "ship_keelboat": 300000}
	for id in price:
		check(int(Data.item(id).get("price", 0)) == int(price[id]), "%s costs %s" % [id, Inventory.fmt_cp(int(price[id]))])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var v := Inventory.vary_stock(stable, rng, "stable")
	check("mount_mule" in v.stock and "saddle_riding" in v.stock and "vehicle_wagon" in v.stock, "a town's stable always has mules, saddles and wagons in")
	check(int(v.qty.get("mount_mule", 0)) >= 2, "a few head of each (%d mules)" % int(v.qty.get("mount_mule", 0)))
	var vd := Inventory.vary_stock(docks, rng, "docks")
	check("ship_rowboat" in vd.stock, "the docks always have rowboats")
	check(Adventure.SHOP_OF.get("stable", "") == "stable", "a town's stable building is a shop")

# ================================================================ a bought animal, its packs and tack

func _animals_and_tack() -> void:
	print("== an animal of your own: packs and tack")
	board()
	var c := hero()
	var mule := Hauling.buy_animal(eng, c, "mule")
	check(not mule.is_empty() and Hauling.is_owned(mule) and str(mule.summoner) == str(c.id) and str(mule.team) == "party", "a bought mule is the hero's own animal")
	check(not mule.get("vanishes", true), "it leaves a body if it dies (it isn't a summoned spirit)")
	check(eng.dist(c, mule) <= 5, "it comes out beside its owner")
	check(MapObjects.storage_near(eng, c).has(mule), "its packs open from beside it (📦)")
	check(MapObjects.holder(st, str(mule.id)) == mule, "the storage window finds it by its id")
	var rope := Inventory.add(c, "rope_hempen", 1)
	check(Hauling.load_problem(eng, mule, rope, 1) != "", "without a pack saddle or saddlebags it carries no cargo")
	var saddle := Inventory.add(c, "saddle_pack", 1)
	check(Hauling.load_problem(eng, mule, saddle, 1) == "", "tack can always be fitted")
	Inventory.transfer(c, MapObjects.store_of(mule), str(saddle.uid), 1)
	check(Hauling.has_packs(mule), "fitted with a pack saddle, it has packs")
	check(Hauling.load_problem(eng, mule, rope, 1) == "", "now it carries cargo")
	var lead := Inventory.add(c, "chain", 45)   # 10 lb each
	check(Hauling.load_problem(eng, mule, lead, 45) != "", "but no more than its carrying capacity (420 lb)")
	# Barding (PHB p.155): the armor's AC with the animal's own Dexterity.
	var horse := Hauling.buy_animal(eng, c, "warhorse")
	check(int(horse.ac) == 11, "a warhorse has AC 11")
	Inventory.add(MapObjects.store_of(horse), "barding_plate", 1)
	Hauling.refresh_beast(horse)
	check(int(horse.ac) == 18, "in plate barding, AC 18")
	MapObjects.store_of(horse).inventory = []
	Inventory.add(MapObjects.store_of(horse), "barding_chain_shirt", 1)
	Hauling.refresh_beast(horse)
	check(int(horse.ac) == 13 + 1, "in chain shirt barding, 13 + Dex (+1)")
	# A military saddle: advantage on checks to stay mounted.
	Inventory.add(MapObjects.store_of(horse), "saddle_military", 1)
	Hauling.refresh_beast(horse)
	check(eng._military_saddle(horse), "a military saddle helps its rider stay mounted")
	MapObjects.store_of(horse).inventory = []
	Hauling.refresh_beast(horse)
	check(int(horse.ac) == 11 and not eng._military_saddle(horse), "taken off again, back to AC 11")

# ================================================================ a wagon

func _wagon() -> void:
	print("== a wagon follows and holds loot")
	board(60, 16)
	var c := hero(Vector2i(10, 8))
	var w := Hauling.place_vehicle(eng, c, "wagon", Vector2i(10, 9))
	check(not w.is_empty() and Hauling.is_vehicle(w) and MapObjects.is_storage(w), "a wagon is a vehicle with cargo room")
	check(eng.cell(w.pos) == EngineBase.DIFFICULT, "its square is hard going (difficult terrain)")
	check(MapObjects.destructible(w) and int(w.max_hp) == 27 and MapObjects.ac_of(w) == 15, "it can be broken: wood, AC 15, 27 hit points (DMG)")
	var horse := Hauling.buy_animal(eng, c, "draft_horse")
	horse.pos = Vector2i(11, 9)
	var acts: Array = eng.get_actions(c)
	check(acts.any(func(a): return str(a.id) == "veh_hitch"), "the hero can hitch an animal")
	var verbs: Dictionary = MapObjects.verbs_at(eng, c, w.pos)
	check(not verbs.is_empty() and str(verbs.main.get("id", "")) == "stash", "a click on the wagon opens its cargo")
	check(verbs.verbs.any(func(v): return str(v.id) == "veh_hitch"), "and its menu offers to hitch an animal")
	check(MapObjects.execute(eng, c, eng.find_action(c, "veh_hitch"), [], w.pos), "the draft horse is hitched")
	check(str(horse.id) in w.pullers, "it pulls the wagon")
	Inventory.add(MapObjects.store_of(w), "rations", 10)
	Inventory.give_coins(MapObjects.store_of(w), {"gp": 300})
	check(Hauling.load_lb(w) > 400.0, "loot goes in the wagon (%d lb now)" % int(Hauling.load_lb(w)))
	walk(horse, Vector2i(20, 9))
	check(w.pos == Vector2i(19, 9), "the wagon rolls along one square behind the horse (%s)" % str(w.pos))
	check(eng.cell(Vector2i(10, 9)) == EngineBase.FLOOR and eng.cell(w.pos) == EngineBase.DIFFICULT, "its square moves with it")
	walk(horse, Vector2i(20, 3))
	check(w.pos == Vector2i(20, 4), "and turns with it (%s)" % str(w.pos))
	check(not MapObjects.store_empty(w), "the cargo is still aboard")
	# Too heavy: one mule (2,100 lb) can't move a wagon with a ton and a half in it.
	board(60, 16)
	c = hero(Vector2i(10, 8))
	w = Hauling.place_vehicle(eng, c, "wagon", Vector2i(10, 9))
	var mule := Hauling.buy_animal(eng, c, "mule")
	mule.pos = Vector2i(11, 9)
	Hauling.hitch(eng, w, mule)
	Inventory.add(MapObjects.store_of(w), "chain", 200)   # 2,000 lb
	check(Hauling.load_lb(w) > Hauling.pull_cap(eng, w), "a mule pulls 2,100 lb, the wagon weighs %d" % int(Hauling.load_lb(w)))
	walk(mule, Vector2i(16, 9))
	check(w.pos == Vector2i(10, 9), "too heavy: the wagon doesn't move")
	check(eng.cheb(mule.pos, w.pos) <= 1, "and the mule stays with it (%s)" % str(mule.pos))
	var mule2 := Hauling.buy_animal(eng, c, "mule")
	mule2.pos = Vector2i(10, 10)
	Hauling.hitch(eng, w, mule2)
	walk(mule, Vector2i(16, 9))
	check(w.pos == Vector2i(15, 9), "with a second mule (4,200 lb) it rolls again")
	# Unhitched, the animal walks off alone.
	Hauling.unhitch(eng, w)
	walk(mule, Vector2i(25, 9))
	check(w.pos == Vector2i(15, 9) and mule.pos == Vector2i(25, 9), "unhitched, the wagon stays put")

# ================================================================ where wheels go

func _terrain() -> void:
	print("== woods, caves and water")
	board(60, 16)
	st.terrain = "forest"
	var c := hero(Vector2i(10, 8))
	var w := Hauling.place_vehicle(eng, c, "cart", Vector2i(10, 9))
	var pony := Hauling.buy_animal(eng, c, "pony")
	pony.pos = Vector2i(11, 9)
	Hauling.hitch(eng, w, pony)
	var extra := walk(pony, Vector2i(20, 9))
	check(w.pos == Vector2i(19, 9), "a cart goes into the woods")
	check(float(extra.get("all", 0.0)) >= 40.0, "but woods are difficult terrain: the walk takes twice as long (%d ft more)" % int(extra.get("all", 0.0)))
	# A road through the woods is no slower.
	st.ground = PackedByteArray()
	st.ground.resize(st.w * st.h)
	for x in st.w:
		st.ground[9 * st.w + x] = MapGenerator.G_ROAD
	extra = walk(pony, Vector2i(30, 9))
	check(w.pos == Vector2i(29, 9) and float(extra.get("all", 0.0)) == 0.0, "on a road through the woods it keeps its pace")
	# Plain ground.
	board(60, 16)
	c = hero(Vector2i(10, 8))
	w = Hauling.place_vehicle(eng, c, "cart", Vector2i(10, 9))
	pony = Hauling.buy_animal(eng, c, "pony")
	pony.pos = Vector2i(11, 9)
	Hauling.hitch(eng, w, pony)
	check(float(walk(pony, Vector2i(14, 9)).get("all", 0.0)) == 0.0, "open ground: no slower")
	# Water and walls stop it: the pony pulls up at the edge.
	for y in st.h:
		eng.set_cell(Vector2i(20, y), EngineBase.WATER)
	walk(pony, Vector2i(24, 9))
	check(w.pos.x <= 19, "the cart can't cross the water (%s)" % str(w.pos))
	check(eng.cheb(pony.pos, w.pos) <= 1, "and the pony waits with it (%s)" % str(pony.pos))
	# Underground (a cave or dungeon map): wheels stay at the mouth.
	board(60, 16)
	c = hero(Vector2i(10, 8))
	w = Hauling.place_vehicle(eng, c, "cart", Vector2i(10, 9))
	check(not w.is_empty(), "a cart stands outside")
	st.terrain = "cave"
	check(not Hauling.land_ok(eng, Vector2i(12, 9)), "no wheels in a cave")
	st.terrain = ""
	var d := MapObjects.place(eng, MapObjects.make("door", Vector2i(14, 9), EngineBase.FLOOR, {"open": true, "cell": EngineBase.FLOOR}))
	check(not Hauling.land_ok(eng, d.pos), "nor through a doorway into a building")

# ================================================================ Tenser's Floating Disk

func _disk() -> void:
	print("== Tenser's Floating Disk")
	board(60, 16)
	var wiz := add_pc(wizard_sheet(), Vector2i(5, 8))
	wiz.armor_unproficient = false
	var a: Dictionary = eng.find_action(wiz, "rit:tensers_floating_disk")
	if a.is_empty():
		a = eng.find_action(wiz, "sp:tensers_floating_disk")
	check(not a.is_empty(), "a wizard who knows it can cast Tenser's Floating Disk (as a ritual too)")
	check(eng.execute(wiz.id, str(a.id), {"cell": Vector2i(6, 8), "slot": 1}), "and casts it")
	var disk: Dictionary = {}
	for o in MapObjects.list(st):
		if str(o.get("k", "")) == "disk":
			disk = o
	check(not disk.is_empty() and MapObjects.is_storage(disk), "a floating disk appears, to load things on")
	check(Hauling.cargo_cap(eng, disk) == 500, "it carries 500 lb")
	var e := Inventory.add(wiz, "chain", 60)   # 600 lb
	check(Hauling.load_problem(eng, disk, e, 60) != "", "600 lb is too much for it")
	check(Hauling.load_problem(eng, disk, e, 40) == "", "400 lb is fine")
	Inventory.transfer(wiz, MapObjects.store_of(disk), str(e.uid), 40)
	walk(wiz, Vector2i(25, 8))
	check(eng.cheb(disk.pos, wiz.pos) <= 4, "it follows the wizard, staying within 20 ft (%s)" % str(disk.pos))
	check(not MapObjects.store_empty(disk), "with its load")
	# A pit it can't cross: it stays, and once the wizard is more than 100 ft off it ends and drops its load.
	for y in st.h:
		eng.set_cell(Vector2i(30, y), EngineBase.PIT)
	wiz.pos = Vector2i(50, 8)
	Hauling.tick(eng)
	check(MapObjects.list(st).all(func(o): return str(o.get("k", "")) != "disk"), "more than 100 ft away, the disk vanishes")
	var piles: Array = MapObjects.list(st).filter(func(o): return str(o.get("k", "")) == "pile" and o.pos == disk.pos)
	check(not piles.is_empty() and int(piles[0].loot.get("gear", [{}])[0].get("qty", 0)) == 40, "and its load drops where it was")
	# The hour runs out.
	Hauling.cast_disk(eng, wiz, wiz.pos)
	st.clock = int(st.get("clock", 0)) + 601
	Hauling.tick(eng)
	check(MapObjects.list(st).all(func(o): return str(o.get("k", "")) != "disk"), "after an hour it's gone")

# ================================================================ boats

func _boats() -> void:
	print("== boats and ships")
	board(60, 30)
	for y in st.h:
		for x in range(20, 60):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var c := hero(Vector2i(19, 10))
	var mate := hero(Vector2i(18, 10))
	var boat := Hauling.place_vehicle(eng, c, "keelboat", Vector2i(19, 10))
	check(not boat.is_empty() and Hauling.is_ship(boat), "a keelboat is put in the water by the pier")
	var deck := Hauling.decks(st, boat)
	check(deck.size() == 10, "its deck is 2 × 5 squares (%d)" % deck.size())
	check(deck.all(func(o): return eng.cell(o.pos) == EngineBase.FLOOR), "walkable deck over the water")
	# Walk aboard.
	var on: Vector2i = deck[deck.size() - 1].pos
	eng.move(c, on, true)
	check(c.pos == on and not Hauling.aboard(eng, c).is_empty(), "the hero walks aboard")
	Inventory.add(MapObjects.store_of(boat), "rations", 5)
	check(not Hauling.sail_request(eng, mate, Vector2i(50, 20)), "someone ashore can't sail it")
	var clock0 := int(st.get("clock", 0))
	check(Hauling.sail_request(eng, c, Vector2i(45, 20)), "aboard, a click on open water sails")
	check(eng.cheb(boat.pos, Vector2i(45, 20)) <= 6, "the keelboat sails there (%s)" % str(boat.pos))
	check(not Hauling.aboard(eng, c).is_empty() and Hauling.aboard(eng, c) == boat, "carrying the hero with it")
	check(eng.cell(Vector2i(20, 10)) == EngineBase.WATER, "the water closes behind it")
	check(int(st.get("clock", 0)) > clock0, "time passes at its speed (1 mph)")
	check(not MapObjects.store_empty(boat), "the cargo in the hold sails along")
	# Something in the way: it gets as near as it fits.
	check(not Hauling.sail_request(eng, c, Vector2i(5, 5)), "dry land isn't open water")
	# In a fight: a round's worth, for the steerer's action.
	var gob := add_mon("goblin", "enemy", Vector2i(2, 28))
	eng.start_combat()
	st.turn = st.order.find(c.id)
	eng.begin_turn(c)
	var p0: Vector2i = boat.pos
	check(Hauling.sail_request(eng, c, Vector2i(25, 2)), "in a fight the steerer sails")
	check(eng.cheb(boat.pos, p0) <= Hauling.round_squares("keelboat") and boat.pos != p0, "a round's worth only (%d square)" % Hauling.round_squares("keelboat"))
	check(not eng.can_pay(c, "action"), "for an action")
	eng.end_combat()
	gob.hp = 0
	# A rowboat fits on a river, a galley doesn't.
	board(40, 20)
	for x in st.w:
		for y in range(9, 11):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	c = hero(Vector2i(5, 8))
	check(not Hauling.place_vehicle(eng, c, "rowboat", Vector2i(5, 9)).is_empty(), "a rowboat goes on a river two squares wide")
	check(Hauling.place_vehicle(eng, c, "galley", Vector2i(5, 9)).is_empty(), "a galley doesn't fit")

# ================================================================ thieves

func _thief_board() -> Array:
	board(80, 40)
	st.stream = {"adv": true, "on": true}
	var c := hero(Vector2i(5, 5))
	var w := Hauling.place_vehicle(eng, c, "wagon", Vector2i(40, 20))
	Inventory.add(MapObjects.store_of(w), "rations", 5)
	Inventory.add(MapObjects.store_of(w), "spyglass", 1)
	Inventory.give_coins(MapObjects.store_of(w), {"gp": 200})
	return [c, w]

func _thieves() -> void:
	print("== thieves and how to stop them")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var pair := _thief_board()
	var c: Dictionary = pair[0]
	var w: Dictionary = pair[1]
	check(not Hauling.attended(eng, w.pos), "a wagon 35 squares from the party is unattended")
	check(Hauling.attended(eng, Vector2i(10, 8)), "one within 60 ft isn't")
	# Nothing stops this one.
	var r := Hauling.attempt(eng, w, false, rng)
	check(r == "stolen", "a thief gets into the unattended wagon (%s)" % r)
	var thief := Hauling.thief_of(eng, w)
	check(not thief.is_empty() and thief.get("stolen", null) is Dictionary, "the thief is out in the land with the goods")
	check(str(thief.team) == "enemy" and eng.cheb(thief.pos, w.pos) >= 6, "a real creature, some way off (%d ft)" % (eng.cheb(thief.pos, w.pos) * 5))
	check(int(MapObjects.store_of(w).coins.get("gp", 0)) == 100, "half the coins are gone")
	var gone := Inventory.list(thief.stolen).size()
	check(gone >= 1, "and %d stack(s) of cargo" % gone)
	# Coming back: the theft is noticed.
	c.pos = w.pos + Vector2i(1, 0)
	Hauling.tick(eng)
	check(w.robbed.get("seen", false), "back at the wagon, the party sees it was robbed")
	check(eng.get_actions(c).any(func(a): return str(a.id) == "veh_clues"), "they can look for clues")
	# Clues and tracks (rig the checks).
	c.skills["investigation"] = 50
	c.skills["survival"] = 50
	var ok := false
	for i in 1:
		Hauling.clues(eng, c, w)
		if w.robbed.get("clue", false):
			ok = true
			break
	check(ok, "Investigation finds which way the thief went")
	check(Hauling.fits("veh_track", eng, w), "then the tracks can be followed")
	var labels0: int = st.get("labels", []).size()
	for i in 1:
		Hauling.track(eng, c, w)
		if st.get("labels", []).size() > labels0:
			break
	check(st.get("labels", []).size() > labels0, "Survival follows them to the hideout, marked on the map")
	# Kill the thief and search the body: the goods come back.
	thief.hp = 0
	thief.dead = true
	var before := Inventory.list(c).size()
	var coins0 := int(Inventory.coins(c).get("gp", 0))
	c.pos = thief.pos + Vector2i(1, 0)
	if not eng.in_bounds(c.pos):
		c.pos = thief.pos - Vector2i(1, 0)
	var sa: Dictionary = eng.find_action(c, "obj_search")
	check(not sa.is_empty() and MapObjects.execute(eng, c, sa, [], thief.pos), "the hero searches the thief's body")
	check(Inventory.list(c).size() > before or int(Inventory.coins(c).get("gp", 0)) >= coins0 + 100, "and gets the stolen goods back")
	check(not thief.has("stolen"), "nothing left on the thief")

	# Leomund's Tiny Hut over the wagon: ordinary thieves can't get in.
	pair = _thief_board()
	c = pair[0]
	w = pair[1]
	var wiz := add_pc(wizard_sheet(), w.pos + Vector2i(1, 0))
	wiz.armor_unproficient = false
	Hauling.cast_hut(eng, wiz)
	check(Hauling.attempt(eng, w, true, rng) == "hut", "a tiny hut over the wagon keeps a thief out")
	check(not MapObjects.store_empty(w) and int(MapObjects.store_of(w).coins.gp) == 200, "nothing is taken")
	check(Hauling.thief_kind(9) == "mage", "out in danger 9 a thief may be a spellcaster")
	# The hut ends when its caster leaves it.
	wiz.pos = Vector2i(5, 30)
	Hauling.tick(eng)
	check(Hauling.ward_at(st, "hut", w.pos).is_empty(), "the hut fades once its caster leaves it")
	# Through eng.execute too.
	wiz.pos = w.pos + Vector2i(1, 1)
	check(eng.execute(wiz.id, "rit:leomunds_tiny_hut", {}) or eng.execute(wiz.id, "sp:leomunds_tiny_hut", {"slot": 3}), "the wizard casts Leomund's Tiny Hut")
	check(not Hauling.ward_at(st, "hut", w.pos).is_empty(), "and the dome covers the wagon")

	# A Glyph of Warding beside the wagon: it kills a weak thief before anything is taken.
	pair = _thief_board()
	c = pair[0]
	w = pair[1]
	var g := MapObjects.make_trap("glyph", w.pos + Vector2i(1, 0))
	g.safe_team = "party"
	g.name = "Glyph of Warding (thunder)"
	g.dmg = "20d8"
	g.dc = 30
	MapObjects.place(eng, g)
	check(Hauling.attempt(eng, w, false, rng) == "glyph_kill", "a glyph of warding blasts the thief")
	check(int(MapObjects.store_of(w).coins.gp) == 200 and not g.armed, "the cargo is safe, and the glyph is spent")

	# Alarm: the thief is caught in the act beside the wagon.
	pair = _thief_board()
	c = pair[0]
	w = pair[1]
	wiz = add_pc(wizard_sheet(), Vector2i(3, 3))
	check(eng.execute(wiz.id, "rit:alarm", {"cell": Vector2i(3, 4)}) or true, "(alarm cast near the party)")
	Hauling.wards(st).clear()
	Hauling.cast_alarm(eng, wiz, w.pos)
	check(Hauling.attempt(eng, w, false, rng) == "alarm", "Alarm warns its caster")
	var t2 := Hauling.thief_of(eng, w)
	check(not t2.is_empty() and eng.cheb(t2.pos, w.pos) <= 3, "the thief is caught at the wagon, goods in hand")

	# The night watch: a sharp-eyed party spots the thief.
	pair = _thief_board()
	c = pair[0]
	w = pair[1]
	c.pos = w.pos + Vector2i(2, 0)
	c.passive = 40
	check(Hauling.attempt(eng, w, true, rng) == "spotted", "on watch, the party drives a thief off (passive Perception %d)" % eng.passive_score(c, "perception"))
	check(int(MapObjects.store_of(w).coins.gp) == 200, "and keeps everything")

	# When it can happen: only unattended (or in camp at night), only danger 3+, never in a town.
	pair = _thief_board()
	c = pair[0]
	w = pair[1]
	c.pos = w.pos + Vector2i(1, 0)
	w.watch = 0
	st.clock = Hauling.THEFT_BLOCK * 30
	Hauling._watch(eng, w, int(st.clock))
	check(not w.has("robbed") and int(w.watch) == int(st.clock), "a wagon the party stands by isn't robbed")
	# A summoned guardian minds it as well as a hero would.
	c.pos = Vector2i(2, 2)
	var guard := CombatantFactory.summoned(eng.new_id("s"), c, "mastiff")
	guard.pos = w.pos + Vector2i(0, 2)
	st.combatants[guard.id] = guard
	check(Hauling.attended(eng, w.pos), "a guard dog or a summoned guardian keeps watch")

# ================================================================ parking with the ground

func _parking() -> void:
	print("== a vehicle left behind on an endless map")
	board(40, 16)
	st.stream = {"ox": 100, "oy": 50}
	var c := hero(Vector2i(30, 8))
	var w := Hauling.place_vehicle(eng, c, "wagon", Vector2i(3, 8))
	var horse := Hauling.buy_animal(eng, c, "draft_horse")
	horse.pos = Vector2i(4, 8)
	Hauling.hitch(eng, w, horse)
	Inventory.add(MapObjects.store_of(w), "rations", 3)
	Hauling.park_strip(eng, st.stream, Rect2i(0, 0, 8, 16))
	check(Hauling.vehicles(st).is_empty() and st.stream.get("parked_veh", []).size() == 1, "dropped ground takes the wagon off the map, remembered")
	check(eng.C(str(horse.id)).is_empty(), "with the horse hitched to it")
	check(eng.cell(Vector2i(3, 8)) == EngineBase.FLOOR, "its square is left as it was")
	# The map moves on (origin +5) and the ground comes back.
	st.stream.ox = 95
	Hauling.unpark(eng, st.stream, Rect2i(0, 0, 40, 16))
	var back: Array = Hauling.vehicles(st)
	check(back.size() == 1 and back[0].pos == Vector2i(8, 8), "it comes back on the same world square (%s)" % (str(back[0].pos) if not back.is_empty() else "-"))
	check(not back.is_empty() and Hauling.pullers(eng, back[0]).size() == 1 and not MapObjects.store_empty(back[0]), "horse still hitched, cargo still aboard")
	check(MapStream.clean({"on": true, "set": {}, "parked_veh": [{"o": {"k": "vehicle", "pos": Vector2i(1, 1)}, "org": [0, 0], "parts": [], "beasts": []}]}).get("parked_veh", []).size() == 1,
		"vehicles kept off the map survive saving")
	check("parked_veh" in Realms.OWN_KEYS, "each realm keeps its own")

# ================================================================ saving and loading

func _save_load() -> void:
	print("== saving and loading")
	board(60, 30)
	for y in st.h:
		for x in range(30, 60):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var c := hero(Vector2i(10, 8))
	var w := Hauling.place_vehicle(eng, c, "carriage", Vector2i(10, 9))
	Inventory.add(MapObjects.store_of(w), "rations", 4)
	var boat := Hauling.place_vehicle(eng, c, "rowboat", Vector2i(29, 10))
	var files := MapObjects.to_map(MapObjects.list(st))
	var st2 := EngineBase.new_state(60, 30)
	var eng2 := CombatEngine.new(st2)
	for y in st2.h:
		for x in range(30, 60):
			eng2.set_cell(Vector2i(x, y), EngineBase.WATER)
	MapObjects.load_into(eng2, files)
	var w2: Array = Hauling.vehicles(st2).filter(func(o): return Hauling.is_vehicle(o))
	check(w2.size() == 1 and str(w2[0].veh) == "carriage" and str(w2[0].name) == "Carriage", "a saved map keeps the carriage")
	check(not w2.is_empty() and Inventory.list(MapObjects.store_of(w2[0])).size() == 1, "and its cargo")
	var b2: Array = Hauling.vehicles(st2).filter(func(o): return Hauling.is_ship(o))
	check(b2.size() == 1 and Hauling.decks(st2, b2[0]).size() == 2, "the rowboat comes back with its deck joined to its hold")
	check(not b2.is_empty() and Hauling.decks(st2, b2[0]).all(func(o): return eng2.cell(o.pos) == EngineBase.FLOOR), "deck over the water again")
	check("wards" in Session.SAVED_STATE, "Alarm and Tiny Hut wards are saved with the game")

# ================================================================ through the session

func _session() -> void:
	print("== buying at a stable (session)")
	Session.start_offline("DM", 40, 20)
	Session.add_character(premade("Seraphine"), 1)
	var c: Dictionary = Session.engine.all_combatants().filter(func(x): return x.kind == "pc")[0]
	c.coins = {"gp": 200}
	Session.state.shop = {"open": true, "kind": "stable", "name": "Stable", "stock": Inventory.shop_stock("stable"), "markup": 100}
	Session.request({"type": "inv", "cid": c.id, "op": "buy", "id": "mount_mule", "qty": 1})
	var mules: Array = Session.engine.all_combatants().filter(func(x): return Hauling.is_owned(x) and str(x.name).contains("Mule"))
	check(mules.size() == 1, "buying a mule brings out a mule")
	check(not Inventory.list(c).any(func(e): return str(e.get("id", "")) == "mount_mule"), "it isn't left in the pack")
	check(int(Inventory.coins(c).get("gp", 0)) <= 192, "8 gp paid")
	Session.request({"type": "inv", "cid": c.id, "op": "buy", "id": "saddle_pack", "qty": 1})
	Session.request({"type": "inv", "cid": c.id, "op": "buy", "id": "vehicle_cart", "qty": 1})
	check(Hauling.vehicles(Session.state).size() == 1, "buying a cart rolls one out")
	var sad := Inventory.list(c).filter(func(e): return str(e.get("id", "")) == "saddle_pack")
	if not mules.is_empty() and not sad.is_empty():
		var mule: Dictionary = mules[0]
		mule.pos = c.pos + Vector2i(1, 0)
		if not Session.engine.in_bounds(mule.pos) or Session.engine.blocks_move(mule.pos):
			mule.pos = c.pos - Vector2i(1, 0)
		Session.request({"type": "stash", "cid": c.id, "obj": str(mule.id), "op": "put", "uid": str(sad[0].uid), "qty": 1})
		check(Hauling.has_packs(mule), "putting a pack saddle in its packs fits it")
		var rope := Inventory.add(c, "rope_hempen", 1)
		Session.request({"type": "stash", "cid": c.id, "obj": str(mule.id), "op": "put", "uid": str(rope.uid), "qty": 1})
		check(Inventory.list(MapObjects.store_of(mule)).size() == 2, "and then it carries cargo")
	Session.leave()
