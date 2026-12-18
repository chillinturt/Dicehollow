extends RefCounted
## Armory chat 9: the DMG's rings and rods (data/items_rings.json, plus the Rod of the Pact Keeper +1 in
## items_magic.json). Most of them are plain effects (tags the engine reads: free_action, feather_ring, ring_evasion,
## ring_regen, mind_shield, spell_turning, rod_absorb, water_walk, alertness, elemental_<plane>) or spells cast from
## the item ("casts", see Inventory._cast_action). This file holds what has to be done: the "acts" an item lists
## (summon the djinni, turn invisible, x-ray vision, Ball Lightning, the Rod of Lordly Might...), the ward against
## a spell aimed at one creature (Spell Turning, the Rod of Absorption), regeneration over time and the elemental
## rings' fights. Actions are ids "inv:rx:<uid>:<kind>"; spells with no combat automation are "inv:rx:<uid>:n:<spell>".

const DAY := 14400
const MIND_SPELLS := ["detect_thoughts", "detect_evil_and_good", "zone_of_truth", "discern_location", "commune", "legend_lore"]
const PLANES := ["air", "earth", "fire", "water"]

# ================================================================ lookups

static func _mk(eng: CombatEngine, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:rx:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _cur_fx(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

## The plane an elemental belongs to ("air", "earth", "fire", "water", or "").
static func plane_of(t: Dictionary) -> String:
	if str(t.get("type", "")).to_lower() != "elemental":
		return ""
	var nm := (str(t.get("name", "")) + " " + str(t.get("mid", ""))).to_lower()
	for p in PLANES:
		if nm.contains(p):
			return p
	return ""

static func has_ring_of(c: Dictionary, plane: String) -> bool:
	return c.get("tags", {}).has("elemental_" + plane)

## `a` attacks `t`: a ring of elemental command gives advantage over elementals of its plane (and they have
## disadvantage against the bearer). Returns 1 for advantage, -1 for disadvantage, 0 for neither.
static func elemental_edge(a: Dictionary, t: Dictionary) -> int:
	var pt := plane_of(t)
	if pt != "" and has_ring_of(a, pt):
		return 1
	var pa := plane_of(a)
	if pa != "" and has_ring_of(t, pa):
		return -1
	return 0

# ================================================================ the hotbar

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var uid := str(e.uid)
	var nm := Inventory.display_name(e)
	var chg := int(e.get("charges", 0))
	for act in fx.get("acts", []):
		var k := str(act.get("kind", ""))
		var cost := str(act.get("cost", "action"))
		var label := str(act.get("name", nm))
		var desc := str(Inventory.def(e).get("desc", ""))
		var a: Dictionary = {}
		match k:
			"djinni":
				a = _mk(eng, e, k, label, cost, "point", 120, desc)
				if chg <= 0:
					_off(a, "Used today: back at dawn")
				elif not _djinni_of(eng, c).is_empty():
					_off(a, "The djinni is already here")
			"invis":
				var on := not _cur_fx(c, "ring_invis").is_empty()
				a = _mk(eng, e, k, "Become Visible" if on else label, "bonus" if on else cost, "self", 0, desc)
			"xray":
				a = _mk(eng, e, k, label, cost, "self", 0, desc)
				if not _cur_fx(c, "xray").is_empty():
					_off(a, "Already looking through things")
			"ball_lightning":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], cost, "point", 120, desc)
				a.choices = [["1", "One sphere: 4d12"], ["2", "Two spheres: 5d4 each"], ["3", "Three spheres: 2d6 each"], ["4", "Four spheres: 2d4 each"]]
				a.choice_key = "n"
				a.choice_title = "Ball Lightning: how many spheres?"
				if chg < 2:
					_off(a, "Needs 2 charges")
			"shooting_stars":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], cost, "point", 60, desc)
				a.choices = [["1", "One star (1 charge)"], ["2", "Two stars (2 charges)"], ["3", "Three stars (3 charges)"]]
				a.choice_key = "n"
				a.choice_title = "Shooting Stars: how many?"
				if chg < 1:
					_off(a, "No charges left")
			"absorb_slot":
				var ab := int(e.get("absorbed", 0))
				a = _mk(eng, e, k, "%s (%d stored)" % [label, ab], cost, "self", 0, desc)
				var ch: Array = []
				var used: Array = c.get("slots_used", [])
				for L in range(1, mini(5, used.size()) + 1):
					if int(used[L - 1]) > 0 and L <= ab:
						ch.append([str(L), "Regain a level %d slot (%d levels)" % [L, L]])
				a.choices = ch
				a.choice_key = "level"
				a.choice_title = "Rod of Absorption: which spent slot comes back?"
				if ch.is_empty():
					_off(a, "No spent slot you have the levels for")
			"aura":
				var planted: bool = not _cur_fx(c, "rod_aura").is_empty() or bool(e.get("planted", false))
				a = _mk(eng, e, k, "Take Up the Rod" if planted else label, cost, "self", 0, desc)
			"immovable":
				var fixed: bool = e.get("fixed", false)
				a = _mk(eng, e, k, "Release the Rod" if fixed else label, "free" if fixed else cost, "point", 5, desc)
			"lordly_form":
				a = _mk(eng, e, k, label, cost, "self", 0, desc)
				a.choices = [["mace", "Mace"], ["battleaxe", "Battleaxe"], ["spear", "Spear"]]
				a.choice_key = "form"
				a.choice_title = "Rod of Lordly Might: which shape?"
			"drain", "paralyze", "terrify":
				a = _mk(eng, e, k, label, cost, "enemy", 5, desc)
				if e.get("rod_used", {}).get(k, false):
					_off(a, "Used: back at dawn")
			"pact_slot":
				a = _mk(eng, e, k, label, cost, "self", 0, desc)
				if chg <= 0:
					_off(a, "Used today: back at dawn")
				elif int(c.get("pact_used", 0)) <= 0:
					_off(a, "No warlock slot is spent")
			"raise", "resurrect":
				var need := 2 if k == "raise" else 3
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], cost, "ally_dead", 5, desc)
				if chg < need:
					_off(a, "Needs %d charges" % need)
			"rule":
				a = _mk(eng, e, k, label, cost, "self", 0, desc)
				if chg <= 0:
					_off(a, "Used today: back at dawn")
			"paradise":
				a = _mk(eng, e, k, label, cost, "self", 0, desc)
				if int(eng.s.get("clock", 0)) < int(e.get("cool", 0)):
					_off(a, "The rod needs %d more days" % int(ceil((int(e.cool) - int(eng.s.get("clock", 0))) / float(DAY))))
				elif eng.s.get("in_combat", false):
					_off(a, "Not in a fight")
		if not a.is_empty():
			out.append(a)
	# Spells cast from the item that have no combat automation (jump, speak with animals, telekinesis, the detects).
	for cs in fx.get("casts", []):
		var sp := Data.spell(str(cs.get("spell", "")))
		if sp.is_empty() or sp.get("combat", null) is Dictionary:
			continue
		var cost2 := int(cs.get("cost", 0))
		var a2 := _mk(eng, e, "n:" + str(cs.spell), "%s (%s%s)" % [str(sp.name), str(cs.get("label", "item")), (", %d" % cost2) if cost2 > 0 else ""],
			str(cs.get("act", "action")), "self", 0, "%s. %s" % [str(Inventory.def(e).get("desc", "")), str(sp.get("summary", ""))])
		if cost2 > chg:
			_off(a2, "Not enough charges")
		elif bool(cs.get("dim", false)) and str(eng.s.get("light", "bright")) in ["bright", "daylight"]:
			_off(a2, "Only in dim light or darkness")
		out.append(a2)

