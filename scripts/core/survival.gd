extends RefCounted
## Food and water (PHB 2014 p.185, "The Environment"): a core rule, not a variant, so it is on in Adventure mode
## (state.cal.food) and a DM switch in any game (the calendar window). Preloaded as GameCalendar.FOOD.
##
## Every day a character needs 1 lb of food and 1 gallon of water (2 gallons in hot weather: here the badlands,
## except in winter). The day's share is taken from the pack on its own, at the first of: the end of the day
## (midnight), or the end of a long rest (a long rest only takes off a level of exhaustion if the character has
## eaten and drunk something, PHB p.291).
##   food  - 1 ration = 1 lb = a day. Going hungry: a character can go 3 + CON modifier days (at least 1) without
##           food; each day beyond that brings a level of exhaustion at the day's end. Half a pound (the "half
##           rations" switch on the sheet's food line) counts as half a day without food. A normal day of eating
##           resets the count.
##   water - in pints (8 to the gallon). Drinking half the day's need: DC 15 Constitution save at the day's end or a
##           level of exhaustion; less than half: a level for sure. Either way two levels if already exhausted.
## Where it comes from, in this order: what the day already gave (an inn meal, a Goodberry, Create Food and Water,
## an outlander's Wanderer feature, fresh water at hand), then Goodberries a party caster still carries, then the
## character's own rations and water, then the party's shared stores within 60 ft (the packs of the party's own
## animals, the cargo of its carts, wagons and other vehicles, a ship's hold, a party caster's Floating Disk:
## stores_of), nearest first, then the other characters' packs (the party shares). Fresh water refills those
## stores too.
## Water containers (Inventory entries): a waterskin holds 4 pints, a jug a gallon; entry key "drawn" counts the
## pints missing from the stack (no key = full: waterskins are sold full, jugs empty). Standing beside fresh water
## (a lake, a river, an Underdark pool, any water on a map that isn't Adventure's sea) or anywhere in a town (wells)
## fills every container and slakes the day's thirst.
## Who doesn't need to: undead and constructs, Sentry's Rest (warforged), an Ioun Stone of Sustenance ("no_food"),
## a 15th-level monk (Timeless Body).
## Foraging (DMG p.111): a character spends an hour, Wisdom (Survival) against the land's DC (10 abundant, 15 limited,
## 20 barely anything); success finds 1d6 + WIS lb of food (as rations) and 1d6 + WIS gallons of water. Once a day.
## c.sus = {"day", "food" (lb today), "water" (pints today), "hungry" (days without food), "crumb" (half a ration
## left over), "half" (half rations), "foraged" (day), "wpos" (where the last water check was)}.

const PINTS := {"waterskin": 4, "jug": 8}
const STARTS_EMPTY := ["jug"]
const GALLON := 8
const MEAL_CP := 30   # PHB p.158: a modest inn meal, 3 sp
const OUTLANDER_FEEDS := 6   # Wanderer: yourself and up to five others
const FORAGE_DC := {"forest": 10, "swamp": 10, "lake": 10, "feywild": 10, "grassland": 10,
	"mountain": 15, "arctic": 15, "graveyard": 15, "cave": 15, "coast": 15, "town": 15, "underdark": 15, "hill": 15,
	"badlands": 20, "desert": 20, "ocean": 20, "islands": 20}
const STORE_REACH := 12   # squares (60 ft): shared stores this close are with the party (as Hauling's GUARD_REACH)
const MAX_CATCH_UP := 120   # days handled at once (the DM moving the calendar on a long way)

# ================================================================ switches and needs

static func on(s: Dictionary) -> bool:
	var cal = s.get("cal", null)
	return cal is Dictionary and bool(cal.get("food", false))

