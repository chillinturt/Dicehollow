extends RefCounted
## Armory chat 17: the last 2014 items the final audit found missing (data/items_final.json).
##   DMG: Cap of Water Breathing, the seven Instruments of the Bards (their spells are "daily" data, run by
##   Inventory.AF), Iron Bands of Bilarro, the four Manuals of Golems, Ring of the Ram, Saddle of the Cavalier,
##   Scroll of Protection, Sending Stones, Sword of Vengeance (its curse lives in Inventory.CS), Tentacle Rod, Tome
##   of the Stilled Tongue, Wind Fan.
##   TCoE: the nine wizard spellbooks, Bell Branch, Devotee's Censer, Emerald Pen, Reveler's Concertina.
## Actions: effects "fn" is a list ({kind, name}); ids are "inv:fn:<uid>:<kind>". Hooks the engine calls:
##   hit_defense (EngineBase.roll_attack: the Scroll of Protection's barrier, the Atlas's step away),
##   mount_dis (EngineBase.attack_advantage: Saddle of the Cavalier), cavalier (the saddle keeps its rider seated),
##   cast_begin / caster_rider / after_cast (CombatEngine._cast: the spellbooks' riders), save_assist (EngineBase
##   saving_throw: Astromancy Archive), turn_start (the censer's incense), ai_ignores (Libram of Souls and Flesh),
##   on_damaged (the libram's semblance breaks toward an undead you hurt), tick (Midnight Tears), dawn.
## Preloaded as Inventory.FN (no class_name).

const DAY := 14400
const HOUR := 600
## Scroll of Protection (DMG p.199): the kinds of creature a scroll can be written against.
const PROT_TYPES := ["aberration", "beast", "celestial", "elemental", "fey", "fiend", "plant", "undead"]
const PROT_PLURAL := {"aberration": "aberrations", "beast": "beasts", "celestial": "celestials", "elemental": "elementals",
	"fey": "fey", "fiend": "fiends", "plant": "plants", "undead": "undead"}
## Bell Branch: what its bells ring for.
const BELL_TYPES := ["aberration", "celestial", "construct", "elemental", "fey", "fiend", "undead"]
const RAM_ATTACK := 7
const ROD_ATTACK := 9
const BANDS_DC := 20

# ================================================================ small helpers

