extends RefCounted
## Armory chat 11: the DMG's wondrous items worn on the body that change stats, defences or senses
## (data/items_wondrous.json). Most are plain effects the old code already reads (set_score, resist, tags, darkvision,
## spells cast from the item). This file holds what needed new rules:
##   - manuals and tomes: 48 hours of reading over 6 days, on the calendar, with no other downtime meanwhile;
##   - Ioun Stones: tossed into orbit (an action), snatched out of orbit by someone else, absorbing spells,
##     regenerating once an hour;
##   - the Helm of Brilliance's gems; the Cloak of Invisibility and the Cloak of the Bat; the Gem of Seeing;
##   - wards against spells aimed at one creature (Amulet of Proof against Detection and Location, Ioun Stone of
##     Absorption) and the Scarab of Protection's rescued save.
## Actions are ids "inv:ww:<uid>:<kind>" ("inv:ww:-:snatch" has no item of its own).

const HOUR := 600
const DAY := 14400
const READ_NEED := 48
const READ_SESSION := 8
const READ_WINDOW := 6 * DAY
const SNATCH_AC := 24
## The Helm of Brilliance's spells: gem -> [spell, spell level].
const GEM_SPELLS := {"opal": ["daylight", 3], "fire_opal": ["fireball", 3], "diamond": ["prismatic_spray", 7], "ruby": ["wall_of_fire", 4]}
const GEM_NAMES := {"opal": "opal", "fire_opal": "fire opal", "diamond": "diamond", "ruby": "ruby"}
const ABILITY_NAMES := {"str": "Strength", "dex": "Dexterity", "con": "Constitution", "int": "Intelligence", "wis": "Wisdom", "cha": "Charisma"}

# ================================================================ building entries

## A new entry's own numbers: a Helm of Brilliance's gems are rolled when it is found. `rng` null: the dice tray.
static func init_entry(e: Dictionary, d: Dictionary, rng: RandomNumberGenerator = null) -> void:
	if d.get("gems", false) and not e.has("gems"):
		var g := {}
		var total := 0
		var table: Dictionary = d.get("effects", {}).get("gems", {})
		for k in table:
			var n: int = Inventory._rng_dice(rng, str(table[k])) if rng != null else int(Dice.roll(str(table[k])).total)
			g[k] = n
			total += n
		e.gems = g
		e.charges = total

static func gem_count(e: Dictionary, kind: String) -> int:
	return int(e.get("gems", {}).get(kind, 0))

static func gems_total(e: Dictionary) -> int:
	var n := 0
	for k in e.get("gems", {}):
		n += int(e.gems[k])
	return n

## "5 diamonds"-style summary of what is left on a helm.
static func gems_text(e: Dictionary) -> String:
	var bits: Array = []
	for k in GEM_SPELLS:
		var n := gem_count(e, str(k))
		if n > 0:
			bits.append("%d %s%s" % [n, GEM_NAMES[k], "" if n == 1 else "s"])
	return ", ".join(bits) if not bits.is_empty() else "no gems"

# ================================================================ what an item adds to its wearer

## Called by Inventory.magic_mods for each active magic item: the effects the sums there don't cover.
static func collect(e: Dictionary, fx: Dictionary, out: Dictionary) -> void:
	var a20 = fx.get("add20", null)
	if a20 is Dictionary:
		if not out.has("add20"):
			out.add20 = {}
		for ab in a20:
			out.add20[ab] = maxi(int(out.add20.get(ab, 0)), int(a20[ab]))   # two stones of the same kind don't stack
	if int(fx.get("prof", 0)) > 0:
		out.prof = maxi(int(out.get("prof", 0)), int(fx.prof))
	if fx.get("climb_walk", false):
		out.climb_walk = true
	if fx.get("absorb", null) is Dictionary and not "ioun_absorb" in out.tags:
		out.tags.append("ioun_absorb")
	if fx.get("gems", null) is Dictionary:
		if gem_count(e, "ruby") > 0 and not "fire" in out.resist:
			out.resist.append("fire")   # a ruby left in the Helm of Brilliance
		if gems_total(e) > 0 and not "helm_gems" in out.tags:
			out.tags.append("helm_gems")
		if gem_count(e, "diamond") > 0 and not "helm_diamond" in out.tags:
			out.tags.append("helm_diamond")

