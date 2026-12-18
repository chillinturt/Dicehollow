extends Node
## Food and water (GameCalendar.FOOD, scripts/core/survival.gd; PHB p.185): on in Adventure mode, a DM switch;
## a day's ration and a gallon of water each at the day's end; going hungry past 3 + CON days and short water
## bring exhaustion; a long rest takes off exhaustion only after food and drink; waterskins and jugs (stacks split
## and merge their water); fresh water refills; Goodberry, Create Food and Water, Wanderer, foraging; who doesn't
## eat; saving.
## Run: Godot --headless --path . res://tests/food_test.tscn

var errors := 0
var FOOD = GameCalendar.FOOD

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_defaults()
	_containers()
	_a_day()
	_hunger()
	_thirst()
	_rest()
	_refill()
	_stores()
	_magic_and_wanderer()
	_forage()
	_who_and_switch()
	_saving()
	print("FOOD DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _eng() -> CombatEngine:
	return Session.engine

## An Adventure map, growth paused, no monsters, raids off, two heroes.
func _session() -> Array:
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 60, "h": 40, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	for c in _eng().all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)
	if Session.state.in_combat:
		_eng().end_combat()
	GameCalendar.ensure(Session.state)
	Session.request({"type": "dm_cal", "events": false})
	var pcs: Array = _eng().all_combatants().filter(func(c): return c.kind == "pc")
	pcs.sort_custom(func(a, b): return str(a.id) < str(b.id))
	return pcs

## Take away every ration and water container, then give `r` rations and `skins` full waterskins.
func _stock(c: Dictionary, r: int, skins: int) -> void:
	for e in Inventory.list(c).duplicate():
		if str(e.id) in ["rations", "waterskin", "jug"]:
			Inventory.list(c).erase(e)
	if r > 0:
		Inventory.add(c, "rations", r)
	if skins > 0:
		Inventory.add(c, "waterskin", skins)
	c.effects = c.effects.filter(func(e): return float(e.get("mods", {}).get("exhaustion", 0)) <= 0)
	c.erase("sus")

func _days(n: int) -> void:
	Session.request({"type": "dm_time", "rounds": GameCalendar.DAY * n})

func _log_has(txt: String) -> bool:
	return Session.state.log.any(func(l): return txt in str(l))

# ================================================================ on by default, the containers

func _defaults() -> void:
	print("== on in Adventure mode")
	var pcs := _session()
	check(bool(Session.state.cal.get("food", false)), "Adventure maps track food and water")
	check(FOOD.rations(pcs[0]) > 0 and FOOD.water_pints(pcs[0]) >= 4, "a premade sets out with rations and a full waterskin (%d rations, %d pints)" % [FOOD.rations(pcs[0]), FOOD.water_pints(pcs[0])])
	Session.start_offline("DM", 20, 12)
	check(not GameCalendar.ensure(Session.state).get("food", true), "other games start with it off (a DM switch)")

func _containers() -> void:
	print("== waterskins and jugs")
	var h := {"inventory": []}
	Inventory.add(h, "waterskin", 3)
	check(FOOD.water_pints(h) == 12 and FOOD.water_cap(h) == 12, "three waterskins hold 12 pints, sold full")
	check(FOOD._pour(h, 8) == 8 and FOOD.water_pints(h) == 4, "drinking 8 pints leaves 4")
	var e: Dictionary = Inventory.list(h)[0]
	check(Inventory.display_name(e).contains("4/12 pints"), "the stack's name shows the water: %s" % Inventory.display_name(e))
	var part := Inventory.take(h, str(e.uid), 1)
	check(int(part.get("drawn", 0)) == 4 and int(e.get("drawn", 0)) == 4, "handing one over: the empties go first (taken %d missing, kept %d missing)" % [int(part.get("drawn", 0)), int(e.get("drawn", 0))])
	var h2 := {"inventory": []}
	Inventory.add_entry(h2, part)
	check(FOOD.water_pints(h2) == 0 and FOOD.water_pints(h) == 4, "the empty skin arrives empty, the full one stays full")
	Inventory.add(h, "waterskin", 1)
	check(FOOD.water_pints(h) == 8 and FOOD.water_cap(h) == 12, "a new full skin joins the stack with its water")
	check(FOOD.fill(h) == 4 and FOOD.water_pints(h) == 12 and not Inventory.list(h)[0].has("drawn"), "filling tops the stack up")
	var j := {"inventory": []}
	Inventory.add(j, "jug", 1)
	check(FOOD.water_pints(j) == 0 and FOOD.water_cap(j) == 8, "a jug is bought empty and holds a gallon")
	FOOD.fill(j)
	var j2 := {"inventory": []}
	Inventory.transfer(j, j2, str(Inventory.list(j)[0].uid))
	check(FOOD.water_pints(j2) == 8, "a full jug stays full when it changes hands")