static func _mk(eng, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:fn:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _used(e: Dictionary, key: String) -> bool:
	return e.get("fn_used", {}).get(key, false)

static func _mark(e: Dictionary, key: String) -> void:
	if not e.get("fn_used", null) is Dictionary:
		e.fn_used = {}
	e.fn_used[key] = true

static func _combat(eng) -> bool:
	return eng.s.get("in_combat", false)

static func _fx_of(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

static func _type_of(c: Dictionary) -> String:
	return str(c.get("type", "humanoid")).to_lower()

## The active, attuned spellbook of `c` that tags itself "fn_book" for `school`, with a charge left, or {}.
static func book(c: Dictionary, school: String, item_id := "") -> Dictionary:
	if not c.get("inventory", null) is Array:
		return {}
	for e in c.inventory:
		var d := Inventory.def(e)
		if str(d.get("book_school", "")) != school or not Inventory.active(e) or int(e.get("charges", 0)) <= 0:
			continue
		if item_id != "" and str(d.id) != item_id:
			continue
		if Inventory.needs_attunement(e) and not e.get("att", false):
			continue
		return e
	return {}

static func _spend(eng, e: Dictionary, n := 1) -> void:
	e.charges = maxi(0, int(e.get("charges", 0)) - n)

## A creature's wizard spellbook (the spells a Tome of the Stilled Tongue can cast).
static func _spellbook(eng, c: Dictionary) -> Array:
	var we: Dictionary = eng.caster_entry(c, "wizard")
	var out: Array = []
	for sid in we.get("spellbook", []) + we.get("spells", []):
		if not str(sid) in out and int(Data.spell(str(sid)).get("level", 0)) >= 1:
			out.append(str(sid))
	out.sort_custom(func(a, b): return [int(Data.spell(a).get("level", 0)), str(Data.spell(a).get("name", a))] < [int(Data.spell(b).get("level", 0)), str(Data.spell(b).get("name", b))])
	return out

## Whether `c` can follow a Manual of Golems: a spellcaster with at least two 5th-level spell slots.
static func golem_ready(c: Dictionary) -> bool:
	var sm = c.get("slots_max", [])
	return sm is Array and sm.size() >= 5 and int(sm[4]) >= 2

# ================================================================ a new entry

static func init_entry(e: Dictionary, d: Dictionary, rng: RandomNumberGenerator) -> void:
	if d.get("choose_ctype", false) and not e.has("ctype"):
		e.ctype = PROT_TYPES[rng.randi() % PROT_TYPES.size()]

## " (fiends)" for a Scroll of Protection, else "".
static func name_suffix(entry: Dictionary) -> String:
	var t := str(entry.get("ctype", ""))
	return " (%s)" % str(PROT_PLURAL.get(t, t)) if t != "" else ""

# ================================================================ actions

static func actions(eng, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var desc := str(d.get("desc", ""))
	var chg := int(e.get("charges", 0))
	var combat := _combat(eng)
	for x in fx.get("fn", []):
		var k := str(x.get("kind", ""))
		var label := str(x.get("name", d.get("name", k)))
		var a := {}
		match k:
			"bands":
				a = _mk(eng, e, k, label, "action", "enemy", 60, desc)
				if _used(e, "bands"):
					_off(a, "Used: again at dawn")
				elif not str(e.get("bands_on", "")).is_empty():
					_off(a, "The bands hold someone")
				if not str(e.get("bands_on", "")).is_empty():
					out.append(_mk(eng, e, "unbind", "Release the Iron Bands", "bonus", "self", 0, "Speak the command word: the bands let go and fold back into a sphere."))
			"ram":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "enemy", 60, desc)
				var rows: Array = []
				for n in range(1, mini(3, chg) + 1):
					rows.append([str(n), "%d charge%s: %dd10 force, push %d ft" % [n, "" if n == 1 else "s", 2 * n, 5 * n]])
				a.choices = rows
				a.choice_key = "n"
				a.choice_title = "Ring of the Ram: how many charges?"
				if chg <= 0:
					_off(a, "No charges: back at dawn")
			"tentacle":
				a = _mk(eng, e, k, label, "action", "enemy", 15, desc)
				a.range = 15
			"fan":
				a = _mk(eng, e, k, label, "action", "point", 60, desc + (" (Used today: %d%% chance it tears.)" % mini(100, 20 * int(e.get("fan_n", 0))) if int(e.get("fan_n", 0)) > 0 else ""))
				a.area = {"shape": "line", "size": 60}
			"golem":
				var gm: Dictionary = d.get("golem", {})
				var done := int(e.get("golem_days", 0))
				a = _mk(eng, e, k, "%s (%d of %d days)" % [label, done, int(gm.get("days", 30))], "free", "self", 0, desc)
				a.choices = [["1", "Work one day"], ["10", "Work ten days"], ["all", "Work until it is finished"]]
				a.choice_key = "days"
				a.choice_title = "%s: how long do you work?" % str(d.name)
				if combat:
					_off(a, "Not in a fight")
				elif not golem_ready(c):
					_off(a, "Needs a spellcaster with two 5th-level slots")
				elif done == 0 and not e.get("golem_paid", false) and Inventory.wealth_cp(Inventory.coins(c)) < int(gm.get("gp", 0)) * 100:
					_off(a, "Needs %s gp of materials" % str(int(gm.get("gp", 0))))
			"prot":
				a = _mk(eng, e, k, "%s%s" % [label, name_suffix(e)], "action", "self", 0, desc)
				if not _fx_of(c, "fn_prot").is_empty():
					_off(a, "A barrier already stands")
			"tome":
				if not e.get("att", false):
					continue
				a = _mk(eng, e, k, label, "free", "self", 0, desc)
				a.choices = _spellbook(eng, c).map(func(sid): return [sid, "%s (level %d)" % [str(Data.spell(sid).get("name", sid)), int(Data.spell(sid).get("level", 1))]])
				a.choice_key = "spell"
				a.choice_title = "Tome of the Stilled Tongue: which spell?"
				if _used(e, "tome"):
					_off(a, "Used: again at dawn")
				elif a.choices.is_empty():
					_off(a, "No spells in your spellbook")
				# The chosen spell: cast as a bonus action, with no slot and no components.
				var pick := str(e.get("tome_pick", ""))
				if pick != "" and not _used(e, "tome") and not Data.spell(pick).is_empty():
					var ca: Dictionary = Inventory._cast_action(eng, c, e, pick, int(Data.spell(pick).get("level", 1)), {"multi": true, "cost": 0, "label": "Stilled Tongue"})
					if not ca.is_empty():
						ca.fn_tome = pick
						ca.cost = "bonus"
						ca.base_cost = "bonus"
						ca.name = "%s (Stilled Tongue, bonus action)" % str(Data.spell(pick).name)
						if not ca.get("enabled", true) and (str(ca.get("reason", "")).contains("slot") or str(ca.get("reason", "")).contains("charge")):
							ca.enabled = true
							ca.reason = ""
						out.append(ca)
			"swap":
				var school := str(d.get("book_school", ""))
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "free", "self", 0, desc)
				if combat:
					_off(a, "A minute's study: not in a fight")
				elif chg <= 0:
					_off(a, "No charges: back at dawn")
				elif not e.get("att", false):
					_off(a, "Attune to it first")
				elif not c.get("prep_swap", {}).is_empty():
					_off(a, "Swap the spell you already opened (Prepare spells)")
				elif school == "":
					a = {}
			"alchemy":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "self", 0, desc)
				if chg <= 0:
					_off(a, "No charges: back at dawn")
			"libram":
				var on := not _fx_of(c, "fn_libram").is_empty()
				a = _mk(eng, e, k, "End the Semblance of Undeath" if on else "%s (%d)" % [label, chg], "bonus" if on else "action", "self", 0, desc)
				if not on and chg <= 0:
					_off(a, "No charges: back at dawn")
			"bell":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "bonus", "self", 0, desc)
				if chg <= 0:
					_off(a, "No charges: back at dawn")
			"censer":
				a = _mk(eng, e, k, label, "bonus", "self", 0, desc)
				if _used(e, "censer"):
					_off(a, "Used: again at dawn")
		if not a.is_empty():
			out.append(a)

