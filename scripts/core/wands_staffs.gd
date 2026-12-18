extends RefCounted
## Armory chat 10: the DMG's wands and staffs (data/items_wands.json, plus the Wands of Magic Missiles, Web and
## Fireballs, the War Mage +1/+2 and the Staff of the Woodlands in items_magic.json). Spells cast from them go
## through Inventory ("casts" / "cast", charges per spell, "level" for a spell cast above its own level, "per_level"
## for the Staff of Healing's cure wounds); this file holds the rest: each item's own powers (effects "ws", action
## ids "inv:ws:<uid>:<kind>"), hit powers (effects "ws_hit": Power Strike, Striking, Withering, Thunder and
## Lightning), what happens when the last charge is spent (data "last_charge"), the Retributive Strike, the Staff of
## the Magi's spell absorption, the Staff of Charming's turned enchantments, the Python and the Adder, and the
## Wand of Wonder's d100 table (every result plays out).

const DAY := 14400
const WONDER_DC := 15
## Tests set this to force the next Wand of Wonder roll (1-100); 0 = roll the d100.
static var wonder_next := 0
## Tests set this to force the next d20 rolled for a last charge (1-20); 0 = roll it.
static var last_next := 0
## Tests set this to force the Retributive Strike's 50% plane shift: 1 = shifted away, 2 = caught, 0 = roll.
static var planes_next := 0

# ================================================================ lookups

static func _mk(eng: CombatEngine, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String, cat := "basic") -> Dictionary:
	return eng._act("inv:ws:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": cat, "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _plural(n: int, word: String) -> String:
	return "%d %s%s" % [n, word, "" if n == 1 else "s"]

static func _left(e: Dictionary) -> String:
	return "%s left" % _plural(int(e.get("charges", 0)), "charge")

## How many charges a hit power spends each hit (the holder's setting, "strike"; the item's default when unset).
static func strike_n(e: Dictionary) -> int:
	var hit: Dictionary = Inventory.effects(e).get("ws_hit", {})
	var mx := int(hit.get("max", 1))
	return clampi(int(e.get("strike", 1)), 0, mx)

## The holder's staff with the "magi_absorb" power (attuned and in hand), or {}.
static func _magi(t: Dictionary) -> Dictionary:
	for e in t.get("inventory", []):
		if Inventory.effects(e).get("tags", []).has("magi_absorb") and e.get("eq", false) and Inventory.active(e):
			return e
	return {}

static func _charm_staff(t: Dictionary) -> Dictionary:
	for e in t.get("inventory", []):
		if Inventory.effects(e).get("tags", []).has("charm_staff") and Inventory.active(e):
			return e
	return {}

static func _binding_wand(t: Dictionary) -> Dictionary:
	for e in t.get("inventory", []):
		if Inventory.effects(e).get("tags", []).has("binding_wand") and Inventory.active(e) and int(e.get("charges", 0)) > 0:
			return e
	return {}

# ================================================================ charges

## Spend `n` charges of `e`; with none left the last-charge roll follows (data "last_charge").
static func spend(eng: CombatEngine, c: Dictionary, e: Dictionary, n: int) -> void:
	e.charges = maxi(0, int(e.get("charges", 0)) - n)
	if int(e.charges) <= 0:
		last_charge(eng, c, e)

## What the last charge's d20 does. "ash": a wand crumbles on a 1. "mundane": a 1 leaves a plain quarterstaff.
## "destroy": a 1 destroys it ("last_text" says how). "power": a 1 leaves only the +2 quarterstaff, a 20 brings back
## 1d8 + 2 charges. "magi": a 20 brings back 1d12 + 1. "none": nothing. Items with no "last_charge" crumble only
## when they are wands (the DMG gives rings and rods nothing of the kind).
static func last_kind(d: Dictionary) -> String:
	if d.has("last_charge"):
		return str(d.last_charge)
	return "ash" if str(d.get("type", "")) == "wand" else "none"

static func last_charge(eng: CombatEngine, c: Dictionary, e: Dictionary) -> void:
	var d := Inventory.def(e)
	var k := last_kind(d)
	if k == "none":
		return
	var r := last_next if last_next > 0 else Dice.d(20)
	last_next = 0
	var nm := Inventory.display_name(e)
	match k:
		"ash":
			if r == 1:
				eng.log_line("[color=#ff9c8f]The %s's last charge is spent and it crumbles to ash.[/color]" % nm)
				Inventory.take(c, str(e.uid), 1)
		"destroy":
			if r == 1:
				eng.log_line("[color=#ff9c8f]The %s's last charge is spent. %s[/color]" % [nm, str(d.get("last_text", "It is destroyed."))])
				Inventory.take(c, str(e.uid), 1)
		"mundane":
			if r == 1:
				eng.log_line("[color=#ff9c8f]The %s's last charge is spent: its magic is gone, leaving a plain quarterstaff.[/color]" % nm)
				_to_quarterstaff(c, e)
		"power":
			if r == 1:
				e.drained = true
				c.gear_dirty = true
				eng.log_line("[color=#ff9c8f]The %s's last charge is spent: it keeps its +2 as a quarterstaff, but every other power is gone.[/color]" % nm)
			elif r == 20:
				var back := int(Dice.roll("1d8+2").total)
				e.charges = back
				eng.log_line("[color=#c8a0ff]The %s's last charge is spent, and it surges back to life with %s.[/color]" % [nm, _plural(back, "charge")])
		"magi":
			if r == 20:
				var back2 := int(Dice.roll("1d12+1").total)
				e.charges = back2
				eng.log_line("[color=#c8a0ff]The %s's last charge is spent, and it regains %s.[/color]" % [nm, _plural(back2, "charge")])

static func _to_quarterstaff(c: Dictionary, e: Dictionary) -> void:
	var was_eq: bool = e.get("eq", false)
	Inventory.take(c, str(e.uid), 1)
	var q := Inventory.add(c, "quarterstaff", 1, {"eq": true} if was_eq else {})
	c.gear_dirty = true

# ================================================================ the hotbar

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	if e.get("drained", false):
		return
	var chg := int(e.get("charges", 0))
	var desc := str(Inventory.def(e).get("desc", ""))
	var held: bool = e.get("eq", false) or not Inventory.equippable(e)
	for w in fx.get("ws", []):
		var k := str(w.get("kind", ""))
		var label := str(w.get("name", Inventory.display_name(e)))
		var a: Dictionary = {}
		match k:
			"binding_escape":
				if eng.escape_effect(c).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				if chg < 1:
					_off(a, "No charges left")
			"enemy_detect", "secrets", "insect_cloud":
				a = _mk(eng, e, k, "%s [%d]" % [label, chg], "action", "self", 0, desc)
				if chg < 1:
					_off(a, "No charges left")
			"fear_cone":
				a = _mk(eng, e, k, "%s [%d]" % [label, chg], "action", "point", 60, desc, "attack")
				if chg < 2:
					_off(a, "Needs 2 charges")
			"paralysis_ray":
				a = _mk(eng, e, k, "%s [%d]" % [label, chg], "action", "enemy", 60, desc, "attack")
				if chg < 1:
					_off(a, "No charges left")
			"wonder":
				a = _mk(eng, e, k, "%s [%d]" % [label, chg], "action", "point", 120, desc, "attack")
				if chg < 1:
					_off(a, "No charges left")
			"strike_set":
				if not held:
					continue
				var hit: Dictionary = fx.get("ws_hit", {})
				var mx := int(hit.get("max", 1))
				var n := strike_n(e)
				a = _mk(eng, e, k, "%s: %s a hit" % [label, "off" if n == 0 else _plural(n, "charge")], "free", "self", 0,
					"How many charges a hit with the %s spends (%s each, %s). Changing it is free." % [Inventory.display_name(e).to_lower(), str(hit.get("dice", "1d6")), str(hit.get("type", "force"))])
				var ch: Array = [["0", "Don't spend charges on hits"]]
				for i in range(1, mx + 1):
					ch.append([str(i), "Spend %s a hit" % _plural(i, "charge")])
				a.choices = ch
				a.choice_key = "n"
				a.choice_title = "%s: charges a hit (now %d)" % [label, n]
			"retribution":
				if not held:
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc, "attack")
				a.choices = [["break", "Break the staff over my knee (%s: it is destroyed)" % _plural(chg, "charge")]]
				a.choice_key = "ok"
				a.choice_title = "Retributive Strike: break the staff? This can't be undone."
			"python":
				var snake := _snake_of(eng, e)
				if not snake.is_empty():
					a = _mk(eng, e, k, "Call the Python Back", "action", "self", 0, desc)
				else:
					a = _mk(eng, e, k, label, "action", "point", 10, desc)
			"adder":
				var awake := not _cur_fx(c, "adder_head", str(e.uid)).is_empty()
				a = _mk(eng, e, k, "Let the Adder Sleep" if awake else label, "bonus", "self", 0, desc)
				if e.get("head_dead", false):
					_off(a, "The snake head is destroyed")
			"adder_bite":
				if _cur_fx(c, "adder_head", str(e.uid)).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "enemy", 5, desc, "attack")
			"tl_lightning", "tl_thunder":
				if not held:
					continue
				var armed: bool = e.get("tl_armed", {}).get(k, false)
				a = _mk(eng, e, k, ("Disarm " if armed else "") + label, "free", "self", 0, desc)
				if not armed and e.get("tl_used", {}).get(k, false):
					_off(a, "Used: back at dawn")
			"tl_strike", "tl_both":
				if not held:
					continue
				a = _mk(eng, e, k, label, "action", "point", 120, desc, "attack")
				if e.get("tl_used", {}).get(k, false):
					_off(a, "Used: back at dawn")
			"tl_clap":
				if not held:
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc, "attack")
				if e.get("tl_used", {}).get(k, false):
					_off(a, "Used: back at dawn")
			"tree_form":
				a = _mk(eng, e, k, "Take Back the Staff" if e.get("tree", false) else label, "action", "self", 0, desc)
				if not e.get("tree", false) and eng.s.get("in_combat", false):
					pass
		if not a.is_empty():
			out.append(a)