## Whether an ioun stone or helm is working: a stone only when orbiting (and not spent), a helm while it has gems.
static func works(e: Dictionary, d: Dictionary) -> bool:
	if d.get("ioun", false):
		if not e.get("orb", false) or e.get("spent", false):
			return false
	if d.get("gems", false) and gems_total(e) <= 0:
		return false
	return true

## The Constitution (etc.) a manual or tome has already added to this character: {"con": 2}.
static func manual_bonus(h: Dictionary) -> Dictionary:
	var b = h.get("manual_bonus", {})
	return b if b is Dictionary else {}

# ================================================================ reading manuals and tomes

static func is_manual(d: Dictionary) -> bool:
	return str(d.get("type", "")) == "manual" and d.get("read", null) is Dictionary

## The entry `h` has started reading (hours done, not finished), or {}.
static func reading_of(h: Dictionary) -> Dictionary:
	for e in Inventory.list(h):
		if is_manual(Inventory.def(e)) and e.get("reading", null) is Dictionary and int(e.reading.get("h", 0)) > 0:
			return e
	return {}

## Why `h` can't take up other downtime (crafting days, copying a spell, scribing a scroll) now: a manual or tome
## is half read. "" when it can.
static func reading_block(h: Dictionary) -> String:
	if not h.get("inventory", null) is Array:
		return ""
	var e := reading_of(h)
	if e.is_empty():
		return ""
	return "In the middle of reading the %s (%d of %d hours): finish it, or set it aside (losing the progress), before any other downtime." % [str(Inventory.def(e).get("name", "book")), int(e.reading.h), READ_NEED]

## Why `c` can't read `e` for a stretch now ("" if it can).
static func read_problem(eng: CombatEngine, c: Dictionary, e: Dictionary) -> String:
	var d := Inventory.def(e)
	if not is_manual(d):
		return "That isn't a book to read."
	if eng.s.get("in_combat", false):
		return "Reading takes hours: not during a fight."
	if not eng.resting().is_empty():
		return "Finish the rest first: reading takes eight hours at a stretch."
	var ab := str(d.read.get("ability", ""))
	var cur := int(c.get("scores", {}).get(ab, 10)) if c.get("scores", null) is Dictionary else 10
	if int(manual_bonus(c).get(ab, 0)) >= 2 and cur >= 28:
		return "Your %s can't go any higher." % ABILITY_NAMES.get(ab, ab)
	var other := reading_of(c)
	if not other.is_empty() and str(other.uid) != str(e.uid):
		return "Already reading the %s." % str(Inventory.def(other).get("name", "book"))
	return ""

## Eight hours of reading (the calendar moves on). At 48 hours the book gives its gift. Returns false when it
## can't be read now.
static func read_session(eng: CombatEngine, c: Dictionary, e: Dictionary) -> bool:
	if read_problem(eng, c, e) != "":
		return false
	var d := Inventory.def(e)
	var now := int(eng.s.get("clock", 0))
	var rd: Dictionary = e.get("reading", {}) if e.get("reading", null) is Dictionary else {}
	if not rd.is_empty() and now + READ_SESSION * HOUR - int(rd.get("t0", now)) > READ_WINDOW:
		eng.log_line("[color=#ffb070]More than six days have passed since %s began the %s: the lessons have gone cold and the reading starts over.[/color]" % [eng.nm(c), str(d.name)])
		rd = {}
	if rd.is_empty():
		rd = {"h": 0, "t0": now}
	rd.h = int(rd.h) + READ_SESSION
	e.reading = rd
	eng.pass_time(READ_SESSION * HOUR)
	var ab := str(d.read.get("ability", ""))
	if int(rd.h) < READ_NEED:
		eng.log_line("%s reads the %s for eight hours (%d of %d done)." % [eng.nm(c), str(d.name), int(rd.h), READ_NEED])
		return true
	# Finished: the score and its maximum both rise by 2 (30 at most); the book crumbles to dust.
	var bonus := manual_bonus(c).duplicate()
	bonus[ab] = int(bonus.get(ab, 0)) + 2
	c.manual_bonus = bonus
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true
	eng.log_line("[color=#ffd166]%s closes the %s: %s and its maximum rise by 2. The book crumbles to dust.[/color]" % [eng.nm(c), str(d.name), ABILITY_NAMES.get(ab, ab)])
	return true

