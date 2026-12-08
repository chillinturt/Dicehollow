extends RefCounted
## Armory chat 16: Tasha's Cauldron items (data/items_tasha.json): class focuses with +1/+2/+3, the five sorcerer shards,
## Guardian Emblem, Nature's Mantle, the magic tattoos, Lyre of Building, the cauldrons, Crystalline Chronicle,
## Prosthetic Limb and the TCoE artifacts (Baba Yaga's Mortar and Pestle, Crook of Rao, Demonomicon of Iggwilv, Mighty
## Servant of Leuk-o, Teeth of Dahlver-Nar).
##
## Spell attack and save DC bonuses are plain data (effects spell_attack / spell_dc / ki_dc). What needs code lives here:
##   - actions: effects "tc" is a list ({kind, name, cost, per, use, text}); ids are "inv:tc:<uid>:<index>";
##   - hooks: guardian_crit (EngineBase attack roll), damage_taken (EngineBase.apply_damage: Absorbing Tattoo, Shadowfell
##     Brand), lifewell (EngineBase._on_zero), hit_riders (CombatEngine._subclass_riders: Blood Fury, Eldritch Claw,
##     Baba Yaga's pestle), metamagic_used (shards), heal_bonus (Moon Sickle), recovery_bonus (Arcane Grimoire),
##     after_hit_dice (Bloodwell Vial), claw_attack (Eldritch Claw's unarmed strikes), turn_start, dawn.
## Items record what was used in e.tc_used {key: true}; a week-long cooldown is e.tc_cool (clock).

const DAY := 14400
const WEEK := 100800
const TYPES := ["acid", "cold", "fire", "force", "lightning", "necrotic", "poison", "psychic", "radiant", "thunder"]

## The twenty teeth of Dahlver-Nar: [tale, creatures called by sowing, what implanting gives].
const TEETH := [
	["The Staring Cats of Uldun-dar", "nine cats", "8 charges: an action and a charge casts Revivify; if you are dead at the start of your turn it spends one to revive you."],
	["Duggle's Surprising Day", "a commoner", "After a long rest, Sanctuary (DC 18) is cast on you for 24 hours or until you break it."],
	["The Golden Age of Dhakaan", "ten goblins and a goblin boss", "Reaction when an attack hits you with an ally within 5 ft: that ally is hit instead (back on a rest)."],
	["The Mill Road Murders", "three green hags", "When you damage a creature that hasn't yet taken a turn in a fight, ghostly blades add 3d10 slashing."],
	["The Dooms of the Malpheggi", "a lizardfolk queen and four lizardfolk", "+2 AC from reptilian scales; after a long rest a DC 15 Constitution save or 1 exhaustion."],
	["The Stable Hand's Secret", "two incubi", "Add a d10 to Charisma checks against a humanoid; it turns hostile at the next dawn."],
	["The Donkey's Dream", "a unicorn", "3 charges, back at dawn: an action and a charge touches a creature to heal 2d8 + 2 and cure disease and poison. You must oppose wickedness you see."],
	["Beyond the Rock of Bral", "two mind flayers", "Telepathy 120 ft and Detect Thoughts at will, but disadvantage on Insight and Perception."],
	["The Disappearances of Half Hollow", "four giant toads", "Long jump 30 ft, high jump 15 ft."],
	["Legendary of Phantoms and Ghosts", "a giant octopus, a mage and a specter", "Once a dawn an action casts Evard's Black Tentacles (DC 18)."],
	["The Thousand Deaths of Jander Sunstar", "a vampire", "Your bite is an unarmed strike: 1d6 piercing + 3d6 necrotic, and you regain the necrotic damage (not in sunlight)."],
	["The Nightmares of Kaggash", "a beholder", "Once a dawn an action casts Eyebite (DC 18); after each long rest a d20, and on a 20 an aberration appears and attacks."],
	["Three Bridges to the Sky", "three oni", "Flying speed 30 ft and Detect Magic at will; attuned to fewer than 3 items you carry 1 exhaustion."],
	["The Claws of Dragotha", "an adult red dracolich", "Once a dawn, Create Undead; each undead made brings a skeleton, zombie or ghoul that hunts the living."],
	["Ashes of the Ages and Eternal Fire", "a dao, a djinni, an efreeti and a marid", "Once a dawn, Counterspell as a 9th-level spell; a long rest without countering costs 2d10 hit point maximum."],
	["The Daughters of Bel", "a pit fiend", "Once a dawn, Dominate Monster (DC 18)."],
	["Why the Sky Screams", "an ancient blue dragon", "Immunity to lightning, vulnerability to thunder."],
	["The Last Tarrasque", "a tarrasque (it ignores you, for 1d4 rounds)", "Double damage to objects and structures; 20+ damage in a turn: DC 18 Wisdom save or a murderous fury."],
	["Incendax's Tooth", "an ancient red dragon", "Immunity to fire; an action breathes a 90-ft cone of fire (DC 24 Dexterity, 26d6), then 2 exhaustion."],
	["Dahlver-Nar's Tooth", "a priest", "Once in 7 days an action calls on a divine force for aid, as a cleric spell the DM chooses."],
]

# ================================================================ small helpers