# ================================================================ the day's end

func _a_day() -> void:
	print("== a day's food and water")
	var pcs := _session()
	for c in pcs:
		_stock(c, 3, 2)
	Session.request({"type": "dm_time", "what": "midnight"})
	_days(0)
	for c in pcs:
		check(FOOD.rations(c) == 2 and FOOD.water_pints(c) == 0, "%s ate a ration and drank both waterskins at midnight (%d left, %d pints)" % [c.name, FOOD.rations(c), FOOD.water_pints(c)])
		check(_eng().exhaustion(c) == 0 and float(c.sus.hungry) == 0.0, "%s is fine" % c.name)
	check(_log_has("Day 1 ends"), "the log sums up the day")
	_days(1)
	check(FOOD.rations(pcs[0]) == 1, "only one ration a day, however the day passes")

func _hunger() -> void:
	print("== going hungry")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	var o: Dictionary = pcs[1]
	_stock(c, 0, 40)
	_stock(o, 0, 40)
	var lim: int = FOOD.limit_days(_eng(), c)
	check(lim == maxi(1, 3 + _eng().ability_mod(c, "con")), "can go 3 + CON days without food (%d)" % lim)
	Session.request({"type": "dm_time", "what": "midnight"})
	_days(lim - 1)
	check(_eng().exhaustion(c) == 0 and float(c.sus.hungry) == float(lim), "%d days without food: no exhaustion yet" % lim)
	_days(1)
	check(_eng().exhaustion(c) == 1, "a day beyond the limit: a level of exhaustion")
	_days(1)
	check(_eng().exhaustion(c) == 2, "and another each day after")
	Inventory.add(c, "rations", 1)
	_days(1)
	check(float(c.sus.hungry) == 0.0, "a normal day of eating resets the count")
	print("-- half rations")
	_stock(c, 2, 40)
	_stock(o, 10, 40)
	Session.request({"type": "half_rations", "cid": c.id, "on": true})
	_days(2)
	check(FOOD.rations(c) == 1 and float(c.sus.hungry) == 1.0, "half rations: one ration lasts two days, each half a day without food (hungry %s)" % str(c.sus.get("hungry")))

func _thirst() -> void:
	print("== short of water")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	_stock(c, 5, 0)
	_stock(pcs[1], 5, 2)
	Session.request({"type": "dm_time", "what": "midnight"})
	pcs[1].erase("sus")
	_stock(pcs[1], 5, 0)
	_days(1)
	check(_eng().exhaustion(c) == 1, "no water at all: a level of exhaustion")
	_days(1)
	check(_eng().exhaustion(c) == 3, "already exhausted: two levels")
	_stock(c, 5, 1)
	_stock(pcs[1], 5, 0)
	var before: int = _eng().exhaustion(c)
	_days(1)
	check(_eng().exhaustion(c) == before or _eng().exhaustion(c) == before + 1, "half the water: a DC 15 Con save or exhaustion")
	check(_log_has("DC 15"), "the save is in the log")
	print("-- the party shares")
	_stock(c, 0, 0)
	_stock(pcs[1], 4, 4)
	_days(1)
	check(FOOD.rations(pcs[1]) == 2 and FOOD.water_pints(pcs[1]) == 0 and _eng().exhaustion(c) == 0, "a hero with nothing eats and drinks from a friend's pack")