# ================================================================ ioun stones

static func orbiting(h: Dictionary) -> Array:
	return Inventory.list(h).filter(func(e): return Inventory.def(e).get("ioun", false) and e.get("orb", false) and str(e.get("in", "")) == "")

## The active ioun stone of absorption `c` has with room for `levels` more levels of spell, or {}.
static func absorber(c: Dictionary, slot := 0) -> Dictionary:
	for e in orbiting(c):
		var ab = Inventory.effects(e).get("absorb", null)
		if ab is Dictionary and Inventory.active(e) and not e.get("spent", false):
			if slot <= 0 or (slot <= int(ab.get("max_level", 4)) and int(e.get("absorbed", 0)) + slot <= int(ab.get("total", 20))):
				return e
	return {}

## The Scarab of Protection `c` wears, with a charge left, or {}.
static func scarab(c: Dictionary) -> Dictionary:
	for e in Inventory.list(c):
		if str(Inventory.def(e).get("id", "")) == "scarab_of_protection" and Inventory.active(e) and int(e.get("charges", 0)) > 0:
			return e
	return {}

## An hour passes (outside a fight): the Ioun Stone of Regeneration heals 15 at the end of each hour.
static func regen(eng: CombatEngine, c: Dictionary, rounds: int) -> void:
	if not c.get("tags", {}).has("ioun_regen") or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
		return
	var acc := int(c.get("ioun_rounds", 0)) + rounds
	var hours := acc / HOUR
	c.ioun_rounds = acc % HOUR
	var total := 0
	for i in mini(hours, 48):
		if int(c.hp) >= int(c.max_hp):
			break
		total += eng.heal_creature(c, 15, c, "Ioun Stone of Regeneration")
	if total > 0:
		eng.log_line("The Ioun Stone of Regeneration circles %s's head and knits their wounds: %d hit point%s." % [eng.nm(c), total, "" if total == 1 else "s"])

# ================================================================ the hotbar