static func _mk(eng: CombatEngine, e: Dictionary, idx, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:tc:%s:%s" % [str(e.uid), str(idx)], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _used(e: Dictionary, key: String) -> bool:
	return e.get("tc_used", {}).get(key, false)

static func _mark(e: Dictionary, key: String) -> void:
	if not e.get("tc_used", null) is Dictionary:
		e.tc_used = {}
	e.tc_used[key] = true

static func _cost_word(cost: String) -> String:
	return cost if cost in ["action", "bonus", "free", "reaction"] else "free"

static func _tagged(c: Dictionary, tag: String) -> Array:
	var out: Array = []
	if not c.get("inventory", null) is Array:
		return out
	for e in c.inventory:
		if not Inventory.is_magic(Inventory.def(e)) or not Inventory.active(e):
			continue
		var t = Inventory.effects(e).get("tags", [])
		if t is Array and tag in t:
			out.append(e)
	return out

static func _res_max(c: Dictionary, id: String) -> int:
	return int(c.get("resources", {}).get(id, {}).get("max", 0))

static func _res_add(c: Dictionary, id: String, n: int) -> int:
	if not c.get("resources", {}).has(id):
		return 0
	var cur := int(c.resources[id].cur)
	var mx := int(c.resources[id].max)
	c.resources[id].cur = mini(mx, cur + n)
	return int(c.resources[id].cur) - cur

static func _spell_choices(level: int, known: Dictionary) -> Array:
	var out: Array = []
	for sp in Data.spells.values():
		if int(sp.get("level", 0)) == level and not known.has(str(sp.id)):
			out.append([str(sp.id), str(sp.name)])
	out.sort_custom(func(a, b): return str(a[1]) < str(b[1]))
	return out

static func _known(c: Dictionary) -> Dictionary:
	var known := {}
	for ent in c.get("casting", []):
		for sid in ent.get("spells", []) + ent.get("at_will", []) + ent.get("bonus_spells", []):
			known[str(sid)] = true
	return known

# ================================================================ a new entry, and what an item adds

static func init_entry(e: Dictionary, d: Dictionary) -> void:
	if d.get("book", null) is Array and not e.has("book"):
		e.book = d.book.duplicate()
	var fx = d.get("effects", {})
	if fx is Dictionary:
		if fx.get("resist_choice", false) and str(d.id) == "absorbing_tattoo" and not e.has("dtype"):
			e.dtype = TYPES[randi() % TYPES.size()]
		if fx.get("tc_shard", "") in ["elemental", "outer"] and not e.has("shard_roll"):
			e.shard_roll = Dice.d(4)

## Called by Inventory.magic_mods for each active magic item.
static func collect(e: Dictionary, fx: Dictionary, out: Dictionary) -> void:
	if int(fx.get("ki_dc", 0)) > 0:
		out["ki_dc"] = int(out.get("ki_dc", 0)) + int(fx.ki_dc)
	# Teeth of Dahlver-Nar: the implanted teeth with a plain effect.
	for n in e.get("teeth_in", []):
		match int(n):
			5:
				out.ac = int(out.ac) + 2
			13:
				out.fly = maxi(int(out.get("fly", 0)), 30)
			17:
				if not "lightning" in out.immune:
					out.immune.append("lightning")
				if not "thunder" in out.vulnerable:
					out.vulnerable.append("thunder")
			19:
				if not "fire" in out.immune:
					out.immune.append("fire")

# ================================================================ actions

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var desc := str(d.get("desc", ""))
	var chg := int(e.get("charges", 0))
	var clock := int(eng.s.get("clock", 0))
	var combat: bool = eng.s.get("in_combat", false)
	var list: Array = fx.get("tc", [])
	for i in list.size():
		var act: Dictionary = list[i]
		var k := str(act.get("kind", ""))
		var cost := _cost_word(str(act.get("cost", "free")))
		var label := str(act.get("name", Inventory.display_name(e)))
		var use := int(act.get("use", 0))
		var per := str(act.get("per", ""))
		var a: Dictionary = {}
		match k:
			"tool_cantrip":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				a.choices = _spell_choices(0, _known(c))
				a.choice_key = "spell"
				a.choice_title = "All-Purpose Tool: which cantrip? (8 hours)"
			"cd_refund":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				if _res_max(c, "channel_divinity") <= 0:
					_off(a, "No Channel Divinity")
				elif int(c.resources.channel_divinity.cur) >= _res_max(c, "channel_divinity"):
					_off(a, "No Channel Divinity use to get back")
			"belt_ki":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				if _res_max(c, "ki") <= 0:
					_off(a, "No ki")
			"drum_bi":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				if _res_max(c, "bardic_inspiration") <= 0:
					_off(a, "No Bardic Inspiration")
				elif res_full(c, "bardic_inspiration"):
					_off(a, "Bardic Inspiration is full")
			"mantle_hide":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
			"coil":
				a = _mk(eng, e, i, label, cost, "enemy", 15, desc)
			"claw":
				a = _mk(eng, e, i, label, cost, "self", 0, desc)
				if eng.has_tag(c, "claw_empowered"):
					_off(a, "Already empowered")
			"ghost":
				a = _mk(eng, e, i, "%s (%d)" % [label, chg], cost, "self", 0, desc)
				if eng.has_tag(c, "ghost_step"):
					_off(a, "Already incorporeal")
			"pestle":
				a = _mk(eng, e, i, "%s (now %d)" % [label, int(e.get("tc_surge", 0))], cost, "self", 0, desc)
				a.choices = [["0", "None"], ["1", "1 charge a hit"], ["2", "2 charges a hit"], ["3", "3 charges a hit"]]
				a.choice_key = "n"
				a.choice_title = "Pestle: how many charges on each melee hit (1d8 force each)?"
			"servant":
				a = _mk(eng, e, i, label, cost, "point", 10, desc)
				if _servant_of(eng, c, e) != "":
					_off(a, "The servant already stands")
			"tooth":
				a = _mk(eng, e, i, "%s (%d left)" % [label, 20 - e.get("tc_teeth_used", []).size()], cost, "self", 0, desc)
				a.choices = [["sow", "Sow it (its creatures appear)"], ["implant", "Implant it in your jaw"]]
				a.choice_key = "way"
				a.choice_title = "Teeth of Dahlver-Nar: what do you do with the tooth?"
				if e.get("tc_teeth_used", []).size() >= 20:
					_off(a, "Every tooth is gone")
			_:
				a = _mk(eng, e, i, label if use <= 0 else "%s (%d)" % [label, chg], cost, "self", 0, desc)
				if use > 0 and chg < use:
					_off(a, "No charges left")
				elif per == "dawn" and _used(e, str(i)):
					_off(a, "Used today: back at dawn")
				elif per == "week" and clock < int(e.get("tc_cool", 0)):
					_off(a, "Again in %d days" % int(ceil((int(e.tc_cool) - clock) / float(DAY))))
		if k in ["tool_cantrip", "cd_refund", "belt_ki", "drum_bi", "claw"] and per == "dawn" and _used(e, str(i)):
			_off(a, "Used today: back at dawn")
		out.append(a)
	# A cantrip the All-Purpose Tool taught: castable all day.
	var cant := str(e.get("tc_cantrip", ""))
	if cant != "" and not Data.spell(cant).is_empty():
		var ca: Dictionary = Inventory._cast_action(eng, c, e, cant, 0, {"cost": 0, "multi": true, "label": "All-Purpose Tool"})
		if not ca.is_empty():
			out.append(ca)
	# A Spellwrought Tattoo: write the spell, then cast it once.
	var sw = fx.get("tc_sw", null)
	if sw is Dictionary:
		var sid := str(e.get("tc_spell", ""))
		if sid == "":
			var wa := _mk(eng, e, "sw", "Write the Spell", "free", "self", 0, desc)
			wa.choices = _spell_choices(int(sw.level), {})
			wa.choice_key = "spell"
			wa.choice_title = "Spellwrought Tattoo: which %s?" % ("cantrip" if int(sw.level) == 0 else "level %d spell" % int(sw.level))
			out.append(wa)
		else:
			var ca2: Dictionary = Inventory._cast_action(eng, c, e, sid, int(sw.level), {"cost": 0, "multi": true, "dc": int(sw.dc), "attack": int(sw.attack), "label": "Spellwrought Tattoo"})
			if not ca2.is_empty():
				ca2.tc_cast = true
				ca2.name = "%s (tattoo, once)" % str(Data.spell(sid).get("name", sid))
				if not ca2.get("enabled", true) and (str(ca2.get("reason", "")).contains("charge") or str(ca2.get("reason", "")).contains("slot")):
					ca2.enabled = true
					ca2.reason = ""
				out.append(ca2)
	# What a shard made ready after Metamagic.
	var pend := str(e.get("tc_pending", ""))
	match pend:
		"astral", "air":
			var pa := _mk(eng, e, "pend", "Shard: step to a space within %d ft" % (30 if pend == "astral" else 60), "free", "point", 30 if pend == "astral" else 60, desc)
			out.append(pa)
		"earth":
			var ea := _mk(eng, e, "pend", "Shard: resist a damage type", "free", "self", 0, desc)
			ea.choices = TYPES.map(func(t): return [t, str(t).capitalize()])
			ea.choice_key = "type"
			ea.choice_title = "Elemental Essence Shard (earth): resist which damage type until your next turn?"
			out.append(ea)
		"lawful", "good":
			var la := _mk(eng, e, "pend", "Shard: %s" % ("end a condition" if pend == "lawful" else "3d6 temporary hit points"), "free", "self", 0, desc)
			var who: Array = []
			for o in eng.allies_of(c, true):
				if eng.dist(c, o) <= 30:
					who.append([str(o.id), eng.nm(o)])
			la.choices = who
			la.choice_key = "who"
			la.choice_title = "Outer Essence Shard: which creature within 30 ft?"
			out.append(la)
	# Teeth implanted in the jaw that give an action.
	for n in e.get("teeth_in", []):
		var t := int(n)
		var key := "t%d" % t
		var tale: String = str(TEETH[t - 1][0])
		if t in [10, 12, 16]:
			var spid: String = {10: "evards_black_tentacles", 12: "eyebite", 16: "dominate_monster"}[t]
			var tca: Dictionary = Inventory._cast_action(eng, c, e, spid, int(Data.spell(spid).get("level", 1)), {"cost": 0, "multi": true, "dc": 18, "label": "tooth"})
			if not tca.is_empty():
				tca.tc_cast = true
				tca.tc_key = key
				tca.name = "%s (tooth, once a dawn)" % str(Data.spell(spid).get("name", spid))
				if _used(e, key):
					_off(tca, "Used: again at dawn")
				elif not tca.get("enabled", true) and (str(tca.get("reason", "")).contains("charge") or str(tca.get("reason", "")).contains("slot")):
					tca.enabled = true
					tca.reason = ""
				out.append(tca)
		elif t in [1, 7, 14, 15, 19, 20]:
			var ta := _mk(eng, e, key, "Tooth: %s" % tale, "action", "self", 0, str(TEETH[t - 1][2]))
			if t != 1 and t != 7 and _used(e, key):
				_off(ta, "Used: again at dawn")
			if t in [1, 7] and int(e.get("tc_tooth_ch_%d" % t, 8 if t == 1 else 3)) <= 0:
				_off(ta, "No charges left")
			out.append(ta)

static func res_full(c: Dictionary, id: String) -> bool:
	return int(c.resources.get(id, {}).get("cur", 0)) >= int(c.resources.get(id, {}).get("max", 0))

static func _servant_of(eng: CombatEngine, c: Dictionary, e: Dictionary) -> String:
	var sid := str(e.get("tc_servant", ""))
	if sid != "" and not eng.C(sid).is_empty() and eng.alive(eng.C(sid)):
		return sid
	return ""

# ================================================================ using an item

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var key := parts[3]
	var combat: bool = eng.s.get("in_combat", false)
	var nmx := Inventory.display_name(e)
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	if key == "sw":
		var sw = Inventory.effects(e).get("tc_sw", null)
		var sid := str(picked.get("spell", ""))
		if not sw is Dictionary or str(e.get("tc_spell", "")) != "" or Data.spell(sid).is_empty() or int(Data.spell(sid).get("level", 0)) != int(sw.level):
			return false
		e.tc_spell = sid
		eng.log_line("  [color=#c8a0ff]%s's tattoo takes the shape of %s.[/color]" % [eng.nm(c), str(Data.spell(sid).name)])
		return true
	if key == "pend":
		return _pending(eng, c, e, picked, cell)
	if key.begins_with("t") and key.length() <= 3 and key.substr(1).is_valid_int():
		return _tooth_power(eng, c, e, int(key.substr(1)), cell)
	var idx := int(key)
	var list: Array = Inventory.effects(e).get("tc", [])
	if idx < 0 or idx >= list.size():
		return false
	var act: Dictionary = list[idx]
	var k := str(act.get("kind", ""))
	var cost := _cost_word(str(act.get("cost", "free")))
	var use := int(act.get("use", 0))
	var per := str(act.get("per", ""))
	var clock := int(eng.s.get("clock", 0))
	if use > 0 and int(e.get("charges", 0)) < use:
		return false
	if per == "dawn" and _used(e, str(idx)):
		return false
	if per == "week" and clock < int(e.get("tc_cool", 0)):
		return false
	var pay_it := func() -> void:
		if combat and cost != "free" and cost != "reaction":
			eng.pay(c, cost)
	match k:
		"tool_cantrip":
			var sid2 := str(picked.get("spell", ""))
			if sid2 == "" or not sid2 in _spell_choices(0, _known(c)).map(func(x): return str(x[0])):
				return false
			_mark(e, str(idx))
			e.tc_cantrip = sid2
			pay_it.call()
			eng.log_line("  [color=#c8a0ff]%s taps the tool and learns %s for the day: it counts as an artificer cantrip.[/color]" % [eng.nm(c), str(Data.spell(sid2).name)])
			return true
		"cd_refund":
			if _res_add(c, "channel_divinity", 1) <= 0:
				return false
			_mark(e, str(idx))
			eng.log_line("  [color=#c8a0ff]%s's holy symbol answers: a Channel Divinity use comes back.[/color]" % eng.nm(c))
			return true
		"belt_ki":
			var die := int(c.get("vals", {}).get("martial_die", 4))
			var got := _res_add(c, "ki", Dice.d(die))
			_mark(e, str(idx))
			pay_it.call()
			eng.log_line("  [color=#c8a0ff]%s draws ki from the belt: %d ki point%s back.[/color]" % [eng.nm(c), got, "" if got == 1 else "s"])
			return true
		"drum_bi":
			if _res_add(c, "bardic_inspiration", 1) <= 0:
				return false
			_mark(e, str(idx))
			pay_it.call()
			eng.log_line("  [color=#c8a0ff]%s beats the drum: a use of Bardic Inspiration comes back.[/color]" % eng.nm(c))
			return true
		"mantle_hide":
			pay_it.call()
			var hs: Dictionary = eng.stealth_roll(c)
			if c.has("last_check"):
				c.last_check.hide = true
			eng._resolve_hide(c, int(hs.total), str(hs.note))
			return true
		"coil":
			if targets.is_empty() or eng.dist(c, targets[0]) > 15:
				return false
			var t: Dictionary = targets[0]
			pay_it.call()
			eng.log_line("  [color=#c8a0ff]%s sends tendrils from the tattoo at %s.[/color]" % [eng.nm(c), eng.nm(t)])
			if not eng.saving_throw(t, "str", 14, c, {"magic": true}):
				eng.apply_damage(t, [{"amount": Dice.roll("3d6").total, "type": "force"}], c, {"magic": true})
				var ge: Dictionary = eng.add_effect(t, {"name": "Grappled", "cond": "grappled", "src": c.id, "rounds": 99, "tick_cid": c.id, "tick_on": "start", "escape_dc": 14, "escape_contest": true})
				if not ge.is_empty():
					eng.sync_move(t)
			return true
		"claw":
			_mark(e, str(idx))
			pay_it.call()
			eng.add_effect(c, {"name": "Eldritch Claw", "tag": "claw_empowered", "src": c.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("  [color=#c8a0ff]Inky tendrils lengthen %s's strikes: reach 15 ft and +1d6 force for a minute.[/color]" % eng.nm(c))
			return true
		"ghost":
			e.charges = int(e.get("charges", 0)) - use
			pay_it.call()
			eng.add_effect(c, {"name": "Ghost Step", "tag": "ghost_step", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("  [color=#c8a0ff]%s turns incorporeal until the end of their next turn (%d charge%s left).[/color]" % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return true
		"pestle":
			e.tc_surge = clampi(int(picked.get("n", 0)), 0, 3)
			eng.log_line("  %s sets the pestle to spend %d charge%s on a hit." % [eng.nm(c), int(e.tc_surge), "" if int(e.tc_surge) == 1 else "s"])
			return true
		"servant":
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 10 or _servant_of(eng, c, e) != "":
				return false
			var o: Dictionary = eng.summon_creature(c, "mighty_servant_of_leuko", cell, {"own_init": true, "dismissable": true, "name": "Mighty Servant of Leuk-o", "rounds": DAY})
			if o.is_empty():
				eng.log_line("[color=#888]There's no room for it there.[/color]")
				return false
			e.tc_servant = str(o.id)
			pay_it.call()
			eng.log_line("  [color=#c8a0ff]The golden pieces unfold into the Mighty Servant of Leuk-o, which stands ready for %s's orders.[/color]" % eng.nm(c))
			return true
		"tooth":
			return _draw_tooth(eng, c, e, str(picked.get("way", "")), pay_it)
		_:
			pay_it.call()
			if use > 0:
				e.charges = int(e.get("charges", 0)) - use
			if per == "dawn":
				_mark(e, str(idx))
			if per == "week":
				e.tc_cool = clock + WEEK
			var txt := str(act.get("text", "%s uses the " + nmx.to_lower() + "."))
			if txt.contains("%s"):
				txt = txt % eng.nm(c)
			eng.log_line("  [color=#c8a0ff]%s[/color]%s" % [txt, (" [color=#999](%d charge%s left)[/color]" % [int(e.charges), "" if int(e.charges) == 1 else "s"]) if use > 0 else ""])
			if str(act.get("text", "")).begins_with("%s finishes a rest"):
				Inventory.add(c, "potion_greater_healing", 1)
			return true

static func _draw_tooth(eng: CombatEngine, c: Dictionary, e: Dictionary, way: String, pay_it: Callable) -> bool:
	if not way in ["sow", "implant"]:
		return false
	var used: Array = e.get("tc_teeth_used", [])
	if used.size() >= 20:
		return false
	var n := Dice.d(20)
	var guard := 0
	while n in used and guard < 40:
		n = n - 1 if n > 1 else 20   # a tooth already used: the next lowest
		guard += 1
	used.append(n)
	e.tc_teeth_used = used
	pay_it.call()
	var row: Array = TEETH[n - 1]
	eng.log_line("  [color=#c8a0ff]%s draws a tooth: %d, %s.[/color]" % [eng.nm(c), n, str(row[0])])
	if way == "sow":
		eng.log_line("  The tooth burrows into the ground, and %s appear as %s's allies for 10 minutes (the DM places them)." % [str(row[1]), eng.nm(c)])
		return true
	var inn: Array = e.get("teeth_in", [])
	var cap := maxi(2, 1 + int(c.get("mods", {}).get("con", 0)))
	if inn.size() >= cap:
		var gone: int = int(inn[randi() % inn.size()])
		inn.erase(gone)
		eng.log_line("  The jaw can hold no more: tooth %d (%s) crumbles away." % [gone, str(TEETH[gone - 1][0])])
	inn.append(n)
	e.teeth_in = inn
	eng.log_line("  [color=#c8a0ff]%s's tooth is replaced by it: %s[/color]" % [eng.nm(c), str(row[2])])
	if n == 13 and Inventory.attuned_count(c) < 3:
		eng.log_line("  The oni tooth weighs on %s: 1 exhaustion until they are attuned to 3 magic items (the DM applies it)." % eng.nm(c))
	return true

static func _tooth_power(eng: CombatEngine, c: Dictionary, e: Dictionary, t: int, cell: Vector2i) -> bool:
	if not t in e.get("teeth_in", []):
		return false
	var key := "t%d" % t
	var row: Array = TEETH[t - 1]
	if t in [1, 7]:
		var ck := "tc_tooth_ch_%d" % t
		var left := int(e.get(ck, 8 if t == 1 else 3))
		if left <= 0:
			return false
		e[ck] = left - 1
		if t == 7:
			var tgt: Dictionary = eng.C(str(c.id))
			eng.heal_creature(tgt, Dice.roll("2d8+2").total, c, "unicorn tooth")
		if eng.s.get("in_combat", false):
			eng.pay(c, "action")
		eng.log_line("  [color=#c8a0ff]%s calls on the tooth (%s) (%d charge%s left).[/color]" % [eng.nm(c), str(row[0]), int(e[ck]), "" if int(e[ck]) == 1 else "s"])
		return true
	if _used(e, key):
		return false
	_mark(e, key)
	if eng.s.get("in_combat", false):
		eng.pay(c, "action")
	eng.log_line("  [color=#c8a0ff]%s calls on the tooth (%s): %s (the DM resolves it).[/color]" % [eng.nm(c), str(row[0]), str(row[2])])
	return true

## What a shard readied after Metamagic does when used.
static func _pending(eng: CombatEngine, c: Dictionary, e: Dictionary, picked: Dictionary, cell: Vector2i) -> bool:
	var pend := str(e.get("tc_pending", ""))
	match pend:
		"astral", "air":
			var rng := 30 if pend == "astral" else 60
			if cell.x < 0 or eng.dist_to_cell(c, cell) > rng:
				return false
			if not eng.teleport(c, cell):
				return false
			e.erase("tc_pending")
			eng.log_line("  [color=#c8a0ff]%s %s to a new space.[/color]" % [eng.nm(c), "steps through the stars" if pend == "astral" else "flies off, untouched by opportunity attacks"])
			return true
		"earth":
			var ty := str(picked.get("type", ""))
			if not ty in TYPES:
				return false
			e.erase("tc_pending")
			eng.add_effect(c, {"name": "Earth shard (%s)" % ty, "tag": "earth_shard", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "start", "mods": {"resist": [ty]}})
			eng.log_line("  [color=#c8a0ff]%s hardens against %s until their next turn.[/color]" % [eng.nm(c), ty])
			return true
		"lawful", "good":
			var who: Dictionary = eng.C(str(picked.get("who", "")))
			if who.is_empty() or eng.dist(c, who) > 30:
				return false
			e.erase("tc_pending")
			if pend == "good":
				eng.grant_temp_hp(who, Dice.roll("3d6").total, "Outer Essence Shard")
			else:
				var cleared := false
				for x in who.effects.duplicate():
					if str(x.get("cond", "")) in ["charmed", "blinded", "deafened", "frightened", "poisoned", "stunned"]:
						eng.remove_effect(who, str(x.eid))
						cleared = true
						eng.log_line("  [color=#c8a0ff]Order is restored: %s is no longer %s.[/color]" % [eng.nm(who), str(x.cond)])
						break
				if not cleared:
					eng.log_line("  The shard finds nothing on %s to put right." % eng.nm(who))
			return true
	return false

## The unspent d4 the shard roll gives: 1 air/lawful, 2 earth/chaotic, 3 fire/good, 4 water/evil.
static func shard_face(e: Dictionary) -> int:
	return clampi(int(e.get("shard_roll", 1)), 1, 4)

# ================================================================ hooks

## A spell cast with a tattoo or a tooth is used up (Inventory.spend_for_cast).
static func spend_cast(eng, c: Dictionary, e: Dictionary, a: Dictionary) -> bool:
	if str(a.get("tc_key", "")) != "":
		if _used(e, str(a.tc_key)):
			return false
		_mark(e, str(a.tc_key))
		return true
	if str(e.get("tc_spell", "")) == "":
		return false
	eng.log_line("  [color=#c8a0ff]The tattoo flares with the spell and fades from %s's skin.[/color]" % eng.nm(c))
	Inventory.take(c, str(e.uid), 1)
	return true

## An attack roll turned into a critical hit on `t`: an emblem's charge can make it a normal hit.
static func guardian_crit(eng: EngineBase, t: Dictionary, attacker: Dictionary) -> String:
	for p in eng.allies_of(t, true):
		if p.get("kind", "") != "pc" or not eng.can_react(p):
			continue
		if p.id != t.id and (eng.dist(p, t) > 30 or not eng.can_see(p, t)):
			continue
		for e in _tagged(p, "guardian_emblem"):
			if int(e.get("charges", 0)) <= 0:
				continue
			e.charges = int(e.charges) - 1
			eng.use_reaction(p)
			eng.log_line("  [color=#c8a0ff]%s's Guardian Emblem turns %s's critical hit on %s into a normal hit (%d charge%s left).[/color]" % [eng.nm(p), eng.nm(attacker), eng.nm(t), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return "%s's Guardian Emblem turns the critical hit" % p.name
	return ""

## Damage on its way to `t` (after resistance): an Absorbing Tattoo of the right colour, or a Shadowfell Brand.
static func damage_taken(eng: EngineBase, t: Dictionary, parts: Array, total: int) -> int:
	if total <= 0 or not t.get("inventory", null) is Array or not eng.can_react(t):
		return total
	for e in t.inventory:
		if not Inventory.active(e):
			continue
		var id := str(e.get("id", ""))
		if id == "absorbing_tattoo" and not _used(e, "absorb"):
			var ty := str(e.get("dtype", ""))
			if parts.any(func(p): return str(p.type) == ty and int(p.amount) > 0):
				_mark(e, "absorb")
				eng.use_reaction(t)
				eng.log_line("  [color=#c8a0ff]%s's tattoo drinks the %s damage: immune to it, and %d hit points flow back.[/color]" % [eng.nm(t), ty, total / 2])
				eng.heal_creature(t, total / 2, t, "Absorbing Tattoo")
				return 0
		elif id == "shadowfell_brand_tattoo" and not _used(e, "brand"):
			_mark(e, "brand")
			eng.use_reaction(t)
			eng.log_line("  [color=#c8a0ff]%s's tattoo goes dark: they turn insubstantial and the damage is halved (%d to %d).[/color]" % [eng.nm(t), total, total / 2])
			return total / 2
	return total

## `t` was about to drop to 0 hit points: a Lifewell Tattoo leaves it at 1.
static func lifewell(eng: EngineBase, t: Dictionary) -> bool:
	if not t.get("inventory", null) is Array:
		return false
	for e in t.inventory:
		if str(e.get("id", "")) == "lifewell_tattoo" and Inventory.active(e) and not _used(e, "life"):
			_mark(e, "life")
			t.hp = 1
			eng.log_line("  [color=#c8a0ff]%s's Lifewell Tattoo holds on: 1 hit point left.[/color]" % eng.nm(t))
			return true
	return false

## Extra damage on a hit: Blood Fury, Eldritch Claw, Baba Yaga's pestle. Rider dictionaries as _subclass_riders makes them.
static func hit_riders(eng: CombatEngine, c: Dictionary, atk: Dictionary, crit: bool, wpn: bool, melee: bool) -> Array:
	var out: Array = []
	if not c.get("inventory", null) is Array:
		return out
	var serial := int(eng.s.get("turn_serial", 0))
	for e in _tagged(c, "blood_fury"):
		if wpn and int(e.get("charges", 0)) > 0 and str(e.get("tc_turn", "")) != "%s:%d" % [c.id, serial]:
			e.tc_turn = "%s:%d" % [c.id, serial]
			e.charges = int(e.charges) - 1
			var rr: Dictionary = Dice.roll("4d6", {"crit": crit})
			out.append({"amount": int(rr.total), "type": "necrotic", "label": "Blood Fury", "faces": rr.dice})
			eng.heal_creature(c, int(rr.total), c, "Blood Fury")
	if melee and eng.has_tag(c, "claw_empowered"):
		var cr: Dictionary = Dice.roll("1d6", {"crit": crit})
		out.append({"amount": int(cr.total), "type": "force", "label": "Eldritch Claw", "faces": cr.dice})
	if wpn and melee:
		for e in _tagged(c, "baba_pestle"):
			var n := mini(int(e.get("tc_surge", 0)), int(e.get("charges", 0)))
			if n > 0 and e.get("eq", false):
				e.charges = int(e.charges) - n
				var pr: Dictionary = Dice.roll("%dd8" % n, {"crit": crit})
				out.append({"amount": int(pr.total), "type": "force", "label": "Pestle (%d charge%s)" % [n, "" if n == 1 else "s"], "faces": pr.dice})
	return out

## An unarmed strike with a Eldritch Claw Tattoo: magical, +1 to hit and damage, and 15 ft of reach when empowered.
static func claw_attack(eng: EngineBase, c: Dictionary, a: Dictionary) -> Dictionary:
	if not a.get("unarmed", false) or not c.get("tags", {}).has("eldritch_claw"):
		return a
	var b: Dictionary = a.duplicate(true)
	b.magic = true
	b.to_hit = int(b.to_hit) + 1
	if not b.damage.is_empty():
		b.damage[0].dice = Dice.add(str(b.damage[0].dice), "1")
	if eng.has_tag(c, "claw_empowered"):
		b.reach = int(b.reach) + 10
	return b

## A Metamagic option was used for a spell on `targets`: the shard's rider.
static func metamagic_used(eng: CombatEngine, c: Dictionary, targets: Array, sp: Dictionary) -> void:
	for e in _tagged(c, "tc_shard"):
		var kind := str(Inventory.effects(e).get("tc_shard", ""))
		var face := shard_face(e)
		var first: Dictionary = targets[0] if not targets.is_empty() else {}
		var nm := eng.nm(c)
		match kind:
			"astral":
				e.tc_pending = "astral"
				eng.log_line("  [color=#c8a0ff]The Astral Shard hums: %s can step up to 30 ft after the spell.[/color]" % nm)
			"feywild":
				if c.get("features", {}).has("wild_magic_surge") or not _used(e, "fey"):
					_mark(e, "fey")
					eng.log_line("  [color=#c8a0ff]The Feywild Shard sings: the spell runs wild![/color]")
					eng.wild_magic_surge(c, eng._surge_d100(c))
			"shadowfell":
				if not first.is_empty() and eng.hostile(c, first):
					var ab := str(sp.get("save", "wis")) if str(sp.get("save", "")) in ["str", "dex", "con", "int", "wis", "cha"] else "wis"
					eng.add_effect(first, {"name": "Shadowfell curse (%s)" % ab.to_upper(), "tag": "shard_curse", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end", "mods": {"save_dis": [ab], "check_dis": [ab]}})
					eng.log_line("  [color=#c8a0ff]The Shadowfell Shard curses %s: disadvantage on %s checks and saves until the end of %s's next turn.[/color]" % [eng.nm(first), ab.to_upper(), nm])
			"elemental":
				match face:
					1:
						e.tc_pending = "air"
						eng.log_line("  [color=#c8a0ff]Air in the shard: %s can fly up to 60 ft, free of opportunity attacks.[/color]" % nm)
					2:
						e.tc_pending = "earth"
						eng.log_line("  [color=#c8a0ff]Earth in the shard: %s can pick a damage type to resist.[/color]" % nm)
					3:
						if not first.is_empty():
							eng.add_effect(first, {"name": "Shard fire", "tag": "shard_fire", "src": c.id, "rounds": 2, "tick_cid": first.id, "tick_on": "start"})
							eng.log_line("  [color=#c8a0ff]Fire in the shard: %s catches fire.[/color]" % eng.nm(first))
					4:
						eng.log_line("  [color=#c8a0ff]Water in the shard: a wave sweeps out from %s.[/color]" % nm)
						for o in eng.enemies_of(c):
							if eng.dist(c, o) <= 10:
								eng.apply_damage(o, [{"amount": Dice.roll("2d6").total, "type": "cold"}], c, {"magic": true, "spell": true})
								if not eng.saving_throw(o, "str", eng.best_spell_dc(c), c, {"magic": true}):
									eng.add_effect(o, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": o.id})
			"outer":
				match face:
					1:
						e.tc_pending = "lawful"
						eng.log_line("  [color=#c8a0ff]Law in the shard: %s can end a condition on a creature within 30 ft.[/color]" % nm)
					2:
						if not first.is_empty() and eng.hostile(c, first):
							eng.add_effect(first, {"name": "Chaos shard", "tag": "shard_chaos", "src": c.id, "rounds": 1, "tick_cid": c.id, "tick_on": "start", "mods": {"disadvantage_attack": true, "check_dis": ["str", "dex", "con", "int", "wis", "cha"]}})
							eng.log_line("  [color=#c8a0ff]Chaos in the shard: %s has disadvantage on attacks and checks until %s's next turn.[/color]" % [eng.nm(first), nm])
					3:
						e.tc_pending = "good"
						eng.log_line("  [color=#c8a0ff]Good in the shard: %s can give 3d6 temporary hit points within 30 ft.[/color]" % nm)
					4:
						if not first.is_empty() and eng.hostile(c, first):
							eng.log_line("  [color=#c8a0ff]Evil in the shard: 3d6 necrotic on %s.[/color]" % eng.nm(first))
							eng.apply_damage(first, [{"amount": Dice.roll("3d6").total, "type": "necrotic"}], c, {"magic": true, "spell": true})
		return

## Moon Sickle: a d4 on top of a healing spell.
static func heal_bonus(eng: EngineBase, c: Dictionary, cls: String) -> int:
	if cls in ["druid", "ranger"] and c.get("tags", {}).has("moon_sickle"):
		var r := Dice.d(4)
		eng.log_line("  [color=#c8a0ff]The Moon Sickle adds a d4 (%d) to the healing.[/color]" % r)
		return r
	return 0

## Arcane Grimoire: one more level of slots from Arcane Recovery.
static func recovery_bonus(c: Dictionary) -> int:
	return 1 if c.get("tags", {}).has("arcane_grimoire") else 0

## Bloodwell Vial: a Hit Die rolled on a short rest gives 5 sorcery points, once between dawns.
static func after_hit_dice(eng: EngineBase, c: Dictionary, spent: int) -> void:
	if spent <= 0:
		return
	for e in _tagged(c, "bloodwell"):
		if _used(e, "well"):
			continue
		_mark(e, "well")
		var got := _res_add(c, "sorcery_points", 5)
		eng.log_line("  [color=#c8a0ff]The Bloodwell Vial drinks the effort: %d sorcery point%s back.[/color]" % [got, "" if got == 1 else "s"])
		return

## The start of a creature's turn: a shard's flames and the pending steps.
static func turn_start(eng: CombatEngine, c: Dictionary) -> void:
	for x in c.get("effects", []).duplicate():
		if str(x.get("tag", "")) == "shard_fire":
			eng.log_line("  [color=#ff9c5b]The shard's flames burn %s.[/color]" % eng.nm(c))
			eng.apply_damage(c, [{"amount": Dice.roll("2d10").total, "type": "fire"}], eng.C(str(x.get("src", ""))), {"magic": true})
			eng.remove_effect(c, str(x.eid))
	if not c.get("inventory", null) is Array:
		return
	for e in c.inventory:
		if e.has("tc_pending"):
			e.erase("tc_pending")

## A long rest.
static func dawn(e: Dictionary) -> void:
	e.erase("tc_used")
	e.erase("tc_pending")
	e.erase("tc_cantrip")
	e.erase("tc_turn")
