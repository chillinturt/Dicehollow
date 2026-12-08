extends RefCounted
## Armory chat 15: Xanathar's Guide common magic items (data/items_xgte.json). Most of them are flavour: an action
## that logs what the item does ("note", with an optional per-dawn limit, charges and use-up). The ones with a
## mechanic are automated here:
##   - Clockwork Amulet: once between dawns, the next attack roll is a 10 on the die;
##   - Hat of Wizardry: once between dawns, try a wizard cantrip you don't know (DC 10 Arcana), cast as an item spell;
##   - Dark Shard Amulet: once between dawns, a warlock cantrip that damages adds 1d6 necrotic;
##   - Hat of Vermin: a bat, frog or rat out of the hat (charges);
##   - Orb of Time: the hour and phase from the calendar; Ruby of the War Mage: fused to a weapon as a focus.
## Actions are ids "inv:xg:<uid>:<index into the item's xg list>". Items record what was used in e.xg_used.

const HOUR := 600
const VERMIN := {"bat": "Bat", "frog": "Frog", "rat": "Rat"}
const VERMIN_ROUNDS := 600

# ================================================================ small helpers

static func _mk(eng: CombatEngine, e: Dictionary, idx: int, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:xg:%s:%d" % [str(e.uid), idx], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _used(e: Dictionary, idx: int) -> bool:
	return e.get("xg_used", {}).get(str(idx), false)

static func _mark(e: Dictionary, idx: int) -> void:
	if not e.get("xg_used", null) is Dictionary:
		e.xg_used = {}
	e.xg_used[str(idx)] = true

static func _cost_word(cost: String) -> String:
	return cost if cost in ["action", "bonus", "free"] else "free"

# ================================================================ what the wearer gets

## Called by Inventory.magic_mods for each active magic item.
static func collect(_e: Dictionary, fx: Dictionary, out: Dictionary) -> void:
	if fx.get("tags", null) is Array and "dark_shard" in fx.tags and not "dark_shard" in out.tags:
		out.tags.append("dark_shard")

# ================================================================ actions

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var desc := str(d.get("desc", ""))
	var chg := int(e.get("charges", 0))
	var list: Array = fx.get("xg", [])
	for i in list.size():
		var act: Dictionary = list[i]
		var k := str(act.get("kind", ""))
		var cost := _cost_word(str(act.get("cost", "free")))
		var label := str(act.get("name", Inventory.display_name(e)))
		var a: Dictionary = {}
		match k:
			"vermin":
				a = _mk(eng, e, i, "%s (%d)" % [label, chg], cost, "point", 10, desc)
				a.choices = [["bat", "A bat"], ["frog", "A frog"], ["rat", "A rat"]]
				a.choice_key = "kind"
				a.choice_title = "Hat of Vermin: which creature?"
				if chg < int(act.get("use", 1)):
					_off(a, "No charges left")
			"hat":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				a.choices = hat_choices(c)
				a.choice_key = "spell"
				a.choice_title = "Hat of Wizardry: which cantrip? (DC 10 Arcana)"
				if _used(e, i):
					_off(a, "Used today: back at dawn")
				elif a.choices.is_empty():
					_off(a, "No wizard cantrip you don't already know")
			"ruby":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				var ws: Array = []
				for w in Inventory.list(c):
					var wd := Inventory.def(w)
					if str(wd.get("kind", "")) == "weapon" or Inventory.weapon_def(w).size() > 0:
						ws.append([str(w.uid), Inventory.display_name(w)])
				a.choices = ws
				a.choice_key = "weapon"
				a.choice_title = "Ruby of the War Mage: fuse it to which weapon?"
				if ws.is_empty():
					_off(a, "No weapon to set it in")
			"clock":
				var winding: bool = not _clock_effect(c).is_empty()
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				if winding:
					_off(a, "Already wound: the next attack roll is a 10")
				elif _used(e, i):
					_off(a, "Used today: back at dawn")
			_:
				var use := int(act.get("use", 0))
				a = _mk(eng, e, i, label if use <= 0 else "%s (%d)" % [label, chg], cost, "self", 0, desc)
				if use > 0 and chg < use:
					_off(a, "No charges left")
				elif str(act.get("per", "")) == "dawn" and _used(e, i):
					_off(a, "Used today: back at dawn")
		out.append(a)
	# A cantrip the Hat of Wizardry has just cast successfully: the spell itself, as an at-will item cast.
	var pend := str(e.get("xg_pending", ""))
	if pend != "" and not Data.spell(pend).is_empty():
		var ca: Dictionary = Inventory._cast_action(eng, c, e, pend, 0, {"cost": 0, "multi": true, "label": "Hat of Wizardry"})
		if not ca.is_empty():
			out.append(ca)

## Wizard cantrips the wearer doesn't already know.
static func hat_choices(c: Dictionary) -> Array:
	var known := {}
	for ent in c.get("casting", []):
		for sid in ent.get("spells", []) + ent.get("at_will", []) + ent.get("bonus_spells", []):
			known[str(sid)] = true
	var out: Array = []
	for sp in Data.spells.values():
		if int(sp.get("level", 0)) == 0 and "wizard" in sp.get("classes", []) and not known.has(str(sp.id)):
			out.append([str(sp.id), str(sp.name)])
	out.sort_custom(func(a, b): return str(a[1]) < str(b[1]))
	return out

static func _clock_effect(c: Dictionary) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == "xg_clock":
			return x
	return {}

# ================================================================ using an item

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, _targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var idx := int(parts[3])
	var list: Array = Inventory.effects(e).get("xg", [])
	if idx < 0 or idx >= list.size():
		return false
	var act: Dictionary = list[idx]
	var k := str(act.get("kind", ""))
	var cost := _cost_word(str(act.get("cost", "free")))
	var combat: bool = eng.s.get("in_combat", false)
	var nmx := Inventory.display_name(e)
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	var use := int(act.get("use", 0))
	if use > 0 and int(e.get("charges", 0)) < use:
		return false
	if str(act.get("per", "")) == "dawn" and _used(e, idx):
		return false
	match k:
		"clock":
			if not _clock_effect(c).is_empty():
				return false
			_mark(e, idx)
			if combat and cost != "free":
				eng.pay(c, cost)
			eng.add_effect(c, {"name": "Clockwork Amulet wound", "tag": "xg_clock", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end", "one_own_attack": true, "uid": str(e.uid)})
			eng.log_line("  [color=#c8a0ff]%s winds the Clockwork Amulet: the next attack roll comes out as a 10 on the die.[/color]" % eng.nm(c))
			return true
		"hat":
			var sid := str(picked.get("spell", ""))
			if sid == "" or not sid in hat_choices(c).map(func(x): return str(x[0])):
				return false
			_mark(e, idx)
			var r: Dictionary = eng.ability_check(c, {"skill": "arcana", "dc": 10, "label": "Hat of Wizardry", "log": true})
			var spn := str(Data.spell(sid).get("name", sid))
			if bool(r.get("ok", false)):
				e.xg_pending = sid
				eng.log_line("  [color=#c8a0ff]%s's hat glows: they have %s ready to cast. Cast it from the hat (this turn).[/color]" % [eng.nm(c), spn])
			else:
				if combat:
					eng.pay(c, "action")   # a failed attempt wastes the action
				eng.log_line("  [color=#ff9c9c]The %s fizzles: %s doesn't take, and the action is wasted.[/color]" % [nmx.to_lower(), spn])
			return true
		"vermin":
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 10:
				return false
			var mid := str(picked.get("kind", ""))
			if not VERMIN.has(mid):
				return false
			var o: Dictionary = eng.summon_creature(c, mid, cell, {"own_init": true, "dismissable": true, "name": VERMIN[mid], "rounds": VERMIN_ROUNDS})
			if o.is_empty():
				eng.log_line("[color=#888]There's no room for it there.[/color]")
				return false
			e.charges = int(e.get("charges", 0)) - use
			if combat:
				eng.pay(c, cost)
			eng.log_line("  %s draws a %s out of the hat (%d charge%s left)." % [eng.nm(c), VERMIN[mid].to_lower(), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return true
		"ruby":
			var wuid := str(picked.get("weapon", ""))
			var w := Inventory.find(c, wuid)
			if w.is_empty():
				return false
			for o in Inventory.list(c):
				o.erase("ruby")
			w.ruby = true
			e.fused_to = wuid
			if combat:
				eng.pay(c, cost)
			eng.log_line("  %s sets the ruby into their %s: the weapon is now a spellcasting focus (the ruby fuses over the next hour)." % [eng.nm(c), Inventory.display_name(w).to_lower()])
			return true
		"time":
			if combat:
				eng.pay(c, cost)
			eng.log_line("  %s holds up the orb: it shows %s." % [eng.nm(c), time_line(eng)])
			return true
		_:
			if combat and cost != "free":
				eng.pay(c, cost)
			if use > 0:
				e.charges = int(e.get("charges", 0)) - use
			if str(act.get("per", "")) == "dawn":
				_mark(e, idx)
			var txt := str(act.get("text", "%s uses the " + nmx.to_lower() + "."))
			if txt.contains("%s"):
				txt = txt % eng.nm(c)
			eng.log_line("  [color=#c8a0ff]%s[/color]%s" % [txt, (" [color=#999](%d charge%s left)[/color]" % [int(e.charges), "" if int(e.charges) == 1 else "s"]) if use > 0 else ""])
			if bool(act.get("consume", false)):
				Inventory.take(c, str(e.uid), 1)
			return true

## What the Orb of Time reads: the phase of the day and the hour on the clock.
static func time_line(eng: EngineBase) -> String:
	var h := GameCalendar.hour(eng.s)
	var ph: Array = GameCalendar.phase_at(h)
	return "%s, %s" % [str(ph[2]).to_lower(), GameCalendar.time_text(eng.s)]

# ================================================================ hooks

## The d20 of an attack roll: a wound Clockwork Amulet turns it into a 10 (and the amulet is spent for the day).
static func clockwork_roll(eng: EngineBase, a: Dictionary) -> bool:
	var x := _clock_effect(a)
	if x.is_empty():
		return false
	eng.log_line("  [color=#c8a0ff]The Clockwork Amulet ticks over: the die reads 10.[/color]")
	return true

## A damaging warlock cantrip with a Dark Shard Amulet worn adds 1d6 necrotic once between dawns.
static func spell_rider(eng: EngineBase, c: Dictionary, sp: Dictionary, cls: String, parts: Array) -> void:
	if int(sp.get("level", 0)) != 0 or cls != "warlock" or parts.is_empty() or not c.get("tags", {}).has("dark_shard"):
		return
	for e in Inventory.list(c):
		if str(e.get("id", "")) != "dark_shard_amulet" or not e.get("eq", false) or e.get("shard_used", false):
			continue
		e.shard_used = true
		parts.append({"dice": "1d6", "type": "necrotic"})
		eng.log_line("  [color=#c8a0ff]The Dark Shard Amulet pulses: +1d6 necrotic.[/color]")
		return

## The start of the wearer's turn: a cantrip the hat made ready doesn't wait for another turn.
static func turn_start(_eng: CombatEngine, c: Dictionary) -> void:
	if not c.get("inventory", null) is Array:
		return
	for e in c.inventory:
		if e.has("xg_pending"):
			e.erase("xg_pending")

## A long rest.
static func dawn(e: Dictionary) -> void:
	e.erase("xg_used")
	e.erase("xg_pending")
	e.erase("shard_used")
