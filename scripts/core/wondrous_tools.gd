extends RefCounted
## Armory chat 12: the DMG's wondrous items for travel and tools (data/items_wondrous2.json). Plain effects are
## read by the old code (resist, tags, climb_walk, casts, container, light). This file holds what needed new rules:
##   - flying mounts of the party's own: boots of levitation, brooms and carpets (load decides the speed), wings;
##   - a Folding Boat and the Apparatus of Kwalish (a Large mount you pilot);
##   - the Instant Fortress (walls on the map, a door only the owner opens), the Cube of Force (a ring of force,
##     charges per face), the Portable Hole and the extradimensional rift, the Efficient Quiver;
##   - tools: Chime of Opening, Decanter of Endless Water, Eversmoking Bottle, Alchemy Jug, Rope of Climbing
##     (a rope-line over a chasm), Rope of Entanglement, Gem of Brightness, Dimensional Shackles, both pipes.
## Actions are ids "inv:wt:<uid>:<kind>". Poll answer: brooms and carpets cross water and ridges at flying speed
## on the map, and the travel encounter roll is still made (the fly speed feeds the usual movement and walking time).

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

const HOUR := 600
const DAY := 14400
const FORT_COOL := 7 * DAY
const CUBE_ROUNDS := 10
const CUBE_COST := {1: 1, 2: 2, 3: 3, 4: 4, 5: 5}
const CUBE_FACES := {1: "gas, wind and fog", 2: "nonliving matter", 3: "living matter", 4: "spell effects", 5: "everything"}
const SMOKE_START := 60
const SMOKE_MAX := 120
const RIFT_ROUNDS := DAY
const ROPE_FT := 60
const JUG := {
	"acid": {"name": "Acid", "item": "acid_vial", "qty": 1, "text": "8 fl oz of acid (a vial)"},
	"poison": {"name": "Basic poison", "item": "poison_basic", "qty": 1, "text": "half a fluid ounce of basic poison (a vial)"},
	"oil": {"name": "Oil", "item": "oil", "qty": 1, "text": "a quart of oil (a flask)"},
	"beer": {"name": "Beer", "text": "4 gallons of beer"},
	"honey": {"name": "Honey", "text": "a gallon of honey"},
	"mayo": {"name": "Mayonnaise", "text": "2 gallons of mayonnaise"},
	"vinegar": {"name": "Vinegar", "text": "2 gallons of vinegar"},
	"water": {"name": "Fresh water", "text": "8 gallons of fresh water"},
	"salt": {"name": "Salt water", "text": "12 gallons of salt water"},
	"wine": {"name": "Wine", "text": "a gallon of wine"},
}

# ================================================================ small helpers