## Whether creature `c` eats and drinks under these rules (the party's characters).
static func needs(eng, c: Dictionary) -> bool:
	if c.is_empty() or str(c.get("kind", "")) != "pc" or str(c.get("team", "")) != "party":
		return false
	if c.get("dead", false) or c.get("death", {}).get("dead", false):
		return false
	if str(c.get("type", "humanoid")) in ["undead", "construct"]:
		return false
	var tags: Dictionary = c.get("tags", {}) if c.get("tags", null) is Dictionary else {}
	if tags.has("no_food") or tags.has("sentrys_rest"):
		return false
	if int(c.get("class_levels", {}).get("monk", 0)) >= 15:
		return false   # Timeless Body: no food or water needed (the druid's only slows ageing)
	return true

static func hot(eng) -> bool:
	var s: Dictionary = eng.s
	if s.get("stream", null) is Dictionary and Adventure._below(s.stream):
		return false
	return GameCalendar.land(eng) in ["badlands", "desert"] and GameCalendar.season(s) != 3

## Pints of water a day.
static func water_need(eng) -> int:
	return GALLON * (2 if hot(eng) else 1)

static func food_need(c: Dictionary) -> float:
	return 0.5 if bool(rec_of(c).get("half", false)) else 1.0

static func limit_days(eng, c: Dictionary) -> int:
	return maxi(1, 3 + eng.ability_mod(c, "con"))

static func rec_of(c: Dictionary) -> Dictionary:
	if not c.get("sus", null) is Dictionary:
		c.sus = {"day": 0, "food": 0.0, "water": 0, "hungry": 0.0}
	return c.sus

## The record for day `d` (a new day starts with nothing eaten or drunk yet).
static func rec(c: Dictionary, d: int) -> Dictionary:
	var r := rec_of(c)
	if int(r.get("day", 0)) != d:
		r.day = d
		r.food = 0.0
		r.water = 0
		r.erase("wpos")
	return r

static func party(eng) -> Array:
	return eng.all_combatants().filter(func(c): return needs(eng, c))

# ================================================================ what's carried

static func rations(h: Dictionary) -> int:
	var n := 0
	for e in Inventory.list(h):
		if str(e.get("id", "")) == "rations":
			n += int(e.get("qty", 1))
	return n

static func cap_of(e: Dictionary) -> int:
	return int(PINTS.get(str(e.get("id", "")), 0)) * int(e.get("qty", 1))

## Pints of water carried.
static func water_pints(h: Dictionary) -> int:
	var n := 0
	for e in Inventory.list(h):
		var cap := cap_of(e)
		if cap > 0:
			n += maxi(0, cap - int(e.get("drawn", 0)))
	return n

static func water_cap(h: Dictionary) -> int:
	var n := 0
	for e in Inventory.list(h):
		n += cap_of(e)
	return n

## Take up to `pints` from `h`'s containers. Returns pints taken.
static func _pour(h: Dictionary, pints: int) -> int:
	var got := 0
	for e in Inventory.list(h):
		if got >= pints:
			break
		var cap := cap_of(e)
		if cap <= 0:
			continue
		var left := maxi(0, cap - int(e.get("drawn", 0)))
		var n := mini(left, pints - got)
		if n > 0:
			e.drawn = int(e.get("drawn", 0)) + n
			got += n
	return got

## Pour `pints` into `h`'s containers. Returns pints that fit.
static func fill(h: Dictionary, pints := 1 << 20) -> int:
	var put := 0
	for e in Inventory.list(h):
		if put >= pints:
			break
		var d := int(e.get("drawn", 0))
		if cap_of(e) <= 0 or d <= 0:
			continue
		var n := mini(d, pints - put)
		e.drawn = d - n
		if int(e.drawn) <= 0:
			e.erase("drawn")
		put += n
	return put

## "Waterskin (2/4 pints)" and the like, for Inventory.display_name ("" when not a water container).
static func name_suffix(e: Dictionary) -> String:
	var cap := cap_of(e)
	if cap <= 0:
		return ""
	var left := maxi(0, cap - int(e.get("drawn", 0)))
	if left >= cap:
		return " (full)"
	if left <= 0:
		return " (empty)"
	return " (%d/%d pints)" % [left, cap]