func _rest() -> void:
	print("== long rests need food and drink")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	_stock(c, 0, 0)
	_stock(pcs[1], 0, 0)
	_eng().add_effect(c, {"name": "Exhaustion", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
	var lv: int = _eng().exhaustion(c)
	_eng().long_rest()
	check(_eng().exhaustion(c) >= lv, "nothing to eat or drink: the rest takes no exhaustion off")
	check(_log_has("nothing to eat or drink today"), "and says why")
	_stock(c, 3, 3)
	_stock(pcs[1], 3, 3)
	_eng().add_effect(c, {"name": "Exhaustion", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
	var r0: int = FOOD.rations(c)
	_eng().long_rest()
	check(_eng().exhaustion(c) == 0, "fed and watered: the level comes off")
	check(float(FOOD.rec(c, GameCalendar.day(Session.state)).food) >= 1.0 and FOOD.rations(c) < r0, "the day's ration was eaten by the rest's end")

func _refill() -> void:
	print("== fresh water")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	_stock(c, 1, 2)
	FOOD._pour(c, 8)
	var st: Dictionary = Session.state
	var q: Vector2i = c.pos + Vector2i(1, 0)
	st.cells[q.y * st.w + q.x] = EngineBase.WATER
	check(FOOD.at_water(_eng(), c), "standing beside water on the map counts as fresh water")
	FOOD.rec_of(c).erase("wpos")
	Session.request({"type": "dm_time", "rounds": 1})
	check(FOOD.water_pints(c) == 8, "the waterskins fill up (%d pints)" % FOOD.water_pints(c))
	check(int(c.sus.water) >= 8, "and the day's thirst is slaked")
	check(_log_has("drinks deep"), "the log says so")

func _store_of(c: Dictionary) -> Dictionary:
	if not c.get("store", null) is Dictionary:
		c.store = {"inventory": [], "coins": {}}
	return c.store

func _stores() -> void:
	print("== shared stores: pack animals, carts, disks")
	var pcs := _session()
	var a: Dictionary = pcs[0]
	var b: Dictionary = pcs[1]
	_stock(a, 0, 0)
	_stock(b, 0, 0)
	var mule := Hauling.buy_animal(_eng(), a, "mule")
	var packs := _store_of(mule)
	Inventory.add(packs, "rations", 4)
	Inventory.add(packs, "waterskin", 4)
	check(FOOD.stores_of(Session.state).size() == 1, "the party's mule's packs are a shared store")
	Session.request({"type": "dm_time", "what": "midnight"})
	check(FOOD.rations(packs) == 2 and FOOD.water_pints(packs) == 0, "two heroes with empty packs eat and drink from the mule's bags (%d rations, %d pints left)" % [FOOD.rations(packs), FOOD.water_pints(packs)])
	check(_eng().exhaustion(a) == 0 and _eng().exhaustion(b) == 0, "nobody goes short")
	check(_log_has("shared stores"), "the day's end counts the shared stores")
	print("-- a cart")
	_stock(a, 0, 0)
	_stock(b, 0, 0)
	mule.dead = true
	var cart := Hauling.place_vehicle(_eng(), a, "cart", a.pos + Vector2i(3, 0))
	check(not cart.is_empty(), "a cart is rolled out")
	Inventory.add(cart.store, "rations", 2)
	Inventory.add(cart.store, "waterskin", 4)
	check(FOOD.stores_of(Session.state).size() == 1, "a dead mule's packs don't count, the cart does")
	_days(1)
	check(FOOD.rations(cart.store) == 0 and FOOD.water_pints(cart.store) == 0 and _eng().exhaustion(a) == 0, "both eat and drink from the cart")
	print("-- a floating disk")
	_stock(a, 0, 0)
	_stock(b, 0, 0)
	var disk := Hauling.cast_disk(_eng(), b, b.pos)
	Inventory.add(disk.store, "rations", 2)
	Inventory.add(disk.store, "waterskin", 4)
	var d := GameCalendar.day(Session.state)
	var ra := FOOD.rec(a, d)
	FOOD.eat(_eng(), a, 1.0, ra)
	FOOD.drink(_eng(), a, 8, ra)
	check(FOOD.rations(disk.store) == 1 and FOOD.water_pints(disk.store) == 8, "a hero eats and drinks from a party caster's Floating Disk")
	print("-- the order, and the reach")
	_stock(a, 1, 0)
	Inventory.add(b, "rations", 3)
	FOOD.eat(_eng(), a, 1.0, FOOD.rec(a, d + 50))
	check(FOOD.rations(a) == 0 and FOOD.rations(disk.store) == 1, "own pack first")
	FOOD.eat(_eng(), a, 1.0, FOOD.rec(a, d + 51))
	check(FOOD.rations(disk.store) == 0 and FOOD.rations(b) == 3, "then the shared stores, before a friend's own pack")
	Inventory.add(cart.store, "rations", 5)
	cart.pos = a.pos + Vector2i(20, 0)
	check(FOOD.stores_near(_eng(), a).all(func(x): return x.h != cart.store), "a cart left more than 60 ft away isn't with the party")
	FOOD.eat(_eng(), a, 1.0, FOOD.rec(a, d + 52))
	check(FOOD.rations(cart.store) == 5 and FOOD.rations(b) == 2, "so a friend's pack is used instead")
	print("-- refills and strangers")
	cart.pos = a.pos + Vector2i(2, 0)
	FOOD._pour(cart.store, 99)
	var st: Dictionary = Session.state
	var q: Vector2i = a.pos + Vector2i(0, 1)
	st.cells[q.y * st.w + q.x] = EngineBase.WATER
	FOOD.rec_of(a).erase("wpos")
	Session.request({"type": "dm_time", "rounds": 1})
	check(FOOD.water_pints(cart.store) == 16, "at fresh water the cart's waterskins are filled too (%d pints)" % FOOD.water_pints(cart.store))
	var other := MapObjects.make("vehicle", a.pos + Vector2i(1, 1), EngineBase.FLOOR, {"veh": "wagon", "name": "A farmer's wagon", "owner": "", "store": {"inventory": [], "coins": {}}})
	MapObjects.place(_eng(), other)
	Inventory.add(other.store, "rations", 9)
	check(not FOOD.stores_of(Session.state).any(func(x): return x.h == other.store), "someone else's wagon isn't the party's to eat from")

func _magic_and_wanderer() -> void:
	print("== Goodberry, Create Food and Water, Wanderer")
	var pcs := _session()
	for c in pcs:
		_stock(c, 0, 4)
	_eng().add_effect(pcs[1], {"name": "Goodberry (batch 1)", "tag": "repeat", "spell": "goodberry", "src": pcs[1].id, "uses": 10, "rounds": GameCalendar.DAY})
	Session.request({"type": "dm_time", "what": "midnight"})
	var e: Array = pcs[1].effects.filter(func(x): return str(x.get("spell", "")) == "goodberry")
	check(not e.is_empty() and int(e[0].uses) == 8, "at the day's end each hero eats a goodberry from the batch (%s left)" % (str(e[0].uses) if not e.is_empty() else "-"))
	check(float(pcs[0].sus.hungry) == 0.0, "a berry is a day's food")
	FOOD.berry(_eng(), pcs[0])
	check(float(FOOD.rec(pcs[0], GameCalendar.day(Session.state)).food) >= 1.0, "feeding a berry by hand counts too")
	print("-- Create Food and Water")
	for c in pcs:
		_stock(c, 0, 2)
		FOOD._pour(c, 8)
		c.pos = pcs[0].pos + Vector2i(0, 1) if c != pcs[0] else c.pos
	FOOD.create_food_water(_eng(), pcs[0])
	var d := GameCalendar.day(Session.state)
	check(pcs.all(func(c): return float(FOOD.rec(c, d).food) >= 1.0 and int(FOOD.rec(c, d).water) >= 8), "everyone near eats and drinks for the day")
	check(pcs.all(func(c): return FOOD.water_pints(c) == 8), "the water left fills the waterskins")
	check(Data.spell("create_food_and_water").get("combat", null) is Dictionary, "the spell can be cast")
	print("-- Wanderer")
	for c in pcs:
		_stock(c, 0, 0)
	pcs[0].background = "outlander"
	_days(1)
	check(pcs.all(func(c): return _eng().exhaustion(c) == 0 and float(c.sus.hungry) == 0.0), "an outlander finds food and water for the party")
	check(_log_has("Wanderer"), "and the log says so")
	pcs[0].background = ""

func _forage() -> void:
	print("== foraging")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	_stock(c, 0, 4)
	FOOD._pour(c, 32)
	var t0 := int(Session.state.clock)
	Session.request({"type": "forage", "cid": c.id})
	# A hero with Lucky is asked whether to spend it on a failed Survival roll: say no, so the forage goes on.
	var q: Dictionary = Session.state.get("pending_fix", {})
	if not q.is_empty():
		Session.request({"type": "fix_choice", "id": q.id, "use": false})
	check(int(Session.state.clock) - t0 >= GameCalendar.HOUR, "foraging takes an hour")
	check(_log_has("forag"), "the log tells how it went")
	check(FOOD.forage_dc(_eng()) == 10, "a forest is plentiful: DC 10")
	check(FOOD.forage_problem(_eng(), c).contains("already"), "once a day")
	var found := false
	for i in 30:
		var d := GameCalendar.day(Session.state)
		c.sus.foraged = -1
		var r0 := FOOD.rations(c)
		FOOD.forage(_eng(), c)
		if FOOD.rations(c) > r0:
			found = true
			break
	check(found, "a good forage brings back food as rations")

func _who_and_switch() -> void:
	print("== who eats, and the switch")
	var pcs := _session()
	var c: Dictionary = pcs[0]
	check(FOOD.needs(_eng(), c), "a living hero needs food")
	c.class_levels = {"monk": 15}
	check(not FOOD.needs(_eng(), c), "a 15th-level monk doesn't (Timeless Body)")
	c.class_levels = {"druid": 18}
	check(FOOD.needs(_eng(), c), "a druid's Timeless Body doesn't waive it")
	c.class_levels = {}
	c.tags["no_food"] = true
	check(not FOOD.needs(_eng(), c), "an Ioun Stone of Sustenance waives it")
	c.tags.erase("no_food")
	c.tags["sentrys_rest"] = true
	check(not FOOD.needs(_eng(), c), "Sentry's Rest waives it")
	c.tags.erase("sentrys_rest")
	print("-- the DM's switch")
	Session.request({"type": "dm_cal", "food": false})
	_stock(c, 3, 2)
	_days(2)
	check(FOOD.rations(c) == 3 and FOOD.water_pints(c) == 8, "switched off: nothing is eaten")
	Session.request({"type": "dm_cal", "food": true})
	_days(1)
	check(FOOD.rations(c) == 2, "back on: counting starts again from that day (one ration, not three)")
	check(FOOD.status(Session.state, c).contains("2 rations"), "the calendar's line: %s" % FOOD.status(Session.state, c))

func _saving() -> void:
	print("== saving")
	var cal := GameCalendar.clean({"offset": 0, "events": true, "food": false, "fed_day": 4})
	check(not cal.food and int(cal.fed_day) == 4, "the switch and the counted day are saved")
	check(GameCalendar.clean({"offset": 0, "events": true}).food, "an older Adventure save (raids on) gets food and water on")
	check(not GameCalendar.clean({"offset": 0, "events": false}).food, "an older game with raids off keeps it off")