static func _mk(eng: CombatEngine, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:wt:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _cur_fx(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

static func _clock(eng: EngineBase) -> int:
	return int(eng.s.get("clock", 0))

static func _combat(eng: EngineBase) -> bool:
	return bool(eng.s.get("in_combat", false))

static func _chg(e: Dictionary) -> int:
	return int(e.get("charges", 0))

static func _span(rounds: int) -> String:
	if rounds >= DAY:
		return "%d day%s" % [int(ceil(float(rounds) / DAY)), "" if rounds <= DAY else "s"]
	if rounds >= HOUR:
		var h := int(ceil(float(rounds) / HOUR))
		return "%d hour%s" % [h, "" if h == 1 else "s"]
	var m := int(ceil(float(rounds) / 10.0))
	return "%d minute%s" % [m, "" if m == 1 else "s"]

## Squares on the straight line from `a` to `b` (not counting `a`), at most `n` of them.
static func _line(a: Vector2i, b: Vector2i, n: int) -> Array:
	var out: Array = []
	var dx := b.x - a.x
	var dy := b.y - a.y
	var steps := maxi(absi(dx), absi(dy))
	for i in range(1, steps + 1):
		if out.size() >= n:
			break
		var p := Vector2i(a.x + int(round(float(dx) * i / steps)), a.y + int(round(float(dy) * i / steps)))
		if out.is_empty() or out[out.size() - 1] != p:
			out.append(p)
	return out

# ================================================================ what an item adds to its wearer

## Called by Inventory.magic_mods for each active magic item: the effects its plain sums don't cover.
static func collect(_e: Dictionary, fx: Dictionary, out: Dictionary) -> void:
	if fx.get("swim_walk", false):
		out.swim_walk = true

## Is `c` held fast by Dimensional Shackles (no teleporting, no plane travel)?
static func shackled(c: Dictionary) -> bool:
	return not _cur_fx(c, "dim_shackles").is_empty()

## Winter boots: ice (and snow) is no hardship: difficult ground made of it costs nothing extra.
static func ice_ok(eng: EngineBase, p: Vector2i, mover: Dictionary) -> bool:
	if not mover.get("tags", {}).has("winter_boots"):
		return false
	var g: PackedByteArray = eng.s.get("ground", PackedByteArray())
	var i: int = p.y * int(eng.s.w) + p.x
	if i < 0 or i >= g.size():
		return false
	return int(g[i]) in [12, 13]   # MapGenerator.G_SNOW, G_ICE

## An Efficient Quiver (extradimensional, "quiver" effect) holds `e`: the arrows in it are shot from it.
static func in_quiver(h: Dictionary, e: Dictionary) -> bool:
	var u := str(e.get("in", ""))
	if u == "" or str(Inventory.def(e).get("cat", "")) != "ammo":
		return false
	var bag := Inventory.find(h, u)
	return not bag.is_empty() and bool(Inventory.effects(bag).get("quiver", false))

## Whether `e` may go in an Efficient Quiver: a weapon (bows, javelins, staffs and spears) or ammunition.
static func quiver_takes(e: Dictionary) -> bool:
	return not Inventory.weapon_def(e).is_empty() or str(Inventory.def(e).get("cat", "")) == "ammo"

## The Skill checks the Gloves of Thievery and the water gloves help: a bonus to add to `skill`.
static func skill_bonus(eng: EngineBase, c: Dictionary, skill: String) -> int:
	var tags: Dictionary = c.get("tags", {})
	var b := 0
	if tags.has("thievery") and skill == "sleight_of_hand":
		b += 5
	if tags.has("swim_climb_gloves") and skill == "athletics" and (eng.in_water(c) or int(c.get("climb", 0)) > 0 and c.get("climbing", false)):
		b += 5
	return b

# ================================================================ Horseshoes: steeds

## A steed's horseshoes (in its tack and packs, Hauling.refresh_beast): speed +30, or a zephyr's float.
static func shoe_kind(c: Dictionary) -> String:
	var st = c.get("store", null)
	if not st is Dictionary:
		return ""
	var best := ""
	for e in st.get("inventory", []):
		var k := str(Data.item(str(e.get("id", ""))).get("mount_gear", ""))
		if k == "zephyr":
			return "zephyr"
		if k == "speed":
			best = "speed"
	return best

# ================================================================ flying: boots, brooms, carpets, wings

## The flying speed of a broom or carpet carrying `load_lb`: 0 when it is too heavy to rise.
static func ride_speed(r: Dictionary, load_lb: float) -> int:
	if load_lb > float(r.get("max", 0)):
		return 0
	if load_lb > float(r.get("cap", 0)):
		return int(r.get("slow", int(r.get("fly", 0)) / 2))
	return int(r.get("fly", 0))

# ================================================================ the hotbar

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var nm := Inventory.display_name(e)
	var desc := str(d.get("desc", ""))
	var chg := _chg(e)
	var combat := _combat(eng)
	for act in fx.get("wt", []):
		var k := str(act.get("kind", ""))
		var label := str(act.get("name", nm))
		var a: Dictionary = {}
		match k:
			"levitate":
				var on := not _cur_fx(c, "wt_lev").is_empty()
				a = _mk(eng, e, k, "Stop Levitating" if on else label, "bonus" if on else "action", "self", 0, desc)
			"ride":
				var r: Dictionary = fx.get("ride", {})
				var cur := _cur_fx(c, "wt_ride")
				var mine: bool = not cur.is_empty() and str(cur.get("uid", "")) == str(e.uid)
				var sp := ride_speed(r, Inventory.carried_lb(c))
				a = _mk(eng, e, k, ("Dismount the %s" % str(r.get("noun", "mount"))) if mine else label, "bonus", "self", 0, desc)
				if not mine:
					if not cur.is_empty():
						_off(a, "Already riding something")
					elif sp <= 0:
						_off(a, "Too heavy to rise (%d lb carried, %d at most)" % [int(Inventory.carried_lb(c)), int(r.get("max", 0))])
					else:
						a.desc = "%s Flying speed %d ft with your load." % [desc, sp]
			"wings":
				var on2 := not _cur_fx(c, "wt_wings").is_empty()
				a = _mk(eng, e, k, "Fold the Wings" if on2 else label, "action", "self", 0, desc)
				var left := int(e.get("wcool", 0)) - _clock(eng)
				if not on2 and left > 0:
					_off(a, "Can't call them again for %s" % _span(left))
			"boat_row", "boat_ship":
				if not _boat_of(eng, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "point", 10, desc)
			"boat_fold":
				var bo := _boat_of(eng, e)
				if bo.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var why := _boat_block(eng, bo)
				if why != "":
					_off(a, why)
			"apparatus":
				var ap := _apparatus_of(eng, e)
				if not ap.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "point", 10, desc)
				if e.get("wrecked", false):
					_off(a, "It was wrecked: beyond repair")
			"apparatus_fold":
				var ap2 := _apparatus_of(eng, e)
				if ap2.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var why2 := _app_block(eng, c, ap2)
				if why2 != "":
					_off(a, why2)
			"fortress":
				if not _fort_of(eng, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "point", 10, desc)
				var cool := int(e.get("fcool", 0)) - _clock(eng)
				if cool > 0:
					_off(a, "Not for another %s" % _span(cool))
			"fortress_door":
				var f := _fort_of(eng, e)
				if f.is_empty():
					continue
				var dr := MapObjects.by_id(eng.s, str(f.get("door", "")))
				a = _mk(eng, e, k, ("Close the Fortress Door" if dr.get("open", false) else "Open the Fortress Door"), "free", "self", 0, desc)
				if dr.is_empty() or eng.dist_to_cell(c, dr.pos) > 30:
					_off(a, "Within 30 feet of the door")
			"fortress_fold":
				if _fort_of(eng, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
			"cube":
				var cu := _cube_of(eng, e)
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "self", 0, desc)
				var ch: Array = []
				for f2 in CUBE_COST:
					if int(CUBE_COST[f2]) <= chg:
						ch.append([str(f2), "Face %d: %s (%d charge%s)" % [f2, CUBE_FACES[f2], CUBE_COST[f2], "" if CUBE_COST[f2] == 1 else "s"]])
				a.choices = ch
				a.choice_key = "face"
				a.choice_title = "Cube of Force: which face?"
				if not cu.is_empty():
					_off(a, "The cube is already up")
				elif ch.is_empty():
					_off(a, "No charges left")
			"cube_off":
				if _cube_of(eng, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
			"chime":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "point", 120, desc)
				if chg <= 0:
					_off(a, "The chime has cracked: no charges")
			"decanter":
				a = _mk(eng, e, k, label, "action", "point", 5, desc)
				a.choices = [["stream", "Stream (1 gallon a round)"], ["fountain", "Fountain (5 gallons a round)"]]
				a.choice_key = "flow"
				a.choice_title = "Decanter of Endless Water: how much?"
			"geyser":
				a = _mk(eng, e, k, label, "action", "enemy", 30, desc)
			"smoke":
				var z := _smoke_zone(eng, e)
				a = _mk(eng, e, k, "Stopper the Bottle" if not z.is_empty() else label, "action", "self", 0, desc)
			"jug":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var jc: Array = []
				for jk in JUG:
					jc.append([jk, "%s: %s" % [JUG[jk].name, JUG[jk].text]])
				a.choices = jc
				a.choice_key = "liquid"
				a.choice_title = "Alchemy Jug: what pours out?"
				if e.get("jug_used", false):
					_off(a, "Empty until dawn")
			"rope_climb":
				a = _mk(eng, e, k, label, "action", "point", ROPE_FT, desc)
				if not (e.get("span", []) as Array).is_empty():
					_off(a, "The rope is already laid across a gap")
			"rope_pull":
				if (e.get("span", []) as Array).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
			"lash":
				a = _mk(eng, e, k, label, "action", "enemy", 20, desc)
				var held := eng.C(str(e.get("lashed", "")))
				if not held.is_empty() and not _cur_fx(held, "wt_lash").is_empty():
					_off(a, "Still wrapped round %s" % eng.nm(held))
			"gem_light":
				var lit := not _cur_fx(c, "gem_light").is_empty()
				a = _mk(eng, e, k, "Douse the Gem" if lit else label, "bonus" if lit else "action", "self", 0, desc)
				if chg <= 0:
					_off(a, "Spent: now a plain jewel")
			"gem_beam":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "enemy", 60, desc)
				if chg < 1:
					_off(a, "Spent: now a plain jewel")
			"gem_flare":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "point", 30, desc)
				if chg < 5:
					_off(a, "Needs 5 charges")
			"shackle":
				if str(e.get("on", "")) != "":
					continue
				a = _mk(eng, e, k, label, "action", "creature", 5, desc)
			"unshackle":
				if str(e.get("on", "")) == "":
					continue
				var tgt := eng.C(str(e.on))
				a = _mk(eng, e, k, "Unlock the Shackles on %s" % (eng.nm(tgt) if not tgt.is_empty() else "the prisoner"), "action", "self", 0, desc)
				if not tgt.is_empty() and eng.dist(c, tgt) > 5:
					_off(a, "Stand next to them")
			"sewer_pipes":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "self", 0, desc)
				a.choices = []
				for n in range(1, mini(3, chg) + 1):
					a.choices.append([str(n), "%d swarm%s (%d charge%s)" % [n, "" if n == 1 else "s", n, "" if n == 1 else "s"]])
				a.choice_key = "n"
				a.choice_title = "Pipes of the Sewers: how many swarms?"
				if chg < 1:
					_off(a, "No charges left")
			"haunting":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "self", 0, desc)
				if chg < 1:
					_off(a, "No charges left")
		if not a.is_empty():
			out.append(a)