# ================================================================ eating and drinking

## Goodberries left in party casters' batches: [[effect, caster], ...].
static func _berries(eng) -> Array:
	var out: Array = []
	for o in eng.all_combatants():
		if str(o.get("team", "")) != "party":
			continue
		for e in o.get("effects", []):
			if str(e.get("tag", "")) == "repeat" and str(e.get("spell", "")) == "goodberry" and int(e.get("uses", 0)) > 0:
				out.append(e)
	return out

## Eat `lb` for `c` (berries, then its own rations, then the party's). Returns lb eaten.
static func eat(eng, c: Dictionary, lb: float, r: Dictionary) -> float:
	var got := 0.0
	if lb <= 0.0:
		return 0.0
	for e in _berries(eng):
		e.uses = int(e.uses) - 1
		r.food = float(r.food) + 1.0   # a berry is a day's nourishment
		return lb
	while got < lb:
		if float(r.get("crumb", 0.0)) > 0.0:
			var n := minf(float(r.crumb), lb - got)
			r.crumb = float(r.crumb) - n
			got += n
			continue
		var from: Dictionary = {}
		for h in [c] + _sources(eng, c):
			if rations(h) > 0:
				from = h
				break
		if from.is_empty() or not _take_ration(from):
			break
		r.crumb = 1.0
	r.food = float(r.food) + got
	return got

## Use up one ration from anywhere in `h`'s belongings (a pack or a bag).
static func _take_ration(h: Dictionary) -> bool:
	for e in Inventory.list(h):
		if str(e.get("id", "")) == "rations" and int(e.get("qty", 1)) > 0:
			Inventory.take(h, str(e.uid), 1)
			return true
	return false

## Drink `pints` for `c` (its own water, then the party's). Returns pints drunk.
static func drink(eng, c: Dictionary, pints: int, r: Dictionary) -> int:
	var got := _pour(c, pints)
	for h in _sources(eng, c):
		if got >= pints:
			break
		got += _pour(h, pints - got)
	r.water = int(r.water) + got
	return got

## Where `c` takes what its own pack lacks: the party's shared stores within 60 ft (nearest first), then the
## other characters' packs (any distance: the party shares out what it carries).
static func _sources(eng, c: Dictionary) -> Array:
	var out: Array = []
	for st in stores_near(eng, c):
		out.append(st.h)
	for o in eng.all_combatants():
		if str(o.get("team", "")) == "party" and str(o.get("kind", "")) == "pc" and str(o.id) != str(c.id):
			out.append(o)
	return out

## The party's shared stores in state `s` (works on a client's state too): the packs of its own animals (a mule's
## saddlebags), and the cargo of its vehicles, ship holds and wheeled siege engines (owner a party member) and of
## Floating Disks a party member cast: [{"h": the store, "pos", "name"}].
static func stores_of(s: Dictionary) -> Array:
	var out: Array = []
	var cs: Dictionary = s.get("combatants", {}) if s.get("combatants", null) is Dictionary else {}
	var ours := {}
	for id in cs:
		if str(cs[id].get("team", "")) == "party":
			ours[str(id)] = true
	for c in cs.values():
		if c.get("owned", false) and str(c.get("team", "")) == "party" and c.get("store", null) is Dictionary and c.get("pos", null) is Vector2i 				and not c.get("dead", false) and int(c.get("hp", 1)) > 0:
			out.append({"h": c.store, "pos": c.pos, "name": str(c.get("name", "an animal"))})
	for o in MapObjects.list(s):
		if not o.get("store", null) is Dictionary or not o.get("pos", null) is Vector2i:
			continue
		var k := str(o.get("k", ""))
		var who := str(o.get("by", "")) if k == "disk" else (str(o.get("owner", "")) if k in ["vehicle", "ship", "siege"] else "")
		if who != "" and ours.has(who):
			out.append({"h": o.store, "pos": o.pos, "name": str(o.get("name", k))})
	return out