# ================================================================ running them

static func execute(eng, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var k := parts[3]
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	var d := Inventory.def(e)
	var combat := _combat(eng)
	var nm := Inventory.display_name(e)
	match k:
		"bands":
			if _used(e, "bands") or targets.is_empty():
				return false
			var t: Dictionary = targets[0]
			if eng.dist(c, t) > 60 or eng.size_rank(t) > 4:
				return false
			if combat:
				eng.pay(c, "action")
			_mark(e, "bands")
			var atk := {"id": "fn_bands", "name": "Iron Bands", "melee": false, "ability": "dex", "to_hit": int(c.get("mods", {}).get("dex", 0)) + int(c.get("prof", 2)), "damage": [], "range": 60, "long_range": 60, "props": ["thrown"], "magic": true}
			eng.log_line("%s hurls the Iron Bands of Bilarro at %s." % [eng.nm(c), eng.nm(t)])
			var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": false})
			t = res.get("target", t)
			eng.fx("bolt", c.pos, t.pos, "#9aa0a8", [], "throw")
			if not res.get("hit", false):
				eng.log_line("  The sphere clangs away harmlessly.")
				return true
			eng.add_effect(t, {"name": "Iron Bands", "cond": "restrained", "tag": "fn_bands", "src": c.id, "rounds": 9999, "tick_cid": "none",
				"escape_dc": BANDS_DC, "escape_with": ["str"], "bands_uid": str(e.uid)})
			e.bands_on = str(t.id)
			eng.sync_move(t)
			eng.log_line("  [color=#c8a0ff]Iron bands spring open and wrap %s tight! (DC %d Strength check to burst them)[/color]" % [eng.nm(t), BANDS_DC])
			return true
		"unbind":
			var held: Dictionary = eng.C(str(e.get("bands_on", "")))
			if combat:
				eng.pay(c, "bonus")
			if not held.is_empty():
				eng.remove_effects_where(held, func(x): return str(x.get("tag", "")) == "fn_bands")
			e.erase("bands_on")
			eng.log_line("%s speaks the command word: the iron bands fold back into a sphere." % eng.nm(c))
			return true
		"ram":
			var n := clampi(int(str(picked.get("n", "1"))), 1, 3)
			if targets.is_empty() or int(e.get("charges", 0)) < n:
				return false
			var t: Dictionary = targets[0]
			if eng.dist(c, t) > 60:
				return false
			if combat:
				eng.pay(c, "action")
			_spend(eng, e, n)
			var atk := {"id": "fn_ram", "name": "Ring of the Ram", "melee": false, "spell_attack": true, "to_hit": RAM_ATTACK, "damage": [], "range": 60, "magic": true}
			eng.log_line("%s thrusts a fist forward: a spectral ram's head charges at %s (%d charge%s)." % [eng.nm(c), eng.nm(t), n, "" if n == 1 else "s"])
			var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": false, "spell": true})
			t = res.get("target", t)
			eng.fx("bolt", c.pos, t.pos, "#c8a0ff", [], "force")
			if not res.get("hit", false):
				return true
			var dmg := int(Dice.roll("%dd10" % (2 * n), {"crit": res.get("crit", false)}).total)
			eng.apply_damage(t, [{"amount": dmg, "type": "force"}], c, {"magic": true})
			if eng.alive(t) and eng.size_rank(t) <= 3:
				eng.push_creature(t, eng.center_of(c), 5 * n)
			return true
		"tentacle":
			if targets.is_empty():
				return false
			var t: Dictionary = targets[0]
			if eng.dist(c, t) > 15:
				return false
			if combat:
				eng.pay(c, "action")
			var hits := 0
			eng.log_line("%s's Tentacle Rod lashes out at %s." % [eng.nm(c), eng.nm(t)])
			for i in 3:
				if not eng.alive(t):
					break
				var atk := {"id": "fn_tentacle", "name": "Tentacle", "melee": true, "to_hit": ROD_ATTACK, "reach": 15, "damage": [{"dice": "1d6", "type": "bludgeoning"}], "magic": true}
				var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": true})
				if res.get("hit", false):
					hits += 1
					eng.apply_damage(t, [{"amount": int(Dice.roll("1d6", {"crit": res.get("crit", false)}).total), "type": "bludgeoning"}], c, {"magic": true})
			if hits == 3 and eng.alive(t) and int(t.get("hp", 0)) > 0:
				if not eng.saving_throw(t, "con", 15, c, {"magic": true}):
					eng.add_effect(t, {"name": "Tentacle Rod", "tag": "fn_tentacled", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end",
						"mods": {"speed_mult": 0.5, "no_reactions": true, "save_dis": ["dex"]}, "save_ends": {"ability": "con", "dc": 15}})
					eng.log_line("  [color=#c8a0ff]All three tentacles take hold: %s is slowed, can't react and fumbles Dexterity saves.[/color]" % eng.nm(t))
			return true
		"fan":
			if cell.x < 0:
				return false
			if combat:
				eng.pay(c, "action")
			var uses := int(e.get("fan_n", 0))
			if uses > 0 and Dice.d(100) <= 20 * uses:
				eng.log_line("[color=#ff9c8f]The Wind Fan tears into a useless scrap as %s waves it once too often.[/color]" % eng.nm(c))
				Inventory.take(c, str(e.uid), 1)
				return true
			e.fan_n = uses + 1
			eng.log_line("%s waves the Wind Fan." % eng.nm(c))
			return Inventory.WS.cast_spell(eng, c, "gust_of_wind", 2, 13, targets, cell, "Wind Fan")
		"golem":
			return _golem_work(eng, c, e, str(picked.get("days", "1")))
		"prot":
			if not _fx_of(c, "fn_prot").is_empty():
				return false
			var pt := str(e.get("ctype", "fiend"))
			if combat:
				eng.pay(c, "action")
			Inventory.take(c, str(e.uid), 1)
			eng.add_effect(c, {"name": "Scroll of Protection (%s)" % str(PROT_PLURAL.get(pt, pt)), "tag": "fn_prot", "ptype": pt, "over": [], "src": c.id, "rounds": 50, "tick_cid": c.id, "tick_on": "end"})
			eng.fx("burst", c.pos, c.pos, "#fff2a8", [], "buff")
			eng.log_line("[color=#fff2a8]%s reads the scroll: a shimmering barrier rises around them. For 5 minutes %s can't reach anyone within 5 feet of them.[/color]" % [eng.nm(c), str(PROT_PLURAL.get(pt, pt))])
			return true
		"tome":
			var sid := str(picked.get("spell", ""))
			if sid == "" or Data.spell(sid).is_empty() or _used(e, "tome") or not sid in _spellbook(eng, c):
				return false
			e.tome_pick = sid
			eng.log_line("%s opens the Tome of the Stilled Tongue at %s: it can be cast as a bonus action, with no slot." % [eng.nm(c), str(Data.spell(sid).name)])
			return true
		"swap":
			if combat or int(e.get("charges", 0)) <= 0 or not e.get("att", false):
				return false
			var school := str(d.get("book_school", ""))
			_spend(eng, e, 1)
			eng.pass_time(10)
			if c.get("prep_open", false):
				eng.log_line("%s studies the %s (a charge spent). Their spells are open to preparing anyway." % [eng.nm(c), nm])
				return true
			c.prep_open = true
			c.prep_swap = {"school": school, "item": str(d.id)}
			eng.log_line("%s studies the %s for a minute: one prepared wizard spell can be swapped for a %s spell from the book (Prepare spells)." % [eng.nm(c), nm, school])
			return true
		"alchemy":
			if int(e.get("charges", 0)) <= 0:
				return false
			if combat:
				eng.pay(c, "action")
			_spend(eng, e, 1)
			eng.log_line("%s touches an object with the Alchemical Compendium open: it flows into a new shape of the same stuff (a charge spent; the DM settles what it becomes)." % eng.nm(c))
			return true
		"libram":
			var on := _fx_of(c, "fn_libram")
			if not on.is_empty():
				if combat:
					eng.pay(c, "bonus")
				eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "fn_libram")
				eng.log_line("%s lets the semblance of undeath fall away." % eng.nm(c))
				return true
			if int(e.get("charges", 0)) <= 0:
				return false
			if combat:
				eng.pay(c, "action")
			_spend(eng, e, 1)
			eng.add_effect(c, {"name": "Semblance of Undeath", "tag": "fn_libram", "hurt": c.get("undead_hurt", []).duplicate(), "src": c.id, "rounds": 100, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("[color=#b0b8c8]%s takes on a deathly pallor: undead take them for one of their own.[/color]" % eng.nm(c))
			return true
		"bell":
			if int(e.get("charges", 0)) <= 0:
				return false
			if combat:
				eng.pay(c, "bonus")
			_spend(eng, e, 1)
			var found: PackedStringArray = []
			for o in eng.all_combatants():
				if o.id == c.id or not eng.alive(o) or not o.has("pos") or eng.dist(c, o) > 60:
					continue
				var ty := _type_of(o).split(" ")[0]
				if ty in BELL_TYPES:
					found.append("%s (%s)" % [eng.nm(o), ty])
			if found.is_empty():
				eng.log_line("%s shakes the Bell Branch: the bells stay silent." % eng.nm(c))
			else:
				eng.log_line("[color=#c8a0ff]%s shakes the Bell Branch: the bells ring softly. %s.[/color]" % [eng.nm(c), ", ".join(found)])
			return true
		"censer":
			if _used(e, "censer"):
				return false
			if combat:
				eng.pay(c, "bonus")
			_mark(e, "censer")
			eng.add_effect(c, {"name": "Devotee's Incense", "tag": "fn_censer", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end", "light": {}})
			eng.log_line("[color=#fff2a8]Fragrant incense curls from %s's censer, filling the air around them.[/color]" % eng.nm(c))
			return true
	return false

## A Manual of Golems: `how` days of work ("1", "10" or "all"). The materials are paid when work begins; the
## golem stands up when the last day is done, and the book burns away.
static func _golem_work(eng, c: Dictionary, e: Dictionary, how: String) -> bool:
	var d := Inventory.def(e)
	var gm: Dictionary = d.get("golem", {})
	var need := int(gm.get("days", 30))
	if _combat(eng) or not golem_ready(c) or gm.is_empty():
		return false
	if not e.get("golem_paid", false):
		if not Inventory.pay(c, int(gm.get("gp", 0)) * 100):
			eng.log_line("[color=#888]%s can't afford the %s gp of materials the golem needs.[/color]" % [eng.nm(c), str(int(gm.get("gp", 0)))])
			return false
		e.golem_paid = true
		eng.log_line("%s buys %s gp of materials and begins the work the %s describes." % [eng.nm(c), str(int(gm.get("gp", 0))), str(d.name)])
	var done := int(e.get("golem_days", 0))
	var n := need - done if how == "all" else clampi(int(how), 1, need - done)
	e.golem_days = done + n
	eng.pass_time(n * DAY)
	if int(e.golem_days) < need:
		eng.log_line("%s works on the golem for %d day%s (%d of %d done)." % [eng.nm(c), n, "" if n == 1 else "s", int(e.golem_days), need])
		return true
	var mid := str(gm.get("mid", "flesh_golem"))
	var o: Dictionary = eng.summon_creature(c, mid, c.pos, {"own_init": true, "dismissable": false, "name": str(Data.monster(mid).get("name", "Golem"))})
	if o.is_empty():
		e.golem_days = need - 1
		eng.log_line("[color=#888]There's no room for the golem to stand up here.[/color]")
		return false
	o.golem_of = str(c.id)
	c.golem_id = str(o.id)
	Inventory.take(c, str(e.uid), 1)
	eng.fx("burst", o.pos, o.pos, "#ffb070", [], "buff")
	eng.log_line("[color=#ffd166]After %d days the %s stands up and waits for %s's orders. The manual curls into flame and is gone.[/color]" % [need, str(o.name).to_lower(), eng.nm(c)])
	return true

## The Tome of the Stilled Tongue's spell was cast (Inventory.spend_for_cast): spent until dawn.
static func spend_cast(_eng, _c: Dictionary, e: Dictionary, _a: Dictionary) -> bool:
	if _used(e, "tome"):
		return false
	_mark(e, "tome")
	e.erase("tome_pick")
	return true

static func dawn(e: Dictionary) -> void:
	e.erase("fn_used")
	e.erase("fan_n")
	e.erase("tome_pick")

# ================================================================ hooks

## An attack has hit `t`: the Scroll of Protection's barrier or the Atlas of Endless Horizons may turn it.
## Returns a note when the attack fails ("" when it still hits).
static func hit_defense(eng, a: Dictionary, t: Dictionary, atk: Dictionary) -> String:
	if not t.has("pos") or not a.has("pos"):
		return ""
	# Scroll of Protection: creatures of its kind can't reach anyone within 5 feet of the reader.
	var aty := _type_of(a)
	for r in eng.all_combatants():
		if not eng.alive(r) or not r.has("pos") or eng.dist(r, t) > 5:
			continue
		var pr := _fx_of(r, "fn_prot")
		if pr.is_empty() or not aty.begins_with(str(pr.get("ptype", "-"))) or str(a.id) in pr.get("over", []):
			continue
		# The creature throws itself at the barrier: a DC 15 Charisma check (its effort this attack) to overcome it.
		var roll := Dice.d(20) + int(a.get("mods", {}).get("cha", 0))
		if roll >= 15:
			pr.over = pr.get("over", []) + [str(a.id)]
			eng.log_line("  %s forces its way through the barrier (Charisma %d)." % [eng.nm(a), roll])
			return ""
		return "%s's Scroll of Protection turns it aside (Charisma %d)" % [eng.nm(r), roll]
	# Atlas of Endless Horizons: the reaction and a charge step the wizard out of a melee attack's reach.
	if atk.get("melee", true) and eng.hostile(a, t) and eng.can_react(t):
		var ab := book(t, "conjuration", "atlas_of_endless_horizons")
		if not ab.is_empty():
			var reach := int(atk.get("reach", 5))
			var best := Vector2i(-1, -1)
			var bd := -1
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					var p: Vector2i = t.pos + Vector2i(dx, dy)
					if not eng.in_bounds(p) or eng.blocks_move(p) or not eng.creature_at(p, t.id).is_empty():
						continue
					var dd: int = eng.dist_to_cell(a, p)
					if dd > reach and dd > bd:
						bd = dd
						best = p
			if best.x >= 0 and eng.teleport(t, best):
				eng.use_reaction(t)
				_spend(eng, ab, 1)
				return "%s steps through the Atlas of Endless Horizons out of reach" % eng.nm(t)
	return ""

## Saddle of the Cavalier: attacks against a mount wearing it, with its rider on, are at disadvantage.
static func mount_dis(t: Dictionary) -> bool:
	return t.get("tags", {}) is Dictionary and t.get("tags", {}).has("cavalier_saddle") and str(t.get("rider", "")) != ""

## Saddle of the Cavalier: its conscious rider can't be dismounted against their will.
static func cavalier(eng, m: Dictionary, r: Dictionary) -> bool:
	if m.is_empty() or not m.get("tags", {}) is Dictionary or not m.get("tags", {}).has("cavalier_saddle"):
		return false
	if not eng.conscious(r):
		return false
	eng.log_line("  The Saddle of the Cavalier holds %s fast." % eng.nm(r))
	return true

## A spell is about to resolve. Remembers what is being cast (for caster_rider and after_cast) and returns
## "heightened" when a spellbook gives one target disadvantage on its first save (Heart Weaver's Primer on an
## enchantment, the Duplicitous Manuscript on an illusion).
static func cast_begin(eng, c: Dictionary, sp: Dictionary, meta: String) -> String:
	if not c.get("inventory", null) is Array:
		return ""
	c.fn_sp = str(sp.get("id", ""))
	c.fn_pre = eng.all_combatants().map(func(o): return str(o.id))
	var school := str(sp.get("school", ""))
	if int(sp.get("level", 0)) < 1 and school != "illusion":
		return ""
	var bk := {}
	if school == "enchantment":
		bk = book(c, "enchantment", "heart_weavers_primer")
	elif school == "illusion":
		bk = book(c, "illusion", "duplicitous_manuscript")
	if bk.is_empty() or meta != "" or not sp.get("combat", {}).has("save"):
		return ""
	_spend(eng, bk, 1)
	eng.log_line("  (%s: the first target resists at disadvantage; a charge spent.)" % str(Inventory.def(bk).name))
	return "heightened"

## Extra damage on a creature hurt by `c`'s spell: the Fulminating Treatise (reaction, a charge: 2d6 force and prone).
static func caster_rider(eng, c: Dictionary, t: Dictionary) -> Array:
	var sid := str(c.get("fn_sp", ""))
	if sid == "" or str(Data.spell(sid).get("school", "")) != "evocation" or not eng.can_react(c) or not eng.hostile(c, t):
		return []
	var bk := book(c, "evocation", "fulminating_treatise")
	if bk.is_empty():
		return []
	_spend(eng, bk, 1)
	eng.use_reaction(c)
	if eng.size_rank(t) <= 3 and not eng.has_cond(t, "prone"):
		eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": t.id})
	eng.log_line("  The Fulminating Treatise crackles: 2d6 force and %s is knocked down." % eng.nm(t))
	return [{"amount": int(Dice.roll("2d6").total), "type": "force", "label": "Fulminating Treatise"}]

## After a spell: Protective Verses (abjuration: 2d10 temporary hit points), Planecaller's Codex (a conjuration
## that brought one creature: it attacks with advantage for a minute).
static func after_cast(eng, c: Dictionary, sp: Dictionary) -> void:
	var pre: Array = c.get("fn_pre", [])
	c.erase("fn_sp")
	c.erase("fn_pre")
	if not c.get("inventory", null) is Array or int(sp.get("level", 0)) < 1:
		return
	var school := str(sp.get("school", ""))
	if school == "abjuration":
		var bk := book(c, "abjuration", "protective_verses")
		if not bk.is_empty():
			var who: Dictionary = c
			var low := 2.0
			for o in eng.all_combatants():
				if not eng.alive(o) or int(o.get("hp", 0)) <= 0 or eng.hostile(c, o) or not o.has("pos") or eng.dist(c, o) > 30:
					continue
				var ratio := float(o.hp) / maxf(1.0, float(o.get("max_hp", 1)))
				if int(o.get("temp_hp", 0)) == 0 and ratio < low:
					low = ratio
					who = o
			_spend(eng, bk, 1)
			var thp := int(Dice.roll("2d10").total)
			eng.grant_temp_hp(who, thp, "Protective Verses")
			eng.log_line("  Protective Verses: %s gains %d temporary hit points." % [eng.nm(who), thp])
	elif school == "conjuration":
		var bk2 := book(c, "conjuration", "planecallers_codex")
		if bk2.is_empty():
			return
		var made: Array = eng.all_combatants().filter(func(o): return not str(o.id) in pre and str(o.get("summoner", "")) == str(c.id) and eng.alive(o))
		if made.size() != 1:
			return
		_spend(eng, bk2, 1)
		eng.add_effect(made[0], {"name": "Planecaller's Codex", "src": c.id, "rounds": 10, "tick_cid": made[0].id, "tick_on": "end", "mods": {"advantage_attack": true}})
		eng.log_line("  Planecaller's Codex: %s attacks with advantage for a minute." % eng.nm(made[0]))

## Astromancy Archive: an ally within 30 feet of the wizard fails a save by 4 or less; the reaction and a charge
## add a d4. Returns the amount added (0 when nothing happens).
static func save_assist(eng, t: Dictionary, total: int, dc: int) -> int:
	if total >= dc or dc - total > 4 or not t.has("pos"):
		return 0
	for w in eng.all_combatants():
		if not eng.alive(w) or not w.has("pos") or eng.hostile(w, t) or eng.dist(w, t) > 30 or not eng.can_react(w):
			continue
		var bk := book(w, "divination", "astromancy_archive")
		if bk.is_empty():
			continue
		var r := Dice.d(4)
		if total + r < dc:
			continue   # it wouldn't turn the roll: the charge is kept
		_spend(eng, bk, 1)
		eng.use_reaction(w)
		eng.log_line("  %s reads the stars in the Astromancy Archive: +%d to %s's save." % [eng.nm(w), r, eng.nm(t)])
		return r
	return 0

## A turn begins: the Devotee's Censer heals everyone in its incense.
static func turn_start(eng, c: Dictionary) -> void:
	if _fx_of(c, "fn_censer").is_empty() or not c.has("pos"):
		return
	for o in eng.all_combatants():
		if not eng.alive(o) or int(o.get("hp", 0)) <= 0 or not o.has("pos") or eng.dist(c, o) > 10:
			continue
		var n := int(Dice.roll("1d4").total)
		eng.heal_creature(o, n, c, "Devotee's Censer")

## Libram of Souls and Flesh: an undead ignores a wizard wearing the semblance, unless they hurt it today.
static func ai_ignores(c: Dictionary, t: Dictionary) -> bool:
	if not _type_of(c).begins_with("undead"):
		return false
	var lb := _fx_of(t, "fn_libram")
	return not lb.is_empty() and not str(c.get("id", "")) in lb.get("hurt", [])

## Damage landed: a wizard with the semblance who hurts an undead loses its indifference.
static func on_damaged(eng, t: Dictionary, src: Dictionary) -> void:
	if src.is_empty() or not _type_of(t).begins_with("undead"):
		return
	var hurt: Array = src.get("undead_hurt", [])
	if not str(t.id) in hurt:
		hurt.append(str(t.id))
		src.undead_hurt = hurt
	var lb := _fx_of(src, "fn_libram")
	if not lb.is_empty() and not str(t.id) in lb.get("hurt", []):
		lb.hurt = lb.get("hurt", []) + [str(t.id)]

## Time passes (outside a fight): Midnight Tears take hold at the stroke of midnight.
static func tick(eng) -> void:
	for c in eng.all_combatants():
		var mt = c.get("fn_midnight", null)
		if not mt is Dictionary or int(eng.s.get("clock", 0)) < int(mt.get("at", 0)):
			continue
		c.erase("fn_midnight")
		if eng.alive(c):
			eng.log_line("[color=#b0a0ff]The clock strikes midnight, and the poison in %s's blood wakes.[/color]" % eng.nm(c))
			eng.apply_on_hit(eng.C(str(mt.get("src", ""))) if not eng.C(str(mt.get("src", ""))).is_empty() else {"id": "midnight"}, c, mt.get("oh", {}))

## When Midnight Tears swallowed now take hold (the clock value of the next midnight).
static func next_midnight(eng) -> int:
	var at := GameCalendar.abs_time(eng.s)
	return int(eng.s.get("clock", 0)) + (DAY - posmod(at, DAY))