static func _mk(eng: CombatEngine, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:ww:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _cur_fx(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

## The actions item `e` (carried by `c`) offers: setting a stone in orbit, reading a manual, the helm's gems, the
## cloak of the bat's wings, the gem of seeing.
static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var combat: bool = eng.s.get("in_combat", false)
	var nm := Inventory.display_name(e)
	if d.get("ioun", false):
		if e.get("spent", false):
			return
		var on: bool = e.get("orb", false)
		var a := _mk(eng, e, "orbit", ("Take %s from Orbit" if on else "Set %s in Orbit") % nm, "action" if combat else "free", "self", 0, str(d.get("desc", "")))
		if not on and Inventory.needs_attunement(e) and not e.get("att", false):
			a.desc = "%s (It does nothing until you are attuned to it.)" % str(a.desc)
		out.append(a)
	if is_manual(d):
		var why := read_problem(eng, c, e)
		var rd: Dictionary = e.get("reading", {}) if e.get("reading", null) is Dictionary else {}
		var a2 := _mk(eng, e, "read", "Read %s (%d of %d hours)" % [nm, int(rd.get("h", 0)), READ_NEED], "free", "self", 0, str(d.get("desc", "")))
		if why != "":
			_off(a2, why)
		out.append(a2)
		if int(rd.get("h", 0)) > 0 and not combat:
			out.append(_mk(eng, e, "abandon", "Set %s Aside" % nm, "free", "self", 0, "Give up the reading: the %d hours so far are lost, and other downtime is open again." % int(rd.h)))
	if d.get("gems", false) and Inventory.active(e) and e.get("eq", false):
		for k in GEM_SPELLS:
			var sid := str(GEM_SPELLS[k][0])
			var sp := Data.spell(sid)
			if sp.is_empty() or not sp.get("combat", null) is Dictionary:
				continue
			var ga: Dictionary = Inventory._cast_action(eng, c, e, sid, int(GEM_SPELLS[k][1]), {"cost": 1, "multi": true, "dc": 18, "label": "%s: %d" % [GEM_NAMES[k], gem_count(e, str(k))], "level": int(GEM_SPELLS[k][1])})
			if ga.is_empty():
				continue
			ga.gem = str(k)
			ga.name = "%s (%s: %d)" % [str(sp.name), GEM_NAMES[k], gem_count(e, str(k))]
			if gem_count(e, str(k)) <= 0:
				_off(ga, "No %s left in the helm" % GEM_NAMES[k])
			out.append(ga)
		if gem_count(e, "fire_opal") > 0 or not _cur_fx(c, "helm_flame").is_empty():
			var lit := not _cur_fx(c, "helm_flame").is_empty()
			out.append(_mk(eng, e, "flame", "Quench the Blazing Weapon" if lit else "Set Your Weapon Ablaze", "bonus", "self", 0, "The helm's fire opal sets the weapon in your hand burning: +1d6 fire damage on a hit, until you say the word again."))
	for act in fx.get("acts", []):
		var k2 := str(act.get("kind", ""))
		if k2 == "bat_wings":
			var fl := not _cur_fx(c, "bat_wings").is_empty()
			var a3 := _mk(eng, e, k2, "Fold the Wings" if fl else str(act.get("name", "Spread the Wings")), "action", "self", 0, str(d.get("desc", "")))
			if not fl and str(eng.s.get("light", "bright")) in ["bright", "daylight"]:
				_off(a3, "Only in dim light or darkness")
			out.append(a3)
		elif k2 == "truesight":
			var a4 := _mk(eng, e, k2, "%s (%d)" % [str(act.get("name", "Truesight")), int(e.get("charges", 0))], "action", "self", 0, str(d.get("desc", "")))
			if int(e.get("charges", 0)) <= 0:
				_off(a4, "No charges left")
			elif not _cur_fx(c, "gem_sight").is_empty():
				_off(a4, "Already looking through the gem")
			out.append(a4)

## Actions that don't belong to one item: snatching an ioun stone out of the air beside you.
static func global_actions(eng: CombatEngine, c: Dictionary, out: Array) -> void:
	if not c.has("pos"):
		return
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not eng.hostile(c, o) or not o.has("pos") or eng.dist(c, o) > 5:
			continue
		if orbiting(o).is_empty():
			continue
		out.append(eng._act("inv:ww:-:snatch", "Snatch an Ioun Stone", "object", "action", "enemy", 5,
			"Grab a stone orbiting a creature's head (DMG): an attack roll against AC %d, or a Dexterity (Acrobatics) check against DC %d. It has 10 hit points and resists all damage." % [SNATCH_AC, SNATCH_AC], {"cat": "basic"}))
		return

# ================================================================ running them

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var k := parts[3]
	var combat: bool = eng.s.get("in_combat", false)
	if k == "snatch":
		return _snatch(eng, c, targets)
	var e := Inventory.find(c, parts[2])
	if e.is_empty():
		return false
	var d := Inventory.def(e)
	var nmx := Inventory.display_name(e)
	match k:
		"orbit":
			var on: bool = e.get("orb", false)
			if combat:
				eng.pay(c, "action")
			if on:
				e.erase("orb")
				eng.log_line("%s catches the %s out of the air and pockets it." % [eng.nm(c), nmx])
			else:
				e.orb = true
				eng.log_line("%s tosses the %s into the air: it settles into orbit about their head." % [eng.nm(c), nmx])
			c.gear_dirty = true
			return true
		"read":
			return read_session(eng, c, e)
		"abandon":
			e.erase("reading")
			eng.log_line("%s sets the %s aside: the reading is given up." % [eng.nm(c), nmx])
			return true
		"flame":
			var cur := _cur_fx(c, "helm_flame")
			eng.pay(c, "bonus")
			if not cur.is_empty():
				c.effects.erase(cur)
				eng.log_line("%s speaks the word and the flames on their weapon die." % eng.nm(c))
				return true
			if gem_count(e, "fire_opal") <= 0:
				return false
			eng.add_effect(c, {"name": "Blazing Weapon (Helm of Brilliance)", "tag": "helm_flame", "src": c.id, "rounds": 99999, "tick_cid": "none"})
			eng.log_line("%s speaks a command word: the weapon in their hand bursts into flames." % eng.nm(c))
			return true
		"bat_wings":
			var cur2 := _cur_fx(c, "bat_wings")
			eng.pay(c, "action")
			if not cur2.is_empty():
				c.effects.erase(cur2)
				eng.sync_move(c)
				eng.log_line("%s folds the cloak's wings away." % eng.nm(c))
				return true
			eng.add_effect(c, {"name": "Cloak of the Bat: flying", "tag": "bat_wings", "src": c.id, "rounds": 99999, "tick_cid": "none", "mods": {"fly": 40}})
			eng.sync_move(c)
			eng.log_line("%s spreads the cloak like wings and rises on the air (fly 40 ft)." % eng.nm(c))
			return true
		"truesight":
			if int(e.get("charges", 0)) <= 0:
				return false
			eng.pay(c, "action")
			e.charges = int(e.charges) - 1
			eng.add_effect(c, {"name": "Gem of Seeing", "tag": "gem_sight", "src": c.id, "rounds": 100, "tick_cid": c.id, "tick_on": "end", "senses": "truesight 120 ft", "mods": {"see_invisible_ft": 120}})
			eng.log_line("%s looks through the gem: truesight to 120 feet for 10 minutes (%d charge%s left)." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return true
	return false

## `c` grabs a stone orbiting `t`'s head.
static func _snatch(eng: CombatEngine, c: Dictionary, targets: Array) -> bool:
	if targets.is_empty():
		return false
	var t: Dictionary = targets[0]
	var stones := orbiting(t)
	if stones.is_empty():
		return false
	var st: Dictionary = stones[0]
	if eng.s.get("in_combat", false):
		eng.pay(c, "action")
	var prof := int(c.get("prof", 2))
	var atk := int(Dice.d(20)) + prof + maxi(int(c.get("mods", {}).get("str", 0)), int(c.get("mods", {}).get("dex", 0)))
	var chk: Dictionary = eng.ability_check(c, {"skill": "acrobatics", "label": "Snatch the stone", "log": false})
	var best := maxi(atk, int(chk.get("total", 0)))
	var nm := Inventory.display_name(st)
	if best < SNATCH_AC:
		eng.log_line("%s grabs at the %s orbiting %s and misses (%d against %d)." % [eng.nm(c), nm, eng.nm(t), best, SNATCH_AC])
		return true
	var got := Inventory.take(t, str(st.uid), 1)
	got.erase("orb")
	got.erase("att")
	t.gear_dirty = true
	if c.get("inventory", null) is Array:
		var ne := Inventory.add(c, str(got.id), 1, got)
		for key in ["absorbed", "spent", "charges"]:
			if got.has(key):
				ne[key] = got[key]
		c.gear_dirty = true
		eng.log_line("[color=#ffd166]%s snatches the %s out of the air beside %s's head and pockets it (%d against %d).[/color]" % [eng.nm(c), nm, eng.nm(t), best, SNATCH_AC])
	else:
		var held: Array = c.get("stolen_stones", [])
		held.append(got)
		c.stolen_stones = held
		eng.log_line("[color=#ffd166]%s snatches the %s out of the air beside %s's head and keeps it (%d against %d).[/color]" % [eng.nm(c), nm, eng.nm(t), best, SNATCH_AC])
	return true

# ================================================================ spells aimed at one creature

## A spell is about to take effect on `targets`: an Amulet of Proof against Detection and Location turns aside
## divination aimed at its wearer, and an Ioun Stone of Absorption (a reaction) swallows a spell of its level or
## lower aimed at the wearer alone. Also notes the school of the spell being cast, for the Scarab of Protection.
static func ward(eng: CombatEngine, caster: Dictionary, sp: Dictionary, cbd: Dictionary, slot: int, targets: Array) -> Array:
	eng.s.cast_school = str(sp.get("school", ""))
	eng.s.cast_src = str(caster.get("id", ""))
	if targets.is_empty() or not cbd.get("area", {}).is_empty():
		return targets
	var ids := {}
	for t in targets:
		ids[str(t.get("id", ""))] = true
	if ids.size() != 1:
		return targets
	var t: Dictionary = targets[0]
	if t.id == caster.id:
		return targets
	var tags: Dictionary = t.get("tags", {})
	if tags.has("undetectable") and str(sp.get("school", "")) == "divination":
		eng.log_line("  [color=#c8a0ff]%s can't be found: the amulet turns %s aside, and the spell finds nothing.[/color]" % [eng.nm(t), str(sp.get("name", "the spell"))])
		return []
	if tags.has("ioun_absorb") and slot > 0 and int(sp.get("level", 0)) >= 0:
		var e := absorber(t, slot)
		if not e.is_empty() and eng.can_react(t):
			if eng.fix_use(t, "ioun_absorb", true, "%s is the only target of %s (level %d). Ioun Stone of Absorption: use your reaction to absorb it?" % [eng.nm(t), str(sp.get("name", "a spell")), slot]):
				eng.use_reaction(t)
				e.absorbed = int(e.get("absorbed", 0)) + slot
				var cap := int(Inventory.effects(e).absorb.get("total", 20))
				eng.log_line("  [color=#c8a0ff]%s's %s drinks %s: the spell has no effect (%d of %d levels stored).[/color]" % [eng.nm(t), Inventory.display_name(e), str(sp.get("name", "the spell")), int(e.absorbed), cap])
				if int(e.absorbed) >= cap:
					e.spent = true
					e.erase("orb")
					t.gear_dirty = true
					eng.log_line("  The stone turns dull gray: it is spent.")
				return []
	return targets

## `t` failed a save: a Scarab of Protection can turn the failure into a success (reaction, one charge) against a
## necromancy spell or an undead's effect. Returns the (possibly rescued) result.
static func scarab_hook(eng: CombatEngine, t: Dictionary, src: Dictionary, spell: bool) -> bool:
	var e := scarab(t)
	if e.is_empty() or src.is_empty() or not eng.can_react(t):
		return false
	var undead := str(src.get("type", "")).to_lower().begins_with("undead")
	var necro: bool = spell and str(eng.s.get("cast_school", "")) == "necromancy" and str(eng.s.get("cast_src", "")) == str(src.get("id", "?"))
	if not undead and not necro:
		return false
	if not eng.fix_use(t, "scarab", true, "%s failed a save against %s. Scarab of Protection: use your reaction and a charge to succeed instead?" % [eng.nm(t), "an undead's power" if undead else "a necromancy spell"]):
		return false
	eng.use_reaction(t)
	e.charges = int(e.charges) - 1
	eng.log_line("  [color=#c8a0ff]The Scarab of Protection flares on %s's chest: the failed save becomes a success (%d charge%s left).[/color]" % [eng.nm(t), int(e.charges), "" if int(e.charges) == 1 else "s"])
	if int(e.charges) <= 0:
		eng.log_line("  The scarab crumbles to powder.")
		Inventory.take(t, str(e.uid), 1)
		t.gear_dirty = true
	return true

# ================================================================ the helm in a fight

## The Helm of Brilliance `c` wears (with gems), or {}.
static func helm(c: Dictionary) -> Dictionary:
	for e in Inventory.list(c):
		if Inventory.def(e).get("gems", false) and Inventory.active(e) and e.get("eq", false):
			return e
	return {}

## The start of `c`'s turn: an undead creature within 30 feet of a helm with a diamond takes 1d6 radiant damage.
static func turn_start(eng: CombatEngine, c: Dictionary) -> void:
	if not str(c.get("type", "")).to_lower().begins_with("undead") or not c.has("pos"):
		return
	for o in eng.all_combatants():
		if o.id == c.id or not eng.alive(o) or not o.get("tags", {}).has("helm_diamond") or not o.has("pos") or eng.dist(o, c) > 30:
			continue
		var h := helm(o)
		if h.is_empty() or gem_count(h, "diamond") <= 0:
			continue
		eng.log_line("  [color=#fff2a8]The diamonds of %s's helm blaze at %s.[/color]" % [eng.nm(o), eng.nm(c)])
		eng.apply_damage(c, [{"amount": int(Dice.roll("1d6").total), "type": "radiant"}], o, {"magic": true})
		return

## A weapon attack of `c` hit: the blazing weapon of a Helm of Brilliance adds 1d6 fire.
static func on_weapon_hit(eng: CombatEngine, c: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	if _cur_fx(c, "helm_flame").is_empty() or not eng.alive(t) or atk.get("spell_attack", false):
		return
	var h := helm(c)
	if h.is_empty() or gem_count(h, "fire_opal") <= 0:
		c.effects.erase(_cur_fx(c, "helm_flame"))
		return
	eng.apply_damage(t, [{"amount": int(Dice.roll("1d6").total), "type": "fire"}], c, {"magic": true})
	eng.log_line("  The flames on the weapon scorch %s." % eng.nm(t))

## A gem is used up casting a spell from the helm. Returns false when there is none to spend.
static func spend_gem(eng: CombatEngine, c: Dictionary, e: Dictionary, a: Dictionary) -> bool:
	var k := str(a.get("gem", ""))
	if k == "" or gem_count(e, k) <= 0:
		return false
	e.gems[k] = int(e.gems[k]) - 1
	e.charges = gems_total(e)
	eng.log_line("%s uses up %s from the helm (%s left)." % [eng.nm(c), "a " + GEM_NAMES[k], gems_text(e)])
	if gems_total(e) <= 0:
		eng.log_line("  The last gem is gone: the Helm of Brilliance is plain metal.")
	c.gear_dirty = true
	return true

## `t` failed a saving throw against a spell and took fire damage while wearing the Helm of Brilliance: a d20,
## and on a 1 the gems burst. Called from the fire damage a failed spell save deals.
static func backlash(eng: CombatEngine, t: Dictionary) -> void:
	var h := helm(t)
	if h.is_empty():
		return
	var r := Dice.d(20)
	if r != 1:
		return
	var n := gems_total(h)
	eng.log_line("[color=#ffd166]The Helm of Brilliance on %s flares: its gems burst in beams of light![/color]" % eng.nm(t))
	for o in eng.all_combatants():
		if o.id == t.id or not eng.alive(o) or not o.has("pos") or eng.dist(o, t) > 60:
			continue
		if not eng.saving_throw(o, "dex", 17, t, {"magic": true, "dmg_type": "radiant"}):
			eng.apply_damage(o, [{"amount": n, "type": "radiant"}], t, {"magic": true})
	Inventory.take(t, str(h.uid), 1)
	t.gear_dirty = true
	eng.log_line("  The helm and its gems are destroyed.")

# ================================================================ time

## A long rest (dawn).
static func dawn(e: Dictionary) -> void:
	pass