## The party's shared stores within 60 ft of `c`, nearest first.
static func stores_near(eng, c: Dictionary) -> Array:
	if not c.get("pos", null) is Vector2i:
		return []
	var out: Array = stores_of(eng.s).filter(func(st): return eng.cheb(st.pos, c.pos) <= STORE_REACH)
	out.sort_custom(func(a, b): return eng.cheb(a.pos, c.pos) < eng.cheb(b.pos, c.pos))
	return out

## Rations and pints of water in all the party's shared stores: [rations, pints, capacity].
static func stores_stock(s: Dictionary) -> Array:
	var r := 0
	var w := 0
	var cap := 0
	for st in stores_of(s):
		r += rations(st.h)
		w += water_pints(st.h)
		cap += water_cap(st.h)
	return [r, w, cap]

## Whether `c` stands where fresh water is to hand: beside fresh water, or anywhere in a town (wells).
static func at_water(eng, c: Dictionary) -> bool:
	if not c.get("pos", null) is Vector2i:
		return false
	var s: Dictionary = eng.s
	var adv: bool = Adventure.on(s)
	var st: Dictionary = s.get("stream", {}) if s.get("stream", null) is Dictionary else {}
	if adv:
		var wp := Vector2(c.pos.x + int(st.get("ox", 0)), c.pos.y + int(st.get("oy", 0)))
		if Adventure.town_of(st, Adventure._chunk_of(wp)) != Adventure.NO_TOWN:
			return true
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var q: Vector2i = c.pos + Vector2i(dx, dy)
			if not eng.in_bounds(q) or eng.cell(q) != EngineBase.WATER:
				continue
			if not adv or Adventure._below(st):
				return true
			var wx: int = q.x + int(st.get("ox", 0))
			var wy: int = q.y + int(st.get("oy", 0))
			var k: int = Adventure.water_kind(st, wx, wy, Adventure.dry_rects(st, Adventure._chunk_of(Vector2(wx, wy))))
			if k in [Adventure.W_LAKE, Adventure.W_RIVER, Adventure.W_LAND]:
				return true   # (W_LAND: a pond or stream the map put there, not the sea)
	return false

## At fresh water: drink the day's fill and top up every container.
static func _slake(eng, c: Dictionary, r: Dictionary) -> bool:
	var need := water_need(eng)
	var did := false
	if int(r.water) < need:
		r.water = need
		did = true
	if fill(c) > 0:
		did = true
	# The party's waterskins in the mule's packs, the cart, the disk... get filled too.
	for st in stores_near(eng, c):
		if fill(st.h) > 0:
			did = true
	return did

# ================================================================ the day

## After each request (GameCalendar.tick): days that have ended, and fresh water to hand. Log lines go to `lines`.
static func tick(eng, lines: Array) -> void:
	if not on(eng.s):
		return
	catch_up(eng, lines)
	eng.s.cal.hot = hot(eng)   # for the calendar window
	var d := GameCalendar.day(eng.s)
	for c in party(eng):
		var r := rec(c, d)
		if not c.get("pos", null) is Vector2i:
			continue
		var key := "%d,%d" % [c.pos.x, c.pos.y]
		if str(r.get("wpos", "")) == key:
			continue
		r.wpos = key
		if at_water(eng, c) and _slake(eng, c, r) and water_cap(c) > 0:
			lines.append("[color=#8fd0ff]💧 %s drinks deep and fills up (%d pints carried).[/color]" % [eng.nm(c), water_pints(c)])

## Handle every day that has ended since the last time (the first time just starts counting from today).
static func catch_up(eng, lines: Array) -> void:
	var s: Dictionary = eng.s
	if not on(s):
		return
	var cal: Dictionary = s.cal
	var today := GameCalendar.day(s)
	if not cal.has("fed_day"):
		cal.fed_day = today
		return
	var n := 0
	while int(cal.fed_day) < today and n < MAX_CATCH_UP:
		end_of_day(eng, int(cal.fed_day), lines)
		cal.fed_day = int(cal.fed_day) + 1
		n += 1
	if int(cal.fed_day) < today:
		cal.fed_day = today