static func _cur_fx(c: Dictionary, tag: String, uid := "") -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag and (uid == "" or str(x.get("uid", "")) == uid):
			return x
	return {}

static func _snake_of(eng: CombatEngine, e: Dictionary) -> Dictionary:
	var sid := str(e.get("snake", ""))
	if sid == "":
		return {}
	var o: Dictionary = eng.C(sid)
	if o.is_empty() or not eng.alive(o) or o.get("gone", false):
		return {}
	return o

# ================================================================ running them

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4 or e.get("drained", false):
		return false
	var k := parts[3]
	var combat: bool = eng.s.get("in_combat", false)
	var chg := int(e.get("charges", 0))
	var nmx := Inventory.display_name(e)
	var picked: Dictionary = a.get("picked", {})
	match k:
		"binding_escape":
			if chg < 1 or eng.escape_effect(c).is_empty():
				return false
			eng.log_line("%s draws on the %s to slip free (1 charge)." % [eng.nm(c), nmx.to_lower()])
			eng.add_effect(c, {"name": "Assisted Escape", "one_roll": true, "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "end"})
			eng._basic(c, {"id": "escape", "cost": "action"}, [])
			spend(eng, c, e, 1)
		"enemy_detect":
			if chg < 1:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 1)
			eng.add_effect(c, {"name": "Enemy Detection", "tag": "enemy_sense", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("%s raises the %s (%s)." % [eng.nm(c), nmx.to_lower(), _left(e)])
			sense_enemies(eng, c)
		"secrets":
			if chg < 1:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 1)
			_secrets(eng, c)
		"insect_cloud":
			if chg < 1:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 1)
			var zc: Array = eng.area_cells(c, {"shape": "sphere", "size": 30, "at": "square"}, c.pos, false)
			eng.s.zones.append({"zid": eng.new_id("z"), "src": c.id, "spell": "", "name": "Insect swarm", "cells": zc, "center": c.pos, "area": {"shape": "sphere", "size": 30, "at": "square"},
				"data": {"trigger": "none", "obscure": "fog"}, "dc": 0, "upl": 0, "conc": false, "rounds": 100, "color": "#8a9a5a", "item": true})
			eng.fx("burst", c.pos, c.pos, "#8a9a5a", zc, "buff")
			eng.log_line("%s raps the staff: a humming swarm of insects fills 30 feet around them for 10 minutes, heavily obscuring it (%s)." % [eng.nm(c), _left(e)])
		"fear_cone":
			if chg < 2 or cell.x < 0:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 2)
			var cells: Array = eng.area_cells(c, {"shape": "cone", "size": 60}, cell, true)
			eng.fx("cone", c.pos, cell, "#b48cff", cells, "buff")
			eng.log_line("%s points the %s: a wave of dread rolls out in a 60-foot cone (%s)." % [eng.nm(c), nmx.to_lower(), _left(e)])
			for o in _in_cells(eng, cells, c):
				if eng.saving_throw(o, "wis", WONDER_DC, c, {"magic": true, "cond": "frightened"}):
					continue
				eng.add_effect(o, {"name": "Frightened (Wand of Fear)", "cond": "frightened", "src": c.id, "flee_from": c.id, "rounds": 10, "tick_cid": o.id, "tick_on": "end",
					"save_ends": {"ability": "wis", "dc": WONDER_DC}, "mods": {"flee": true}})
				eng.log_line("  %s flees in terror." % eng.nm(o))
		"paralysis_ray":
			var t: Dictionary = targets[0] if not targets.is_empty() else {}
			if chg < 1 or t.is_empty() or eng.dist(c, t) > 60:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 1)
			eng.fx("bolt", c.pos, t.pos, "#6fb8ff", [], "lightning")
			eng.log_line("%s fires a thin blue ray from the %s at %s (%s)." % [eng.nm(c), nmx.to_lower(), eng.nm(t), _left(e)])
			if not eng.saving_throw(t, "con", WONDER_DC, c, {"magic": true, "cond": "paralyzed"}):
				eng.add_effect(t, {"name": "Paralyzed (Wand of Paralysis)", "cond": "paralyzed", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end",
					"save_ends": {"ability": "con", "dc": WONDER_DC}})
				eng.log_line("  %s is paralyzed." % eng.nm(t))
		"wonder":
			if chg < 1 or cell.x < 0 or eng.dist_to_cell(c, cell) > 120:
				return false
			if combat:
				eng.pay(c, "action")
			spend(eng, c, e, 1)
			var t2: Dictionary = targets[0] if not targets.is_empty() else eng.creature_at(cell)
			wonder(eng, c, t2, cell)
		"strike_set":
			var n := clampi(int(str(picked.get("n", "1"))), 0, int(Inventory.effects(e).get("ws_hit", {}).get("max", 1)))
			e.strike = n
			eng.log_line("%s will spend %s on each hit with the %s." % [eng.nm(c), "no charges" if n == 0 else _plural(n, "charge"), nmx.to_lower()])
		"retribution":
			if str(picked.get("ok", "")) != "break":
				return false
			if combat:
				eng.pay(c, "action")
			retributive_strike(eng, c, e, c)
		"python":
			return _python(eng, c, e, cell)
		"adder":
			var cur := _cur_fx(c, "adder_head", str(e.uid))
			if combat:
				eng.pay(c, "bonus")
			if not cur.is_empty():
				c.effects.erase(cur)
				eng.log_line("%s speaks the word again: the snake head stiffens back into wood." % eng.nm(c))
			else:
				eng.add_effect(c, {"name": "Adder head", "tag": "adder_head", "uid": str(e.uid), "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end"})
				e.head_hp = 20
				eng.log_line("%s speaks the command word: the head of the staff becomes a hissing, living snake for a minute." % eng.nm(c))
		"adder_bite":
			return _adder_bite(eng, c, e, targets)
		"tl_lightning", "tl_thunder":
			if not e.has("tl_armed"):
				e.tl_armed = {}
			if e.tl_armed.get(k, false):
				e.tl_armed.erase(k)
				eng.log_line("%s holds back the staff's %s." % [eng.nm(c), "lightning" if k == "tl_lightning" else "thunder"])
				return true
			if e.get("tl_used", {}).get(k, false):
				return false
			e.tl_armed[k] = true
			eng.log_line("%s readies the staff's %s for the next melee hit." % [eng.nm(c), "lightning" if k == "tl_lightning" else "thunder"])
		"tl_strike", "tl_clap", "tl_both":
			if e.get("tl_used", {}).get(k, false):
				return false
			if k != "tl_clap" and cell.x < 0:
				return false
			if combat:
				eng.pay(c, "action")
			if not e.has("tl_used"):
				e.tl_used = {}
			e.tl_used[k] = true
			if k == "tl_strike" or k == "tl_both":
				_lightning_strike(eng, c, cell)
			if k == "tl_clap" or k == "tl_both":
				_thunderclap(eng, c)
		"tree_form":
			if combat:
				eng.pay(c, "action")
			if e.get("tree", false):
				e.erase("tree")
				eng.log_line("%s touches the great tree and speaks the word: it shrinks back into the staff." % eng.nm(c))
			else:
				e.tree = true
				eng.log_line("%s plants the staff in the earth and speaks the word: it grows into a 60-foot tree, spreading 10 feet of branches. Nothing can tell it from a normal tree." % eng.nm(c))
		_:
			return false
	return true