static func _djinni_of(eng: CombatEngine, c: Dictionary) -> Dictionary:
	for o in eng.companions_of(c):
		if str(o.get("mid", o.get("monster_id", ""))) == "djinni" or str(o.get("name", "")).begins_with("Djinni"):
			return o
	return {}

# ================================================================ running them

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var k := parts[3]
	var fx := Inventory.effects(e)
	var combat: bool = eng.s.get("in_combat", false)
	var chg := int(e.get("charges", 0))
	var nmx := Inventory.display_name(e)
	if k == "n":
		# A spell with no combat automation: the action is spent and the DM resolves it.
		var sid := parts[4] if parts.size() > 4 else ""
		var cs := {}
		for x in fx.get("casts", []):
			if str(x.get("spell", "")) == sid:
				cs = x
		if cs.is_empty() or int(cs.get("cost", 0)) > chg:
			return false
		if combat:
			eng.pay(c, str(cs.get("act", "action")))
		if int(cs.get("cost", 0)) > 0:
			e.charges = chg - int(cs.cost)
		var sp := Data.spell(sid)
		eng.log_line("%s casts [b][color=#c8a0ff]%s[/color][/b] from the %s%s. [color=#999](%s)[/color]" % [eng.nm(c), str(sp.get("name", sid)), nmx.to_lower(),
			(" (%d charge%s left)" % [int(e.charges), "" if int(e.charges) == 1 else "s"]) if int(cs.get("cost", 0)) > 0 else "",
			str(cs.get("note", "the DM resolves the rest"))])
		if sid == "jump":
			eng.add_effect(c, {"name": "Jump (%s)" % nmx, "src": c.id, "spell": "jump", "rounds": 10, "tick_cid": c.id, "tick_on": "end", "mods": {"jump_x3": true}})
		eng.fx("burst", c.pos, c.pos, "#c8a0ff", [], "buff")
		return true
	match k:
		"djinni":
			if chg <= 0 or not _djinni_of(eng, c).is_empty():
				return false
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 120:
				return false
			var dj: Dictionary = eng.summon_creature(c, "djinni", cell, {"own_init": true, "dismissable": true, "name": "Djinni"})
			if dj.is_empty():
				eng.log_line("[color=#888]There's no room for the djinni there.[/color]")
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = 0
			var g: String = eng.new_id("g")
			dj.summon_group = g
			eng.add_effect(c, {"name": "Djinni (%s)" % nmx, "tag": "summon_timer", "src": c.id, "summon_group": g, "rounds": 600, "tick_cid": c.id, "tick_on": "start"})
			eng.enter_initiative(c, [dj])
			eng.fx("burst", dj.pos, dj.pos, "#8fd8ff", [], "buff")
			eng.log_line("%s speaks the ring's command word: a djinni rises from a swirl of wind and bows. It is a friend for the next hour." % eng.nm(c))
		"invis":
			var cur := _cur_fx(c, "ring_invis")
			if not cur.is_empty():
				if combat:
					eng.pay(c, "bonus")
				c.effects.erase(cur)
				eng.log_line("%s lets the ring's magic fall away and is visible again." % eng.nm(c))
				return true
			if combat:
				eng.pay(c, "action")
			eng.add_effect(c, {"name": "Invisible (ring)", "tag": "ring_invis", "cond": "invisible", "breaks": true, "src": c.id, "rounds": 99999, "tick_cid": "none"})
			eng.log_line("%s turns the ring and vanishes, with everything worn and carried." % eng.nm(c))
		"xray":
			if combat:
				eng.pay(c, "action")
			var used := int(e.get("xr_uses", 0))
			if used > 0:
				var ok: bool = eng.saving_throw(c, "con", 15, {}, {"magic": true})
				if not ok:
					eng.add_effect(c, {"name": "Exhaustion", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
					eng.log_line("  The strain of looking through things leaves %s exhausted." % eng.nm(c))
			e.xr_uses = used + 1
			eng.add_effect(c, {"name": "X-ray Vision", "tag": "xray", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("%s speaks the command word and looks straight through the stone: sight reaches 30 feet through solid matter for a minute." % eng.nm(c))
		"ball_lightning":
			var n := clampi(int(str(a.get("picked", {}).get("n", "1"))), 1, 4)
			if chg < 2 or cell.x < 0 or eng.dist_to_cell(c, cell) > 120:
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = chg - 2
			var dice: String = {1: "4d12", 2: "5d4", 3: "2d6", 4: "2d4"}[n]
			var spots: Array = [cell]
			for off in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(2, 2), Vector2i(-2, -2)]:
				if spots.size() < n and eng.in_bounds(cell + off) and not eng.blocks_move(cell + off):
					spots.append(cell + off)
			var made := 0
			for p in spots:
				if made >= n:
					break
				var zc: Array = eng.area_cells(c, {"shape": "cube", "size": 15}, p, false)
				eng.s.zones.append({"zid": eng.new_id("z"), "src": c.id, "spell": "", "name": "Ball lightning", "cells": zc, "center": p, "area": {"shape": "cube", "size": 15},
					"data": {"trigger": "end_turn", "enter": true, "not_caster": true, "save": "dex", "half_on_save": true, "damage": [{"dice": dice, "type": "lightning"}]},
					"dc": 15, "upl": 0, "conc": false, "rounds": 10, "color": "#a9d8ff", "uses": 1, "item": true})
				made += 1
			eng.fx("bolt", c.pos, cell, "#a9d8ff", [], "lightning")
			eng.log_line("%s conjures %d sphere%s of lightning (%d charge%s left). Each discharges (%s, DC 15 Dexterity) on the first creature other than %s to come near it." % [
				eng.nm(c), n, "" if n == 1 else "s", int(e.charges), "" if int(e.charges) == 1 else "s", dice, eng.nm(c)])
		"shooting_stars":
			var ns := clampi(int(str(a.get("picked", {}).get("n", "1"))), 1, 3)
			if chg < ns or cell.x < 0 or eng.dist_to_cell(c, cell) > 60:
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = chg - ns
			var cells: Array = eng.area_cells(c, {"shape": "cube", "size": 15}, cell, false)
			eng.fx("bolt", c.pos, cell, "#ffd27a", cells, "fire")
			eng.log_line("%s sends %d shooting star%s down (%d charge%s left)." % [eng.nm(c), ns, "" if ns == 1 else "s", int(e.charges), "" if int(e.charges) == 1 else "s"])
			for o in eng.all_combatants():
				if not eng.alive(o) or not o.has("pos") or not eng.occupied_cells(o).any(func(p): return p in cells):
					continue
				var total := 0
				for i in ns:
					var ok2: bool = eng.saving_throw(o, "dex", 15, c, {"dmg_type": "fire", "magic": true})
					var amt := int(Dice.roll("5d4").total)
					total += eng.save_dmg(o, "dex", ok2, amt)
				eng.apply_damage(o, [{"amount": total, "type": "fire"}], c, {"magic": true})
		"absorb_slot":
			var L := int(str(a.get("picked", {}).get("level", "0")))
			var used2: Array = c.get("slots_used", [])
			if L < 1 or L > 5 or L > used2.size() or int(used2[L - 1]) <= 0 or int(e.get("absorbed", 0)) < L:
				return false
			e.absorbed = int(e.absorbed) - L
			c.slots_used[L - 1] = int(used2[L - 1]) - 1
			eng.log_line("%s draws %d stored level%s out of the rod and regains a level %d spell slot (%d stored)." % [eng.nm(c), L, "" if L == 1 else "s", L, int(e.absorbed)])
			eng.float_text(c.id, "+L%d slot" % L, "#c8a0ff")
		"aura":
			if combat:
				eng.pay(c, "action")
			var cur2 := _cur_fx(c, "rod_aura")
			if e.get("planted", false) or not cur2.is_empty():
				e.erase("planted")
				for o in eng.all_combatants():
					eng.remove_effects_where(o, func(x): return str(x.get("tag", "")) == "rod_aura" and str(x.get("src", "")) == str(c.id))
				eng.log_line("%s takes the rod up out of the ground: its light goes out." % eng.nm(c))
				return true
			e.planted = true
			var sv := {"str": 1, "dex": 1, "con": 1, "int": 1, "wis": 1, "cha": 1}
			var n2 := 0
			for o in eng.all_combatants():
				if not eng.alive(o) or not o.has("pos") or eng.dist(c, o) > 60 or (o.id != c.id and eng.hostile(c, o)):
					continue
				eng.add_effect(o, {"name": "Rod of Alertness: protective aura", "tag": "rod_aura", "src": c.id, "rounds": 600, "tick_cid": "none", "mods": {"ac": 1, "save_flat": sv}})
				n2 += 1
			eng.log_line("%s plants the rod in the ground: it glows (60 feet bright, 60 dim). %d creature%s in its light get +1 to AC and saving throws while it stays." % [eng.nm(c), n2, "" if n2 == 1 else "s"])
		"immovable":
			if e.get("fixed", false):
				e.erase("fixed")
				for ob in MapObjects.list(eng.s):
					if ob.get("rod_uid", "") == str(e.uid):
						ob.erase("rod_uid")
						ob.erase("rod")
				eng.log_line("%s presses the button again: the rod comes loose." % eng.nm(c))
				return true
			if combat:
				eng.pay(c, "action")
			var door: Dictionary = MapObjects.door_at(eng.s, cell) if cell.x >= 0 and eng.cheb(c.pos, cell) <= 1 else {}
			e.fixed = true
			if not door.is_empty():
				door.rod = true
				door.rod_uid = str(e.uid)
				eng.log_line("%s jams the Immovable Rod across the %s and presses the button: it will not budge (DC 30 Strength to move it)." % [eng.nm(c), MapObjects.name_of(door).to_lower()])
			else:
				eng.log_line("%s presses the button and lets go: the rod hangs in the air, fixed in place (DC 30 Strength to move it)." % eng.nm(c))
		"lordly_form":
			var form := str(a.get("picked", {}).get("form", ""))
			if not form in ["mace", "battleaxe", "spear"]:
				return false
			if combat:
				eng.pay(c, "bonus")
			e.base = form
			c.gear_dirty = true
			eng.log_line("%s presses a button: the Rod of Lordly Might becomes a +3 %s." % [eng.nm(c), form])
		"drain", "paralyze", "terrify":
			return _lordly_strike(eng, c, e, k, targets)
		"pact_slot":
			if chg <= 0 or int(c.get("pact_used", 0)) <= 0:
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = 0
			c.pact_used = int(c.pact_used) - 1
			eng.log_line("%s draws on the rod and regains an expended warlock spell slot." % eng.nm(c))
			eng.float_text(c.id, "+pact slot", "#c8a0ff")
		"raise", "resurrect":
			var need := 2 if k == "raise" else 3
			var t0: Dictionary = targets[0] if not targets.is_empty() else {}
			if chg < need or t0.is_empty() or not eng.revivable(t0):
				eng.log_line("[color=#888]There is no one there who can be brought back.[/color]")
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = chg - need
			if int(e.charges) <= 0:
				Inventory.WS.last_charge(eng, c, e)   # the Rod of Resurrection may vanish
			t0.death = {"s": 0, "f": 0, "stable": false, "dead": false}
			t0.hp = maxi(1, int(t0.max_hp) if k == "resurrect" else 1)
			eng.log_line("%s holds up the rod (%d charge%s left): %s returns to life%s!" % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s", eng.nm(t0), " whole and hale" if k == "resurrect" else ""])
		"rule":
			if chg <= 0:
				return false
			if combat:
				eng.pay(c, "action")
			e.charges = 0
			eng.log_line("%s raises the Rod of Rulership: 'Kneel before your ruler!'" % eng.nm(c))
			for o in eng.all_combatants():
				if o.id == c.id or not eng.alive(o) or int(o.hp) <= 0 or not o.has("pos") or eng.dist(c, o) > 120 or not eng.hostile(c, o) or not eng.can_see(o, c):
					continue
				if not eng.saving_throw(o, "wis", 15, c, {"magic": true, "cond": "charmed"}):
					eng.add_effect(o, {"name": "Charmed (Rod of Rulership)", "cond": "charmed", "tag": "dominated", "src": c.id, "rounds": 4800, "tick_cid": "none", "save_on_damage": true})
					eng.log_line("  %s bows to %s." % [eng.nm(o), eng.nm(c)])
		"paradise":
			if combat or int(eng.s.get("clock", 0)) < int(e.get("cool", 0)):
				return false
			var party: Array = []
			for o in eng.all_combatants():
				if not eng.alive(o) or not o.has("pos") or int(o.hp) <= 0 and o.get("kind", "") != "pc":
					continue
				if o.id == c.id or (not eng.hostile(c, o) and eng.dist(c, o) <= 120):
					party.append(o)
			var days := maxi(1, 200 / maxi(1, party.size()))
			eng.log_line("%s turns the Rod of Security: %d friend%s step into a safe paradise and spend %d day%s there." % [eng.nm(c), party.size(), "" if party.size() == 1 else "s", days, "" if days == 1 else "s"])
			eng.long_rest()
			eng.pass_time(days * DAY)
			e.cool = int(eng.s.get("clock", 0)) + 10 * DAY
			eng.log_line("  The paradise fades. %s stand%s where they stood, rested, with %d day%s gone by in the world." % [", ".join(party.map(func(o): return eng.nm(o))), "s" if party.size() == 1 else "", days, "" if days == 1 else "s"])
		_:
			return false
	return true

## The Rod of Lordly Might's three on-hit powers, each once until dawn: a melee attack with the rod, and on a hit
## the rider (a save against DC 17).
static func _lordly_strike(eng: CombatEngine, c: Dictionary, e: Dictionary, k: String, targets: Array) -> bool:
	if targets.is_empty() or e.get("rod_used", {}).get(k, false):
		return false
	var t: Dictionary = targets[0]
	if eng.dist(c, t) > 5:
		return false
	var atk: Dictionary = {}
	for x in eng.attacks_of(c):
		if str(x.get("item_uid", "")) == str(e.uid) and x.get("melee", true) and not x.get("thrown", false) and not str(x.id).begins_with("speed_"):
			atk = x
			break
	if atk.is_empty():
		return false
	if eng.s.get("in_combat", false):
		eng.pay(c, "action")
	if not e.has("rod_used"):
		e.rod_used = {}
	e.rod_used[k] = true
	var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": true})
	t = res.get("target", t)
	if not res.hit:
		eng.log_line("%s swings the rod at %s and misses: the power is spent for today." % [eng.nm(c), eng.nm(t)])
		return true
	eng._attack_hit(c, t, atk, res, false, {})
	if not eng.alive(t):
		return true
	match k:
		"drain":
			if not eng.saving_throw(t, "con", 17, c, {"magic": true, "dmg_type": "necrotic"}):
				var amt := int(Dice.roll("4d6").total)
				eng.apply_damage(t, [{"amount": amt, "type": "necrotic"}], c, {"magic": true})
				eng.heal_creature(c, amt / 2, c, "Drain Life")
				eng.log_line("  The rod drinks the life out of %s: %d necrotic, and %s heals %d." % [eng.nm(t), amt, eng.nm(c), amt / 2])
		"paralyze":
			if not eng.saving_throw(t, "str", 17, c, {"magic": true, "cond": "paralyzed"}):
				eng.add_effect(t, {"name": "Paralyzed (Rod of Lordly Might)", "cond": "paralyzed", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end", "save_ends": {"ability": "str", "dc": 17}})
				eng.log_line("  %s is paralyzed." % eng.nm(t))
		"terrify":
			if not eng.saving_throw(t, "wis", 17, c, {"magic": true, "cond": "frightened"}):
				eng.add_effect(t, {"name": "Frightened (Rod of Lordly Might)", "cond": "frightened", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end", "save_ends": {"ability": "wis", "dc": 17}})
				eng.log_line("  %s is gripped by terror." % eng.nm(t))
	return true

# ================================================================ a spell aimed at one creature

## `caster` casts `sp` (level `slot`) at `targets`. A creature alone on the receiving end who holds a Rod of
## Absorption absorbs a hostile spell (it stores the levels); a Ring of Spell Turning gives advantage on the save and
## turns a 20 on it (spell of 7th level or lower) back on the caster. The mind-reading spells find nothing in
## someone wearing a Ring of Mind Shielding. Returns the targets the spell still affects.
static func ward(eng: CombatEngine, caster: Dictionary, sp: Dictionary, cbd: Dictionary, slot: int, targets: Array) -> Array:
	for o in eng.all_combatants():
		if o.has("spell_turn"):
			o.erase("spell_turn")
	if str(sp.get("id", "")) in MIND_SPELLS:
		for o in eng.all_combatants():
			if o.id != caster.id and o.get("tags", {}).has("mind_shield") and eng.alive(o) and o.has("pos") and eng.dist(caster, o) <= 60:
				eng.log_line("  [color=#c8a0ff]The spell finds nothing in %s: a Ring of Mind Shielding closes their mind to it.[/color]" % eng.nm(o))
			# Mind Blank (PHB p.259): immune to anything that would sense its emotions or read its thoughts.
			elif o.id != caster.id and eng.has_tag(o, "mind_blank") and eng.alive(o) and o.has("pos") and eng.dist(caster, o) <= 60:
				eng.log_line("  [color=#c8a0ff]The spell finds nothing in %s: Mind Blank hides their thoughts and feelings.[/color]" % eng.nm(o))
			# Soul of Deceit (Mastermind 17th, XGtE p.46): thoughts unreadable unless allowed, lies pass as truth.
			elif o.id != caster.id and o.get("features", {}).has("soul_of_deceit") and eng.alive(o) and o.has("pos") and eng.dist(caster, o) <= 60:
				eng.log_line("  [color=#c8a0ff]%s's mind stays closed (Soul of Deceit): the spell reads only what they allow (false thoughts on a Deception check against the caster's Insight), shows them truthful if they wish, and can't compel them to tell the truth.[/color]" % eng.nm(o))
	if targets.is_empty():
		return targets
	var ids := {}
	for t in targets:
		ids[str(t.get("id", ""))] = true
	if ids.size() != 1 or not cbd.get("area", {}).is_empty():
		return targets
	var t: Dictionary = targets[0]
	if t.id == caster.id or not eng.hostile(caster, t) or int(sp.get("level", 0)) < 0:
		return targets
	var tags: Dictionary = t.get("tags", {})
	if tags.has("rod_absorb"):
		for e in t.get("inventory", []):
			if str(Inventory.def(e).get("id", "")) == "rod_of_absorption" and e.get("eq", false) and Inventory.active(e):
				var mx := int(Inventory.effects(e).get("absorb_max", 50))
				if int(e.get("absorbed", 0)) + slot <= mx:
					e.absorbed = int(e.get("absorbed", 0)) + slot
					eng.log_line("  [color=#c8a0ff]%s's Rod of Absorption drinks %s: the spell has no effect (%d level%s stored, %d in all).[/color]" % [eng.nm(t), str(sp.get("name", "the spell")), slot, "" if slot == 1 else "s", int(e.absorbed)])
					return []
	if tags.has("spell_turning") and cbd.get("save", null) != null:
		var r: Dictionary = Dice.roll_d20(1, t.get("tags", {}).has("halfling_lucky"))
		eng.dice_event(t.id, "Spell Turning (%s)" % str(sp.get("name", "")), EngineBase.d20_faces(r), 0, int(r.roll), "TURNED" if int(r.roll) == 20 and slot <= 7 else "", caster.id)
		if int(r.roll) == 20 and slot <= 7:
			eng.log_line("  [color=#c8a0ff]%s's Ring of Spell Turning flares: %s turns back on %s![/color]" % [eng.nm(t), str(sp.get("name", "the spell")), eng.nm(caster)])
			return [caster]
		t.spell_turn = str(caster.id)
	return targets

# ================================================================ time

## Rounds go by outside a fight: a Ring of Regeneration heals 1d6 every 10 minutes (100 rounds).
static func regen(eng: CombatEngine, c: Dictionary, rounds: int) -> void:
	if not c.get("tags", {}).has("ring_regen") or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
		return
	var acc := int(c.get("regen_rounds", 0)) + rounds
	var beats := acc / 100
	c.regen_rounds = acc % 100
	var total := 0
	for i in mini(beats, 48 * 7):
		if int(c.hp) >= int(c.max_hp):
			break
		total += eng.heal_creature(c, int(Dice.roll("1d6").total), c, "Ring of Regeneration")
	if total > 0:
		eng.log_line("The Ring of Regeneration knits %s's wounds: %d hit point%s." % [eng.nm(c), total, "" if total == 1 else "s"])

## An elemental dies at the hands of a bearer of the matching Ring of Elemental Command: the ring's gift is theirs.
static func on_zero(eng: CombatEngine, t: Dictionary, src: Dictionary) -> void:
	var p := plane_of(t)
	if p == "" or src.is_empty() or not has_ring_of(src, p):
		return
	for e in src.get("inventory", []):
		if str(Inventory.def(e).get("id", "")) == "ring_of_%s_elemental_command" % p and e.get("att", false) and not e.get("slain", false):
			e.slain = true
			src.gear_dirty = true
			eng.log_line("  [color=#c8a0ff]The ring on %s's finger warms: with %s slain, its second gift wakes.[/color]" % [eng.nm(src), eng.nm(t)])

## A long rest (dawn): the day's uses come back.
static func dawn(e: Dictionary) -> void:
	e.erase("xr_uses")
	e.erase("rod_used")