## The end of day `d`: each character eats and drinks what it still needs, then lives with what it didn't get.
static func end_of_day(eng, d: int, lines: Array) -> void:
	var who := party(eng)
	if who.is_empty():
		return
	var need := water_need(eng)
	_wanderer(eng, who, d, lines)
	var short: Array = []
	for c in who:
		var r := rec(c, d)
		if at_water(eng, c):
			_slake(eng, c, r)
		eat(eng, c, food_need(c) - float(r.food), r)
		drink(eng, c, need - int(r.water), r)
		# The food.
		var food := float(r.food)
		if food >= 1.0:
			r.hungry = 0.0
		else:
			r.hungry = float(r.get("hungry", 0.0)) + (0.5 if food >= 0.5 else 1.0)
			var lim := limit_days(eng, c)
			if float(r.hungry) > float(lim):
				lines.append("[color=#ff9c8f]🍞 %s has gone hungry too long (%s days, more than %d): a level of exhaustion.[/color]" % [eng.nm(c), _days(float(r.hungry)), lim])
				_exhaust(eng, c, 1)
			else:
				short.append("%s ate %s (%s of %d days without food)" % [eng.nm(c), "half rations" if food >= 0.5 else "nothing", _days(float(r.hungry)), lim])
		# The water.
		var wat := int(r.water)
		if wat < need:
			var lv := 2 if eng.exhaustion(c) > 0 else 1
			if wat * 2 >= need:
				if eng.saving_throw(c, "con", 15, {}):
					short.append("%s only had half the water they need, but held out (DC 15 Con save)" % eng.nm(c))
				else:
					lines.append("[color=#ff9c8f]💧 %s had only half the water they need and failed a DC 15 Constitution save: %d level%s of exhaustion.[/color]" % [eng.nm(c), lv, "" if lv == 1 else "s"])
					_exhaust(eng, c, lv)
			else:
				lines.append("[color=#ff9c8f]💧 %s had %s water they need: %d level%s of exhaustion.[/color]" % [eng.nm(c), "none of the" if wat <= 0 else "less than half the", lv, "" if lv == 1 else "s"])
				_exhaust(eng, c, lv)
	var stock: Array = []
	for c in who:
		stock.append("%s %d ration%s, %s water" % [eng.nm(c), rations(c), "" if rations(c) == 1 else "s", _gal(water_pints(c))])
	var shared := stores_stock(eng.s)
	if not stores_of(eng.s).is_empty():
		stock.append("shared stores %d ration%s, %s water" % [int(shared[0]), "" if int(shared[0]) == 1 else "s", _gal(int(shared[1]))])
	lines.append("[color=#a59cb5]🍞 Day %d ends%s. Left: %s.[/color]" % [d, " (hot: 2 gallons of water each)" if need > GALLON else "", "; ".join(stock)])
	for t in short:
		lines.append("[color=#ffd166]  %s.[/color]" % t)
	for c in who:
		if rations(c) == 0 and _berries(eng).is_empty() and party(eng).all(func(o): return rations(o) == 0) and int(shared[0]) == 0:
			lines.append("[color=#ffd166]  ⚠ The party is out of food: forage (📅 calendar window), hunt, or buy rations in a town.[/color]")
			break
	for c in who:
		if water_pints(c) == 0 and party(eng).all(func(o): return water_pints(o) == 0) and int(shared[1]) == 0:
			lines.append("[color=#ffd166]  ⚠ The party is out of water: find a river, a lake or a town, or forage.[/color]")
			break

static func _exhaust(eng, c: Dictionary, n: int) -> void:
	for i in n:
		if not eng.alive(c):
			return
		eng.add_effect(c, {"name": "Exhaustion", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})

static func _days(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, floorf(v)) else "%.1f" % v

static func _gal(pints: int) -> String:
	if pints % GALLON == 0:
		return "%d gal" % (pints / GALLON)
	return "%.1f gal" % (float(pints) / GALLON)