static func _in_cells(eng: CombatEngine, cells: Array, not_c := {}) -> Array:
	var out: Array = []
	for o in eng.all_combatants():
		if not eng.alive(o) or not o.has("pos") or int(o.get("hp", 0)) <= 0 or (not not_c.is_empty() and o.id == not_c.id):
			continue
		if eng.occupied_cells(o).any(func(p): return p in cells):
			out.append(o)
	return out

## The way from `from` to `to` as a compass word.
static func compass(from: Vector2i, to: Vector2i) -> String:
	var d := Vector2(to - from)
	if d.length() < 0.01:
		return "right here"
	var ang := fposmod(rad_to_deg(atan2(d.y, d.x)) + 90.0, 360.0)   # 0 = north (up), clockwise
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return names[int(round(ang / 45.0)) % 8]

## Wand of Enemy Detection: the direction (not the distance) of the nearest hostile creature within 60 feet.
static func sense_enemies(eng: CombatEngine, c: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not o.has("pos") or int(o.get("hp", 0)) <= 0 or not eng.hostile(c, o) or eng.dist(c, o) > 60:
			continue
		if best.is_empty() or eng.dist(c, o) < eng.dist(c, best):
			best = o
	if best.is_empty():
		eng.log_line("  The wand lies still: no one hostile is within 60 feet.")
	else:
		eng.log_line("  The wand tugs %s: something hostile lies that way." % compass(c.pos, best.pos))
	return best

## Wand of Secrets: points at the nearest secret door or trap within 30 feet, and it is found.
static func _secrets(eng: CombatEngine, c: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var bd := 9999
	for o in MapObjects.list(eng.s):
		if not str(o.get("k", "")) in ["secret_door", "trap"]:
			continue
		if o.get("disarmed", false) or o.get("sprung", false) and str(o.k) == "trap" and not o.get("rearm", false):
			continue
		var dd := eng.dist_to_cell(c, o.pos)
		if dd <= 30 and dd < bd:
			bd = dd
			best = o
	if best.is_empty():
		eng.log_line("%s waves the wand: nothing. No secret door or trap within 30 feet." % eng.nm(c))
		return best
	best.found = true
	eng.fx("burst", best.pos, best.pos, "#ffe08a", [best.pos], "buff")
	eng.log_line("%s waves the wand: it pulses and points %s at a hidden %s %d feet away." % [eng.nm(c), compass(c.pos, best.pos), "door" if str(best.k) == "secret_door" else "trap", bd])
	return best

# ================================================================ hit powers

## A melee hit with a staff that has a hit power ("ws_hit"); called from Inventory._item_riders.
static func on_hit(eng: CombatEngine, c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, d: Dictionary) -> void:
	var hit: Dictionary = d.get("effects", {}).get("ws_hit", {})
	var uid := str(atk.get("item_uid", ""))
	var e := Inventory.find(c, uid) if uid != "" else {}
	if e.is_empty() or e.get("drained", false) or atk.get("thrown", false) or not atk.get("melee", true):
		return
	var k := str(hit.get("kind", ""))
	var crit: bool = res.get("crit", false)
	match k:
		"power_strike", "striking", "withering":
			var n := mini(strike_n(e), int(e.get("charges", 0)))
			if n <= 0:
				return
			var dice := str(hit.get("dice", "1d6"))
			var all := dice
			for i in range(1, n):
				all = Dice.add(all, dice)
			if crit:
				all = Dice.add(all, all)
			var amt := int(Dice.roll(all).total)
			spend(eng, c, e, n)
			eng.log_line("  [color=#c8a0ff]The %s spends %s: %d %s damage (%s).[/color]" % [Inventory.display_name(e).to_lower(), _plural(n, "charge"), amt, str(hit.get("type", "force")), _left(e)])
			eng.apply_damage(t, [{"amount": amt, "type": str(hit.get("type", "force"))}], c, {"magic": true})
			if k == "withering" and eng.alive(t) and int(t.get("hp", 0)) > 0:
				if not eng.saving_throw(t, "con", 15, c, {"magic": true}):
					eng.add_effect(t, {"name": "Withered", "tag": "withered", "src": c.id, "rounds": 600, "tick_cid": "none",
						"mods": {"save_dis": ["str", "con"], "check_dis": ["str", "con"]}})
					eng.log_line("  %s withers: disadvantage on Strength and Constitution checks and saves for an hour." % eng.nm(t))
		"thunder_lightning":
			var armed: Dictionary = e.get("tl_armed", {})
			if armed.is_empty():
				return
			if not e.has("tl_used"):
				e.tl_used = {}
			if armed.get("tl_lightning", false):
				armed.erase("tl_lightning")
				e.tl_used.tl_lightning = true
				var ld := "4d6" if crit else "2d6"
				var la := int(Dice.roll(ld).total)
				eng.log_line("  [color=#a9d8ff]Lightning crackles from the staff: %d lightning damage.[/color]" % la)
				eng.apply_damage(t, [{"amount": la, "type": "lightning"}], c, {"magic": true})
			if armed.get("tl_thunder", false) and eng.alive(t):
				armed.erase("tl_thunder")
				e.tl_used.tl_thunder = true
				eng.log_line("  [color=#9fd8ff]The staff booms with thunder, audible 300 feet away.[/color]")
				if not eng.saving_throw(t, "con", 17, c, {"magic": true, "cond": "stunned"}):
					eng.add_effect(t, {"name": "Stunned (Staff of Thunder and Lightning)", "cond": "stunned", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
					eng.log_line("  %s is stunned until the end of %s's next turn." % [eng.nm(t), eng.nm(c)])

static func _lightning_strike(eng: CombatEngine, c: Dictionary, cell: Vector2i) -> void:
	var cells: Array = eng.area_cells(c, {"shape": "line", "size": 120, "width": 5}, cell, true)
	eng.fx("bolt", c.pos, cell, "#a9d8ff", cells, "lightning")
	eng.log_line("%s levels the staff: a bolt of lightning 120 feet long leaps from its tip (9d6 lightning, DC 17 Dexterity for half)." % eng.nm(c))
	for o in _in_cells(eng, cells, c):
		var ok: bool = eng.saving_throw(o, "dex", 17, c, {"magic": true, "dmg_type": "lightning"})
		var amt := int(Dice.roll("9d6").total)
		eng.apply_damage(o, [{"amount": eng.save_dmg(o, "dex", ok, amt), "type": "lightning"}], c, {"magic": true})

static func _thunderclap(eng: CombatEngine, c: Dictionary) -> void:
	eng.fx("burst", c.pos, c.pos, "#9fd8ff", [], "lightning")
	eng.log_line("%s strikes the ground with the staff: a thunderclap rolls out 60 feet (2d6 thunder, DC 17 Constitution for half; deafened on a failure)." % eng.nm(c))
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not o.has("pos") or int(o.get("hp", 0)) <= 0 or eng.dist(c, o) > 60:
			continue
		var ok: bool = eng.saving_throw(o, "con", 17, c, {"magic": true, "dmg_type": "thunder"})
		var amt := int(Dice.roll("2d6").total)
		eng.apply_damage(o, [{"amount": amt / 2 if ok else amt, "type": "thunder"}], c, {"magic": true})
		if not ok and eng.alive(o):
			eng.add_effect(o, {"name": "Deafened (thunderclap)", "cond": "deafened", "src": c.id, "rounds": 10, "tick_cid": o.id, "tick_on": "end"})

# ================================================================ the Retributive Strike

## Break a Staff of Power or of the Magi (or overfill the Magi): its charges explode in a 30-foot sphere. The one
## who breaks it has a 50% chance to be flung to a random plane (out of the fight until the DM brings them back);
## otherwise they take 16 x the charges in force damage. Creatures within 10 feet take 8x, 11-20 feet 6x and
## 21-30 feet 4x (a DC 17 Dexterity save halves it).
static func retributive_strike(eng: CombatEngine, c: Dictionary, e: Dictionary, at: Dictionary) -> void:
	var n := int(e.get("charges", 0))
	var nm := Inventory.display_name(e)
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true
	eng.fx("burst", at.pos, at.pos, "#ffffff", eng.area_cells(at, {"shape": "sphere", "size": 30, "at": "square"}, at.pos, false), "fire")
	eng.log_line("[color=#ffd166]%s breaks the %s: %s of magic explode outward in a 30-foot sphere![/color]" % [eng.nm(c), nm, _plural(n, "charge")])
	var away := planes_next == 1 if planes_next > 0 else randf() < 0.5
	planes_next = 0
	if away:
		eng.add_effect(c, {"name": "Lost on another plane", "cond": "banished", "src": c.id, "rounds": 99999, "tick_cid": "none", "retribution": true})
		eng.log_line("  %s vanishes in the flash, flung to a random plane of existence, and escapes the blast. (The DM decides when and how they come back.)" % eng.nm(c))
	elif n > 0:
		eng.apply_damage(c, [{"amount": 16 * n, "type": "force"}], c, {"magic": true})
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not o.has("pos") or int(o.get("hp", 0)) <= 0:
			continue
		var dd := eng.dist(at, o)
		var mult := 8 if dd <= 10 else (6 if dd <= 20 else (4 if dd <= 30 else 0))
		if mult == 0 or n <= 0:
			continue
		var ok: bool = eng.saving_throw(o, "dex", 17, c, {"magic": true, "dmg_type": "force"})
		var amt := mult * n
		eng.apply_damage(o, [{"amount": eng.save_dmg(o, "dex", ok, amt), "type": "force"}], c, {"magic": true})

# ================================================================ the Python and the Adder

static func _python(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	var combat: bool = eng.s.get("in_combat", false)
	var snake := _snake_of(eng, e)
	if not snake.is_empty():
		if combat:
			eng.pay(c, "action")
		eng._vanish(snake, "%s speaks the command word: the python stiffens and becomes a staff again, its wounds gone." % eng.nm(c))
		e.erase("snake")
		eng.purge_gone(true)
		return true
	if cell.x < 0 or eng.dist_to_cell(c, cell) > 10:
		return false
	var o: Dictionary = eng.summon_creature(c, "giant_constrictor_snake", cell, {"own_init": true, "dismissable": false, "name": "Python"})
	if o.is_empty():
		eng.log_line("[color=#888]There's no room for the snake there.[/color]")
		return false
	if combat:
		eng.pay(c, "action")
	o.python_uid = str(e.uid)
	o.python_owner = str(c.id)
	e.snake = str(o.id)
	eng.enter_initiative(c, [o])
	eng.fx("burst", o.pos, o.pos, "#7fbf6f", [], "buff")
	eng.log_line("%s throws the staff: it lands as a giant constrictor snake that obeys %s's commands." % [eng.nm(c), eng.nm(c)])
	return true

## A creature drops to 0 hit points. The Python dies and its staff crumbles; an Adder's head is not a creature here.
static func on_zero(eng: CombatEngine, t: Dictionary, src: Dictionary) -> void:
	if str(t.get("python_uid", "")) == "":
		return
	var owner: Dictionary = eng.C(str(t.get("python_owner", "")))
	if owner.is_empty():
		return
	var e := Inventory.find(owner, str(t.python_uid))
	if e.is_empty():
		return
	Inventory.take(owner, str(e.uid), 1)
	owner.gear_dirty = true
	eng.log_line("  [color=#ff9c8f]The python dies and turns back into its staff, which crumbles away.[/color]")

static func _adder_bite(eng: CombatEngine, c: Dictionary, e: Dictionary, targets: Array) -> bool:
	var t: Dictionary = targets[0] if not targets.is_empty() else {}
	if t.is_empty() or eng.dist(c, t) > 5 or _cur_fx(c, "adder_head", str(e.uid)).is_empty():
		return false
	if eng.s.get("in_combat", false):
		eng.pay(c, "action")
	var ab := maxi(int(c.mods.get("str", 0)), int(c.mods.get("dex", 0)))
	var atk := {"id": "adder_bite", "name": "Adder Bite", "melee": true, "reach": 5, "to_hit": int(c.get("prof", 2)) + ab,
		"damage": [{"dice": Dice.add("1d6", str(ab)), "type": "piercing"}], "magic": true}
	var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": true})
	t = res.get("target", t)
	if not res.hit:
		eng.log_line("%s's snake head strikes at %s and misses." % [eng.nm(c), eng.nm(t)])
		return true
	eng._attack_hit(c, t, atk, res, false, {})
	if eng.alive(t) and int(t.get("hp", 0)) > 0 and not eng.saving_throw(t, "con", 15, c, {"dmg_type": "poison"}):
		eng.apply_damage(t, [{"amount": int(Dice.roll("6d6" if res.get("crit", false) else "3d6").total), "type": "poison"}], c, {})
	return true

# ================================================================ spells aimed at one creature

## `caster` casts `sp` at `targets`. A lone target holding a Staff of the Magi may spend its reaction to absorb the
## spell (the staff gains charges equal to its level; past 50 it explodes). A lone target holding a Staff of
## Charming is marked, so saving_throw can save it from an enchantment and turn the spell back afterwards.
## Returns the targets the spell still affects.
static func ward(eng: CombatEngine, caster: Dictionary, sp: Dictionary, cbd: Dictionary, slot: int, targets: Array) -> Array:
	for o in eng.all_combatants():
		o.erase("charm_ward")
	if targets.is_empty() or int(sp.get("level", 0)) < 1:
		return targets
	var ids := {}
	for t in targets:
		ids[str(t.get("id", ""))] = true
	if ids.size() != 1 or not cbd.get("area", {}).is_empty():
		return targets
	var t: Dictionary = targets[0]
	if t.id == caster.id:
		return targets
	var mg := _magi(t)
	if not mg.is_empty() and eng.can_react(t) and not eng.is_incapacitated(t) \
			and eng.fix_use(t, "staff_absorb", eng.hostile(caster, t), "%s casts %s at %s. Staff of the Magi: absorb it with your reaction (+%d charges)?" % [eng.nm(caster), str(sp.get("name", "a spell")), eng.nm(t), slot]):
		eng.use_reaction(t)
		mg.charges = int(mg.get("charges", 0)) + slot
		eng.log_line("  [color=#c8a0ff]%s's Staff of the Magi drinks %s: the spell has no effect (+%d, %s).[/color]" % [eng.nm(t), str(sp.get("name", "the spell")), slot, _left(mg)])
		if int(mg.charges) > int(Inventory.def(mg).get("charges", 50)):
			eng.log_line("  [color=#ffd166]Too much power! The staff can't hold it.[/color]")
			retributive_strike(eng, t, mg, t)
		return []
	if str(sp.get("school", "")) == "enchantment" and not _charm_staff(t).is_empty():
		t.charm_ward = {"src": str(caster.id), "sid": str(sp.get("id", "")), "slot": slot}
	return targets

## Called at the end of every saving throw. A Staff of Charming's holder, saving against an enchantment spell aimed
## at them alone: once a day a failure becomes a success, and after a success the reaction and 1 charge can turn the
## spell back on its caster (done in after_action, once the spell is over). A Wand of Binding is handled before the
## roll (binding_adv). Returns whether the save succeeds.
static func save_hook(eng: CombatEngine, t: Dictionary, src: Dictionary, ok: bool, spell: bool) -> bool:
	var w = t.get("charm_ward", null)
	if not w is Dictionary or src.is_empty() or str(w.get("src", "")) != str(src.get("id", "?")) or not spell:
		return ok
	var e := _charm_staff(t)
	if e.is_empty():
		return ok
	if not ok and not e.get("charm_saved", false) and eng.fix_use(t, "staff_turn", true, "%s failed the save against %s. Staff of Charming: make it a success (once a day)?" % [eng.nm(t), str(Data.spell(str(w.sid)).get("name", "the spell"))]):
		e.charm_saved = true
		ok = true
		eng.log_line("  [color=#c8a0ff]The Staff of Charming wards %s's mind: the failure becomes a success.[/color]" % eng.nm(t))
	if ok and int(e.get("charges", 0)) > 0 and eng.can_react(t) and not t.has("charm_reflect") \
			and eng.fix_use(t, "staff_reflect", true, "%s resisted %s. Staff of Charming: spend your reaction and 1 charge to turn it back on %s?" % [eng.nm(t), str(Data.spell(str(w.sid)).get("name", "the spell")), eng.nm(src)]):
		t.charm_reflect = w.duplicate()
	return ok

## Wand of Binding: about to save against being paralyzed or restrained, the reaction and 1 charge give advantage.
static func binding_adv(eng: CombatEngine, t: Dictionary, cond: String) -> bool:
	if not cond in ["paralyzed", "restrained"]:
		return false
	var e := _binding_wand(t)
	if e.is_empty() or not eng.can_react(t):
		return false
	if not eng.fix_use(t, "binding_wand", true, "%s saves against being %s. Wand of Binding: your reaction and 1 charge for advantage?" % [eng.nm(t), cond]):
		return false
	eng.use_reaction(t)
	spend(eng, t, e, 1)
	eng.log_line("  %s grips the Wand of Binding against the hold (advantage; %s)." % [eng.nm(t), _left(e)])
	return true

## After each action: spells a Staff of Charming turns back on their casters.
static func after_action(eng: CombatEngine) -> void:
	for o in eng.all_combatants():
		o.erase("charm_ward")
		var w = o.get("charm_reflect", null)
		if not w is Dictionary:
			continue
		o.erase("charm_reflect")
		var e := _charm_staff(o)
		var to: Dictionary = eng.C(str(w.get("src", "")))
		if e.is_empty() or to.is_empty() or not eng.alive(to) or int(e.get("charges", 0)) <= 0 or not eng.can_react(o):
			continue
		eng.use_reaction(o)
		spend(eng, o, e, 1)
		eng.log_line("%s turns %s back on %s with the Staff of Charming (%s)." % [eng.nm(o), str(Data.spell(str(w.sid)).get("name", "the spell")), eng.nm(to), _left(e)])
		cast_spell(eng, o, str(w.sid), int(w.get("slot", 1)), eng.best_spell_dc(o), [to], to.pos, "Staff of Charming")

# ================================================================ casting from code

## Cast `sid` as `c` without a slot or action (the item already paid): Wand of Wonder results, turned spells.
static func cast_spell(eng: CombatEngine, c: Dictionary, sid: String, slot: int, dc: int, targets: Array, cell: Vector2i, label := "item") -> bool:
	var sp := Data.spell(sid)
	if sp.is_empty():
		return false
	var mine: Dictionary = eng.caster_entry(c, "") if not c.get("casting", []).is_empty() else {}
	var entry := {"class": "item", "name": label, "ability": str(mine.get("ability", "int")), "mod": int(mine.get("mod", 0)), "dc": dc, "attack": int(mine.get("attack", 5)),
		"spells": [sid], "bonus_spells": [], "pact": false, "max_level": maxi(slot, int(sp.get("level", 0)))}
	var a: Dictionary = eng._spell_action(c, entry, sid)
	a.cost = "free"
	a.base_cost = "free"
	a.slots = [slot]
	a.innate = false
	a.surge = true
	a.readied = true   # paid for already, and it may happen on someone else's turn (a turned spell)
	a["class"] = "item"
	a.dc = dc
	return eng._cast(c, a, targets, cell, {"slot": slot})

# ================================================================ the Wand of Wonder

static func wonder(eng: CombatEngine, c: Dictionary, t: Dictionary, cell: Vector2i) -> int:
	var r := wonder_next if wonder_next > 0 else Dice.d(100)
	wonder_next = 0
	var creature := not t.is_empty() and eng.alive(t)
	var at: Vector2i = t.pos if creature else cell
	eng.dice_event(c.id, "Wand of Wonder", [r], 0, r, "", "")
	eng.log_line("%s waves the Wand of Wonder at %s... (d100: %d)" % [eng.nm(c), eng.nm(t) if creature else "a spot", r])
	if r <= 5:
		var foes: Array = [t] if creature else []
		for o in eng.all_combatants():
			if foes.size() >= 6:
				break
			if o.has("pos") and eng.alive(o) and int(o.get("hp", 0)) > 0 and not o in foes and eng.cheb(o.pos, at) <= 4 and o.id != c.id:
				foes.append(o)
		_say(eng, "slow")
		cast_spell(eng, c, "slow", 3, WONDER_DC, foes, at, "Wand of Wonder")
	elif r <= 10:
		_say(eng, "faerie fire")
		cast_spell(eng, c, "faerie_fire", 1, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 15:
		eng.add_effect(c, {"name": "Stunned (awestruck)", "cond": "stunned", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start"})
		eng.log_line("  %s is stunned until the start of their next turn, sure that something awesome just happened." % eng.nm(c))
	elif r <= 20:
		_say(eng, "gust of wind")
		cast_spell(eng, c, "gust_of_wind", 2, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 25:
		if creature:
			eng.log_line("  %s casts detect thoughts on %s and hears the surface of its mind for a moment. (The DM shares what it is thinking.)" % [eng.nm(c), eng.nm(t)])
		else:
			eng.log_line("  The wand lashes back at an empty mind: %s takes psychic damage." % eng.nm(c))
			eng.apply_damage(c, [{"amount": int(Dice.roll("1d6").total), "type": "psychic"}], c, {"magic": true})
	elif r <= 30:
		_say(eng, "stinking cloud")
		cast_spell(eng, c, "stinking_cloud", 3, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 33:
		_zone(eng, c, at, 60, "Heavy rain", "rain", 1, "#6f8fbf")
		eng.log_line("  Heavy rain pours down in a 60-foot radius, lightly obscuring the area until the start of %s's next turn." % eng.nm(c))
	elif r <= 36:
		var roll2 := Dice.d(100)
		var mid := "rhinoceros" if roll2 <= 25 else ("elephant" if roll2 <= 50 else "rat")
		_animal(eng, c, mid, at)
	elif r <= 46:
		_say(eng, "lightning bolt")
		cast_spell(eng, c, "lightning_bolt", 3, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 49:
		_zone(eng, c, at, 30, "Butterflies", "fog", 100, "#e8a0d8")
		eng.log_line("  A cloud of 600 oversized butterflies fills a 30-foot radius, heavily obscuring it for 10 minutes.")
	elif r <= 53:
		var who: Dictionary = t if creature and int(t.get("hp", 0)) > 0 else c
		_enlarge(eng, c, who, true)
	elif r <= 58:
		_say(eng, "darkness")
		cast_spell(eng, c, "darkness", 2, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 62:
		eng.log_line("  Grass sprouts across the ground in a 60-foot radius; where grass already grew, it shoots up to ten times its height for a minute.")
		eng.fx("burst", at, at, "#7fcf5f", eng.area_cells(c, {"shape": "sphere", "size": 60}, at, false), "buff")
	elif r <= 65:
		eng.log_line("  An object near the target, no larger than 10 feet and neither worn nor carried, winks out into the Ethereal Plane. (The DM picks it.)")
	elif r <= 69:
		_enlarge(eng, c, c, false)
	elif r <= 79:
		_say(eng, "fireball")
		cast_spell(eng, c, "fireball", 3, WONDER_DC, [], at, "Wand of Wonder")
	elif r <= 84:
		_say(eng, "invisibility on themself")
		cast_spell(eng, c, "invisibility", 2, WONDER_DC, [c], c.pos, "Wand of Wonder")
	elif r <= 87:
		var lt: Dictionary = t if creature else _nearest(eng, at)
		if not lt.is_empty():
			eng.add_effect(lt, {"name": "Sprouting leaves", "src": c.id, "rounds": 14400, "tick_cid": "none"})
			eng.log_line("  Leaves sprout all over %s. Unless picked off, they turn brown and fall after a day." % eng.nm(lt))
	elif r <= 90:
		_gems(eng, c, at)
	elif r <= 95:
		_shimmer(eng, c)
	elif r <= 97:
		var bt: Dictionary = t if creature else _nearest(eng, at)
		if not bt.is_empty():
			var days := Dice.d(10)
			eng.add_effect(bt, {"name": "Bright blue skin", "src": c.id, "rounds": days * DAY, "tick_cid": "none"})
			eng.log_line("  %s's skin turns bright blue, for %s." % [eng.nm(bt), _plural(days, "day")])
	else:
		_stone(eng, c, t if creature and int(t.get("hp", 0)) > 0 else c)
	return r

static func _say(eng: CombatEngine, what: String) -> void:
	eng.log_line("  The wand casts %s (DC %d)." % [what, WONDER_DC])

static func _nearest(eng: CombatEngine, at: Vector2i) -> Dictionary:
	var best: Dictionary = {}
	for o in eng.all_combatants():
		if not o.has("pos") or not eng.alive(o) or int(o.get("hp", 0)) <= 0:
			continue
		if best.is_empty() or eng.cheb(o.pos, at) < eng.cheb(best.pos, at):
			best = o
	return best

static func _zone(eng: CombatEngine, c: Dictionary, at: Vector2i, ft: int, nm: String, obscure: String, rounds: int, col: String) -> void:
	var zc: Array = eng.area_cells(c, {"shape": "sphere", "size": ft}, at, false)
	var data := {"trigger": "none", "obscure": obscure}
	if obscure == "rain":
		data = {"trigger": "none", "light_obscure": true}
	eng.s.zones.append({"zid": eng.new_id("z"), "src": c.id, "spell": "", "name": nm, "cells": zc, "center": at, "area": {"shape": "sphere", "size": ft},
		"data": data, "dc": 0, "upl": 0, "conc": false, "rounds": rounds, "color": col, "item": true})
	eng.fx("burst", at, at, col, zc, "buff")

static func _animal(eng: CombatEngine, c: Dictionary, mid: String, at: Vector2i) -> void:
	var m := CombatantFactory.from_monster(eng.new_id("m"), mid)
	if m.is_empty():
		return
	var spot: Vector2i = eng._free_spot_near(at, int(m.get("sz", 1)), false)
	if spot.x < 0:
		eng.log_line("  A %s tries to appear, but there's no room." % str(m.name).to_lower())
		return
	m.pos = spot
	m.team = "wild"
	m.wild = true
	eng.s.combatants[m.id] = m
	if eng.s.get("in_combat", false):
		eng.enter_initiative(c, [m])
	eng.fx("burst", spot, spot, "#d8c08a", [], "buff")
	eng.log_line("  A %s appears out of nowhere! It is no one's friend, and does as it pleases." % str(m.name).to_lower())

static func _enlarge(eng: CombatEngine, c: Dictionary, who: Dictionary, big: bool) -> void:
	if big:
		if who.id != c.id and eng.hostile(c, who) and eng.saving_throw(who, "con", WONDER_DC, c, {"spell": true}):
			eng.log_line("  %s resists the wand's magic." % eng.nm(who))
			return
		eng.add_effect(who, {"name": "Enlarged (Wand of Wonder)", "src": c.id, "rounds": 10, "tick_cid": who.id, "tick_on": "end",
			"mods": {"extra_damage": {"dice": "1d4", "type": "bludgeoning"}, "save_adv": ["str"]}})
		eng.log_line("  %s swells to twice their size." % eng.nm(who))
	else:
		eng.add_effect(who, {"name": "Reduced (Wand of Wonder)", "src": c.id, "rounds": 10, "tick_cid": who.id, "tick_on": "end",
			"mods": {"weapon_damage_penalty": "1d4", "save_dis": ["str"]}})
		eng.log_line("  %s shrinks to half their size." % eng.nm(who))

static func _gems(eng: CombatEngine, c: Dictionary, at: Vector2i) -> void:
	var n := Dice.d(4) * 10
	var cells: Array = eng.area_cells(c, {"shape": "line", "size": 30, "width": 5}, at, true)
	var hit := _in_cells(eng, cells, c)
	eng.fx("bolt", c.pos, at, "#9fe8ff", cells, "buff")
	eng.log_line("  A stream of %d gems (1 gp each) shoots from the wand's tip in a 30-foot line." % n)
	if not hit.is_empty():
		var each := n / hit.size()
		for o in hit:
			eng.apply_damage(o, [{"amount": each, "type": "bludgeoning"}], c, {"magic": true})
	var end: Vector2i = cells.back() if not cells.is_empty() else at
	if eng.in_bounds(end) and not eng.blocks_move(end):
		MapObjects.place(eng, MapObjects.make("pile", end, EngineBase.FLOOR, {"loot": {"gp": n}}))
		eng.log_line("  The gems scatter on the ground (%d gp worth, there to be picked up)." % n)

static func _shimmer(eng: CombatEngine, c: Dictionary) -> void:
	eng.fx("burst", c.pos, c.pos, "#ffe8ff", eng.area_cells(c, {"shape": "sphere", "size": 30, "at": "square"}, c.pos, false), "buff")
	eng.log_line("  A burst of shimmering, colourful light flares 30 feet around %s." % eng.nm(c))
	for o in eng.all_combatants():
		if not eng.alive(o) or not o.has("pos") or int(o.get("hp", 0)) <= 0 or eng.dist(c, o) > 30 or eng.has_cond(o, "blinded"):
			continue
		if not eng.saving_throw(o, "con", WONDER_DC, c, {"magic": true, "cond": "blinded"}):
			eng.add_effect(o, {"name": "Blinded (shimmering light)", "cond": "blinded", "src": c.id, "rounds": 10, "tick_cid": o.id, "tick_on": "end",
				"save_ends": {"ability": "con", "dc": WONDER_DC}})
			eng.log_line("  %s is blinded." % eng.nm(o))

## 98-100: a DC 15 Constitution save. Failing by 5 or more: petrified at once. Any other failure: restrained and
## turning to stone; the save is made again at the end of its next turn (petrified on a failure, freed on a success).
static func _stone(eng: CombatEngine, c: Dictionary, who: Dictionary) -> void:
	var before := int(who.get("hp", 0))
	var ok: bool = eng.saving_throw(who, "con", WONDER_DC, c, {"magic": true, "cond": "petrified"})
	if ok:
		eng.log_line("  A grey chill creeps over %s, then fades." % eng.nm(who))
		return
	var last := _last_save_total(eng, str(who.id))
	if last > -999 and last <= WONDER_DC - 5:
		petrify(eng, who, c)
		return
	eng.add_effect(who, {"name": "Turning to stone", "cond": "restrained", "tag": "turning_to_stone", "src": c.id, "rounds": 1, "tick_cid": who.id, "tick_on": "end", "stone_dc": WONDER_DC})
	eng.log_line("  %s begins to turn to stone (restrained); another save at the end of their next turn decides it." % eng.nm(who))

static func petrify(eng: CombatEngine, who: Dictionary, src: Dictionary) -> void:
	eng.remove_effects_where(who, func(x): return str(x.get("tag", "")) == "turning_to_stone")
	eng.add_effect(who, {"name": "Petrified", "cond": "petrified", "src": str(src.get("id", "")), "rounds": 99999, "tick_cid": "none", "greater_restoration": true})
	eng.log_line("  [color=#bbbbbb]%s turns to stone! (Greater restoration or similar magic undoes it.)[/color]" % eng.nm(who))

## The total of `cid`'s last saving throw (from the dice-tray event saving_throw sends), or -999.
static func _last_save_total(eng: CombatEngine, cid: String) -> int:
	for i in range(eng.events.size() - 1, -1, -1):
		var ev: Dictionary = eng.events[i]
		if str(ev.get("t", "")) == "dice" and str(ev.get("cid", "")) == cid and str(ev.get("label", "")).contains("save"):
			return int(ev.get("total", -999))
	return -999

## An effect running out at the end of a creature's turn (CombatEngine calls this for "turning_to_stone").
static func stone_tick(eng: CombatEngine, who: Dictionary, x: Dictionary) -> void:
	var src: Dictionary = eng.C(str(x.get("src", "")))
	if eng.saving_throw(who, "con", int(x.get("stone_dc", WONDER_DC)), src, {"magic": true, "cond": "petrified"}):
		eng.log_line("  The stone recedes from %s." % eng.nm(who))
	else:
		petrify(eng, who, src)

# ================================================================ time

## A long rest (dawn): the once-a-day powers come back.
static func dawn(e: Dictionary) -> void:
	e.erase("tl_used")
	e.erase("tl_armed")
	e.erase("charm_saved")