# ================================================================ running them

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var k := parts[3]
	var d := Inventory.def(e)
	var fx := Inventory.effects(e)
	var nmx := Inventory.display_name(e)
	var chg := _chg(e)
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	match k:
		"levitate":
			var cur := _cur_fx(c, "wt_lev")
			if not cur.is_empty():
				eng.pay(c, "bonus")
				c.effects.erase(cur)
				eng.sync_move(c)
				eng.log_line("%s settles to the ground." % eng.nm(c))
				return true
			eng.pay(c, "action")
			eng.add_effect(c, {"name": "Levitating (boots)", "tag": "wt_lev", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"fly": 20}})
			eng.sync_move(c)
			eng.log_line("%s speaks the boots' word and rises off the ground, drifting at 20 feet a round." % eng.nm(c))
			return true
		"ride":
			var r: Dictionary = fx.get("ride", {})
			var cr := _cur_fx(c, "wt_ride")
			if not cr.is_empty():
				if str(cr.get("uid", "")) != str(e.uid):
					return false
				eng.pay(c, "bonus")
				c.effects.erase(cr)
				eng.sync_move(c)
				eng.log_line("%s climbs off the %s and sets it down." % [eng.nm(c), str(r.get("noun", "mount"))])
				return true
			var sp := ride_speed(r, Inventory.carried_lb(c))
			if sp <= 0:
				eng.log_line("[color=#888]The %s won't rise under that load.[/color]" % str(r.get("noun", "mount")))
				return false
			eng.pay(c, "bonus")
			eng.add_effect(c, {"name": "Riding the %s" % str(r.get("noun", "mount")), "tag": "wt_ride", "uid": str(e.uid), "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"fly": sp}})
			eng.sync_move(c)
			eng.log_line("%s straddles the %s and rises: flying speed %d ft%s." % [eng.nm(c), str(r.get("noun", "mount")), sp, " (slowed by the load)" if sp < int(r.get("fly", 0)) else ""])
			return true
		"wings":
			var w := _cur_fx(c, "wt_wings")
			eng.pay(c, "action")
			if not w.is_empty():
				c.effects.erase(w)
				eng.sync_move(c)
				eng.log_line("%s folds the wings back into a cloak." % eng.nm(c))
				return true
			if int(e.get("wcool", 0)) > _clock(eng):
				return false
			e.wcool = _clock(eng) + HOUR + Dice.d(12) * HOUR
			eng.add_effect(c, {"name": "Wings of Flying", "tag": "wt_wings", "src": c.id, "rounds": HOUR, "tick_cid": c.id, "tick_on": "end", "mods": {"fly": 60}})
			eng.sync_move(c)
			eng.log_line("%s speaks the word: the cloak unfurls into great wings (fly 60 ft for an hour)." % eng.nm(c))
			return true
		"boat_row", "boat_ship":
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 10 or not _boat_of(eng, e).is_empty():
				return false
			var vk := "rowboat" if k == "boat_row" else "keelboat"
			var hold: Dictionary = Hauling.launch(eng, c, vk, cell)
			if hold.is_empty():
				return false
			eng.pay(c, "action")
			hold.item_uid = str(e.uid)
			hold.folding = true
			e.boat = str(hold.id)
			eng.log_line("%s sets the box on the water and speaks the word: it unfolds into %s." % [eng.nm(c), "a rowboat" if vk == "rowboat" else "a ship"])
			return true
		"boat_fold":
			var bo := _boat_of(eng, e)
			if bo.is_empty():
				return false
			if _boat_block(eng, bo) != "":
				eng.log_line("[color=#888]%s[/color]" % _boat_block(eng, bo))
				return false
			eng.pay(c, "action")
			for q in Hauling.decks(eng.s, bo).duplicate():
				MapObjects.remove(eng, q, WATER)
			e.erase("boat")
			eng.log_line("%s speaks the third word: the boat folds itself back into a little box." % eng.nm(c))
			return true
		"apparatus":
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 10 or not _apparatus_of(eng, e).is_empty() or e.get("wrecked", false):
				return false
			var ap := _spawn_owned(eng, c, "apparatus_of_kwalish", cell)
			if ap.is_empty():
				eng.log_line("[color=#888]There's no room to open the apparatus there.[/color]")
				return false
			eng.pay(c, "action")
			ap.app_uid = str(e.uid)
			e.app = str(ap.id)
			e.app_cid = str(ap.id)
			eng.log_line("%s opens the iron barrel: it unfolds into a great lobster-shaped vessel. Climb aboard (a mount, steered by its pilot)." % eng.nm(c))
			return true
		"apparatus_fold":
			var ap2 := _apparatus_of(eng, e)
			if ap2.is_empty() or _app_block(eng, c, ap2) != "":
				return false
			eng.pay(c, "action")
			ap2.gone = true
			eng.purge_gone(true)
			e.erase("app")
			e.erase("app_cid")
			eng.log_line("%s folds the apparatus back into its barrel." % eng.nm(c))
			return true
		"fortress":
			return _raise_fortress(eng, c, e, cell)
		"fortress_door":
			var f := _fort_of(eng, e)
			var dr := MapObjects.by_id(eng.s, str(f.get("door", "")))
			if dr.is_empty() or eng.dist_to_cell(c, dr.pos) > 30:
				return false
			if dr.get("open", false):
				var why := MapObjects.close_blocked(eng, dr)
				if why != "":
					eng.log_line("[color=#888]The door can't close: %s.[/color]" % why)
					return false
				MapObjects.set_door(eng, dr, false, c)
				eng.log_line("%s speaks the word: the adamantine door slides shut." % eng.nm(c))
			else:
				MapObjects.set_door(eng, dr, true, c)
				eng.log_line("%s speaks the word: the adamantine door swings open." % eng.nm(c))
			return true
		"fortress_fold":
			if _fort_of(eng, e).is_empty():
				return false
			eng.pay(c, "action")
			_fold_fortress(eng, e)
			eng.log_line("%s speaks the word: the fortress shrinks back into its cube." % eng.nm(c))
			return true
		"cube":
			return _raise_cube(eng, c, e, int(str(picked.get("face", "0"))))
		"cube_off":
			var cu := _cube_of(eng, e)
			if cu.is_empty():
				return false
			eng.pay(c, "action")
			_drop_cube(eng, cu, "%s presses the sixth face: the cube winks out." % eng.nm(c))
			return true
		"chime":
			return _chime(eng, c, e, cell)
		"decanter":
			eng.pay(c, "action")
			var big := str(picked.get("flow", "stream")) == "fountain"
			var doused := _douse(eng, cell)
			eng.log_line("%s pulls the stopper: %s of fresh water pours out%s." % [eng.nm(c), "a fountain (5 gallons a round)" if big else "a stream (a gallon a round)", (" onto the " + doused) if doused != "" else ""])
			return true
		"geyser":
			if targets.is_empty():
				return false
			eng.pay(c, "action")
			var t: Dictionary = targets[0]
			eng.log_line("%s speaks the word and the decanter fires a geyser (30 gallons a round) at %s!" % [eng.nm(c), eng.nm(t)])
			if eng.size_rank(t) > 2:
				eng.log_line("  %s is too big to be knocked over." % eng.nm(t))
			elif not eng.saving_throw(t, "str", 13, c, {"magic": true, "cond": "prone"}):
				eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
				eng.log_line("  The jet knocks %s prone." % eng.nm(t))
			return true
		"smoke":
			return _smoke(eng, c, e)
		"jug":
			var lq := str(picked.get("liquid", ""))
			if not JUG.has(lq) or e.get("jug_used", false):
				return false
			eng.pay(c, "action")
			e.jug_used = true
			var j: Dictionary = JUG[lq]
			if j.has("item"):
				Inventory.add(c, str(j.item), int(j.qty))
				c.gear_dirty = true
			eng.log_line("%s tips the jug: %s pours out." % [eng.nm(c), str(j.text)])
			return true
		"rope_climb":
			return _lay_rope(eng, c, e, cell)
		"rope_pull":
			eng.pay(c, "action")
			_gather_rope(eng, e)
			eng.log_line("%s calls the rope back: it coils itself into a neat loop." % eng.nm(c))
			return true
		"lash":
			if targets.is_empty():
				return false
			var t2: Dictionary = targets[0]
			eng.pay(c, "action")
			eng.log_line("%s speaks the word: the rope whips out at %s!" % [eng.nm(c), eng.nm(t2)])
			if eng.saving_throw(t2, "dex", 15, c, {"magic": true, "cond": "restrained"}):
				eng.log_line("  %s twists clear." % eng.nm(t2))
				return true
			eng.add_effect(t2, {"name": "Rope of Entanglement", "tag": "wt_lash", "cond": "restrained", "src": c.id, "rounds": 9999, "tick_cid": "none", "escape_dc": 15, "escape_with": ["str", "dex"]})
			e.lashed = str(t2.id)
			eng.sync_move(t2)
			eng.log_line("  The rope winds round %s: restrained (DC 15 Strength or Dexterity to wriggle free)." % eng.nm(t2))
			return true
		"gem_light":
			var gl := _cur_fx(c, "gem_light")
			if not gl.is_empty():
				eng.pay(c, "bonus")
				c.effects.erase(gl)
				eng.log_line("%s covers the gem: the light goes out." % eng.nm(c))
				return true
			if chg <= 0:
				return false
			eng.pay(c, "action")
			eng.add_effect(c, {"name": "Gem of Brightness (lit)", "tag": "gem_light", "src": c.id, "light_uid": str(e.uid), "light_id": "gem_of_brightness", "light_ft": 60, "light_bright": 30, "rounds": 99999, "tick_cid": "none"})
			eng.log_line("%s speaks the first word: the gem blazes with light (bright 30 ft, dim 30 more)." % eng.nm(c))
			return true
		"gem_beam":
			if targets.is_empty() or chg < 1:
				return false
			eng.pay(c, "action")
			e.charges = chg - 1
			var gt: Dictionary = targets[0]
			eng.log_line("%s speaks the second word: a brilliant beam leaps from the gem at %s (%d charge%s left)." % [eng.nm(c), eng.nm(gt), int(e.charges), "" if int(e.charges) == 1 else "s"])
			_dazzle(eng, c, gt)
			return true
		"gem_flare":
			if chg < 5 or cell.x < 0:
				return false
			eng.pay(c, "action")
			e.charges = chg - 5
			var cone: Array = eng.area_cells(c, {"shape": "cone", "size": 30}, cell, true)
			eng.fx("burst", c.pos, cell, "#fff4b0", cone, "buff")
			eng.log_line("%s speaks the third word: the gem flares in a 30-foot cone (%d charge%s left)." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
			for o in eng.all_combatants():
				if o.id != c.id and eng.alive(o) and o.has("pos") and eng.occupied_cells(o).any(func(q): return q in cone):
					_dazzle(eng, c, o)
			return true
		"shackle":
			if targets.is_empty() or str(e.get("on", "")) != "":
				return false
			var st: Dictionary = targets[0]
			if not (eng.has_cond(st, "restrained") or eng.is_incapacitated(st)):
				eng.log_line("[color=#888]The shackles close only on a creature that is restrained or incapacitated.[/color]")
				return false
			eng.pay(c, "action")
			eng.add_effect(st, {"name": "Dimensional Shackles", "tag": "dim_shackles", "cond": "restrained", "src": c.id, "rounds": 99999, "tick_cid": "none", "escape_dc": 30, "escape_with": ["str", "dex"], "shackle_uid": str(e.uid)})
			e.on = str(st.id)
			eng.sync_move(st)
			eng.log_line("%s locks the Dimensional Shackles on %s: restrained, and no teleporting or plane travel (DC 30 to break free)." % [eng.nm(c), eng.nm(st)])
			return true
		"unshackle":
			var pr := eng.C(str(e.get("on", "")))
			eng.pay(c, "action")
			if not pr.is_empty():
				eng.remove_effects_where(pr, func(x): return str(x.get("tag", "")) == "dim_shackles")
				eng.sync_move(pr)
			e.erase("on")
			eng.log_line("%s unlocks the shackles%s." % [eng.nm(c), (" on " + eng.nm(pr)) if not pr.is_empty() else ""])
			return true
		"sewer_pipes":
			return _sewer_pipes(eng, c, e, int(str(picked.get("n", "1"))))
		"haunting":
			return _haunt(eng, c, e)
	return false

# ================================================================ boats

static func _boat_of(eng: EngineBase, e: Dictionary) -> Dictionary:
	var id := str(e.get("boat", ""))
	if id == "":
		return {}
	var h := MapObjects.by_id(eng.s, id)
	if h.is_empty():
		e.erase("boat")   # sunk or smashed: the box is a box again
	return h

static func _boat_block(eng: EngineBase, hold: Dictionary) -> String:
	for q in Hauling.decks(eng.s, hold):
		var cr: Dictionary = eng.creature_at(q.pos)
		if not cr.is_empty():
			return "%s is still aboard" % str(cr.name)
	var st = hold.get("store", {})
	if st is Dictionary:
		if not (st.get("inventory", []) as Array).is_empty():
			return "Empty the hold first"
		for v in st.get("coins", {}).values():
			if int(v) > 0:
				return "Empty the hold first"
	return ""

# ================================================================ the Apparatus of Kwalish

static func _apparatus_of(eng: EngineBase, e: Dictionary) -> Dictionary:
	var id := str(e.get("app", ""))
	if id == "":
		return {}
	var o := eng.C(id)
	if o.is_empty() or o.get("gone", false):
		e.erase("app")
		return {}
	if int(o.get("hp", 0)) <= 0:
		e.wrecked = true
		e.erase("app")
		return {}
	return o

static func _app_block(eng: CombatEngine, c: Dictionary, ap: Dictionary) -> String:
	if not eng.rider_of(ap).is_empty():
		return "Someone is still aboard"
	if eng.dist(c, ap) > 10:
		return "Within 10 feet of it"
	return ""

## A creature of `mid` that serves `c` and is owned by them (it stays until folded away), as a bought steed does.
static func _spawn_owned(eng: CombatEngine, c: Dictionary, mid: String, at: Vector2i) -> Dictionary:
	if Data.monster(mid).is_empty():
		return {}
	var o: Dictionary = CombatantFactory.summoned(eng.new_id("s"), c, mid)
	var spot: Vector2i = eng._free_spot_near(at, int(o.get("sz", 1)), false)
	if spot.x < 0:
		return {}
	o.pos = spot
	o.vanishes = false
	o.owned = true
	o.base_ac = int(o.get("ac", 10))
	o.summary = "%s, owned by %s" % [str(o.summary).get_slice(",", 0), str(c.name)]
	o.init = int(c.get("init", 0))
	eng.s.combatants[o.id] = o
	if eng.s.get("in_combat", false):
		eng.enter_initiative(c, [o])
	eng.fx("burst", spot, spot, "#b8c0d0", [], "buff")
	return o

# ================================================================ the Instant Fortress

static func _fort_of(eng: EngineBase, e: Dictionary) -> Dictionary:
	var f = e.get("fort", null)
	if not f is Dictionary:
		return {}
	return f

## The 4x4 footprint with the point `at` as its inner corner (cells at-1 .. at+2).
static func fort_cells(at: Vector2i) -> Array:
	var out: Array = []
	for y in range(at.y - 1, at.y + 3):
		for x in range(at.x - 1, at.x + 3):
			out.append(Vector2i(x, y))
	return out

static func _fort_ring(at: Vector2i) -> Array:
	return fort_cells(at).filter(func(p): return p.x == at.x - 1 or p.x == at.x + 2 or p.y == at.y - 1 or p.y == at.y + 2)

static func _raise_fortress(eng: CombatEngine, c: Dictionary, e: Dictionary, at: Vector2i) -> bool:
	if at.x < 0 or eng.dist_to_cell(c, at) > 10 or not _fort_of(eng, e).is_empty():
		return false
	if int(e.get("fcool", 0)) > _clock(eng):
		return false
	var cells := fort_cells(at)
	for p in cells:
		if not eng.in_bounds(p):
			eng.log_line("[color=#888]The fortress needs 20 feet of room there.[/color]")
			return false
		var v := eng.cell(p)
		if v == WATER or v == PIT:
			eng.log_line("[color=#888]The fortress needs solid ground.[/color]")
			return false
		if MapObjects.at(eng.s, p).any(func(o): return not MapObjects.is_trap(o)):
			eng.log_line("[color=#888]Something stands in the way: clear the ground first.[/color]")
			return false
	eng.pay(c, "action")
	eng.log_line("%s sets the cube down and speaks the word: a tower of adamantine springs up, 20 feet square!" % eng.nm(c))
	# Everyone in the area makes a DC 15 Dexterity save, or takes 10d10 bludgeoning (half on a save), and is thrown clear.
	var out_of: Array = []
	for o in eng.all_combatants():
		if eng.alive(o) and o.has("pos") and eng.occupied_cells(o).any(func(q): return q in cells):
			out_of.append(o)
	for o in out_of:
		var ok: bool = eng.saving_throw(o, "dex", 15, c, {"magic": true})
		var dmg := int(Dice.roll("10d10").total)
		eng.apply_damage(o, [{"amount": dmg / 2 if ok else dmg, "type": "bludgeoning"}], c, {"magic": true})
		eng.log_line("  %s is caught in the rising walls (%s) and thrown clear." % [eng.nm(o), "half damage" if ok else "full damage"])
	var saved: Array = []
	for p in cells:
		saved.append([p.x, p.y, eng.cell(p)])
	var ring := _fort_ring(at)
	for p in cells:
		eng.set_cell(p, WALL if p in ring else FLOOR)
	# The door: a middle square of the side nearest the owner.
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for p in ring:
		var corner: bool = (p.x in [at.x - 1, at.x + 2]) and (p.y in [at.y - 1, at.y + 2])
		if corner:
			continue
		var dd: int = eng.cheb(p, c.pos)
		if dd < bd:
			bd = dd
			best = p
	var door := MapObjects.make("iron_door", best, FLOOR, {"locked": true, "dc": 40, "fortress": str(e.uid), "name": "Adamantine door"})
	var placed := MapObjects.place(eng, door)
	if not placed.is_empty():
		placed.hp = 200
		placed.max_hp = 200
	for o in out_of:
		var spot := _clear_spot(eng, at, o)
		if spot.x >= 0:
			eng.teleport(o, spot)
	e.fort = {"cells": saved, "door": str(placed.get("id", "")), "at": [at.x, at.y]}
	e.fcool = _clock(eng) + FORT_COOL
	MapObjects.HOLD.instant_raised(eng, c, str(e.uid), cells, best)   # armory chat 28: a stronghold while it stands
	return true

## A free square outside the fortress, as near as can be.
static func _clear_spot(eng: CombatEngine, at: Vector2i, o: Dictionary) -> Vector2i:
	var cells := fort_cells(at)
	for r in range(3, 9):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := Vector2i(at.x + 0 + dx, at.y + dy)
				if p in cells or not eng.in_bounds(p) or eng.blocks_move(p):
					continue
				if eng.creature_at(p, str(o.get("id", ""))).is_empty():
					return p
	return Vector2i(-1, -1)

static func _fold_fortress(eng: CombatEngine, e: Dictionary) -> void:
	var f := _fort_of(eng, e)
	if f.is_empty():
		return
	MapObjects.HOLD.instant_folded(eng, str(e.uid))
	var dr := MapObjects.by_id(eng.s, str(f.get("door", "")))
	if not dr.is_empty():
		MapObjects.list(eng.s).erase(dr)
	for t in f.get("cells", []):
		eng.set_cell(Vector2i(int(t[0]), int(t[1])), int(t[2]))
	e.erase("fort")

# ================================================================ the Cube of Force

static func cubes(s: Dictionary) -> Array:
	if not s.get("cubes", null) is Array:
		s.cubes = []
	return s.cubes

static func _cube_of(eng: EngineBase, e: Dictionary) -> Dictionary:
	var id := str(e.get("cube_id", ""))
	if id == "":
		return {}
	for q in cubes(eng.s):
		if str(q.id) == id:
			return q
	e.erase("cube_id")
	return {}

static func _raise_cube(eng: CombatEngine, c: Dictionary, e: Dictionary, face: int) -> bool:
	if not CUBE_COST.has(face) or not _cube_of(eng, e).is_empty():
		return false
	var cost: int = CUBE_COST[face]
	if _chg(e) < cost:
		return false
	var center: Vector2i = c.pos
	var cells: Array = []
	if face in [3, 5]:
		# Living matter / everything: the walls stand in the squares just round the 15-ft cube.
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if maxi(absi(dx), absi(dy)) != 2:
					continue
				var p := center + Vector2i(dx, dy)
				if not eng.in_bounds(p) or eng.cell(p) == WALL:
					continue
				if not eng.creature_at(p).is_empty():
					eng.log_line("[color=#888]Someone stands where the cube's wall would rise: step clear first.[/color]")
					return false
				cells.append(p)
	eng.pay(c, "action")
	e.charges = _chg(e) - cost
	var saved: Array = []
	for p in cells:
		saved.append({"p": p, "old": eng.cell(p)})
		eng.set_cell(p, WALL)
	var cube := {"id": eng.new_id("cu"), "owner": str(c.id), "uid": str(e.uid), "center": center, "face": face, "until": _clock(eng) + CUBE_ROUNDS, "cells": saved}
	cubes(eng.s).append(cube)
	e.cube_id = str(cube.id)
	eng.fx("burst", center, center, "#9fd0ff", cells, "buff")
	eng.log_line("%s presses face %d of the cube: an invisible 15-foot cube of force closes round them, stopping %s for a minute (%d charge%s left)." % [
		eng.nm(c), face, str(CUBE_FACES[face]), int(e.charges), "" if int(e.charges) == 1 else "s"])
	return true

static func _drop_cube(eng: EngineBase, cu: Dictionary, why: String) -> void:
	for t in cu.get("cells", []):
		eng.set_cell(t.p, int(t.old))
	cubes(eng.s).erase(cu)
	var h := eng.C(str(cu.get("owner", "")))
	if not h.is_empty():
		var e := Inventory.find(h, str(cu.get("uid", "")))
		if not e.is_empty():
			e.erase("cube_id")
	if why != "":
		eng.log_line(why)

## Whether a Cube of Force (face 2 to 5) stands between `a` and `t`: one of them inside the cube, one outside. A
## weapon attack is stopped by face 2 (nonliving matter) and 5; a spell by face 4 and 5.
static func cube_blocks(eng: EngineBase, a: Dictionary, t: Dictionary, weapon: bool) -> bool:
	var list: Array = eng.s.get("cubes", [])
	if list.is_empty() or not a.has("pos") or not t.has("pos"):
		return false
	for cu in list:
		var ctr: Vector2i = cu.center
		var ia: bool = eng.cheb(a.pos, ctr) <= 1
		var it: bool = eng.cheb(t.pos, ctr) <= 1
		if ia == it:
			continue
		var f := int(cu.face)
		if (weapon and f in [2, 5]) or (not weapon and f in [4, 5]):
			return true
	return false

# ================================================================ time passing

## Out of a fight (pass_time) or at the start of any turn: cubes run out, an open Eversmoking Bottle's cloud grows.
static func tick(eng: EngineBase) -> void:
	var now := _clock(eng)
	for cu in cubes(eng.s).duplicate():
		if int(cu.until) <= now:
			_drop_cube(eng, cu, "[color=#9fd0ff]The Cube of Force flickers and is gone.[/color]")
	for z in eng.s.get("zones", []):
		if not z.has("wt_bottle") or int(z.get("rounds", 0)) < 1000:
			continue
		var r: int = mini(SMOKE_MAX, SMOKE_START + 10 * ((now - int(z.get("wt_from", now))) / 10))
		if r != int(z.get("area", {}).get("size", SMOKE_START)):
			var src: Dictionary = eng.C(str(z.get("src", "")))
			if not src.is_empty():
				z.cells = eng.area_cells(src, {"shape": "sphere", "size": r, "at": "square"}, z.center, false)
				z.area = {"shape": "sphere", "size": r, "at": "square"}

static func turn_start(eng: EngineBase, _c: Dictionary) -> void:
	tick(eng)

## A long rest (dawn): the jug fills again.
static func dawn(e: Dictionary) -> void:
	e.erase("jug_used")

# ================================================================ the tools

static func _chime(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if _chg(e) <= 0 or cell.x < 0 or eng.dist_to_cell(c, cell) > 120:
		return false
	var found: Dictionary = {}
	for o in MapObjects.at(eng.s, cell):
		if MapObjects.is_door(o) or MapObjects.is_container(o) or o.get("locked", false):
			found = o
			break
	if found.is_empty():
		eng.log_line("[color=#888]There's nothing there that opens.[/color]")
		return false
	if MapObjects.hidden(found):
		eng.log_line("[color=#888]There's nothing there that opens.[/color]")
		return false
	eng.pay(c, "action")
	e.charges = _chg(e) - 1
	var nm := MapObjects.name_of(found).to_lower()
	eng.log_line("%s rings the chime at the %s: a clear note, and the lock gives way (%d charge%s left)." % [eng.nm(c), nm, int(e.charges), "" if int(e.charges) == 1 else "s"])
	found.locked = false
	found.erase("glued")
	if MapObjects.is_door(found):
		if not found.get("open", false):
			MapObjects.set_door(eng, found, true, c)
	else:
		found.opened = true
	if _chg(e) <= 0:
		eng.log_line("  The chime's last note rings sour: it cracks, and falls silent for good.")
	return true

## Water poured on a torch or lamp puts it out. Returns what was doused ("" for nothing).
static func _douse(eng: CombatEngine, cell: Vector2i) -> String:
	if cell.x < 0:
		return ""
	for o in MapObjects.at(eng.s, cell):
		if str(o.get("k", "")) == "torch":
			o.out = true
			return "torch, which goes out"
		if MapObjects.lamp_lit(o):
			o.lit = false
			return "lamp, which goes out"
	return ""

static func _smoke_zone(eng: EngineBase, e: Dictionary) -> Dictionary:
	var zid := str(e.get("smoke", ""))
	if zid == "":
		return {}
	for z in eng.s.get("zones", []):
		if str(z.get("zid", "")) == zid:
			return z
	e.erase("smoke")
	return {}

static func _smoke(eng: CombatEngine, c: Dictionary, e: Dictionary) -> bool:
	var z := _smoke_zone(eng, e)
	eng.pay(c, "action")
	if not z.is_empty():
		z.rounds = 10
		z.erase("wt_bottle")
		e.erase("smoke")
		eng.log_line("%s speaks the word and stoppers the bottle: the smoke begins to thin." % eng.nm(c))
		return true
	var zc: Array = eng.area_cells(c, {"shape": "sphere", "size": SMOKE_START, "at": "square"}, c.pos, false)
	var zid: String = eng.new_id("z")
	eng.s.zones.append({"zid": zid, "src": c.id, "spell": "", "name": "Eversmoking Bottle", "cells": zc, "center": c.pos, "area": {"shape": "sphere", "size": SMOKE_START, "at": "square"},
		"data": {"trigger": "none", "obscure": "fog"}, "dc": 0, "upl": 0, "conc": false, "rounds": 99999, "color": "#b0b0b8", "item": true, "wt_bottle": str(e.uid), "wt_from": _clock(eng)})
	e.smoke = zid
	eng.fx("burst", c.pos, c.pos, "#b0b0b8", zc, "buff")
	eng.log_line("%s pulls the stopper: thick smoke pours out and fills a 60-foot radius, growing 10 feet a minute while it stays open." % eng.nm(c))
	return true

static func _lay_rope(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if cell.x < 0 or eng.dist_to_cell(c, cell) > ROPE_FT or not (e.get("span", []) as Array).is_empty():
		return false
	var span: Array = []
	for p in _line(c.pos, cell, ROPE_FT / 5):
		if eng.in_bounds(p) and eng.cell(p) == PIT:
			span.append([p.x, p.y])
	if span.is_empty():
		eng.log_line("[color=#888]There's no chasm or pit along that line for the rope to cross.[/color]")
		return false
	eng.pay(c, "action")
	for t in span:
		eng.set_cell(Vector2i(int(t[0]), int(t[1])), DIFFICULT)
	e.span = span
	eng.log_line("%s speaks the word: the rope slithers out and fastens itself across the gap, %d squares of rope-line to climb along." % [eng.nm(c), span.size()])
	return true

static func _gather_rope(eng: EngineBase, e: Dictionary) -> void:
	for t in e.get("span", []):
		var p := Vector2i(int(t[0]), int(t[1]))
		if eng.cell(p) == DIFFICULT and eng.creature_at(p).is_empty():
			eng.set_cell(p, PIT)
	e.erase("span")

static func _dazzle(eng: CombatEngine, c: Dictionary, t: Dictionary) -> void:
	if eng.has_cond(t, "blinded") and not _cur_fx(t, "gem_blind").is_empty():
		return
	if eng.saving_throw(t, "con", 15, c, {"magic": true, "cond": "blinded"}):
		eng.log_line("  %s shuts their eyes in time." % eng.nm(t))
		return
	eng.add_effect(t, {"name": "Blinded by the gem", "tag": "gem_blind", "cond": "blinded", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end", "save_ends": {"ability": "con", "dc": 15}})
	eng.log_line("  %s is blinded by the light (a minute; a DC 15 Constitution save at the end of each turn ends it)." % eng.nm(t))

static func _sewer_pipes(eng: CombatEngine, c: Dictionary, e: Dictionary, n: int) -> bool:
	n = clampi(n, 1, 3)
	if _chg(e) < n:
		return false
	eng.pay(c, "action")
	e.charges = _chg(e) - n
	var made: Array = []
	var g: String = eng.new_id("g")
	for i in n:
		var sw: Dictionary = eng.summon_creature(c, "swarm_of_rats", c.pos, {"own_init": true, "dismissable": true, "name": "Rat Swarm"})
		if sw.is_empty():
			continue
		sw.summon_group = g
		made.append(sw)
	if made.is_empty():
		eng.log_line("%s plays the pipes, but there is no room for the rats to come." % eng.nm(c))
		return true
	eng.add_effect(c, {"name": "Pipes of the Sewers", "tag": "summon_timer", "src": c.id, "summon_group": g, "rounds": 100, "tick_cid": c.id, "tick_on": "start"})
	eng.enter_initiative(c, made)
	eng.log_line("%s plays a skittering tune on the pipes: %d swarm%s of rats pour out of the walls and gather at their feet, friendly while the music lasts (about ten minutes)." % [eng.nm(c), made.size(), "" if made.size() == 1 else "s"])
	return true

static func _haunt(eng: CombatEngine, c: Dictionary, e: Dictionary) -> bool:
	if _chg(e) < 1:
		return false
	eng.pay(c, "action")
	e.charges = _chg(e) - 1
	eng.log_line("%s plays a spine-chilling tune on the pipes (%d charge%s left)." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not o.has("pos") or eng.dist(c, o) > 30 or eng.has_cond(o, "deafened"):
			continue
		if not _cur_fx(o, "haunt_immune").is_empty():
			continue
		if eng.saving_throw(o, "wis", 15, c, {"magic": true, "cond": "frightened"}):
			eng.add_effect(o, {"name": "Shrugged off the Haunting Pipes", "tag": "haunt_immune", "src": c.id, "rounds": DAY, "tick_cid": "none"})
			eng.log_line("  %s shivers, and shrugs the tune off." % eng.nm(o))
		else:
			eng.add_effect(o, {"name": "Frightened by the Pipes", "cond": "frightened", "src": c.id, "rounds": 10, "tick_cid": o.id, "tick_on": "end", "save_ends": {"ability": "wis", "dc": 15}})
			eng.log_line("  %s is gripped by terror (frightened for a minute)." % eng.nm(o))
	return true

# ================================================================ the rift

## `c` just put an extradimensional space (a Bag of Holding, a Handy Haversack, a Portable Hole, an Efficient Quiver)
## into another: both are gone with what they held, and everything within 10 feet is drawn into the Astral Plane
## (it comes back after a day, or when the DM brings it back).
static func open_rift(eng: CombatEngine, c: Dictionary) -> void:
	var r = c.get("rift", null)
	c.erase("rift")
	if not r is Dictionary:
		return
	eng.log_line("[color=#ff6f6f][b]Space tears![/b] The %s and the %s rip each other open: both are gone, with everything they held, and a silver rift swallows all within 10 feet.[/color]" % [str(r.get("a", "bag")), str(r.get("b", "bag"))])
	eng.fx("burst", c.pos, c.pos, "#c8d8ff", [], "buff")
	for o in eng.all_combatants():
		if not eng.alive(o) or not o.has("pos") or eng.dist(c, o) > 10:
			continue
		eng.add_effect(o, {"name": "Lost in the Astral Plane", "cond": "banished", "src": c.id, "rounds": RIFT_ROUNDS, "tick_cid": "none"})
		eng.log_line("  %s is drawn through the rift into the Astral Plane." % eng.nm(o))