## Wanderer (outlander background): food and fresh water for yourself and up to five others each day, where the
## land offers it (not in the barest lands: DC 20 to forage).
static func _wanderer(eng, who: Array, d: int, lines: Array) -> void:
	var finder: Dictionary = {}
	for c in who:
		if str(c.get("background", "")) == "outlander" and int(c.get("hp", 0)) > 0:
			finder = c
			break
	if finder.is_empty() or forage_dc(eng) >= 20:
		return
	var fed: Array = [finder]
	for c in who:
		if fed.size() >= OUTLANDER_FEEDS:
			break
		if not c in fed:
			fed.append(c)
	var need := water_need(eng)
	for c in fed:
		var r := rec(c, d)
		r.food = maxf(float(r.food), 1.0)
		r.water = maxi(int(r.water), need)
	lines.append("[color=#9fe0a0]🌿 %s finds food and fresh water for %s (Wanderer).[/color]" % [eng.nm(finder), "themselves" if fed.size() == 1 else "%d of you" % fed.size()])

# ================================================================ rests, spells, inns and foraging

## A long rest is ending for `c`: whether it has eaten and drunk today (it eats now if it hasn't: an inn meal at an
## inn, 3 sp, if it can pay). Off, or a creature that doesn't eat: true.
static func rest_fed(eng, c: Dictionary) -> bool:
	if not on(eng.s) or not needs(eng, c):
		return true
	var lines: Array = []
	catch_up(eng, lines)
	for l in lines:
		eng.log_line(l)
	var r := rec(c, GameCalendar.day(eng.s))
	if Adventure.on(eng.s) and Adventure.at_inn(eng.s, c) and float(r.food) < 1.0 and Inventory.pay(c, MEAL_CP):
		r.food = 1.0
		r.water = maxi(int(r.water), water_need(eng))
		eng.log_line("[color=#a59cb5]🍲 %s eats a hot meal at the inn (3 sp).[/color]" % eng.nm(c))
	if at_water(eng, c):
		_slake(eng, c, r)
	if float(r.food) <= 0.0:
		eat(eng, c, food_need(c), r)
	if int(r.water) <= 0:
		drink(eng, c, water_need(eng), r)
	return float(r.food) > 0.0 and int(r.water) > 0

## Goodberry: `t` ate a berry, a day's nourishment.
static func berry(eng, t: Dictionary) -> void:
	if on(eng.s) and needs(eng, t):
		var r := rec(t, GameCalendar.day(eng.s))
		r.food = maxf(float(r.food), 1.0)

## Create Food and Water: 45 lb of food and 30 gallons of water, enough for fifteen people for the day (the food
## spoils after 24 hours, so it's eaten today). The water left over fills the party's containers.
static func create_food_water(eng, caster: Dictionary) -> void:
	var gallons := 30 * GALLON
	var need := water_need(eng)
	var d := GameCalendar.day(eng.s)
	var n := 0
	for c in eng.all_combatants():
		if str(c.get("team", "")) != "party" or not c.get("pos", null) is Vector2i or not caster.get("pos", null) is Vector2i:
			continue
		if eng.dist(caster, c) > 30 or not needs(eng, c) or n >= 15:
			continue
		var r := rec(c, d)
		r.food = maxf(float(r.food), 1.0)
		var w := maxi(0, need - int(r.water))
		r.water = int(r.water) + mini(w, gallons)
		gallons -= mini(w, gallons)
		n += 1
	for c in eng.all_combatants():
		if gallons <= 0:
			break
		if str(c.get("team", "")) == "party" and str(c.get("kind", "")) == "pc" and c.get("pos", null) is Vector2i and caster.get("pos", null) is Vector2i and eng.dist(caster, c) <= 30:
			gallons -= fill(c, gallons)
	if on(eng.s):
		eng.log_line("[color=#9fe0a0]🍞 Food and water for the day appear: %d of the party eat and drink their fill, and the water left fills the waterskins.[/color]" % n)
	else:
		eng.log_line("[color=#9fe0a0]🍞 45 pounds of plain food and 30 gallons of water appear.[/color]")

## How hard the land around the party is to live off (DMG p.111): 10, 15 or 20.
static func forage_dc(eng) -> int:
	var land := GameCalendar.land(eng)
	if land.begins_with("underdark") or land in ["upper_underdark", "lower_underdark"]:
		return 15
	return int(FORAGE_DC.get(land, 15))

## Why `c` can't forage now ("" when it can).
static func forage_problem(eng, c: Dictionary) -> String:
	if not on(eng.s):
		return "Food and water aren't tracked in this game."
	if eng.s.get("in_combat", false):
		return "Not in the middle of a fight."
	if c.is_empty() or int(c.get("hp", 0)) <= 0:
		return "Only someone on their feet can forage."
	if int(rec(c, GameCalendar.day(eng.s)).get("foraged", -1)) == GameCalendar.day(eng.s):
		return "%s has already foraged today." % eng.nm(c)
	return ""

## Forage for an hour (DMG p.111): Wisdom (Survival) against the land's DC.
static func forage(eng, c: Dictionary) -> void:
	var d := GameCalendar.day(eng.s)
	var r := rec(c, d)
	r.foraged = d
	var dc := forage_dc(eng)
	eng.pass_time(GameCalendar.HOUR)
	var chk: Dictionary = eng.ability_check(c, {"skill": "survival", "dc": dc, "label": "Survival (forage)"})
	if not bool(chk.get("ok", false)):
		eng.log_line("[color=#a59cb5]🌿 %s spends an hour foraging and comes back empty-handed (Survival %d against DC %d).[/color]" % [eng.nm(c), int(chk.total), dc])
		return
	var wis: int = eng.ability_mod(c, "wis")
	var lb := maxi(0, Dice.d(6) + wis)
	var gal := maxi(0, Dice.d(6) + wis)
	if lb > 0:
		Inventory.add(c, "rations", lb)
	var pints := gal * GALLON
	r = rec(c, d)
	var sip := mini(pints, maxi(0, water_need(eng) - int(r.water)))
	r.water = int(r.water) + sip
	pints -= sip
	var kept := fill(c, pints)
	eng.log_line("[color=#9fe0a0]🌿 %s forages for an hour (Survival %d against DC %d): %d lb of food (as rations) and %d gallon%s of water%s.[/color]" % [
		eng.nm(c), int(chk.total), dc, lb, gal, "" if gal == 1 else "s", ("; %d pints go into the waterskins" % kept) if kept > 0 else ""])

## The calendar window's line for `c` (from the state `st` a client sees): what it carries and how it is doing.
static func status(st: Dictionary, c: Dictionary) -> String:
	var nm := str(c.get("name", "?"))
	if not needs(null, c):
		return "%s doesn't need to eat or drink." % nm
	var r: Dictionary = c.get("sus", {}) if c.get("sus", null) is Dictionary else {}
	var today := int(r.get("day", 0)) == GameCalendar.day(st)
	var need := GALLON * (2 if bool(st.get("cal", {}).get("hot", false)) else 1)
	var bits: Array = ["%d ration%s" % [rations(c), "" if rations(c) == 1 else "s"], "%s of %s water" % [_gal(water_pints(c)), _gal(water_cap(c))]]
	if today and float(r.get("food", 0.0)) >= (0.5 if bool(r.get("half", false)) else 1.0):
		bits.append("fed today")
	if today and int(r.get("water", 0)) >= need:
		bits.append("watered today")
	if float(r.get("hungry", 0.0)) > 0.0:
		var lim := maxi(1, 3 + int(c.get("mods", {}).get("con", 0)))
		bits.append("%s of %d days without food" % [_days(float(r.hungry)), lim])
	if bool(r.get("half", false)):
		bits.append("half rations")
	return "%s: %s" % [nm, ", ".join(bits)]
