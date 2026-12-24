class_name EngineBase
extends RefCounted
## Battle state, geometry, effects and the core d20 machinery (attacks, saves, damage).
## The state is a plain Dictionary so it can be synced over the network unchanged.

const RR := preload("res://scripts/core/rings_rods.gd")   # armory chat 9: rings and rods
const WS := preload("res://scripts/core/wands_staffs.gd")   # armory chat 10: wands and staffs
const WW := preload("res://scripts/core/wondrous_worn.gd")   # armory chat 11: worn wondrous items
const WT := preload("res://scripts/core/wondrous_tools.gd")   # armory chat 12: wondrous travel and tools
const WM := preload("res://scripts/core/wondrous_summons.gd")   # armory chat 13: wondrous summons and spellwork
const CS := preload("res://scripts/core/cursed_sentient.gd")   # armory chat 14: curses and sentient items
const AF := preload("res://scripts/core/artifacts.gd")   # armory chat 14: talismans, the deck, artifacts

const FLOOR := 0
const WALL := 1
const DIFFICULT := 2
const WATER := 3
const PIT := 4

var s: Dictionary
var events: Array = []
## Whether the DM, not the dice, picks what a Bag of Beans grows (set by Session: a game run by a DM).
var dm_choose := false

# ---------------------------------------------------------------- read-only spells (speed)
# While the AI weighs its options, or a screen redraws its HUD or the pointer's preview, nothing in the state
# changes except the square the acting creature is tried out on (the AI sets c.pos and puts it back). Inside
# such a spell (memo_open / memo_close, which nest) the light map and lines of sight are worked out once and
# reused, keyed on whatever may still change. memo_check (tests) works every reused answer out again and counts
# any difference in memo_bad, so the tests prove the reuse never changes an answer.
var memo_depth := 0
var memo := {}
## The creature the AI tries out on other squares inside the spell ({} for none): every reused answer is keyed on
## where it stands (memo_mover_pos).
var memo_mover: Dictionary = {}
## (Also on when the environment sets DICEHOLLOW_MEMO_CHECK: the whole test suite can be run that way.)
static var memo_check := OS.has_environment("DICEHOLLOW_MEMO_CHECK")
static var memo_bad := 0

func memo_open(mover: Dictionary = {}) -> void:
	if memo_depth == 0:
		memo = {}
		memo_mover = mover
	memo_depth += 1

func memo_close() -> void:
	memo_depth = maxi(0, memo_depth - 1)
	if memo_depth == 0:
		memo = {}
		memo_mover = {}

func memo_mover_pos() -> Variant:
	return memo_mover.get("pos") if not memo_mover.is_empty() else null

## A request handled while a read-only spell is open (something pressed during a refresh) changes the state: it runs
## with the spell set aside and nothing reused, and the spell starts over afterwards. Returns what memo_resume takes.
func memo_suspend() -> int:
	var d := memo_depth
	memo_depth = 0
	memo = {}
	memo_mover = {}
	return d

func memo_resume(d: int) -> void:
	memo_depth = d
	memo = {}

## memo_check: a reused answer `kept` against the one worked out again (`fresh`).
static func memo_verify(what: String, kept: Variant, fresh: Variant) -> void:
	if kept != fresh:
		memo_bad += 1
		push_error("Reused %s differs from a fresh one" % what)

func _init(state: Dictionary = {}) -> void:
	s = state

static func new_state(w: int, h: int) -> Dictionary:
	var cells = PackedByteArray()
	cells.resize(w * h)
	cells.fill(FLOOR)
	# "clock" counts elapsed game time in rounds (6 seconds each); see revivable().
	return {"name": "Untitled", "w": w, "h": h, "cells": cells, "combatants": {}, "order": [], "turn": 0, "round": 0, "clock": 0,
		"in_combat": false, "zones": [], "items": [], "log": [], "next_id": 1, "spawns": [], "theme": "stone",
		"fog": {"mode": "off", "shared": true, "range": 0}, "fog_seen": {},
		# Map dressing (drawn only): per-cell ground material, furniture/props and place-name labels.
		"ground": PackedByteArray(), "props": [], "labels": [],
		# Things to break, pick up or open (MapObjects); "stream": endless-map bookkeeping (MapStream).
		"objects": [], "stream": {}}

# ================================================================ basics

func C(id: String) -> Dictionary:
	return s.combatants.get(id, {})

func all_combatants() -> Array:
	return s.combatants.values()

func alive(c: Dictionary) -> bool:
	return not c.is_empty() and not c.dead and not c.death.dead and not has_cond(c, "banished")

func conscious(c: Dictionary) -> bool:
	return alive(c) and (c.hp > 0 or beyond_death(c)) and not is_incapacitated(c)

## Rage Beyond Death (Zealot 14th): a raging zealot at 0 hit points keeps fighting; it still makes death saves,
## and dies when the rage ends if it is still at 0 hit points with three failures (see CombatEngine).
func beyond_death(c: Dictionary) -> bool:
	if c.get("kind", "") != "pc" or int(c.get("hp", 1)) > 0 or c.get("death", {}).get("dead", false):
		return false
	# Strength before Death (Samurai 18th): up at 0 HP for the extra turn.
	if has_tag(c, "strength_before_death"):
		return true
	return c.get("features", {}).has("rage_beyond_death") and has_tag(c, "rage")

func new_id(prefix: String) -> String:
	var n: int = s.next_id
	s.next_id = n + 1
	return "%s%d" % [prefix, n]

func log_line(text: String) -> void:
	s.log.append(text)
	if s.log.size() > 300:
		s.log = s.log.slice(s.log.size() - 300)
	events.append({"t": "log", "text": text})

func float_text(cid: String, text: String, color := "#ffffff") -> void:
	events.append({"t": "float", "cid": cid, "text": text, "color": color})

## sound: an Sfx name ("sword", "fire"...). Left empty, the client picks one from kind and color.
func fx(kind: String, from: Vector2i, to: Vector2i, color := "#ffffff", cells: Array = [], sound := "") -> void:
	var e = {"t": "fx", "kind": kind, "from": from, "to": to, "color": color, "cells": cells}
	if sound != "":
		e.sfx = sound
	events.append(e)

## A sound. cid (optional) names the creature it comes from, so the client can add a visual there.
func sfx(sound: String, cid := "") -> void:
	var e = {"t": "sfx", "name": sound}
	if cid != "":
		e.cid = cid
	events.append(e)

## A dice roll that clients may animate in their dice tray (each player chooses whether to see it).
## cid: who rolled; tid: who it was against ("" if no one). dice: [{"s": sides, "v": value, "off": true if dropped}].
## mod: the bonus added to the kept roll; total: the final result; result: "HIT", "MISS", "CRIT", "SUCCESS", "FAIL" or "".
## kind: "d20" (attacks, saves, checks: the client holds the next event briefly so the dice land first) or "damage".
func dice_event(cid: String, label: String, dice: Array, mod: int, total: int, result := "", tid := "", kind := "d20") -> void:
	if dice.is_empty():
		return
	events.append({"t": "dice", "cid": cid, "tid": tid, "label": label, "dice": dice, "mod": mod, "total": total,
		"result": result, "kind": kind})

## Dice-tray dice for a Dice.roll_d20 result: the roll it didn't keep (advantage / disadvantage) is marked "off".
static func d20_faces(rr: Dictionary) -> Array:
	var out: Array = []
	var kept_done := false
	for v in rr.get("rolls", [rr.get("roll", 0)]):
		var keep: bool = not kept_done and int(v) == int(rr.roll)
		if keep:
			kept_done = true
		out.append({"s": 20, "v": int(v), "off": not keep})
	return out

func nm(c: Dictionary) -> String:
	var col = "#8fd0ff" if c.get("team", "") == "party" else "#ff9c8f"
	return "[color=%s]%s[/color]" % [col, c.get("name", "?")]

## Enemies Abound: `a` regards every other creature as an enemy.
## Adventure mode: a party creature attacked enemy `t` or forced a save on it, hit or miss. Adventure.tick reads
## the mark after the request and starts the fight (or brings its group into the one under way), even when
## nothing was hurt: a missed arrow gives the archer away as surely as a hit. The mark is the attacker's id, so the
## archer is in that fight however far off it stands.
func adv_struck(a: Dictionary, t: Dictionary) -> void:
	if str(a.get("team", "")) == "party" and str(t.get("team", "")) == "enemy" and Adventure.on(s):
		t["adv_struck"] = str(a.get("id", ""))

func hostile(a: Dictionary, b: Dictionary) -> bool:
	return a.team != b.team or (a.get("id", "") != b.get("id", "") and _sees_all_as_enemies(a))

func _sees_all_as_enemies(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if e.get("tag", "") == "enemies_abound":
			return true
	return false

func allies_of(c: Dictionary, include_self := true) -> Array:
	return all_combatants().filter(func(o): return alive(o) and o.team == c.team and (include_self or o.id != c.id))

func enemies_of(c: Dictionary) -> Array:
	# A pit fighter (an orc pit bout, TownRules) fights the one character who stepped into the pit, nobody else.
	if str(c.get("bout_vs", "")) != "":
		var v: Dictionary = C(str(c.bout_vs))
		return [v] if not v.is_empty() and alive(v) else []
	var all_foes: bool = _sees_all_as_enemies(c)
	return all_combatants().filter(func(o): return (o.team != c.team or (all_foes and o.id != c.id)) and alive(o) and (not o.get("hidden", false) or blindsense_finds(c, o)) and same_space(c, o))

## Blindsense (rogue 14th): a rogue that can hear knows where hidden or invisible creatures within 10 ft are.
func blindsense_finds(c: Dictionary, o: Dictionary) -> bool:
	if not c.has("pos") or not o.has("pos"):
		return false
	if c.get("features", {}).has("blindsense") and not has_cond(c, "deafened") and conscious(c) and dist(c, o) <= 10:
		return true
	# Magic Awareness (Wild Magic barbarian 3rd): while it lasts, creatures under a spell within 60 ft can't hide.
	return c.get("effects", []).any(func(e): return e.get("tag", "") == "magic_awareness") and dist(c, o) <= 60 \
		and o.get("effects", []).any(func(e): return str(e.get("spell", "")) != "" and int(Data.spell(str(e.spell)).get("level", 0)) >= 1)

## Sanctuary: `a` must pass a WIS save to target the warded `t` with an attack or a harmful spell.
## Returns true when `a` is turned away. (Attacking or harming an enemy ends the ward; see _break_sanctuary.)
func sanctuary_blocks(a: Dictionary, t: Dictionary) -> bool:
	if a.is_empty() or t.is_empty() or a.get("id", "") == t.get("id", ""):
		return false
	# A Bead of Force's sphere (armory chat 8): nothing passes its wall, either way.
	if sphere_of(a) != sphere_of(t):
		log_line("  [color=#aaaaaa]The sphere of force between %s and %s stops it.[/color]" % [nm(a), nm(t)])
		return true
	# A Cube of Force (armory chat 12): face 2 stops weapons, face 4 spells, face 5 both.
	if WT.cube_blocks(self, a, t, _sanct_attack):
		log_line("  [color=#aaaaaa]The cube of force between %s and %s stops it.[/color]" % [nm(a), nm(t)])
		return true
	# A charmed creature can't attack its charmer or aim harmful magic at it; Calm Emotions leaves
	# a creature unwilling to harm the caster's side (no save in either case).
	if charm_blocks(a, t):
		log_line("  [color=#aaaaaa]%s can't bring itself to harm %s.[/color]" % [nm(a), nm(t)])
		return true
	# Hound of Ill Omen (Shadow Magic 6th): the hound can only harm the creature it hunts.
	if str(a.get("hound_target", "")) != "" and str(a.hound_target) != str(t.get("id", "")) and hostile(a, t):
		log_line("  [color=#aaaaaa]%s only hunts its quarry.[/color]" % nm(a))
		return true
	if not hostile(a, t):
		return false
	# Among the Dead (Undying warlock 1st): an undead must pass a WIS save against the warlock's spell DC to target
	# them; after a success, or once the warlock harms it, it is immune for 24 hours (the rest of the fight).
	if t.get("features", {}).has("among_the_dead") and str(a.get("type", "")) == "undead" and not str(t.id) in a.get("atd_immune", []):
		log_line("  %s must overcome %s's deathly aura (Among the Dead)." % [nm(a), nm(t)])
		if saving_throw(a, "wis", int(caster_entry(t, "warlock").get("dc", 13)), t, {"magic": true}):
			a.atd_immune = a.get("atd_immune", []) + [str(t.id)]
		else:
			log_line("  [color=#aaaaaa]%s turns away from %s.[/color]" % [nm(a), nm(t)])
			float_text(t.id, "Among the Dead", "#b0e0c0")
			return true
	# Nature's Sanctuary (Circle of the Land 14th): a beast or plant that attacks the druid makes a WIS save against
	# the druid's spell DC or must pick another target (or lose the attack). One that saves is immune for 24 hours.
	if _sanct_attack and t.get("features", {}).has("natures_sanctuary") and str(a.get("type", "")) in ["beast", "plant"]:
		var ns: Dictionary = a.get("ns_immune", {}) if a.get("ns_immune", null) is Dictionary else {}
		if int(ns.get(str(t.id), -1)) <= int(s.get("clock", 0)):
			log_line("  %s hesitates before %s (Nature's Sanctuary)." % [nm(a), nm(t)])
			if saving_throw(a, "wis", int(caster_entry(t, "druid").get("dc", 13)), t, {"magic": true}):
				ns[str(t.id)] = int(s.get("clock", 0)) + 14400
				a.ns_immune = ns
			else:
				log_line("  [color=#aaaaaa]%s won't attack %s.[/color]" % [nm(a), nm(t)])
				float_text(t.id, "Nature's Sanctuary", "#b0e0c0")
				return true
	# Unbreakable Majesty (College of Glamour 14th): the first time a creature attacks the bard on a turn, it makes a
	# CHA save or can't attack the bard this turn (it picks another target). One that saves has disadvantage on
	# saves against the bard's spells until the end of the bard's next turn.
	if _sanct_attack:
		for e in t.effects:
			if e.get("tag", "") != "unbreakable_majesty":
				continue
			var tk := "%d|%d" % [int(s.get("round", 0)), int(s.get("turn", 0))]
			var tried: Dictionary = e.get("tried", {})
			var was := str(tried.get(a.id, ""))
			if was.begins_with(tk + "|"):
				if was.ends_with("fail"):
					log_line("  [color=#aaaaaa]%s still can't bring itself to attack %s.[/color]" % [nm(a), nm(t)])
					return true
				break
			log_line("  %s must face %s's unbreakable majesty." % [nm(a), nm(t)])
			var mok := saving_throw(a, "cha", best_spell_dc(t), t, {"magic": true})
			tried[a.id] = tk + ("|ok" if mok else "|fail")
			e.tried = tried
			if not mok:
				log_line("  [color=#aaaaaa]%s falters before %s's majesty.[/color]" % [nm(a), nm(t)])
				float_text(t.id, "Majesty", "#f0c0ff")
				return true
			remove_effects_where(a, func(x): return x.get("tag", "") == "majesty_dis" and str(x.get("src", "")) == str(t.id))
			add_effect(a, {"name": "Shaken by Majesty", "tag": "majesty_dis", "src": t.id, "rounds": 1, "tick_cid": t.id, "tick_on": "end"})
			break
	for e in t.effects:
		if e.get("tag", "") == "sanctuary":
			log_line("  %s must overcome %s's Sanctuary." % [nm(a), nm(t)])
			if saving_throw(a, "wis", int(e.get("dc", 13)), C(e.get("src", "")), {"spell": true}):
				return false
			log_line("  [color=#aaaaaa]%s can't bring itself to harm %s.[/color]" % [nm(a), nm(t)])
			float_text(t.id, "Sanctuary", "#f0e6a0")
			return true
	return false

## True while roll_attack asks sanctuary_target (Unbreakable Majesty only turns attacks away, not spells).
var _sanct_attack := false

## Charmed by `t` (or by an ally of `t`, for Calm Emotions' "pacified"): `a` won't harm `t`.
func charm_blocks(a: Dictionary, t: Dictionary) -> bool:
	for e in a.get("effects", []):
		if e.get("cond", "") == "charmed" and e.get("src", "") == t.get("id", "") and not e.get("no_charm_block", false):
			return true
		if e.get("tag", "") == "pacified":
			var src = C(e.get("src", ""))
			if not src.is_empty() and src.team == t.get("team", ""):
				return true
		# Dark Delirium (Archfey 14th): lost in the illusion, it perceives only itself and the warlock.
		if e.get("delirium", false) and str(e.get("src", "")) != str(t.get("id", "")):
			return true
	return false

## The sphere of force (Bead of Force) creature `c` is shut inside ("" when none).
func sphere_of(c: Dictionary) -> String:
	for e in c.get("effects", []):
		if str(e.get("tag", "")) == "force_sphere":
			return str(e.get("sphere", ""))
	return ""

## Sanctuary: resolve who `a` actually targets when it aims at `t`. If the ward turns it away, it picks
## a new target within `reach` (unwarded, standing foes first; any new pick may be warded too and needs
## its own save). Returns {} if no target is left, so the attack or spell is lost.
func sanctuary_target(a: Dictionary, t: Dictionary, reach: int, exclude: Array = []) -> Dictionary:
	var tried: Array = exclude.duplicate()
	var cur: Dictionary = t
	while not cur.is_empty():
		if not sanctuary_blocks(a, cur):
			return cur
		tried.append(cur.id)
		cur = _sanctuary_new_target(a, reach, tried)
		if not cur.is_empty():
			log_line("  %s turns on %s instead." % [nm(a), nm(cur)])
	log_line("  [color=#aaaaaa]%s finds no other target.[/color]" % nm(a))
	return {}

func _sanctuary_new_target(a: Dictionary, reach: int, tried: Array) -> Dictionary:
	var best: Dictionary = {}
	if reach < 0:
		return best
	var best_k := INF
	for o in enemies_of(a):
		if o.id in tried or o.id == a.id or (reach > 0 and dist(a, o) > reach) or not los(a, o):
			continue
		var k := float(dist(a, o))
		if o.hp <= 0: k += 1000.0
		for e in o.effects:
			if e.get("tag", "") == "sanctuary":
				k += 500.0
		if k < best_k:
			best_k = k
			best = o
	return best

## The warded creature attacked or harmed an enemy: its Sanctuary ends.
func _break_sanctuary(a: Dictionary, t: Dictionary) -> void:
	if a.is_empty() or t.is_empty() or a.get("id", "") == t.get("id", "") or not hostile(a, t):
		return
	if a.get("features", {}).has("among_the_dead") and str(t.get("type", "")) == "undead" and not str(a.id) in t.get("atd_immune", []):
		t.atd_immune = t.get("atd_immune", []) + [str(a.id)]
	for e in a.effects.duplicate():
		if e.get("tag", "") == "sanctuary":
			a.effects.erase(e)
			log_line("  %s's Sanctuary ends." % nm(a))

# ================================================================ grid

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < s.w and p.y < s.h

func cell(p: Vector2i) -> int:
	if not in_bounds(p):
		return WALL
	return s.cells[p.y * s.w + p.x]

func set_cell(p: Vector2i, v: int) -> void:
	if in_bounds(p):
		s.cells[p.y * s.w + p.x] = v

func blocks_move(p: Vector2i) -> bool:
	var v = cell(p)
	return v == WALL or v == PIT or force_wall_at(p)

## Walls stop lines of effect (attacks, spells, areas). So does a Wall of Force, which is invisible: the fog of war
## (Fog.opacity) reads the map's walls itself and still sees through it.
func blocks_sight(p: Vector2i) -> bool:
	return cell(p) == WALL or force_wall_at(p) or opaque_at(p)

## A zone with data.opaque (a green dragon's wall of thorns, a white dragon's wall of ice: CombatEngine "lair actions")
## blocks sight through its squares. s.opaque_on is set when one goes up and cleared here once none is left.
func opaque_at(p: Vector2i) -> bool:
	if not s.get("opaque_on", false):
		return false
	var any := false
	for z in s.get("zones", []):
		if z.get("data", {}).get("opaque", false):
			any = true
			if p in z.cells:
				return true
	if not any:
		s.opaque_on = false
	return false

## Wall of Force (PHB p.285): a zone with data.force. Nothing physical passes through its squares. s.force_on is set
## when one goes up and cleared here once none is left, so the check costs nothing the rest of the time.
func force_wall_at(p: Vector2i) -> bool:
	if not s.get("force_on", false):
		return false
	var any := false
	for z in s.get("zones", []):
		if z.get("data", {}).get("force", false):
			any = true
			if p in z.cells:
				return true
	if not any:
		s.force_on = false
	return false

## A creature's swimming speed (a wild-shaped druid uses its beast form's).
func swim_speed(c: Dictionary) -> int:
	if c.is_empty():
		return 0
	var f: Dictionary = c.get("form", {})
	# Effects can give a swimming speed (Revelation in Flesh).
	return maxi(int(f.get("swim", 0)) if not f.is_empty() else int(c.get("swim", 0)), int(mod_sum(c, "swim")))

## No land speed at all (a quipper, a sea horse): it can only move through water, and is only ever placed in it.
func water_only(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	var f: Dictionary = c.get("form", {})
	return bool(f.get("water_only", false)) if not f.is_empty() else bool(c.get("water_only", false))

## Does `c` stand in water (any of its cells)?
func in_water(c: Dictionary) -> bool:
	if not c.has("pos") or c.get("tags", {}).has("water_walk"):
		return false
	for p in occupied_cells(c):
		if cell(p) == WATER:
			return true
	return false

# ---------------------------------------------------------------- underwater (PHB p.198) and air (PHB p.183)
# Wading is not being underwater: a creature is under once it has dived (CombatEngine "dive" / "surface", c.under).
# A water-only creature is always under.

const UNDERWATER_MELEE := ["dagger", "javelin", "shortsword", "spear", "trident"]
const UNDERWATER_RANGED := ["crossbow", "net", "javelin", "spear", "trident", "dart"]
const BREATHES_WATER_TRAITS := ["amphibious", "water breathing", "limited amphibiousness", "child of the sea"]

func underwater(c: Dictionary) -> bool:
	if c.is_empty() or not c.has("pos") or alt(c) > 0 or not in_water(c):
		return false
	return bool(c.get("under", false)) or water_only(c)

## Whether `atk` is (or is named for) one of the weapons `kinds` lists. A monster's attacks go by name.
func _underwater_weapon(atk: Dictionary, kinds: Array) -> bool:
	var what: String = (str(atk.get("weapon", "")) if str(atk.get("weapon", "")) != "" else str(atk.get("name", ""))).to_lower()
	for k in kinds:
		if (what == k) if k == "net" else what.contains(k):
			return true
	return false

## Disadvantage for a weapon attack made underwater: a melee one without a swimming speed unless the weapon suits
## the water, a ranged one unless it is a crossbow, a net or something thrown like a javelin.
func underwater_dis(a: Dictionary, melee: bool, atk: Dictionary) -> bool:
	# An unarmed strike is a melee weapon attack too.
	if not underwater(a) or atk.get("spell_attack", false) or not (is_weapon_attack(atk) or atk.get("unarmed", false)):
		return false
	if melee:
		return swim_speed(a) <= 0 and not (not atk.get("unarmed", false) and _underwater_weapon(atk, UNDERWATER_MELEE))
	return not _underwater_weapon(atk, UNDERWATER_RANGED)

## A ranged weapon attack made underwater automatically misses beyond the weapon's normal range.
func underwater_miss(a: Dictionary, t: Dictionary, melee: bool, atk: Dictionary) -> bool:
	if melee or not underwater(a) or not is_weapon_attack(atk) or atk.get("spell_attack", false):
		return false
	return int(atk.get("range", 0)) > 0 and dist(a, t) > int(atk.range)

func _trait_list(c: Dictionary) -> Array:
	var f: Dictionary = c.get("form", {})
	if not f.is_empty():
		return Data.monster(str(f.get("monster_id", ""))).get("traits", [])
	return c.get("traits", []) + c.get("race_traits", [])

## Whether `c` can breathe water.
func breathes_water(c: Dictionary) -> bool:
	if water_only(c) or has_tag(c, "water_breathing"):
		return true
	var tags: Dictionary = c.get("tags", {}) if c.get("form", {}).is_empty() else c.form.get("tags", {})
	if tags.has("amphibious") or tags.has("water_breathing"):
		return true
	return _trait_list(c).any(func(t): return str(t.get("name", "")).to_lower() in BREATHES_WATER_TRAITS)

## Whether being underwater will drown `c` in the end. Undead, constructs and elementals don't breathe.
func needs_air(c: Dictionary) -> bool:
	if str(c.get("type", "")).to_lower() in ["undead", "construct", "elemental"]:
		return false
	var tags: Dictionary = c.get("tags", {})
	if tags.has("no_breath") or tags.has("adaptation"):
		return false
	if _trait_list(c).any(func(t): return str(t.get("name", "")).to_lower() == "unending breath"):
		return false
	return not breathes_water(c)

## Rounds `c` can hold its breath: 1 + Constitution modifier minutes (30 seconds at least), or what its Hold Breath
## trait says.
func breath_rounds(c: Dictionary) -> int:
	for t in _trait_list(c):
		if str(t.get("name", "")).to_lower() == "hold breath":
			var mt := RegEx.create_from_string("([0-9]+) *(minute|hour)").search(str(t.get("desc", "")).to_lower())
			if mt:
				return int(mt.get_string(1)) * (600 if mt.get_string(2) == "hour" else 10)
	return maxi(5, 10 * (1 + ability_mod(c, "con")))

## The ground's own part of is_difficult, for terrain byte `v` (and ground byte `g`: MapGenerator's ground codes, -1
## for none): 1 = difficult, -1 = never (not even in a zone or an aura), 0 = not by itself (zones and auras decide).
## The mover's traits count; nothing else about the square does. PathFlood relies on that: it asks once per terrain
## byte, for terrain bytes 0..4, and goes to is_difficult square by square for a mover with winter boots (the only
## one `g` matters to) and for any other terrain byte.
func difficult_ground(v: int, g: int, mover: Dictionary) -> int:
	# Ring of Free Action: difficult terrain costs no extra movement. Ring of Water Walking: liquid is solid ground.
	if mover.get("tags", {}).has("free_action") or (v == WATER and mover.get("tags", {}).has("water_walk")):
		return -1
	# Land's Stride (Land druid 6th): nonmagical difficult terrain costs no extra movement.
	if v == DIFFICULT and mover.get("features", {}).has("lands_stride"):
		return 0
	# Boots of the Winterlands: ice and snow cost nothing extra.
	if v == DIFFICULT and WT.ice_ground(g, mover):
		return 0
	if v == DIFFICULT or (v == WATER and swim_speed(mover) <= 0):  # a swimmer isn't slowed by water
		return 1
	return 0

## The ground byte under `p` (MapGenerator's ground codes: snow, ice, sand...), or -1 where the map has none.
func ground_at(p: Vector2i) -> int:
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	var i: int = p.y * int(s.w) + p.x
	if i < 0 or i >= g.size():
		return -1
	return g[i]

func is_difficult(p: Vector2i, mover: Dictionary = {}) -> bool:
	var v = cell(p)
	var g: int = difficult_ground(v, ground_at(p) if v == DIFFICULT else -1, mover)
	if g != 0:
		return g > 0
	for z in s.zones:
		if z.data.get("difficult", false) and p in z.cells:
			return true
	# Auras that make the ground around their bearer hard going for others (Warding Wind,
	# Investiture of Ice); "enemies_only" spares the bearer's allies.
	for o in all_combatants():
		if not alive(o) or o.get("id", "") == mover.get("id", "") or in_rope(o):
			continue
		for e in o.effects:
			var a: Dictionary = e.get("aura", {})
			if a.is_empty() or not a.get("difficult", false):
				continue
			if a.get("enemies_only", false) and not mover.is_empty() and not hostile(o, mover):
				continue
			for q in occupied_cells(o):
				if cheb(q, p) * 5 <= int(a.get("radius", 10)):
					return true
	return false

## Zones on cell `p` whose data sets `key` (obscure, silence, reveal...).
func zone_flag_at(p: Vector2i, key: String) -> Dictionary:
	for z in s.zones:
		if z.data.get(key, false) and p in z.cells:
			# Antimagic Field: the part of a spell's area inside the sphere is suppressed (PHB p.213).
			if amf_on() and amf_zone(z) and cell_in_antimagic(p):
				continue
			return z
	return {}

# ================================================================ Antimagic Field (PHB p.213; combat test chat 14)
# s.amf lists the casters holding an Antimagic Field: a 10-ft-radius sphere centred on each, moving with it. While one
# is up, the effect readers (has_tag, has_cond, is_incapacitated, mod_sum, mod_any, mod_list, auras, zones) leave out
# the magic on a creature inside a sphere: a spell's effect, a magic item's. It is suppressed, not ended: its time
# still runs. CombatEngine does the rest: no spells cast in or into a sphere, magic weapons, armor and rings mundane
# there (amf_base, the character's numbers with every magic item asleep), summons winking out, teleports failing.

const AMF_RADIUS := 10
var _amf_busy := false

## True while any Antimagic Field is up (a fast way out for the readers).
func amf_on() -> bool:
	return s.has("amf") and s.amf is Array and not s.amf.is_empty()

## Whether creature `o` is inside an Antimagic Field (its caster stands in its own).
func in_antimagic(o: Dictionary) -> bool:
	if _amf_busy or not amf_on() or o.is_empty() or not o.has("pos"):
		return false
	_amf_busy = true
	var hit := false
	for id in s.amf:
		var src: Dictionary = C(str(id))
		if src.is_empty() or not src.has("pos") or src.get("dead", false) or src.get("death", {}).get("dead", false):
			continue
		# A beholder's central eye makes a cone instead, and the beholder itself isn't in it.
		if src.has("amf_cone"):
			if str(src.id) != str(o.get("id", "")) and same_space(src, o):
				var cone: Array = amf_cone_cells(src)
				if occupied_cells(o).any(func(q): return q in cone):
					hit = true
					break
			continue
		if str(src.id) == str(o.get("id", "")) or (same_space(src, o) and dist(src, o) <= AMF_RADIUS):
			hit = true
			break
	_amf_busy = false
	return hit

## Whether square `p` (on the ground) is inside an Antimagic Field.
func cell_in_antimagic(p: Vector2i) -> bool:
	if _amf_busy or not amf_on():
		return false
	_amf_busy = true
	var hit := false
	for id in s.amf:
		var src: Dictionary = C(str(id))
		if src.is_empty() or not src.has("pos") or src.get("dead", false) or src.get("death", {}).get("dead", false) or rope_space(src) != "":
			continue
		if (p in amf_cone_cells(src)) if src.has("amf_cone") else dist_to_cell(src, p) <= AMF_RADIUS:
			hit = true
			break
	_amf_busy = false
	return hit

## The squares of a beholder's antimagic cone: c.amf_cone is the square it looks toward, relative to its own.
func amf_cone_cells(src: Dictionary) -> Array:
	var aim: Vector2i = src.pos + Vector2i(int(src.amf_cone[0]), int(src.amf_cone[1]))
	return area_cells(src, {"shape": "cone", "size": 150}, aim, true)

## Whether effect `e` is magic an Antimagic Field suppresses: a spell's (the field itself aside), a magic item's, or
## one marked magical. A creature sent off the plane (Banishment, Maze) isn't in the sphere, so that effect stays.
func amf_magic(e: Dictionary) -> bool:
	if str(e.get("tag", "")) in ["antimagic_field", "amf_wink"] or str(e.get("pocket", "")) != "" or str(e.get("cond", "")) == "banished":
		return false
	if e.get("magic", false) or str(e.get("item", "")) != "" or str(e.get("item_uid", "")) != "":
		return true
	var sp: String = str(e.get("spell", ""))
	return sp != "" and not Data.spell(sp).is_empty()

## A spell's zone (or a magical one): an Antimagic Field suppresses the part of it inside a sphere.
func amf_zone(z: Dictionary) -> bool:
	var sp: String = str(z.get("spell", ""))
	return (sp != "" and not Data.spell(sp).is_empty()) or z.get("data", {}).get("magic", false)

## True when any cell `c` occupies lies in a zone with data `key`.
func in_zone_flag(c: Dictionary, key: String) -> bool:
	if c.is_empty() or not c.has("pos"):
		return false
	for p in occupied_cells(c):
		if not zone_flag_at(p, key).is_empty():
			return true
	return false

## Heavily obscured (Darkness, Fog Cloud, Sleet Storm...): `o` can't see `t` if either stands in such
## a zone, unless blindsight (or, for magical darkness, truesight / Devil's Sight) cuts through it.
func obscured_between(o: Dictionary, t: Dictionary) -> bool:
	if not in_zone_flag(o, "obscure") and not in_zone_flag(t, "obscure"):
		return false
	var d: int = dist(o, t) if o.has("pos") and t.has("pos") else 0
	# Blindsight, truesight and Devil's Sight only reach so far (MM p.8-9, PHB p.110).
	if _has_sense(o, "blindsight") and d <= Lighting.sense_ft(o, "blindsight"):
		return false
	var dark: bool = false
	for c in [o, t]:
		for p in occupied_cells(c):
			var z = zone_flag_at(p, "obscure")
			if not z.is_empty() and str(z.data.obscure) == "darkness":
				dark = true
	if dark and ((_has_sense(o, "truesight") and d <= truesight_ft(o)) or (Lighting.devils_sight(o) and d <= 120)):
		return false
	return true

## The mount `c` is riding ({} if it isn't riding, or the mount has gone). The link is kept on both sides:
## rider.mount = the mount's id, mount.rider = the rider's id (see "companions & mounts" in CombatEngine).
func mount_of(c: Dictionary) -> Dictionary:
	var mid: String = str(c.get("mount", ""))
	if mid == "":
		return {}
	var m: Dictionary = s.combatants.get(mid, {})
	if m.is_empty() or str(m.get("rider", "")) != str(c.get("id", "")) or m.get("dead", false):
		return {}
	return m

## The creature riding `m` ({} if nobody is).
func rider_of(m: Dictionary) -> Dictionary:
	var rid: String = str(m.get("rider", ""))
	if rid == "":
		return {}
	var r: Dictionary = s.combatants.get(rid, {})
	if r.is_empty() or str(r.get("mount", "")) != str(m.get("id", "")) or r.get("dead", false):
		return {}
	return r

## The squares `c` stands in (at `at` instead of where it is, when given). A creature too big for the spot is
## squeezing (see squeezed) and takes up a space one size smaller.
func occupied_cells(c: Dictionary, at = null) -> Array:
	var p: Vector2i = c.pos if at == null else at
	var sz: int = foot_sz(c)
	if sz > 1 and _walled(p, sz):
		sz -= 1
	return square_cells(p, sz)

## Side of a creature's full space in squares (its own size, or its form's).
func own_sz(c: Dictionary) -> int:
	return int(c.get("form", {}).get("sz", c.sz)) if not c.get("form", {}).is_empty() else int(c.sz)

## Side of the space `c` takes up when it has room. A rider shares its mount's space (PHB p.198): reach, range
## and areas are measured from the whole of it. The rider's `pos` is kept on the mount's.
func foot_sz(c: Dictionary) -> int:
	var sz: int = own_sz(c)
	if c.has("mount"):
		var m: Dictionary = mount_of(c)
		if not m.is_empty():
			sz = maxi(sz, own_sz(m))
	return sz

## The sz x sz squares whose corner is `p`.
func square_cells(p: Vector2i, sz: int) -> Array:
	var out: Array = []
	for dx in sz:
		for dy in sz:
			out.append(p + Vector2i(dx, dy))
	return out

## Whether a wall (or the map's edge) cuts into the sz x sz space at `p`.
func _walled(p: Vector2i, sz: int) -> bool:
	if not in_bounds(p):
		return false
	for dx in sz:
		for dy in sz:
			if cell(p + Vector2i(dx, dy)) == WALL:
				return true
	return false

## Squeezing into a smaller space (PHB p.192): a creature can squeeze through a space big enough for one a size
## smaller, so a Large horse fits a 5-ft doorway. There, each foot costs an extra foot, it has disadvantage on
## attack rolls and Dexterity saves, and attacks against it have advantage. Nothing is stored: a creature is
## squeezing whenever walls cut into its full space. A rider isn't squeezing just because its mount is.
func squeezed(c: Dictionary, at = null) -> bool:
	if c.is_empty() or not c.has("pos"):
		return false
	var sz: int = own_sz(c)
	return sz > 1 and _walled(c.pos if at == null else at, sz)

func creature_at(p: Vector2i, exclude := "") -> Dictionary:
	for c in all_combatants():
		# Creatures up in a Rope Trick space aren't on the map. A rider is in its mount's space: the mount is
		# the creature standing there.
		if c.id == exclude or not alive(c) or in_rope(c) or in_maze(c) or (c.has("mount") and not mount_of(c).is_empty()) or swallowed_by(c) != "":
			continue
		if p in occupied_cells(c):
			return c
	return {}

## True while `c` wanders Maze's demiplane (PHB p.260): it isn't on the map, so its space is free until it comes
## back (CombatEngine._effect_gone puts it in the nearest unoccupied space if that one is taken by then).
func in_maze(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if str(e.get("pocket", "")).begins_with("maze"):
			return true
	return false

## The id of the creature that has swallowed c (a giant toad's Swallow: CombatEngine), or "". It is inside it, not on the map.
func swallowed_by(c: Dictionary) -> String:
	for e in c.get("effects", []):
		if e.get("tag", "") == "swallowed":
			return str(e.get("src", ""))
	return ""

func cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

## Distance in feet between two creatures (closest occupied cells, 5e diagonal = 5 ft). Height counts the same
## way (PHB p.191, flying): a creature 15 ft up is 15 ft from a Medium one standing under it.
## dist(a, b) <= ft, quicker: creatures whose footprints (foot_sz squares from pos) lie farther apart than that are
## ruled out before dist() looks closer (no square of one is nearer to a square of the other than the gap).
func within(a: Dictionary, b: Dictionary, ft: int) -> bool:
	if a.has("pos") and b.has("pos"):
		var pa: Vector2i = a.pos
		var pb: Vector2i = b.pos
		var sa: int = foot_sz(a)
		var sb: int = foot_sz(b)
		var gx: int = maxi(pb.x - (pa.x + sa - 1), pa.x - (pb.x + sb - 1))
		var gy: int = maxi(pb.y - (pa.y + sa - 1), pa.y - (pb.y + sb - 1))
		if maxi(gx, gy) * 5 > ft:
			return false
		return _dist_sz(a, b, sa, sb) <= ft
	return dist(a, b) <= ft

func dist(a: Dictionary, b: Dictionary) -> int:
	return _dist_sz(a, b, foot_sz(a), foot_sz(b))

## dist, given each one's foot_sz. Both spaces are full squares (occupied_cells: a squeezing creature's one size
## smaller), so the closest two cells are as far apart across as the gap between the squares, and as far down:
## the larger of the two gaps, worked out directly rather than over every pair of cells.
func _dist_sz(a: Dictionary, b: Dictionary, sa: int, sb: int) -> int:
	var pa: Vector2i = a.pos
	var pb: Vector2i = b.pos
	if sa > 1 and _walled(pa, sa):
		sa -= 1
	if sb > 1 and _walled(pb, sb):
		sb -= 1
	var best := 9999
	if sa > 0 and sb > 0:
		best = maxi(0, maxi(maxi(pb.x - (pa.x + sa - 1), pa.x - (pb.x + sb - 1)), maxi(pb.y - (pa.y + sa - 1), pa.y - (pb.y + sb - 1))))
	if memo_check:
		# Tests: the same as the closest pair over every cell of both spaces.
		var slow := 9999
		for p in occupied_cells(a):
			for q in occupied_cells(b):
				slow = mini(slow, cheb(p, q))
		memo_verify("distance", best, slow)
	return maxi(best * 5, z_ft(a, b))

## Feet from creature a to square p (a square on the ground, or `pz` feet up).
func dist_to_cell(a: Dictionary, p: Vector2i, pz := 0) -> int:
	var best = 9999
	for q in occupied_cells(a):
		best = mini(best, cheb(p, q))
	return maxi(best * 5, _z_gap(alt(a), height_ft(a), pz, 5))

# ================================================================ altitude
# Flying creatures move up and down as well as across (PHB p.191). `c.alt` is how many feet above the ground the
# bottom of its space is (0 or missing = on the ground). Height is counted the grid way, like the diagonals: a
# creature 10 ft up is 10 ft from a Medium creature below it, so a 5-ft reach can't touch it. Spaces stay one
# creature per square: a flier may pass over others but can't stop above them.

## Feet above the ground. A rider is as high as its mount.
func alt(c: Dictionary) -> int:
	if c.has("mount"):
		var m: Dictionary = mount_of(c)
		if not m.is_empty():
			return int(m.get("alt", 0))
	return int(c.get("alt", 0))

## How tall a creature's space is: 5 ft for Medium and smaller, 10 ft for Large, and so on.
func height_ft(c: Dictionary) -> int:
	return maxi(1, int(sqrt(occupied_cells(c).size()))) * 5

## Vertical feet between two spaces: 0 when they overlap in height, else the gap plus 5 (stacked spaces = 5 ft).
static func _z_gap(a0: int, ah: int, b0: int, bh: int) -> int:
	if a0 >= b0 + bh:
		return a0 - b0 - bh + 5
	if b0 >= a0 + ah:
		return b0 - a0 - ah + 5
	return 0

## Vertical distance between creatures a and b (a_alt: as if a were that high instead).
func z_ft(a: Dictionary, b: Dictionary, a_alt := -1) -> int:
	var za: int = alt(a) if a_alt < 0 else a_alt
	var zb: int = alt(b)
	if za == 0 and zb == 0:
		return 0
	return _z_gap(za, height_ft(a), zb, height_ft(b))

## Highest a creature may fly: no limit worth tracking outdoors, a 20-ft ceiling underground and indoors.
const ALT_MAX_OPEN := 500
const ALT_MAX_COVERED := 15

func alt_max() -> int:
	return ALT_MAX_COVERED if str(s.get("theme", "")) in COVERED_THEMES else ALT_MAX_OPEN

## Whether two creatures' spaces are apart in height (a flier passing over a creature's head).
func z_apart(a: Dictionary, b: Dictionary) -> bool:
	return z_ft(a, b) > 0

## Spheres and cylinders aimed at a point start at a grid intersection (DMG p.251, "Areas of Effect"): the target
## cell then names the intersection at its top-left corner, and a radius of r squares covers 2r x 2r squares.
## Areas marked "at": "square" (Flaming Sphere, bursts around a creature or object) stay centred on one square.
static func corner_area(area: Dictionary, from_self := false) -> bool:
	return not from_self and str(area.get("shape", "")) in ["sphere", "cylinder"] and str(area.get("at", "")) != "square" and int(area.get("size", 0)) >= 5

## The area an aimed action places: its own, or for moving a zone (Dawn, Whirlwind) the spell's area.
static func aim_area(a: Dictionary) -> Dictionary:
	var area: Dictionary = a.get("area", {})
	return area if not area.is_empty() else a.get("zone_area", {})

## The four squares that touch intersection p (the top-left corner of square p).
static func corner_squares(p: Vector2i) -> Array:
	return [p, p - Vector2i(1, 0), p - Vector2i(0, 1), p - Vector2i(1, 1)]

## Feet from creature a to a point target: a corner is as near as the nearest square touching it.
func dist_to_point(a: Dictionary, p: Vector2i, area: Dictionary, from_self := false) -> int:
	if not corner_area(area, from_self):
		# Aimed at a flier: the point is up where it is.
		var t: Dictionary = creature_at(p)
		return dist_to_cell(a, p, 0 if t.is_empty() else alt(t))
	var best := 9999
	for q in corner_squares(p):
		best = mini(best, dist_to_cell(a, q))
	return best

## Line of sight from square `from` to a point target (a corner is seen when any open square touching it is).
func los_to_point(from: Vector2i, p: Vector2i, area: Dictionary, from_self := false) -> bool:
	if not corner_area(area, from_self):
		return los_cells(from, p)
	for q in corner_squares(p):
		if in_bounds(q) and not blocks_sight(q) and los_cells(from, q):
			return true
	return false

## Line of effect from an exact map point (a grid intersection) to the centre of square b; walls block.
func los_from_point(pa: Vector2, b: Vector2i) -> bool:
	var pb = Vector2(b) + Vector2(0.5, 0.5)
	var steps = int(ceil(pa.distance_to(pb) * 3.0))
	for i in range(1, steps):
		var p = pa.lerp(pb, float(i) / steps)
		var cp = Vector2i(floori(p.x), floori(p.y))
		if cp != b and blocks_sight(cp):
			return false
	return true

func center_of(c: Dictionary) -> Vector2:
	var sz = occupied_cells(c).size()
	var side = int(sqrt(sz))
	return Vector2(c.pos) + Vector2(side, side) * 0.5

## Line of sight between cell centres; walls block.
func los_cells(a: Vector2i, b: Vector2i) -> bool:
	if s.get("cage_on", false) and not see_through_cage and cage_blocks_line(a, b):
		return false
	var pa = Vector2(a) + Vector2(0.5, 0.5)
	var pb = Vector2(b) + Vector2(0.5, 0.5)
	var steps = int(ceil(pa.distance_to(pb) * 3.0))
	# No Wall of Force or opaque zone switched on (force_on / opaque_on): a square blocks sight just when it is a
	# wall or off the map, so the cells are read straight from the map (the same samples as below).
	if not s.get("force_on", false) and not s.get("opaque_on", false):
		var w: int = s.w
		var h: int = s.h
		var cells: PackedByteArray = s.cells
		for i in range(1, steps):
			var p = pa.lerp(pb, float(i) / steps)
			var cp = Vector2i(floori(p.x), floori(p.y))
			if cp != a and cp != b and (cp.x < 0 or cp.y < 0 or cp.x >= w or cp.y >= h or cells[cp.y * w + cp.x] == WALL):
				return false
		return true
	for i in range(1, steps):
		var p = pa.lerp(pb, float(i) / steps)
		var cp = Vector2i(floori(p.x), floori(p.y))
		if cp != a and cp != b and blocks_sight(cp):
			return false
	return true

## Set while a sight-only check runs: a Forcecage is invisible, so a caster inside sees out (Misty Step).
var see_through_cage := false

## Forcecage (PHB p.243): a box's solid walls stop every line in or out, and any line passing through it. s.cage_on is
## set when one goes up and cleared here once none is left. (A cage of bars stops no line.)
func cage_blocks_line(a: Vector2i, b: Vector2i) -> bool:
	var any := false
	for z in s.get("zones", []):
		var kind: String = str(z.get("data", {}).get("forcecage", ""))
		if kind == "":
			continue
		any = true
		if kind != "box":
			continue
		var ia: bool = a in z.cells
		var ib: bool = b in z.cells
		if ia != ib:
			return true
		if ia:
			continue
		var pa = Vector2(a) + Vector2(0.5, 0.5)
		var pb = Vector2(b) + Vector2(0.5, 0.5)
		var steps = int(ceil(pa.distance_to(pb) * 3.0))
		for i in range(1, steps):
			var p = pa.lerp(pb, float(i) / steps)
			if Vector2i(floori(p.x), floori(p.y)) in z.cells:
				return true
	if not any:
		s.cage_on = false
	return false

## Cover a zone gives (Blade Barrier: zone data "cover", 5 = three-quarters) to `t` against a line from map point pa
## (in squares), when the line passes through the zone's squares (not those of the attacker or the target).
func zone_cover(pa: Vector2, t: Dictionary, skip: Array) -> int:
	var best := 0
	var tc: Array = occupied_cells(t)
	for z in s.get("zones", []):
		var cv: int = int(z.get("data", {}).get("cover", 0))
		if cv <= best:
			continue
		var pb: Vector2 = center_of(t)
		var steps = int(ceil(pa.distance_to(pb) * 3.0))
		for i in range(1, steps):
			var p = pa.lerp(pb, float(i) / steps)
			var cp := Vector2i(floori(p.x), floori(p.y))
			if cp in tc or cp in skip:
				continue
			if cp in z.cells:
				best = cv
				break
	return best

func los(a: Dictionary, b: Dictionary) -> bool:
	if not same_space(a, b):
		return false
	# Armory chat 29: a creature in a siege tower has total cover from outside it.
	if int(s.get("siege_towers", 0)) > 0 and a.has("pos") and MapObjects.SIEGE.tower_hides(self, a.pos, b):
		return false
	for p in occupied_cells(a):
		for q in occupied_cells(b):
			if los_cells(p, q):
				return true
	return false

## Rope Trick: the id of the caster whose extradimensional space `c` is hiding in, or "" when
## it's out in the world. Nothing passes between the space and the outside: no attacks, no
## spells, no sight lines, no areas, zones or auras. Creatures do: the entrance stays open for
## the spell's duration (see s.ropes and enter_rope / exit_rope in CombatEngine).
func rope_space(c: Dictionary) -> String:
	for e in c.get("effects", []):
		if e.get("tag", "") == "rope_trick":
			return str(e.get("src", "rope"))
		# Other sealed-off spaces work the same way (Maze's demiplane, Otiluke's Resilient Sphere, Blink).
		if str(e.get("pocket", "")) != "":
			return str(e.pocket)
	return ""

func same_space(a: Dictionary, b: Dictionary) -> bool:
	return rope_space(a) == rope_space(b)

## True while `c` is up in a Rope Trick space. Its `pos` is then the rope's cell, but it isn't
## standing there: it takes up no room on the map.
func in_rope(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if e.get("tag", "") == "rope_trick":
			return true
	return false

## s.ropes holds the open Rope Tricks: {id, src (caster id), team, pos (cell the rope hangs over),
## rounds, name}. One per caster.
func ropes() -> Array:
	if not s.has("ropes"):
		s.ropes = []
	return s.ropes

func rope_of(src_id: String) -> Dictionary:
	for r in ropes():
		if str(r.get("src", "")) == src_id:
			return r
	return {}

## Everyone currently inside the Rope Trick space that `src_id` cast.
func rope_occupants(src_id: String) -> Array:
	return all_combatants().filter(func(o): return in_rope(o) and rope_space(o) == src_id)

# ================================================================ area shapes

func area_cells(origin_c: Dictionary, area: Dictionary, target_cell: Vector2i, from_self: bool) -> Array:
	var shape: String = area.get("shape", "sphere")
	var size_ft = int(area.get("size", 5))
	var out: Array = []
	var origin: Vector2 = center_of(origin_c)
	var tc = Vector2(target_cell) + Vector2(0.5, 0.5)
	match shape:
		"sphere", "cylinder":
			# The grid counts every diagonal as 5 ft (PHB p.192), so a radius is measured the way movement and
			# range are: a sphere or cylinder covers every square within its radius of the centre, a square.
			# Aimed at a point it starts at the intersection on target_cell's top-left corner: 2r x 2r squares.
			var r: int = size_ft / 5
			var hi: int = r - 1 if corner_area(area, from_self) else r
			for x in range(target_cell.x - r, target_cell.x + hi + 1):
				for y in range(target_cell.y - r, target_cell.y + hi + 1):
					var p = Vector2i(x, y)
					if in_bounds(p):
						out.append(p)
		"cube", "square":
			var n = maxi(1, size_ft / 5)
			var x0: int
			var y0: int
			if from_self:
				var d = Vector2i(signi(target_cell.x - origin_c.pos.x), signi(target_cell.y - origin_c.pos.y))
				if d == Vector2i.ZERO:
					d = Vector2i(1, 0)
				var sz = int(sqrt(occupied_cells(origin_c).size()))
				x0 = origin_c.pos.x + sz if d.x > 0 else (origin_c.pos.x - n if d.x < 0 else origin_c.pos.x - (n - 1) / 2)
				y0 = origin_c.pos.y + sz if d.y > 0 else (origin_c.pos.y - n if d.y < 0 else origin_c.pos.y - (n - 1) / 2)
			else:
				x0 = target_cell.x - (n - 1) / 2
				y0 = target_cell.y - (n - 1) / 2
			for x in range(x0, x0 + n):
				for y in range(y0, y0 + n):
					if in_bounds(Vector2i(x, y)):
						out.append(Vector2i(x, y))
		"cone":
			var length = size_ft / 5.0
			var dir = (tc - origin).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2.RIGHT
			var half_angle = atan(0.5) + 0.02
			# Length counted in squares from the creature's edge, diagonals 5 ft like everything else.
			var edge: float = (sqrt(occupied_cells(origin_c).size()) - 1.0) * 0.5
			for x in range(int(origin.x - length - edge) - 1, int(origin.x + length + edge) + 2):
				for y in range(int(origin.y - length - edge) - 1, int(origin.y + length + edge) + 2):
					var p = Vector2i(x, y)
					if not in_bounds(p) or p in occupied_cells(origin_c):
						continue
					var v = (Vector2(p) + Vector2(0.5, 0.5)) - origin
					if maxf(absf(v.x), absf(v.y)) - edge <= length + 0.01 and absf(v.angle_to(dir)) <= half_angle + (0.45 / maxf(v.length(), 0.5)):
						out.append(p)
		"line":
			var length2 = size_ft / 5.0
			var width = float(area.get("width", 5)) / 5.0
			var dir2 = (tc - origin).normalized()
			if dir2 == Vector2.ZERO:
				dir2 = Vector2.RIGHT
			# A 100-ft line reaches 20 squares whichever way it points (diagonals count 5 ft), from the creature's edge.
			var edge2: float = (sqrt(occupied_cells(origin_c).size()) - 1.0) * 0.5
			var end = origin + dir2 * (length2 + edge2) / maxf(absf(dir2.x), absf(dir2.y))
			for x in range(int(minf(origin.x, end.x)) - 1, int(maxf(origin.x, end.x)) + 2):
				for y in range(int(minf(origin.y, end.y)) - 1, int(maxf(origin.y, end.y)) + 2):
					var p = Vector2i(x, y)
					if not in_bounds(p) or p in occupied_cells(origin_c):
						continue
					var cpt = Vector2(p) + Vector2(0.5, 0.5)
					var closest = Geometry2D.get_closest_point_to_segment(cpt, origin, end)
					if cpt.distance_to(closest) <= width * 0.5 + 0.08:
						out.append(p)
		"wall":
			# A wall centred on the chosen point, running across the caster's line of sight to it
			# (Wall of Fire, Blade Barrier, Tidal Wave). area.width is its thickness (default 5 ft).
			var half_len: float = size_ft / 10.0
			var thick: float = float(area.get("width", 5)) / 5.0
			var los_dir = (tc - origin).normalized()
			if los_dir == Vector2.ZERO:
				los_dir = Vector2.RIGHT
			var along = Vector2(-los_dir.y, los_dir.x)
			# Its length counts squares the grid way too: a 60-ft wall run diagonally still spans 12 squares.
			half_len /= maxf(absf(along.x), absf(along.y))
			var a0 = tc - along * half_len
			var a1 = tc + along * half_len
			var reach_c: int = int(half_len + thick) + 2
			for x in range(target_cell.x - reach_c, target_cell.x + reach_c + 1):
				for y in range(target_cell.y - reach_c, target_cell.y + reach_c + 1):
					var p = Vector2i(x, y)
					if not in_bounds(p):
						continue
					var cpt = Vector2(p) + Vector2(0.5, 0.5)
					var closest = Geometry2D.get_closest_point_to_segment(cpt, a0, a1)
					if cpt.distance_to(closest) <= thick * 0.5 + 0.08:
						out.append(p)
		"ring":
			# A ring-shaped wall centred on the chosen square, size_ft across (Wall of Fire's 20-ft ring, Wall of
			# Force's dome 10 ft in radius): the squares at its edge.
			var rr: int = maxi(1, size_ft / 10)
			for x in range(target_cell.x - rr, target_cell.x + rr + 1):
				for y in range(target_cell.y - rr, target_cell.y + rr + 1):
					var p = Vector2i(x, y)
					if in_bounds(p) and maxi(absi(x - target_cell.x), absi(y - target_cell.y)) == rr:
						out.append(p)
		"emanation", "aura", "radius":
			var r2 = size_ft / 5
			var occ = occupied_cells(origin_c)
			for x in range(origin_c.pos.x - r2, origin_c.pos.x + r2 + int(sqrt(occ.size()))):
				for y in range(origin_c.pos.y - r2, origin_c.pos.y + r2 + int(sqrt(occ.size()))):
					var p = Vector2i(x, y)
					if in_bounds(p) and not p in occ:
						out.append(p)
	# Walls stop areas: drop cells without line of effect from the origin point.
	if corner_area(area, from_self):
		var corner := Vector2(target_cell)
		return out.filter(func(p): return not blocks_sight(p) and los_from_point(corner, p))
	var src_cell = target_cell if (shape in ["sphere", "cylinder", "wall", "ring"] or (shape in ["cube", "square"] and not from_self)) else Vector2i(floori(origin.x), floori(origin.y))
	return out.filter(func(p): return not blocks_sight(p) and los_cells(src_cell, p))

## band: the feet of height the area fills, [low, high) (a creature is in it when its space overlaps). Left out,
## an area on the ground reaches up about half its width (a 20-ft-radius sphere, 20 ft up).
func creatures_in_cells(cells: Array, exclude_id := "", band = null) -> Array:
	var out: Array = []
	var top := -1
	for c in all_combatants():
		# Areas fill the world, not a Rope Trick space hanging above it.
		if c.id == exclude_id or not alive(c) or rope_space(c) != "":
			continue
		var z: int = alt(c)
		if z > 0:
			var lo := -9999
			var hi: int
			if band is Vector2i:
				lo = band.x
				hi = band.y
			else:
				if top < 0:
					top = area_top(cells)
				hi = top
			if z >= hi or z + height_ft(c) <= lo:
				continue
		for p in occupied_cells(c):
			if p in cells:
				out.append(c)
				break
	return out

## How high an area on the ground reaches when nothing says otherwise: half its width, at least one square.
static func area_top(cells: Array) -> int:
	if cells.is_empty():
		return 5
	var x0: int = cells[0].x
	var x1: int = x0
	var y0: int = cells[0].y
	var y1: int = y0
	for p in cells:
		x0 = mini(x0, p.x)
		x1 = maxi(x1, p.x)
		y0 = mini(y0, p.y)
		y1 = maxi(y1, p.y)
	return maxi(5, ceili(maxi(x1 - x0 + 1, y1 - y0 + 1) / 2.0) * 5)

## The height an area fills, [low, high) in feet. Point areas sit on the ground, or up at the flier they were aimed
## at; areas that start from the caster (cones, lines, emanations) start at the caster's height and tilt toward
## a flier they are aimed at.
func area_band(c: Dictionary, area: Dictionary, cell_p: Vector2i, from_self: bool) -> Vector2i:
	var shape: String = str(area.get("shape", "sphere"))
	var size_ft: int = int(area.get("size", 5))
	var t: Dictionary = creature_at(cell_p, str(c.get("id", "")))
	var tz: int = 0 if t.is_empty() else alt(t)
	if not from_self:
		if shape == "cylinder":
			var h: int = int(area.get("height", size_ft))
			return Vector2i(tz, tz + maxi(5, h))
		if shape in ["cube", "square"]:
			return Vector2i(tz - size_ft / 2, tz + maxi(5, size_ft - size_ft / 2))
		return Vector2i(tz - size_ft, tz + size_ft + (0 if corner_area(area, false) else 5))
	var cz: int = alt(c) if c.has("id") else 0
	var spread: int = 0
	match shape:
		"cone":
			spread = size_ft / 2
		"line":
			spread = 0
		_:
			spread = size_ft
	if shape in ["emanation", "aura", "radius"]:
		return Vector2i(cz - spread, cz + height_ft(c) + spread)
	return Vector2i(mini(cz, tz) - spread, maxi(cz, tz) + 5 + spread)

# ================================================================ effects

func effects_named(c: Dictionary, tag: String) -> Array:
	return c.effects.filter(func(e): return e.get("tag", "") == tag)

func has_tag(c: Dictionary, tag: String) -> bool:
	# (Whether an Antimagic Field holds it is asked once an effect matches: most creatures have none.)
	var off = null
	for e in c.effects:
		if e.get("tag", "") == tag:
			if off == null:
				off = amf_on() and in_antimagic(c)
			# Antimagic Field: a spell's effect that does something (a condition, a bonus) is suppressed; a bare
			# marker (which spell is up, which summons belong to it) stays readable.
			if off and amf_magic(e) and (str(e.get("cond", "")) != "" or not e.get("mods", {}).is_empty()):
				continue
			return true
	return false

func has_cond(c: Dictionary, cond: String) -> bool:
	if c.is_empty():
		return false
	if cond == "unconscious" and c.get("kind", "") == "pc" and c.hp <= 0 and not c.death.dead and not beyond_death(c):
		return true
	if cond == "prone" and has_cond(c, "unconscious") and c.hp <= 0:
		return true
	# Mindless Rage (Berserker 6th): no charm or fear while raging (effects already on it are suspended).
	if (cond == "charmed" or cond == "frightened") and c.get("features", {}).has("mindless_rage") and has_tag(c, "rage"):
		return false
	# Faerie Fire, Branding Smite, Sickening Radiance: the creature can't benefit from being invisible.
	if cond == "invisible" and (mod_any(c, "no_invisible") or in_zone_flag(c, "reveal")):
		return false
	# (Whether an Antimagic Field holds it is asked once an effect matches: most creatures have none.)
	var off = null
	for e in c.get("effects", []):
		# A grapple that also restrains while it lasts (a giant toad's or crocodile's bite, a constrictor's coils).
		if e.get("cond", "") == cond or (cond == "restrained" and e.get("restrains", false)):
			if off == null:
				off = amf_on() and in_antimagic(c)
			# Antimagic Field (PHB p.213): a spell's condition on a creature inside the sphere is suppressed.
			if off and amf_magic(e):
				continue
			# Aura of Courage / Aura of Devotion: fear or charm already on a creature is suppressed while it
			# stands in the aura of a conscious paladin.
			if cond == "frightened" and _aura_of_courage(c):
				return false
			if cond == "charmed" and _aura_of_devotion(c):
				return false
			return true
	return false

func is_incapacitated(c: Dictionary) -> bool:
	if c.hp <= 0 and c.get("kind", "") == "pc" and not beyond_death(c):
		return true
	var off: bool = amf_on() and in_antimagic(c)
	for e in c.effects:
		if off and amf_magic(e):
			continue
		if e.get("cond", "") in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified", "banished"]:
			return true
		# Stone Rune's trance: charmed and incapacitated together.
		if e.get("incap", false):
			return true
	return false

## Bonuses and penalties that the same spell from two casters doesn't give twice (PHB p.205: only the most potent
## counts, and of equals the most recent). Other mods can belong to their caster (Hex), so they are left alone.
const SAME_SPELL_ONCE := ["attack_dice", "attack_penalty_dice", "save_dice", "save_penalty_dice", "check_dice", "ac", "speed"]

## Whether effect `e` on `c` gives no `key` because another casting of the same spell already does.
func _outdone(c: Dictionary, e: Dictionary, key: String) -> bool:
	var sp: String = str(e.get("spell", ""))
	if sp == "" or not key in SAME_SPELL_ONCE:
		return false
	var later := false
	for o in c.effects:
		if is_same(o, e):
			later = true
			continue
		if str(o.get("spell", "")) != sp or str(o.get("name", "")) != str(e.get("name", "")) or str(o.get("src", "")) == str(e.get("src", "")) or not o.get("mods", {}).has(key):
			continue
		var mine: int = int(e.get("upl", 0))
		var theirs: int = int(o.get("upl", 0))
		if theirs > mine or (theirs == mine and later):
			return true
	return false

func mod_sum(c: Dictionary, key: String) -> float:
	var t = 0.0
	var off: bool = amf_on() and in_antimagic(c)
	for e in c.effects:
		if off and amf_magic(e):
			continue
		var m: Dictionary = e.get("mods", {})
		if m.has(key) and (m[key] is int or m[key] is float) and not _outdone(c, e, key):
			t += float(m[key])
	return t

func mod_any(c: Dictionary, key: String) -> bool:
	var off: bool = amf_on() and in_antimagic(c)
	for e in c.effects:
		if e.get("mods", {}).get(key, false):
			if off and amf_magic(e):
				continue
			return true
	return false

func mod_list(c: Dictionary, key: String) -> Array:
	var out: Array = []
	var off: bool = amf_on() and in_antimagic(c)
	for e in c.effects:
		if off and amf_magic(e):
			continue
		var m: Dictionary = e.get("mods", {})
		if m.has(key) and not _outdone(c, e, key):
			out.append(m[key])
	# Purity of Spirit (Oath of Devotion 15th): always under the effects of Protection from Evil and Good.
	if key in PURITY_MODS and c.get("features", {}).has("purity_of_spirit"):
		out.append(PURITY_MODS[key])
	return out

const PFEG_TYPES := ["aberration", "celestial", "elemental", "fey", "fiend", "undead"]
const PURITY_MODS := {"grants_disadvantage_vs": PFEG_TYPES, "cond_immune_vs": {"types": PFEG_TYPES, "conds": ["charmed", "frightened"]}}

func add_effect(t: Dictionary, e: Dictionary) -> Dictionary:
	var cond: String = e.get("cond", "")
	# Ring of Free Action: magic can neither slow nor paralyze or restrain the wearer.
	if t.get("tags", {}).has("free_action") and (e.get("spell", "") != "" or e.get("magic", false) or str(e.get("name", "")).contains("(Rod")):
		var m0: Dictionary = e.get("mods", {})
		if cond in ["paralyzed", "restrained"] or (m0.has("speed") and float(m0.speed) < 0) or (m0.has("speed_mult") and float(m0.speed_mult) < 1.0):
			log_line("%s's Ring of Free Action shrugs the magic off." % nm(t))
			return {}
	if cond != "" and (cond in t.get("cond_immune", []) or _effect_cond_immune(t, cond)):
		log_line("%s is immune to being %s." % [nm(t), cond])
		return {}
	# A petrified creature is immune to poison (PHB p.291).
	if cond == "poisoned" and has_cond(t, "petrified"):
		log_line("%s is stone: it can't be poisoned." % nm(t))
		return {}
	if cond == "frightened" and _aura_of_courage(t):
		log_line("%s is protected from fear by an Aura of Courage." % nm(t))
		return {}
	if cond == "frightened" and has_tag(t, "heroism"):
		return {}
	if cond == "charmed" and _aura_of_devotion(t):
		log_line("%s is protected from charm by an Aura of Devotion." % nm(t))
		return {}
	# Divine Health (paladin 3rd): immune to disease (Contagion).
	if e.get("disease", false) and (t.get("features", {}).has("divine_health") or t.get("disease_immune", false) or t.get("tags", {}).has("disease_immunity")):
		log_line("%s is immune to disease." % nm(t))
		return {}
	# Protection from Evil and Good: no charm or fear from the listed creature types.
	if cond != "":
		var from = C(str(e.get("src", "")))
		for v in mod_list(t, "cond_immune_vs"):
			if v is Dictionary and cond in v.get("conds", []) and str(from.get("type", "")) in v.get("types", []):
				log_line("%s is protected from being %s." % [nm(t), cond])
				return {}
	var exh_level: bool = float(e.get("mods", {}).get("exhaustion", 0)) > 0
	if exh_level and "exhaustion" in t.get("cond_immune", []):
		log_line("%s is immune to exhaustion." % nm(t))
		return {}
	# Knocked prone in the saddle, or a mount knocked prone under its rider (PHB p.198): see CombatEngine.
	if cond == "prone" and (t.has("mount") or t.has("rider")) and has_method("_mounted_prone") and not call("_mounted_prone", t):
		return {}
	if not e.has("eid"):
		e.eid = new_id("e")
	if not e.has("mods"):
		e.mods = {}
	# Same named effect from the same source refreshes instead of stacking. Exhaustion levels
	# are one effect each and do stack.
	if not exh_level:
		for old in t.effects.duplicate():
			if old.get("name", "") == e.get("name", "") and old.get("src", "") == e.get("src", "") and e.get("name", "") != "":
				t.effects.erase(old)
	t.effects.append(e)
	if exh_level:
		_apply_exhaustion(t)
	# Levitate (PHB): the creature rises up to 20 ft and hangs there; it floats down when the effect ends.
	if int(e.get("rise", 0)) > 0 and t.has("pos") and not t.has("mount"):
		var up: int = maxi(int(t.get("alt", 0)), mini(int(e.rise), alt_max()))
		if up > int(t.get("alt", 0)):
			t.alt = up
			t.lev_alt = true
			log_line("  %s rises %d ft into the air." % [nm(t), up])
	# An incapacitated creature loses concentration (stunned, paralysed, asleep, banished...).
	if (cond in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified", "banished"] or e.get("incap", false)) and not t.get("conc", {}).is_empty() \
			and not (e.get("src", "") == t.id and e.get("spell", "") == t.conc.get("spell", "")):
		log_line("  %s is incapacitated and loses concentration." % nm(t))
		end_concentration(t, true)
	# A creature that goes unconscious falls prone, and is still prone when it wakes (PHB p.292).
	if cond == "unconscious" and not t.effects.any(func(x): return x.get("cond", "") == "prone"):
		add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 9999, "tick_cid": "none"})
	# A grapple ends when the grappler is incapacitated (PHB p.290).
	if (cond in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified"] or e.get("incap", false)) and has_method("release_broken_grapples"):
		call("release_broken_grapples")
	if e.get("tag", "") == "dominated":
		refresh_teams()
	if cond == "prone":
		float_text(t.id, "Prone", "#e0c060")
	elif cond != "":
		float_text(t.id, cond.capitalize(), "#e0a0ff")
	return e

## Condition immunity granted by an effect (Freedom of Movement: "cond_immune": [...]).
func _effect_cond_immune(t: Dictionary, cond: String) -> bool:
	for v in mod_list(t, "cond_immune"):
		if v is Array and cond in v:
			return true
	return false

func remove_effect(t: Dictionary, eid: String) -> void:
	for e in t.effects.duplicate():
		if e.eid == eid:
			t.effects.erase(e)
			if e.get("form_effect", false):
				end_wild_shape(t)
			_effect_gone(t, e)

func remove_effects_where(t: Dictionary, pred: Callable) -> void:
	for e in t.effects.duplicate():
		if pred.call(e):
			t.effects.erase(e)
			_effect_gone(t, e)

## Hook: effect `e` has just come off `o` (ended, removed, its spell's concentration lost). Haste's lethargy.
func _effect_gone(_o: Dictionary, _e: Dictionary) -> void:
	pass

## Whether `src` is the maker of effect `e` or one of its companions.
func _from_side_of(e: Dictionary, src: Dictionary) -> bool:
	if src.is_empty():
		return false
	var maker: Dictionary = C(str(e.get("src", "")))
	return str(src.get("id", "")) == str(e.get("src", "")) or (not maker.is_empty() and not hostile(maker, src))

func end_concentration(c: Dictionary, quiet := false) -> void:
	if c.conc.is_empty():
		return
	var sp: String = c.conc.get("spell", "")
	if not quiet:
		log_line("%s loses concentration on %s." % [nm(c), c.conc.get("name", sp)])
	var held: Dictionary = c.conc
	c.conc = {}
	_on_spell_end(c, sp, held)
	for o in all_combatants():
		for e in o.effects.duplicate():
			if e.get("conc", false) and e.get("src", "") == c.id and e.get("spell", "") == sp:
				o.effects.erase(e)
				if e.get("form_effect", false):
					end_wild_shape(o)
				_effect_gone(o, e)
	s.zones = s.zones.filter(func(z): return not (z.get("conc", false) and z.src == c.id and z.spell == sp))
	_end_conc_summons(c, sp)
	refresh_teams()

## Hook for spells that do something when they end (Delayed Blast Fireball detonates). `held` is the
## caster's concentration record at the moment it ended ({} for spells without concentration).
func _on_spell_end(_c: Dictionary, _sp: String, _held: Dictionary) -> void:
	pass

## Dominated creatures fight for whoever dominates them: their team follows the "dominated" effect
## and goes back to their own side when it ends.
func refresh_teams() -> void:
	for o in all_combatants():
		var boss: String = ""
		for e in o.get("effects", []):
			if e.get("tag", "") == "dominated":
				var src = C(str(e.get("src", "")))
				if not src.is_empty() and alive(src):
					boss = src.get("base_team", src.team)
		if boss != "":
			if not o.has("base_team"):
				o.base_team = o.team
			if o.team != boss:
				o.team = boss
				log_line("  %s now fights for the other side." % nm(o))
		elif o.has("base_team"):
			if o.team != o.base_team:
				o.team = o.base_team
				log_line("  %s is no longer dominated." % nm(o))
			o.erase("base_team")

## Creatures a concentration spell keeps in being (Animate Objects) are gone when it ends.
func _end_conc_summons(c: Dictionary, sp: String) -> void:
	for o in all_combatants():
		if o.get("conc_summon", "") == c.id + ":" + sp and not o.dead:
			if WM.break_free(self, o):
				continue   # an item-called elemental breaks free and turns on its summoner (armory chat 13)
			if o.get("vanishes", false) and has_method("_summon_expires"):
				call("_summon_expires", o)
				continue
			o.dead = true
			drop_held_stones(o)
			log_line("  %s falls lifeless." % nm(o))

# ---------------------------------------------------------------- items on the ground
# s.items holds loose objects lying on the map: {id, kind, pos, name, src, ...}. Magic stones are the
# only kind so far; one carried by a creature is a "magic_stone" effect on it instead (see Magic Stone).

func ground_items() -> Array:
	if not s.has("items"):
		s.items = []
	return s.items

## Magic stones lying in cell `p`.
func stones_at(p: Vector2i) -> Array:
	return ground_items().filter(func(it): return it.get("kind", "") == "magic_stone" and it.pos == p)

## Put one magic stone carried in effect `e` down in cell `p` (the effect loses a use).
func put_stone_down(holder: Dictionary, e: Dictionary, p: Vector2i) -> void:
	ground_items().append({"id": new_id("i"), "kind": "magic_stone", "name": "Magic Stone", "pos": p, "src": e.get("src", ""),
		"spell": e.get("spell", "magic_stone"), "attack": int(e.attack), "dice": str(e.dice), "rounds": int(e.get("rounds", 10))})
	e.uses = int(e.uses) - 1
	if int(e.uses) <= 0:
		holder.effects.erase(e)

## A creature that dies, falls unconscious or stops existing lets go of the stones it carries.
func drop_held_stones(o: Dictionary) -> void:
	for e in o.get("effects", []).duplicate():
		if e.get("tag", "") != "magic_stone":
			continue
		var n: int = int(e.uses)
		for i in n:
			put_stone_down(o, e, o.pos)
		log_line("  %s drops %d magic stone%s." % [nm(o), n, "" if n == 1 else "s"])

## Summons made by one casting of a timed, non-concentration spell (Tiny Servant) end together.
func _end_summon_group(group: String) -> void:
	for o in all_combatants():
		if o.get("summon_group", "") == group and not o.dead:
			# A summoned creature leaves (a Phantom Steed fades under its rider first): CombatEngine.
			if not o.get("servant", false) and has_method("_summon_expires"):
				call("_summon_expires", o)
				continue
			o.dead = true
			drop_held_stones(o)
			log_line("  %s goes still, an ordinary object again." % nm(o))

func start_concentration(c: Dictionary, spell_id: String, name: String) -> void:
	if not c.conc.is_empty():
		end_concentration(c)
	c.conc = {"spell": spell_id, "name": name}

## Tick effect durations at the start/end of `cid`'s turn.
func tick_effects(cid: String, when: String) -> void:
	for o in all_combatants():
		for e in o.effects.duplicate():
			if e.get("tick_cid", "") == cid and e.get("tick_on", "start") == when:
				e.rounds = int(e.get("rounds", 1)) - 1
				if e.rounds <= 0:
					o.effects.erase(e)
					if e.get("form_effect", false):
						end_wild_shape(o)
					e.expired = true   # it ran its course (Banishment held for the whole minute)
					_effect_gone(o, e)
					if e.get("conc", false) and not e.get("outlived", false):
						var src = C(e.get("src", ""))
						if not src.is_empty() and src.conc.get("spell", "") == e.get("spell", ""):
							_end_conc_summons(src, str(e.get("spell", "")))
							var held: Dictionary = src.conc
							src.conc = {}
							_on_spell_end(src, str(e.get("spell", "")), held)
					if e.get("tag", "") == "dominated":
						refresh_teams()
					# Wand of Wonder: turning to stone ends with another save (petrified on a failure).
					if e.get("tag", "") == "turning_to_stone" and alive(o):
						WS.stone_tick(self as CombatEngine, o, e)
					# Hurl Through Hell: the creature returns and takes the damage of its trip.
					var oed = e.get("on_end_damage", null)
					if oed is Dictionary and alive(o) and str(o.get("type", "")) != str(oed.get("not_type", "")):
						log_line("%s returns, screaming, from the lower planes." % nm(o))
						apply_damage(o, [{"amount": Dice.roll(str(oed.dice)).total, "type": str(oed.type)}], C(str(e.get("src", ""))), {"magic": true})
					if e.get("summon_group", "") != "":
						_end_summon_group(str(e.summon_group))
					if e.get("name", "") != "":
						log_line("%s: %s ends." % [nm(o), e.name])

## Aura of Courage (paladin 10th): the paladin and friendly creatures within 10 ft (30 ft at 18th) can't be
## frightened while the paladin is conscious.
func _aura_of_courage(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.features.has("aura_of_courage") and aura_awake(p) and (p.id == t.id or dist(p, t) <= paladin_aura(p)):
			return true
	return false

## A paladin's "while you are conscious" auras (PHB p.85, 86: Protection, Courage, Devotion). Conscious is not the
## same as able to act: a stunned or paralyzed paladin still grants them. Asleep, dying, petrified (unaware of its
## surroundings), dead or sent off to another plane, it doesn't.
func aura_awake(p: Dictionary) -> bool:
	if not alive(p) or (int(p.get("hp", 0)) <= 0 and not beyond_death(p)):
		return false
	for e in p.get("effects", []):
		if str(e.get("cond", "")) in ["unconscious", "petrified"]:
			return false
	return true

## Aura of Devotion (Oath of Devotion 7th level): the paladin and friendly creatures within 10 ft
## (30 ft at 18th) can't be charmed while the paladin is conscious.
func _aura_of_devotion(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.features.has("aura_of_devotion") and aura_awake(p) and (p.id == t.id or dist(p, t) <= paladin_aura(p)):
			return true
	return false

func end_wild_shape(c: Dictionary) -> void:
	if c.form.is_empty():
		return
	log_line("%s returns to their normal form." % nm(c))
	c.form = {}
	# Polymorph (PHB p.266) ends when the new form drops to 0 hit points: its caster has nothing left to hold.
	var holders: Array = []
	for e in c.effects:
		if e.get("tag", "") == "wild_shape" and e.get("conc", false) and str(e.get("spell", "")) != "":
			var by: Dictionary = C(str(e.get("src", "")))
			if not by.is_empty() and str(by.get("conc", {}).get("spell", "")) == str(e.spell):
				holders.append(by)
	remove_effects_where(c, func(e): return e.get("tag", "") == "wild_shape")
	for by in holders:
		if str(by.get("conc", {}).get("spell", "")) != "" and not all_combatants().any(func(o): return o.get("effects", []).any(func(e): return e.get("tag", "") == "wild_shape" and str(e.get("src", "")) == str(by.id) and str(e.get("spell", "")) == str(by.conc.spell))):
			end_concentration(by, true)

# ================================================================ derived numbers

func eff_ac(c: Dictionary) -> int:
	var base: int = c.ac
	# Antimagic Field: magic armor, shields, rings and cloaks give nothing inside the sphere.
	if c.get("amf_base", null) is Dictionary and amf_on() and in_antimagic(c):
		base = int(c.amf_base.get("ac", base))
	if not c.form.is_empty():
		base = c.form.ac
	for v in mod_list(c, "set_ac"):
		base = maxi(base, int(v) + (2 if c.get("has_shield", false) else 0))
	# Mage Armor (PHB p.256) does nothing once its target dons armor.
	if not c.get("armored", false):
		for v in mod_list(c, "set_ac_unarmored"):
			base = maxi(base, int(v) + (2 if c.get("has_shield", false) else 0))
	var ac: int = base + int(mod_sum(c, "ac")) + cover_bonus(c)
	# Durable Magic (War Magic 10th): +2 AC while concentrating on a spell.
	if c.get("features", {}).has("durable_magic") and not c.get("conc", {}).is_empty():
		ac += 2
	# Barkskin: AC can't be less than the floor, whatever armor is worn.
	for v in mod_list(c, "min_ac"):
		ac = maxi(ac, int(v))
	return ac

func eff_speed(c: Dictionary) -> int:
	var sp: int = c.speed if c.form.is_empty() else c.form.speed
	if not mod_any(c, "no_fly"):
		sp = maxi(sp, int(mod_sum(c, "fly")))  # the Fly spell's flying speed
		# A creature with wings moves at its flying speed (an owl walks 5 ft but flies 60).
		if c.form.is_empty():
			sp = maxi(sp, int(c.get("fly", 0)))
	# In the water a swimmer moves at its swimming speed (an octopus crawls 5 ft but swims 30).
	if swim_speed(c) > 0 and (water_only(c) or in_water(c)):
		sp = maxi(sp, swim_speed(c))
	sp += int(mod_sum(c, "speed"))
	# Carrying too much (Inventory.encumbrance: the variant rule's -10 / -20 ft; over capacity, 5 ft or none).
	var enc: Dictionary = Inventory.encumbrance_of(s, c) if c.form.is_empty() else {}
	sp += int(enc.get("speed", 0))
	if enc.has("max_speed"):
		sp = mini(sp, int(enc.max_speed))
	var mult = 1.0
	for v in mod_list(c, "speed_mult"):
		mult *= float(v)
	for a in _auras_affecting(c):
		if a.aura.has("speed_mult"):
			mult *= float(a.aura.speed_mult)
	sp = int(sp * mult)
	# Power Word Pain: no faster than 10 ft.
	for v in mod_list(c, "max_speed"):
		sp = mini(sp, int(v))
	# Exhaustion (Sickening Radiance): level 2 halves speed, level 5 drops it to 0.
	var exh: int = exhaustion(c)
	if exh >= 5:
		return 0
	if exh >= 2:
		sp = sp / 2
	for cond in ["grappled", "restrained", "paralyzed", "stunned", "unconscious", "petrified"]:
		if has_cond(c, cond):
			return 0
	# Aura of Conquest (Oath of Conquest 7th): a creature frightened of the paladin has speed 0 in its aura.
	for e in c.get("effects", []):
		if e.get("cond", "") != "frightened":
			continue
		var p := C(str(e.get("src", "")))
		if not p.is_empty() and p.get("features", {}).has("aura_of_conquest") and alive(p) and not is_incapacitated(p) \
				and p.has("pos") and dist(p, c) <= paladin_aura(p) and has_cond(c, "frightened"):
			return 0
	return maxi(0, sp)

## A creature's bonus with `skill`: its sheet value, plus proficiency while Knowledge of the Ages grants that skill
## and it isn't proficient already.
func skill_bonus(c: Dictionary, skill: String) -> int:
	var ab: String = str(Data.SKILLS.get(skill, "str"))
	var listed: Variant = c.get("skills", {}).get(skill, Data.monster(str(c.get("monster_id", ""))).get("skills", {}).get(skill, null))
	var base: int = ability_mod(c, ab) if listed == null else int(listed) + score_shift(c, ab)
	for e in c.get("effects", []):
		if e.get("tag", "") == "knowledge_of_the_ages" and str(e.get("skill", "")) == skill and base - ability_mod(c, ab) < int(c.get("prof", 2)):
			base += int(c.get("prof", 2))
			break
	# Emissary of Peace (Oath of Redemption): +5 to Persuasion for 10 minutes.
	if skill == "persuasion" and has_tag(c, "emissary_of_peace"):
		base += 5
	# Mantle of Whispers (College of Whispers 6th): wearing a shadow, +5 to Deception to pass as its owner.
	if skill == "deception" and has_tag(c, "mantle_shadow"):
		base += 5
	if skill == "stealth" and pass_without_trace(c):
		base += 10
	base += WT.skill_bonus(self, c, skill)   # Gloves of Thievery, Gloves of Swimming and Climbing
	# Hide in Plain Sight (ranger 10th): camouflaged and not moved since.
	if skill == "stealth" and has_tag(c, "camouflage"):
		base += 10
	# Frost Rune (Rune Knight): +2 to Strength and Constitution checks.
	if ab in ["str", "con"] and has_tag(c, "frost_rune"):
		base += 2
	return base

## Is `c` proficient in `skill`? A character's sheet says (Jack of All Trades and Remarkable Athlete's half
## proficiency don't count); a monster is proficient in the skills its stat block lists.
func skill_proficient(c: Dictionary, skill: String) -> bool:
	if c.get("skill_prof", null) is Array:
		return skill in c.skill_prof
	if c.get("kind", "") == "pc":
		# Creatures made before skill_prof was kept: a sheet bonus at least a full proficiency above the ability.
		return int(c.get("skills", {}).get(skill, 0)) - ability_mod(c, str(Data.SKILLS.get(skill, "str"))) >= int(c.get("prof", 2))
	return Data.monster(str(c.get("monster_id", ""))).get("skills", {}).has(skill)

## Passive score with `skill` (PHB p.175): 10 + the check bonus. Observant adds 5 to passive Perception and
## Investigation. Perception keeps the number worked out when the creature was made (magic items count there).
func passive_score(c: Dictionary, skill: String) -> int:
	var v: int
	if skill == "perception":
		v = int(c.get("passive", 10 + skill_bonus(c, "perception")))
	else:
		v = 10 + skill_bonus(c, skill)
		if skill == "investigation" and "observant" in c.get("feats", []):
			v += 5
	# Disadvantage on the check means -5 to the passive score (PHB p.175): exhaustion, poisoned, frightened.
	if exhaustion(c) >= 1 or has_cond(c, "poisoned") or fear_dis(c):
		v -= 5
	return v

## Pass without Trace: `c` is the caster, or a creature on its side within 30 ft of it (+10 to Stealth checks).
func pass_without_trace(c: Dictionary) -> bool:
	for o in all_combatants():
		if not has_tag(o, "pass_without_trace") or not alive(o) or hostile(o, c):
			continue
		if o.id == c.get("id", "") or (o.has("pos") and c.has("pos") and same_space(o, c) and dist(o, c) <= 30):
			return true
	return false

# ---------------------------------------------------------------- Compelled Duel's endings
# The spell ends when its caster attacks another creature, casts a spell at a hostile creature other than the
# target, ends a turn more than 30 ft from the target, or when a creature friendly to the caster damages the
# target (PHB p.224).

## The creature `c` holds in a Compelled Duel ({} when it concentrates on none).
func duel_target(c: Dictionary) -> Dictionary:
	if c.is_empty() or not c.get("conc", null) is Dictionary or str(c.conc.get("spell", "")) != "compelled_duel":
		return {}
	for o in all_combatants():
		for e in o.effects:
			if str(e.get("spell", "")) == "compelled_duel" and str(e.get("src", "")) == c.id:
				return o
	return {}

func end_duel(c: Dictionary, why: String) -> void:
	if duel_target(c).is_empty():
		return
	log_line("  [color=#c8a0ff]%s's Compelled Duel ends: %s.[/color]" % [nm(c), why])
	end_concentration(c, true)

## `c` attacks `t`, or aims a spell at it: the duel ends if `t` is some other hostile creature.
func duel_turns_on(c: Dictionary, t: Dictionary, how: String) -> void:
	var d := duel_target(c)
	if not d.is_empty() and not t.is_empty() and t.get("id", "") != d.id and t.get("id", "") != c.id and hostile(c, t):
		end_duel(c, "%s %s another creature" % [str(c.name), how])

## Advantage from effects on checks with `skill` (Blessing of the Trickster: Stealth).
## Advantage on a plain ability check with `ab` (no skill): Living Legend on Charisma checks.
func check_adv(c: Dictionary, ab: String) -> bool:
	return ab == "cha" and has_tag(c, "living_legend")

## Peerless Athlete: Athletics and Acrobatics. Living Legend: every Charisma check.
## Mind Sharpener (artificer infusion): worn armor or robes let a creature that failed a concentration save use its
## reaction and a charge to succeed instead. True when it did.
func _mind_sharpener(t: Dictionary) -> bool:
	if not t.get("inventory", null) is Array or not can_react(t):
		return false
	for e in t.inventory:
		if str(e.get("infused", "")) == "mind_sharpener" and e.get("eq", false) and int(e.get("charges", 0)) > 0:
			e.charges = int(e.charges) - 1
			use_reaction(t)
			log_line("  %s's Mind Sharpener jolts them back to focus (%d charge%s left)." % [nm(t), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return true
	return false

func skill_adv(c: Dictionary, skill: String) -> bool:
	if skill == "stealth" and has_tag(c, "trickster_blessing"):
		return true
	# Visage of the Astral Self (Astral Self 6th): advantage on Wisdom (Insight) and Charisma (Intimidation) checks.
	if skill in ["insight", "intimidation"] and has_tag(c, "astral_visage"):
		return true
	if skill in ["athletics", "acrobatics"] and has_tag(c, "peerless_athlete"):
		return true
	# Bladesong (Bladesinging 2nd): advantage on Dexterity (Acrobatics) checks.
	if skill == "acrobatics" and has_tag(c, "bladesong"):
		return true
	if skill == "perception" and has_tag(c, "surge_eye"):
		return true
	# One with the Word (Order of Scribes 14th): advantage on Intelligence (Arcana) checks.
	if skill == "arcana" and c.get("features", {}).has("one_with_the_word"):
		return true
	# Supreme Sneak (Thief 9th): advantage on Stealth after moving no more than half its speed this turn.
	if skill == "stealth" and c.get("features", {}).has("supreme_sneak") \
			and (not s.get("in_combat", false) or int(c.get("turn", {}).get("moved", 0)) * 2 <= eff_speed(c)):
		return true
	# Rune Knight runes known: Cloud (Deception, Sleight of Hand), Frost (Animal Handling, Intimidation), Stone
	# (Insight), Storm (Arcana).
	if c.get("features", {}).has("rune_carver"):
		var rk: Array = Rules.runes_known(c.features, c.get("choices", {}))
		for row in [["cloud", ["deception", "sleight_of_hand"]], ["frost", ["animal_handling", "intimidation"]], ["stone", ["insight"]], ["storm", ["arcana"]]]:
			if row[0] in rk and skill in row[1]:
				return true
	return str(Data.SKILLS.get(skill, "")) == "cha" and has_tag(c, "living_legend")

## An ability check that missed `dc` by `need`: Emboldening Bond's d4 if it helps (a player decides). Returns the bonus.
## `ctx` replaces the question's text (a called check keeps its DC from the player).
func check_helpers(c: Dictionary, total: int, dc: int, what: String, ctx := "") -> int:
	var need: int = dc - total
	if dc <= 0 or need <= 0 or not _bond_available(c):
		return 0
	if fix_use(c, "emboldening_bond", need <= 4, ctx if ctx != "" else "%s's %s check is %d against DC %d." % [c.name, what, total, dc]):
		_spend_bond(c)
		var b: int = Dice.d(4)
		log_line("  %s adds Emboldening Bond: +%d." % [nm(c), b])
		return b
	return 0

## Map themes that are underground or indoors (dungeon stone, caves, buildings, dwarven halls).
const COVERED_THEMES := ["stone", "cave", "tavern", "dwarfhold"]

## Stormborn (Tempest Domain 17th): a flying speed equal to the walking speed, but not underground or indoors.
func stormborn_flies(c: Dictionary) -> bool:
	return c.get("features", {}).has("stormborn") and c.get("form", {}).is_empty() and not str(s.get("theme", "")) in COVERED_THEMES

## Frightened (PHB p.290): disadvantage on attacks and ability checks only while a source of the fear is within line
## of sight. A fright with no source (set by the DM) always counts.
func fear_dis(c: Dictionary) -> bool:
	if not has_cond(c, "frightened"):
		return false
	for e in c.effects:
		if e.get("cond", "") != "frightened":
			continue
		var id := str(e.get("src", ""))
		var src: Dictionary = C(id) if id != "" else {}
		if src.is_empty() or src.id == c.get("id", ""):
			return true
		if alive(src) and can_see(c, src) and (not c.has("pos") or not src.has("pos") or los(c, src)):
			return true
	return false

## Exhaustion level from effects (each carries mods.exhaustion = 1 per level).
func exhaustion(c: Dictionary) -> int:
	return int(mod_sum(c, "exhaustion"))

## Hit point maximum after exhaustion: level 4 halves it.
func eff_max_hp(c: Dictionary) -> int:
	var mx: int = int(c.max_hp)
	return mx / 2 if exhaustion(c) >= 4 else mx

## Consequences of a new exhaustion level: at 4 the HP maximum halves (current HP drops to fit),
## at 6 the creature dies.
func _apply_exhaustion(t: Dictionary) -> void:
	var lv: int = exhaustion(t)
	log_line("  %s now has %d level%s of exhaustion." % [nm(t), lv, "" if lv == 1 else "s"])
	if lv >= 6 and alive(t):
		if t.get("kind", "") == "pc":
			_kill(t, "exhaustion")
		else:
			t.hp = 0
			t.dead = true
			log_line("  [color=#ff5050]%s dies of exhaustion![/color]" % nm(t))
		return
	if int(t.hp) > eff_max_hp(t):
		t.hp = eff_max_hp(t)

## Remove one level of exhaustion (a long rest, Greater Restoration). Returns true if one was removed.
func remove_exhaustion_level(t: Dictionary) -> bool:
	for i in range(t.effects.size() - 1, -1, -1):
		var e: Dictionary = t.effects[i]
		if float(e.get("mods", {}).get("exhaustion", 0)) > 0:
			t.effects.remove_at(i)
			return true
	return false

func _auras_affecting(t: Dictionary) -> Array:
	var out: Array = []
	var t_off: bool = amf_on() and in_antimagic(t)
	for o in all_combatants():
		# (Whether o is alive and in t's space is asked only of a creature that has an aura: most have none.)
		var asked := false
		for e in o.effects:
			var a: Dictionary = e.get("aura", {})
			if a.is_empty():
				continue
			if not asked:
				asked = true
				if not alive(o) or not same_space(o, t):
					break
			# Antimagic Field: a spell's aura doesn't reach into the sphere, nor work from inside it.
			if amf_on() and amf_magic(e) and (t_off or in_antimagic(o)):
				continue
			# Most auras work on others; a few also on their source (Twilight Sanctuary: "you or a creature").
			if o.id == t.id and not a.get("include_self", false):
				continue
			if a.get("enemies_only", false) and not hostile(o, t):
				continue
			if a.get("allies_only", false) and hostile(o, t):
				continue
			if dist(o, t) <= int(a.get("radius", 10)):
				out.append({"src": o, "aura": a, "effect": e})
	return out

func ability_mod(c: Dictionary, ab: String) -> int:
	if not c.form.is_empty() and ab in ["str", "dex", "con"]:
		return Rules.mod(int(c.form.scores.get(ab, 10)))
	return int(c.mods.get(ab, 0)) + score_shift(c, ab)

## How far drained or overridden ability scores move `ab`'s modifier from the sheet's: a shadow's Strength drain,
## or a score set outright by an effect (mods.score_set {ability: score}: Feeblemind's Intelligence and Charisma
## of 1, PHB p.239; Wish's stress, Strength 3, PHB p.289). A set score never raises one already lower. Checks,
## saves and Strength weapon attacks all take it. 0 when nothing does (and for a beast form's own scores).
func score_shift(c: Dictionary, ab: String) -> int:
	if not c.get("form", {}).is_empty() and ab in ["str", "dex", "con"]:
		return 0
	var set_to: int = -1
	for v in mod_list(c, "score_set"):
		if v is Dictionary and v.has(ab):
			set_to = int(v[ab]) if set_to < 0 else mini(set_to, int(v[ab]))
	if set_to >= 0:
		var cur: int = int(c.get("scores", {}).get(ab, 10))
		var base: int = int(c.get("mods", {}).get(ab, Rules.mod(cur)))
		return mini(0, Rules.mod(mini(set_to, cur)) - base)
	return str_drain_shift(c) if ab == "str" else 0

## Strength points a shadow has drained from `c` (MM p.269), until a short or long rest.
func str_drained(c: Dictionary) -> int:
	var n := 0
	for e in c.get("effects", []):
		if e.get("tag", "") == "str_drain":
			n += int(e.get("drain", 0))
	return n

## What that does to the Strength modifier (0 or less). Saves, Athletics and Strength attacks take it too.
func str_drain_shift(c: Dictionary) -> int:
	var n := str_drained(c)
	if n <= 0 or not c.get("form", {}).is_empty():
		return 0
	var score: int = int(c.get("scores", {}).get("str", 10))
	return Rules.mod(score - n) - Rules.mod(score)

func caster_entry(c: Dictionary, class_id: String) -> Dictionary:
	for e in c.casting:
		if e["class"] == class_id:
			return e
	return c.casting[0] if c.casting.size() > 0 else {}

func best_spell_dc(c: Dictionary) -> int:
	var best = 10
	for e in c.casting:
		best = maxi(best, int(e.dc))
	return best

# ================================================================ advantage

## Net advantage for `a` attacking `t`: +1 advantage, -1 disadvantage, 0 straight.
## What the last attack_advantage call found: [any advantage, any disadvantage]. The attack roll adds its own
## sources (Inspiration, reactions) to these flags, so they still cancel as the PHB says (p.173).
var adv_flags: Array = [false, false]
## Ids of the creatures the attacker can't perceive although an attack reaches them: set while a cleric casts from an
## Invoke Duplicity illusion's space at a creature it has no line of sight to (PHB p.63: "you must use your own
## senses"). An unseen target is attacked at disadvantage (PHB p.194-195).
var unseen_targets: Dictionary = {}

## Net roll from the flags: 1 advantage, -1 disadvantage, 0 straight (both or neither).
static func _adv_net(af: Array) -> int:
	if af[0] and not af[1]:
		return 1
	if af[1] and not af[0]:
		return -1
	return 0

## One more source of advantage (adv_src) or disadvantage. Returns the net roll.
static func _adv_add(af: Array, adv_src: bool) -> int:
	af[0 if adv_src else 1] = true
	return _adv_net(af)

## A shift of +1 / -1 from a caller or a rune is one more source; 0 changes nothing.
static func _adv_shift(af: Array, d: int) -> int:
	if d > 0:
		af[0] = true
	elif d < 0:
		af[1] = true
	return _adv_net(af)

## Take away all advantage (no_adv) and / or all disadvantage (no_dis).
static func _adv_clear(af: Array, no_adv: bool, no_dis: bool) -> int:
	if no_adv:
		af[0] = false
	if no_dis:
		af[1] = false
	return _adv_net(af)

func attack_advantage(a: Dictionary, t: Dictionary, melee: bool, atk: Dictionary = {}) -> int:
	var adv = false
	var dis = false
	var d = dist(a, t)
	if mod_any(a, "advantage_attack"): adv = true
	if mod_any(t, "grants_advantage"): adv = true
	if WM.candle_adv(self, a): adv = true   # a Candle of Invocation of the attacker's alignment
	# Armory chat 14: a Berserker Axe's wielder with other weapons, Demon Armor against demons, a holy halo.
	var csa := CS.attack_mods(self, a, t, atk)
	if csa > 0: adv = true
	elif csa < 0: dis = true
	if Inventory.FN.mount_dis(t): dis = true   # Saddle of the Cavalier (armory chat 17)
	# Oathbow: advantage against the sworn enemy (a first shot swears it); every other weapon is at disadvantage
	# while the sworn enemy lives.
	if is_weapon_attack(atk) and not atk.get("spell_attack", false):
		var sworn: String = oath_target(a)
		if str(atk.get("item", "")) == "oathbow":
			if sworn == "" or sworn == str(t.get("id", "")): adv = true
		elif sworn != "":
			dis = true
	# An invisible attacker has advantage (PHB p.291), even against a creature that can see it (blindsight,
	# truesight, See Invisibility): seeing it doesn't end the condition (Crawford, Ask the Sage 2021). Only an
	# effect that says it "can't benefit from being invisible" (Faerie Fire) takes it away: has_cond skips it then.
	# A hidden attacker has advantage too (PHB p.195).
	# Alert (PHB p.165): other creatures don't gain advantage on attack rolls against the target as a result of
	# being unseen by it (invisible, hidden, in the dark or in heavy obscurement).
	var alert_t: bool = t.get("feats", []).has("alert")
	if (has_cond(a, "invisible") or a.get("hidden", false)) and not alert_t: adv = true
	for cond in ["blinded", "paralyzed", "restrained", "stunned", "unconscious", "petrified"]:
		if has_cond(t, cond): adv = true
	if squeezed(t): adv = true   # squeezing into a smaller space (PHB p.192)
	if has_cond(t, "prone"):
		if d <= 5: adv = true
		else: dis = true
	if a.get("toggles", {}).get("reckless", false) and melee: adv = true
	if has_tag(t, "reckless_target"): adv = true
	if has_tag(a, "fighting_spirit"): adv = true
	# Blood Frenzy (quipper): advantage on melee attacks against a creature missing any hit points.
	if melee and a.tags.has("blood_frenzy") and int(t.get("hp", 0)) < int(t.get("max_hp", 0)):
		adv = true
	# Grappler (mimic, MM p.220): advantage against any creature it is grappling.
	if a.tags.has("grappler") and t.get("effects", []).any(func(e): return e.get("cond", "") == "grappled" and str(e.get("src", "")) == str(a.get("id", "?"))):
		adv = true
	if RR.elemental_edge(a, t) > 0: adv = true   # Ring of Elemental Command
	if a.tags.has("pack_tactics") or a.tags.has("pack_tactics_true"):
		for o in allies_of(a, false):
			if conscious(o) and dist(o, t) <= 5:
				adv = true
				break
	# Grovel, Cower, and Beg (kobold): allies have advantage against enemies within 10 ft that can see the kobold.
	for o in allies_of(a, false):
		if has_tag(o, "grovel") and conscious(o) and dist(o, t) <= 10 and hostile(o, t) and can_see(t, o):
			adv = true
			break
	if melee:
		for o in allies_of(a, false):
			if o.features.has("totem_spirit_wolf") and has_tag(o, "rage") and dist(o, t) <= 5:
				adv = true
	for e in t.effects:
		if e.get("tag", "") in ["vow_of_enmity", "true_strike", "distracted"] and e.get("src", "") in [a.id, "*"]:
			adv = true
		if e.get("tag", "") == "distracted" and e.get("for_team", "") == a.team:
			adv = true
		# Help (PHB p.192): an ally of the helper attacks with advantage; the helper itself doesn't.
		if helped_by(e, a):
			adv = true
		# Avenging Angel: attack rolls against a creature frightened by the aura of menace have advantage.
		if e.get("tag", "") == "angel_fear" and has_cond(t, "frightened"):
			adv = true
	if a.features.has("assassinate") and not t.get("acted", false) and s.round <= 1: adv = true
	# Invoke Duplicity (Trickery Domain): advantage when the cleric and its duplicate are both within 5 ft of a
	# target that can see the duplicate.
	if d <= 5 and not has_cond(t, "blinded"):
		for e in a.effects:
			if e.get("tag", "") == "duplicity" and e.get("dups", []).any(func(q): return q is Vector2i and dist_to_cell(t, q) <= 5):
				adv = true
	# Disadvantage.
	if t.tags.has("spellguard") and (atk.get("spell_attack", false) or atk.get("spell", false)): dis = true   # Spellguard Shield
	if mod_any(a, "disadvantage_attack"): dis = true
	if mod_any(t, "grants_disadvantage") or has_tag(t, "dodge"): dis = true
	# Protection from Evil and Good: only some creature types attack at disadvantage.
	for v in mod_list(t, "grants_disadvantage_vs"):
		if v is Array and str(a.get("type", "")) in v:
			dis = true
	for cond in ["blinded", "poisoned", "prone", "restrained"]:
		if has_cond(a, cond): dis = true
	if fear_dis(a): dis = true
	if squeezed(a): dis = true
	if underwater_dis(a, melee, atk): dis = true
	# Feral Senses (ranger 18th): not seeing the target imposes no disadvantage.
	var feral: bool = a.get("features", {}).has("feral_senses")
	# Attacks against an invisible creature have disadvantage (PHB p.291), even when the attacker can see it.
	if (has_cond(t, "invisible") or t.get("hidden", false)) and not feral: dis = true
	if unseen_targets.has(str(t.get("id", ""))) and not feral: dis = true
	# Cloak of Displacement: attacks against the wearer have disadvantage, unless it was hurt since its last
	# turn began, or is incapacitated, restrained or unable to move.
	if t.get("tags", {}).has("displacement") and not t.get("displace_off", false) and not is_incapacitated(t) \
			and not has_cond(t, "restrained") and eff_speed(t) > 0:
		dis = true
	if RR.elemental_edge(a, t) < 0: dis = true   # an elemental against the bearer of its plane's ring
	if not melee:
		# A hostile creature within 5 ft "who can see you and who isn't incapacitated" (PHB p.195).
		# (Not for what falls from above: a white dragon's lair raining ice shards.)
		if not a.get("feats", []).has("crossbow_expert") and not atk.get("from_above", false):
			for o in enemies_of(a):
				if conscious(o) and dist(o, a) <= 5 and not is_incapacitated(o) and can_see(o, a):
					dis = true
					break
		var normal: int = atk.get("range", 0)
		if normal > 0 and d > normal and not a.get("feats", []).has("sharpshooter") and not (str(atk.get("item", "")) == "oathbow" and oath_target(a) in ["", str(t.get("id", ""))]): dis = true
	for e in a.effects:
		if e.get("tag", "") in ["ancestral_mark", "guardian_mark", "goaded", "panache"] and e.get("src", "") != t.id:
			dis = true
		# Compelled Duel: disadvantage against anyone but the caster.
		if e.get("mods", {}).get("dis_unless_src", false) and e.get("src", "") != t.id:
			dis = true
	# Investiture of Wind: ranged weapon attacks against the creature have disadvantage.
	if not melee and not atk.get("spell_attack", false) and mod_any(t, "grants_disadvantage_ranged"):
		dis = true
	# Exhaustion level 3+: disadvantage on attack rolls.
	if exhaustion(a) >= 3:
		dis = true
	# Armor worn without proficiency: disadvantage on attack rolls that use STR or DEX.
	# Heavily encumbered (variant rule): disadvantage on attack rolls that use STR, DEX or CON.
	if Inventory.encumbrance_of(s, a).get("dis", false) and str(atk.get("ability", "str")) in ["str", "dex", "con"]:
		dis = true
	if a.get("armor_unproficient", false) and not atk.get("spell_attack", false) and str(atk.get("ability", "str")) in ["str", "dex"]:
		dis = true
	# Heavy obscurement: an unseen target is attacked at disadvantage, an unseen attacker gains
	# advantage, so two creatures that can't see each other roll normally.
	if obscured_between(a, t) and not feral:
		dis = true
	if obscured_between(t, a) and not alert_t:
		adv = true
	# Darkness is heavily obscured too (PHB p.183): a target the attacker can't see by the light there is
	# attacked at disadvantage, and an attacker the target can't see attacks with advantage. A torch-bearer
	# stands in its own light, so creatures in the dark see it while it can't see them.
	if Lighting.hidden_by_dark(self, a, t) and not feral:
		dis = true
	if Lighting.hidden_by_dark(self, t, a) and conscious(t) and not alert_t:
		adv = true
	# Sunlight Sensitivity (drow, kobolds...): disadvantage on attack rolls in direct sunlight.
	if Lighting.sunlit(s) and (a.get("tags", {}).has("sunlight_sensitivity") or a.get("tags", {}).has("sun_hypersensitive")):
		dis = true
	# Entropic Ward's edge: advantage on the warlock's next attack against the creature that missed it.
	for e in a.effects:
		if e.get("tag", "") == "entropic_edge" and e.get("src", "") == t.get("id", ""):
			adv = true
		# Unwavering Mark (Cavalier 3rd): disadvantage attacking anyone but the cavalier while within 5 ft of it.
		if e.get("tag", "") == "unwavering_mark" and e.get("src", "") != t.get("id", ""):
			var cav := C(str(e.get("src", "")))
			if not cav.is_empty() and alive(cav) and not is_incapacitated(cav) and dist(cav, a) <= 5:
				dis = true
	# Totemic Attunement (Bear, 14th): while a bear barbarian rages, its enemies within 5 ft have disadvantage on
	# attacks against anyone else.
	for o in all_combatants():
		if o.id == t.get("id", "") or o.id == a.get("id", "") or not o.get("features", {}).has("totemic_attunement") or not o.features.has("totem_spirit_bear"):
			continue
		if alive(o) and hostile(o, a) and has_tag(o, "rage") and not is_incapacitated(o) and dist(o, a) <= 5:
			dis = true
	# Elusive (rogue 18th): no attack roll has advantage against the rogue unless it is incapacitated.
	if t.get("features", {}).has("elusive") and not is_incapacitated(t):
		adv = false
	adv_flags = [adv, dis]
	if adv and not dis: return 1
	if dis and not adv: return -1
	return 0

func hit_chance(to_hit: int, ac: int, adv: int) -> float:
	var need = clampi(ac - to_hit, 2, 20)
	var p = (21.0 - need) / 20.0
	if adv > 0: p = 1.0 - (1.0 - p) * (1.0 - p)
	elif adv < 0: p = p * p
	return clampf(p, 0.05, 0.95)

## Whether `a`'s Great Weapon Master or Sharpshooter switch applies to this attack (-5 to hit, +10 damage).
## Mirrors CombatEngine._attack_with.
func power_attack_on(a: Dictionary, atk: Dictionary, melee: bool) -> bool:
	if atk.get("spell_attack", false):
		return false
	var tg: Dictionary = a.get("toggles", {})
	if tg.get("gwm", false) and melee and atk.get("heavy", false) and a.get("feats", []).has("great_weapon_master"):
		return true
	# Sharpshooter's -5/+10 needs a ranged weapon: a thrown dagger or javelin is a melee weapon (SAC).
	if atk.get("thrown", false) and bool(Data.item(str(atk.get("weapon", ""))).get("melee", false)):
		return false
	return tg.get("sharpshooter", false) and not melee and a.get("feats", []).has("sharpshooter")

## Sharpshooter (PHB p.170): the creature's ranged weapon attacks (a thrown weapon's too) ignore half and
## three-quarters cover.
func ignores_cover(a: Dictionary, atk: Dictionary, melee: bool, spell: bool) -> bool:
	return not melee and not spell and not atk.get("spell_attack", false) and is_weapon_attack(atk) and a.get("feats", []).has("sharpshooter")

## The chance `a`'s attack hits `t`, worked out the way _roll_attack_at rolls it, for the targeting tooltip:
## advantage/disadvantage (with Inspiration switched on, Trance of Order, a Perfected Armor glow), Great Weapon
## Master / Sharpshooter, bonus or penalty dice (Bless, Bane, Bardic-style boosts), Sacred Weapon, wall cover,
## Multiattack Defense, an Arrow-Catching Shield, the attacker's critical range, a natural 1 and Halfling Lucky.
## Reactions nobody has chosen yet (Shield, Warding Flare, Silvery Barbs...) are left out.
## opts: "spell" (a spell attack), "melee" (overrides atk.melee), "bonus" (an extra flat bonus).
## Returns {p, adv, to_hit, ac, power, notes: PackedStringArray}.
func attack_odds(a: Dictionary, t: Dictionary, atk: Dictionary, opts := {}) -> Dictionary:
	var melee: bool = opts.get("melee", atk.get("melee", true))
	var spell: bool = opts.get("spell", false) or atk.get("spell_attack", false)
	var notes: PackedStringArray = []
	attack_advantage(a, t, melee, atk)
	var af: Array = adv_flags.duplicate()   # sources cancel as flags, like the real roll (_roll_attack_at)
	var adv: int = _adv_shift(af, int(opts.get("adv", 0)))
	if a.get("inspiration", false) and a.get("toggles", {}).get("use_insp", false):
		adv = _adv_add(af, true)
		notes.append("Inspiration")
	if hostile(a, t):
		for ge in t.get("effects", []):
			if ge.get("tag", "") == "infil_glow":
				adv = _adv_add(af, true)
				break
	if has_tag(t, "trance_of_order") and af[0]:
		adv = _adv_clear(af, true, false)
	if t.get("features", {}).has("elusive") and not is_incapacitated(t):
		adv = _adv_clear(af, true, false)
	var bonus: int = int(atk.get("to_hit", 0)) + int(opts.get("bonus", 0)) - defender_shift(a, atk)
	var power: bool = not spell and power_attack_on(a, atk, melee)
	if power:
		bonus -= 5
		notes.append("%s -5" % ("Great Weapon Master" if melee else "Sharpshooter"))
	var weapon_atk: bool = is_weapon_attack(atk) and not spell
	if has_tag(a, "sacred_weapon") and weapon_atk:
		var sw: int = maxi(1, int(a.get("mods", {}).get("cha", 0)))
		bonus += sw
		notes.append("Sacred Weapon +%d" % sw)
	# Bonus and penalty dice as one distribution of extra points: {total: probability}.
	var extra: Dictionary = {0: 1.0}
	for pair in [["attack_dice", 1], ["attack_penalty_dice", -1]]:
		for dexp in mod_list(a, pair[0]):
			notes.append(("+" if pair[1] > 0 else "-") + str(dexp))
			for term in Dice.parse(str(dexp)):
				if term.has("flat"):
					bonus += int(term.flat) * pair[1]
					continue
				var sides: int = maxi(1, int(term.s))
				for _i in absi(int(term.n)):
					var sgn: int = pair[1] * (1 if int(term.n) > 0 else -1)
					var nx: Dictionary = {}
					for k in extra:
						for f in range(1, sides + 1):
							var key: int = int(k) + f * sgn
							nx[key] = float(nx.get(key, 0.0)) + float(extra[k]) / sides
					extra = nx
	var ac: int = eff_ac(t)
	var sharp: bool = ignores_cover(a, atk, melee, spell)
	if sharp and cover_bonus(t) > 0:
		ac -= cover_bonus(t)
		notes.append("Sharpshooter: cover ignored")
	var wc: int = wall_cover(a, t) if a.has("pos") and t.has("pos") and not sharp else 0
	if wc > cover_bonus(t) and not sharp:
		ac += wc - cover_bonus(t)
		notes.append("%s cover" % ("half" if wc == 2 else "three-quarters"))
	if str(t.get("mad", "")) == "%s:%d" % [str(a.get("id", "")), int(s.get("turn_serial", 0))]:
		ac += 4
		notes.append("Multiattack Defense +4 AC")
	if not melee and t.get("tags", {}).has("arrow_catching"):
		ac += 2
		notes.append("Arrow-Catching Shield +2 AC")
	var crit_range: int = 20 if spell else int(a.get("vals", {}).get("crit_range", 20))
	if not spell:
		crit_range = mini(crit_range, CS.crit_from(atk))   # the Sword of Kas: 19-20
	for e in t.get("effects", []):
		if e.get("tag", "") == "hexblade_curse" and e.get("src", "") == a.get("id", ""):
			crit_range = mini(crit_range, 19)
	if has_tag(a, "invincible_conqueror") and melee and weapon_atk:
		crit_range = mini(crit_range, 19)
	if crit_range < 20:
		notes.append("crits on %d-20" % crit_range)
	# The kept d20: one die (Halfling Lucky rerolls a 1 once), then the higher or lower of two.
	var lucky: bool = a.get("tags", {}).has("halfling_lucky")
	if lucky:
		notes.append("Halfling Lucky")
	var one: Array = [0.0]
	for v in range(1, 21):
		one.append((1.0 / 400.0) if (lucky and v == 1) else ((21.0 / 400.0) if lucky else 0.05))
	var cdf: Array = [0.0]
	for v in range(1, 21):
		cdf.append(float(cdf[v - 1]) + float(one[v]))
	var trance: bool = has_tag(a, "trance_of_order")
	var p := 0.0
	for v in range(1, 21):
		var pv: float = float(one[v])
		if adv > 0:
			pv = float(cdf[v]) * float(cdf[v]) - float(cdf[v - 1]) * float(cdf[v - 1])
		elif adv < 0:
			pv = (1.0 - float(cdf[v - 1])) * (1.0 - float(cdf[v - 1])) - (1.0 - float(cdf[v])) * (1.0 - float(cdf[v]))
		var nat: int = 10 if trance and v < 10 else v
		if nat == 1:
			continue
		if nat >= crit_range:
			p += pv
			continue
		for k in extra:
			if nat + bonus + int(k) >= ac:
				p += pv * float(extra[k])
	if underwater_miss(a, t, melee, atk):
		p = 0.0
		notes.append("underwater: misses beyond normal range")
	return {"p": clampf(p, 0.0, 1.0), "adv": adv, "to_hit": bonus, "ac": ac, "power": power, "notes": notes}

func save_chance(c: Dictionary, ability: String, dc: int) -> float:
	var need = dc - int(c.save_bonus.get(ability, 0))
	return clampf((21.0 - need) / 20.0, 0.05, 0.95)

# ================================================================ helpers for reactions

func can_react(c: Dictionary) -> bool:
	# Time Stop (PHB p.298): no time passes for anyone but its caster, so nobody else reacts.
	if s.has("time_stop") and str(s.time_stop.get("cid", "")) != str(c.get("id", "")):
		return false
	# A surprised creature can't take reactions until its first turn has ended (PHB p.189).
	return conscious(c) and c.get("turn", {}).get("reaction", true) and not mod_any(c, "no_reactions") and not c.get("surprised", false)

## True while it is `c`'s own turn in combat.
func is_current(c: Dictionary) -> bool:
	return s.in_combat and not s.order.is_empty() and s.order[clampi(int(s.turn), 0, s.order.size() - 1)] == c.get("id", "")

## Reaction spells (Shield, Hellish Rebuke, ...). A creature that cast a bonus-action spell
## on its own turn can cast nothing but action cantrips for the rest of that turn.
func can_react_spell(c: Dictionary) -> bool:
	if not can_react(c):
		return false
	if mod_any(c, "no_spells") or in_zone_flag(c, "silence") or in_antimagic(c):
		return false
	return not (is_current(c) and c.get("turn", {}).get("cast_bonus", false))

const SIZE_RANK := {"tiny": 0, "small": 1, "medium": 2, "large": 3, "huge": 4, "gargantuan": 5}

## Size category as a number (tiny 0 ... gargantuan 5).
func size_rank(c: Dictionary) -> int:
	if not c.get("form", {}).is_empty() and c.form.has("size"):
		return int(SIZE_RANK.get(str(c.form.size), 2))
	if c.has("size"):
		return int(SIZE_RANK.get(str(c.size), 2))
	var sz: int = int(c.get("sz", 1))
	return 2 if sz <= 1 else mini(5, sz + 1)

func _has_sense(c: Dictionary, sense: String) -> bool:
	if sense == "truesight" and c.get("tags", {}).has("truesight"):
		return true   # the Eye of Vecna
	return str(c.get("senses", "")).to_lower().contains(sense)

## Whether `o` perceives invisible creatures (blindsight or truesight, out to their range (MM p.8-9); a blinded
## creature only by blindsight).
func _sees_invisible(o: Dictionary, t: Dictionary = {}) -> bool:
	var d: int = dist(o, t) if not t.is_empty() and t.has("pos") and o.has("pos") else -1
	if has_cond(o, "blinded"):
		return _has_sense(o, "blindsight") and (d < 0 or d <= Lighting.sense_ft(o, "blindsight"))
	# The Third Eye (Divination 10th), See Invisibility: only out to 10 ft.
	if not t.is_empty() and t.has("pos") and o.has("pos") and mod_sum(o, "see_invisible_ft") > 0 and dist(o, t) <= int(mod_sum(o, "see_invisible_ft")):
		return true
	# See Invisibility (the spell) works like truesight for this.
	if o.get("tags", {}).has("see_invisible_120") and not t.is_empty() and t.has("pos") and o.has("pos") and dist(o, t) <= 120:
		return true   # Robe of Eyes
	if d >= 0 and not mod_any(o, "see_invisible"):
		return (_has_sense(o, "blindsight") and d <= Lighting.sense_ft(o, "blindsight")) or (_has_sense(o, "truesight") and d <= truesight_ft(o))
	return _has_sense(o, "blindsight") or _has_sense(o, "truesight") or mod_any(o, "see_invisible")

## How far `o`'s truesight reaches (0 without it). The Eye of Vecna's has no set range here.
func truesight_ft(o: Dictionary) -> int:
	if o.get("tags", {}).has("truesight"):
		return 1 << 20
	return Lighting.sense_ft(o, "truesight")

## "Blind beyond this radius" (oozes, grimlocks, a purple worm): it perceives nothing past its blindsight.
func blind_beyond(o: Dictionary) -> bool:
	return str(o.get("senses", "")).to_lower().contains("blind beyond")

## Whether `o` can see ` (blindness, invisibility, hiding; blindsight and truesight help).
func can_see(o: Dictionary, t: Dictionary) -> bool:
	var placed: bool = o.has("pos") and t.has("pos")
	# Blinded, blindsight still perceives what is within its range.
	if has_cond(o, "blinded") and not (_has_sense(o, "blindsight") and (not placed or dist(o, t) <= Lighting.sense_ft(o, "blindsight"))):
		return false
	if placed and blind_beyond(o) and dist(o, t) > Lighting.sense_ft(o, "blindsight"):
		return false
	if has_cond(t, "invisible") and not _sees_invisible(o, t):
		return false
	# Etherealness, Blink (PHB p.238, 219): a creature on the Ethereal Plane can't be perceived from outside it (it can
	# see out, into the grey).
	if not t.get("effects", []).is_empty() and rope_space(t) == "ethereal" and rope_space(o) != "ethereal":
		return false
	if obscured_between(o, t):
		return false
	# Darkness (or dim light beyond what darkvision reaches): see Lighting.
	if Lighting.hidden_by_dark(self, o, t):
		return false
	if t.get("hidden", false) and hostile(o, t):
		return false
	return true

# ---------------------------------------------------------------- hiding (PHB p.177, 192)
# "You can't hide from a creature that can see you clearly." To hide from `o`, `t` must be out of its clear
# sight: no line of sight (total cover), three-quarters cover or better, heavily obscured (Fog Cloud,
# darkness), invisible, or `o` blinded. Lightly obscured (dim light, rain) is not enough, except for:
# Skulker (any light obscurement), a Wood Elf's Mask of the Wild (natural light obscurement: rain, snow,
# mist; dim light alone is not a natural phenomenon), and a Lightfoot's Naturally Stealthy (a creature at
# least one size larger in the way).

## Why `o` can see `t` clearly, so `t` can't hide from it ("" when it can't, and hiding is possible).
func sees_clearly(o: Dictionary, t: Dictionary) -> String:
	if o.is_empty() or t.is_empty() or o.get("id", "") == t.get("id", "") or not o.has("pos") or not t.has("pos"):
		return ""
	if has_cond(o, "blinded") and not _has_sense(o, "blindsight"):
		return ""
	if not los(o, t):
		return ""   # total cover
	if has_cond(t, "invisible") and not _sees_invisible(o, t):
		return ""
	if obscured_between(o, t) or Lighting.hidden_by_dark(self, o, t):
		return ""   # heavily obscured
	if maxi(manual_cover(t), wall_cover(o, t)) >= 5:
		return ""   # three-quarters cover
	var dim: bool = Lighting.creature_level(self, o, t) == Lighting.DIM
	var weather: bool = in_zone_flag(t, "light_obscure")
	if (dim or weather) and "skulker" in t.get("feats", []):
		return ""
	if weather and t.get("tags", {}).has("mask_of_the_wild"):
		return ""
	if t.get("tags", {}).has("naturally_stealthy") and not _larger_between(o, t).is_empty():
		return ""
	if dim or weather:
		return "only lightly obscured"
	return "in plain view"

## A creature at least one size larger than `t` standing on the line from `o` to `t` (Naturally Stealthy).
func _larger_between(o: Dictionary, t: Dictionary) -> Dictionary:
	var pa: Vector2 = center_of(o)
	var pb: Vector2 = center_of(t)
	var steps: int = int(ceil(pa.distance_to(pb) * 3.0))
	for i in range(1, steps):
		var p: Vector2 = pa.lerp(pb, float(i) / steps)
		var x: Dictionary = creature_at(Vector2i(floori(p.x), floori(p.y)))
		if not x.is_empty() and x.id != o.id and x.id != t.id and size_rank(x) > size_rank(t):
			return x
	return {}

## Outside a fight nobody counts rounds: every reaction is back by the next thing that happens (a second fall,
## a trap a minute later). The Session calls this before each request while no fight is on; in a fight a
## reaction returns at the start of the creature's turn.
func refresh_reactions() -> void:
	if s.get("in_combat", false):
		return
	for c in all_combatants():
		if c.get("turn", null) is Dictionary and c.turn.has("reaction"):
			c.turn.reaction = true

func use_reaction(c: Dictionary) -> void:
	if not c.has("turn") or c.turn.is_empty():
		c.turn = {"reaction": true}
	c.turn.reaction = false

func res_left(c: Dictionary, id: String) -> int:
	return int(c.resources.get(id, {}).get("cur", 0))

func spend_res(c: Dictionary, id: String, n := 1) -> bool:
	if res_left(c, id) < n:
		return false
	c.resources[id].cur = res_left(c, id) - n
	return true

func knows_spell(c: Dictionary, sid: String) -> bool:
	for e in c.casting:
		if sid in e.get("spells", []) or sid in e.get("at_will", []):
			return true
	return false

## True when `c` has a class that prepares its spells each day (cleric, druid, paladin, artificer, wizard) and
## has spells to prepare: its list can change after a long rest.
func prepares_spells(c: Dictionary) -> bool:
	for e in c.get("casting", []):
		var k = e.get("counts", {})
		if k is Dictionary and not k.is_empty() and str(k.get("prepare", "known")) != "known" and int(k.get("spells", 0)) > 0:
			return true
	return false

## Lowest available slot level >= lv (0 if none). Includes pact slots.
func lowest_slot(c: Dictionary, lv: int) -> int:
	for i in range(maxi(lv, 1) - 1, c.slots_max.size()):
		if int(c.slots_max[i]) - int(c.slots_used[i]) > 0:
			return i + 1
	if c.pact_max - c.pact_used > 0 and c.pact_level >= lv:
		return c.pact_level
	return 0

## Spell Mastery (wizard 18th) and Signature Spells (20th): the level at which `c` can cast `sid` right now without
## a slot (the spell's own level), or 0. A mastered spell must be prepared; a Signature Spell needs the free
## casting of this short rest.
func free_cast_level(c: Dictionary, sid: String) -> int:
	for e in c.get("casting", []):
		if str(e.get("class", "")) != "wizard" or not sid in e.get("spells", []):
			continue
		if sid in e.get("mastery", []):
			return int(Data.spell(sid).get("level", 1))
		var i: int = (e.get("signature", []) as Array).find(sid)
		if i >= 0 and res_left(c, "signature_%d" % (i + 1)) > 0:
			return int(Data.spell(sid).get("level", 3))
	return 0

## Pay for reaction spell `sid` (Shield, Counterspell...) cast at slot level `lv` (0: the lowest slot of `min_lv`
## or higher): nothing when Spell Mastery or a Signature Spell covers that level, otherwise the slot; with no slot
## (or for a spell that isn't the caster's own), a scroll of it is read (reaction_scroll), at the scroll's level.
## `scroll`: read the scroll even when a slot is free. Returns the level it is cast at, 0 if it can't be paid.
func pay_reaction_spell(c: Dictionary, sid: String, min_lv := 1, lv := 0, scroll := false) -> int:
	if knows_spell(c, sid) and not scroll:
		var free: int = free_cast_level(c, sid)
		if free >= min_lv and free > 0 and (lv == 0 or lv == free):
			var how := "Spell Mastery"
			for e in c.get("casting", []):
				if str(e.get("class", "")) == "wizard" and not sid in e.get("mastery", []):
					var i: int = (e.get("signature", []) as Array).find(sid)
					if i >= 0:
						spend_res(c, "signature_%d" % (i + 1))
						how = "Signature Spell"
			log_line("  (%s: no spell slot.)" % how)
			return free
		var sl: int = lv if lv > 0 else lowest_slot(c, min_lv)
		if sl > 0 and spend_slot(c, sl):
			return sl
	var sc: Dictionary = reaction_scroll(c, sid)
	if sc.is_empty() or not Inventory.read_scroll(self, c, sc):
		return 0
	return maxi(min_lv, int(Inventory.def(sc).get("scroll", {}).get("level", min_lv)))

## A spell scroll of reaction spell `sid` that `c` carries and can read at once ({} when none): the spell is on
## one of its classes' lists (or Use Magic Device), and no higher than it can cast, so no check is needed (a
## scrivener's scroll: only its scribe).
func reaction_scroll(c: Dictionary, sid: String) -> Dictionary:
	var inv = c.get("inventory", [])
	if not inv is Array:
		return {}
	for e in inv:
		if not e is Dictionary or str(e.get("spell", "")) != sid:
			continue
		var d: Dictionary = Inventory.def(e)
		if not d.has("scroll"):
			continue
		if str(e.get("scriv", "")) != "":
			if str(e.scriv) == str(c.get("id", "")):
				return e
			continue
		if Inventory._on_class_list(c, Data.spell(sid)) and int(d.scroll.level) <= Inventory._max_castable(c):
			return e
	return {}

func spend_slot(c: Dictionary, lv: int) -> bool:
	if lv <= 0:
		return true
	if lv - 1 < c.slots_max.size() and int(c.slots_max[lv - 1]) - int(c.slots_used[lv - 1]) > 0:
		c.slots_used[lv - 1] = int(c.slots_used[lv - 1]) + 1
		return true
	if c.pact_level == lv and c.pact_max - c.pact_used > 0:
		c.pact_used += 1
		return true
	return false

func slots_free(c: Dictionary, lv: int) -> int:
	var n = 0
	if lv - 1 < c.slots_max.size() and lv >= 1:
		n += int(c.slots_max[lv - 1]) - int(c.slots_used[lv - 1])
	if c.pact_level == lv:
		n += c.pact_max - c.pact_used
	return n

# ================================================================ roll-fixing choices

## Abilities a player decides to use after seeing a roll. In 5e the choice is theirs, so a player's
## character asks first; a player can switch any of them to "automatic" (c.toggles.auto_fix[id]).
## Monsters, characters the AI plays and unconscious ones always use the automatic rules below, which
## only spend an ability when it turns the roll around.
const FIX_NAMES := {
	"lucky": "Lucky", "indomitable": "Indomitable", "bardic_inspiration": "Bardic Inspiration",
	"emboldening_bond": "Emboldening Bond", "flash_of_genius": "Flash of Genius", "guided_strike": "Guided Strike",
	"favored_by_the_gods": "Favored by the Gods", "precision": "Precision Attack",
	"war_gods_blessing": "War God's Blessing", "sentinel_at_deaths_door": "Sentinel at Death's Door",
	"protective_bond": "Protective Bond", "destructive_wrath": "Destructive Wrath",
	"relentless_avenger": "Relentless Avenger", "soul_of_vengeance": "Soul of Vengeance", "aura_of_the_guardian": "Aura of the Guardian",
	"rebuke_the_violent": "Rebuke the Violent", "glorious_defense": "Glorious Defense", "inspiring_smite": "Inspiring Smite",
	"living_legend": "Living Legend",
	"fanatical_focus": "Fanatical Focus", "diamond_soul": "Diamond Soul", "dark_ones_own_luck": "Dark One's Own Luck",
	"stroke_of_luck": "Stroke of Luck", "master_duelist": "Master Duelist", "bend_luck": "Bend Luck", "cosmic_omen": "Cosmic Omen",
	"portent": "Portent", "illusory_self": "Illusory Self", "entropic_ward": "Entropic Ward", "misty_escape": "Misty Escape",
	"song_of_defense": "Song of Defense", "spirit_shield": "Spirit Shield", "warding_maneuver": "Warding Maneuver",
	"protective_field": "Protective Field", "shadowy_dodge": "Shadowy Dodge", "spectral_defense": "Spectral Defense",
	"armor_of_hexes": "Armor of Hexes", "restore_balance": "Restore Balance", "projected_ward": "Projected Ward",
	"combat_inspiration": "Combat Inspiration", "retaliation": "Retaliation", "counterstrike": "Sword of Answering", "storms_fury": "Storm's Fury",
	"swarming_dispersal": "Swarming Dispersal", "favored_foe": "Favored Foe", "magical_inspiration": "Magical Inspiration",
	"shield": "Shield", "absorb_elements": "Absorb Elements", "silvery_barbs": "Silvery Barbs", "counterspell": "Counterspell",
	"feather_fall": "Feather Fall", "hellish_rebuke": "Hellish Rebuke", "temporal_shunt": "Temporal Shunt",
	"guidance": "Guidance",
	"fire_rune": "Fire Rune", "cloud_rune": "Cloud Rune", "stone_rune": "Stone Rune", "storm_rune": "Storm Rune",
	"runic_shield": "Runic Shield", "shadow_martyr": "Shadow Martyr", "strength_before_death": "Strength before Death",
	"rapid_strike": "Rapid Strike", "misdirection": "Misdirection",
	"tokens_of_the_departed": "Tokens of the Departed", "skirmisher": "Skirmisher", "spell_thief": "Spell Thief",
	"beguiling_twist": "Beguiling Twist",
	"instinctive_charm": "Instinctive Charm", "convergent_future": "Convergent Future", "one_with_the_word": "One with the Word",
	"infectious_inspiration": "Infectious Inspiration", "peerless_skill": "Peerless Skill", "raging_storm": "Raging Storm",
	"infectious_fury": "Infectious Fury", "unstable_backlash": "Unstable Backlash", "controlled_surge": "Controlled Surge",
	"mantle_of_whispers": "Mantle of Whispers", "call_the_hunt": "Call the Hunt",
	"soul_of_artifice": "Soul of Artifice (Cheat Death)", "bastion_of_law": "Bastion of Law", "perfected_armor": "Perfected Armor (Guardian pull)",
	"controlled_chaos": "Controlled Chaos", "empowered_healing": "Empowered Healing",
	"fungal_infestation": "Fungal Infestation", "cauterizing_flames": "Cauterizing Flames", "blazing_revival": "Blazing Revival",
	"deflect_return": "Deflect Missiles (throw it back)",
	"opportunist": "Opportunist", "tipsy_sway": "Tipsy Sway (Redirect Attack)", "drunkards_luck": "Drunkard's Luck",
	"accursed_specter": "Accursed Specter", "master_of_hexes": "Master of Hexes", "guardian_coil": "Guardian Coil",
	"readied": "Readied action",
	"staff_absorb": "Staff of the Magi (Spell Absorption)", "staff_turn": "Staff of Charming (succeed on a save)",
	"staff_reflect": "Staff of Charming (turn the spell back)", "binding_wand": "Wand of Binding (Assisted Escape)",
	"ioun_absorb": "Ioun Stone of Absorption", "scarab": "Scarab of Protection",
	"sentinel": "Sentinel", "war_caster": "War Caster", "polearm_reach": "Polearm Master (reach)", "opportunity_attack": "Opportunity Attack",
	"stunning_strike": "Stunning Strike", "uncanny_dodge": "Uncanny Dodge",
	# Asked of the DM for the monsters they run (when the game doesn't play them: Session.auto_monsters off).
	"lair_action": "a lair action", "legendary_resistance": "Legendary Resistance",
}

## The questions above that a DM running the monsters is asked for them (see fix_manual).
const DM_FIX := ["lair_action", "legendary_resistance"]

## Questions whose "stop asking" answer means "always do it" (automatic) rather than "never": a player who tires
## of being asked about each opportunity attack still wants to make them.
const FIX_ALWAYS := ["opportunity_attack", "polearm_reach"]

## Reaction spells that ask first, and the lowest slot each needs. A character's own slot and reaction are
## theirs to spend, so these go through the same questions as Lucky.
const FIX_SPELLS := {"shield": 1, "absorb_elements": 1, "silvery_barbs": 1, "counterspell": 3, "feather_fall": 1,
	"hellish_rebuke": 1, "temporal_shunt": 5}

## When the newer roll-fixing abilities are ready: the feature `feat` (or resource `res`, `n` uses), the reaction
## (`react`), an effect tag (`tag`). Abilities with more to check are in fix_ready's match.
const FIX_RULES := {
	"fanatical_focus": {"feat": "fanatical_focus", "tag": "rage"}, "diamond_soul": {"feat": "diamond_soul", "res": "ki"},
	"dark_ones_own_luck": {"res": "dark_ones_own_luck"}, "stroke_of_luck": {"res": "stroke_of_luck"},
	"master_duelist": {"res": "master_duelist"}, "bend_luck": {"feat": "bend_luck", "res": "sorcery_points", "n": 2, "react": true},
	"cosmic_omen": {"res": "cosmic_omen", "react": true}, "portent": {"feat": "portent"},
	"illusory_self": {"res": "illusory_self", "react": true}, "entropic_ward": {"res": "entropic_ward", "react": true},
	"misty_escape": {"res": "misty_escape", "react": true}, "song_of_defense": {"feat": "song_of_defense", "tag": "bladesong", "react": true},
	"spirit_shield": {"feat": "spirit_shield", "tag": "rage", "react": true}, "warding_maneuver": {"res": "warding_maneuver", "react": true},
	"protective_field": {"feat": "psionic_power", "res": "psi_dice", "react": true}, "shadowy_dodge": {"feat": "shadowy_dodge", "react": true},
	"spectral_defense": {"feat": "spectral_defense", "react": true}, "armor_of_hexes": {"feat": "armor_of_hexes", "react": true},
	"restore_balance": {"res": "restore_balance", "react": true}, "projected_ward": {"feat": "projected_ward", "react": true},
	"combat_inspiration": {"tag": "bardic_inspiration"}, "retaliation": {"feat": "retaliation", "react": true},
	"storms_fury": {"feat": "storms_fury", "react": true}, "swarming_dispersal": {"res": "swarming_dispersal", "react": true},
	"favored_foe": {"feat": "favored_foe", "res": "favored_foe"},
	"fire_rune": {"res": "rune_fire"}, "cloud_rune": {"res": "rune_cloud", "react": true}, "stone_rune": {"res": "rune_stone", "react": true},
	"storm_rune": {"feat": "rune_carver", "tag": "storm_rune", "react": true}, "runic_shield": {"res": "runic_shield", "react": true},
	"shadow_martyr": {"res": "shadow_martyr", "react": true}, "strength_before_death": {"res": "strength_before_death", "react": true},
	"rapid_strike": {"feat": "rapid_strike"}, "misdirection": {"feat": "misdirection", "react": true},
	"tokens_of_the_departed": {"feat": "tokens_of_the_departed", "react": true}, "skirmisher": {"feat": "skirmisher", "react": true},
	"spell_thief": {"res": "spell_thief", "react": true}, "beguiling_twist": {"feat": "beguiling_twist", "react": true},
	"instinctive_charm": {"feat": "instinctive_charm", "react": true}, "convergent_future": {"feat": "convergent_future", "react": true},
	"one_with_the_word": {"res": "one_with_the_word", "tag": "manifest_mind", "react": true},
	"infectious_inspiration": {"res": "infectious_inspiration", "react": true}, "peerless_skill": {"feat": "peerless_skill", "res": "bardic_inspiration"},
	"raging_storm": {"feat": "raging_storm", "tag": "rage", "react": true}, "infectious_fury": {"res": "infectious_fury", "tag": "rage"},
	"unstable_backlash": {"feat": "unstable_backlash", "tag": "rage", "react": true}, "controlled_surge": {"feat": "controlled_surge"},
	"mantle_of_whispers": {"res": "mantle_of_whispers", "react": true}, "call_the_hunt": {"res": "call_the_hunt"},
	"soul_of_artifice": {"feat": "soul_of_artifice"}, "bastion_of_law": {"tag": "bastion"}, "perfected_armor": {"res": "perfected_armor", "react": true},
	"controlled_chaos": {"feat": "controlled_chaos"}, "empowered_healing": {"feat": "empowered_healing", "res": "sorcery_points"},
	"fungal_infestation": {"res": "fungal_infestation", "react": true}, "cauterizing_flames": {"res": "cauterizing_flames", "react": true},
	"blazing_revival": {"res": "blazing_revival"}, "opportunist": {"feat": "opportunist", "react": true},
	"deflect_return": {"feat": "deflect_missiles", "res": "ki"},
	"tipsy_sway": {"feat": "tipsy_sway", "res": "ki", "react": true}, "drunkards_luck": {"feat": "drunkards_luck", "res": "ki", "n": 2},
	"accursed_specter": {"res": "accursed_specter"}, "master_of_hexes": {"feat": "master_of_hexes"},
	"guardian_coil": {"feat": "guardian_coil", "react": true},
	# The Ready action (PHB p.193): the trigger came, and the reaction is free to answer it.
	"readied": {"tag": "readied", "react": true},
	# Wands and staffs (armory chat 10): the item is checked in fix_ready's match; these say what else it needs.
	"staff_absorb": {"react": true, "item": "staff_of_the_magi"}, "staff_turn": {"item": "staff_of_charming"},
	"staff_reflect": {"react": true, "item": "staff_of_charming"}, "binding_wand": {"react": true, "item": "wand_of_binding"},
	"ioun_absorb": {"react": true}, "scarab": {"react": true},
	# Chat 9 of the combat test plan: feats and class features a player may want to hold back.
	"sentinel": {"feat": "feat_sentinel", "react": true}, "war_caster": {"feat": "feat_war_caster", "react": true},
	"polearm_reach": {"feat": "feat_polearm_master", "react": true},
	"stunning_strike": {"feat": "stunning_strike", "res": "ki"}, "uncanny_dodge": {"feat": "uncanny_dodge", "react": true},
}

## The Session turns this on while it resolves a request, so questions can be asked. Off (the default),
## every roll-fixing ability is automatic, which is what the AI, the tests and scripted fights want.
var fix_ask := false
## Answers already given to this request's questions, in the order they were asked. The Session rolls the
## request back when a question has no answer yet and runs it again with the answer added; the dice are
## the same each time, so the question comes back in the same place.
var fix_answers: Array = []
var fix_n := 0
## The first question that had no answer: {cid, key, title, detail, answers}. Once set, the rest of this
## run is a throwaway (every later question just gets "no").
var fix_wait: Dictionary = {}
## "Stop asking" given as an answer during this request: {"<cid>|<ability>": number of answers given by then}.
## From that answer on the ability counts as switched off, so the replay asks the same questions up to it and
## none about that ability after it. The Session then saves the setting.
var fix_mutes: Dictionary = {}
## Guidance on initiative, asked after the roll instead of in the middle of it (the Session sets this). A fight
## can start outside a request that can be rolled back and run again (Adventure fights that start themselves,
## raids), where a question raised during the roll would be lost. With this on, start_combat rolls initiative
## without the player's Guidance, notes who could add it in s.init_offers and holds the first turn (s.init_hold)
## until the Session has asked each of them (Session._init_offer_next, CombatEngine.raise_initiative).
var init_defer := false

## A character's setting for one ask-first ability: "ask" (the default), "auto" (the game decides, as it does
## for monsters) or "never" (switched off: no question and no use). Kept in c.toggles.auto_fix[id] as
## false / true / "never".
static func fix_mode(c: Dictionary, id: String) -> String:
	var v = c.get("toggles", {}).get("auto_fix", {}).get(id, false)
	if v is String:
		return v if v in ["auto", "never"] else "ask"
	return "auto" if bool(v) else "ask"

## The value to keep in c.toggles.auto_fix for `mode`.
static func fix_mode_value(mode: String) -> Variant:
	if mode == "never":
		return "never"
	return mode == "auto"

## True when a player's character has `id` switched off.
func fix_never(c: Dictionary, id: String) -> bool:
	return (c.get("kind", "") == "pc" or id in DM_FIX) and fix_mode(c, id) == "never"

## The ids of the roll-fixing abilities `c` can have (the setting menu lists them).
static func fix_owned(c: Dictionary) -> Array:
	var out: Array = []
	var res: Dictionary = c.get("resources", {})
	var feats: Dictionary = c.get("features", {})
	for sid in FIX_SPELLS:
		var has_it := false
		for e in c.get("casting", []):
			if sid in e.get("spells", []) or sid in e.get("at_will", []):
				has_it = true
		# A carried scroll of a reaction spell asks too.
		if has_it or (c.get("inventory", null) is Array and c.inventory.any(func(e): return e is Dictionary and str(e.get("spell", "")) == sid)):
			out.append(sid)
	if res.has("lucky"): out.append("lucky")
	if c.get("tags", {}).has("sword_of_answering"): out.append("counterstrike")
	if res.has("indomitable"): out.append("indomitable")
	if res.has("flash_of_genius"): out.append("flash_of_genius")
	if feats.has("guided_strike"): out.append("guided_strike")
	if res.has("favored_by_the_gods"): out.append("favored_by_the_gods")
	if "precision" in c.get("maneuvers", []): out.append("precision")
	if feats.has("war_gods_blessing"): out.append("war_gods_blessing")
	if res.has("sentinel_at_deaths_door"): out.append("sentinel_at_deaths_door")
	if feats.has("destructive_wrath"): out.append("destructive_wrath")
	for pid in ["relentless_avenger", "soul_of_vengeance", "aura_of_the_guardian", "rebuke_the_violent", "glorious_defense", "inspiring_smite", "living_legend"]:
		if feats.has(pid): out.append(pid)
	for fid in FIX_RULES:
		var fr: Dictionary = FIX_RULES[fid]
		if (fr.has("feat") and feats.has(fr.feat)) or (not fr.has("feat") and fr.has("res") and res.has(fr.res)):
			out.append(fid)
	# Anyone can be handed these by an ally.
	out.append("bardic_inspiration")
	out.append("magical_inspiration")
	out.append("emboldening_bond")
	out.append("protective_bond")
	out.append("guidance")
	# Anyone can take the Ready action, and make an opportunity attack.
	out.append("readied")
	out.append("opportunity_attack")
	return out

## Does `c` have this ability ready to use right now?
func fix_ready(c: Dictionary, id: String) -> bool:
	match id:
		"staff_absorb":
			return can_react(c) and not WS._magi(c).is_empty()
		"staff_turn":
			var cs: Dictionary = WS._charm_staff(c)
			return not cs.is_empty() and not cs.get("charm_saved", false)
		"staff_reflect":
			return can_react(c) and int(WS._charm_staff(c).get("charges", 0)) > 0
		"ioun_absorb":
			return can_react(c) and not WW.absorber(c).is_empty()
		"scarab":
			return can_react(c) and not WW.scarab(c).is_empty()
		"binding_wand":
			return can_react(c) and not WS._binding_wand(c).is_empty()
		"lucky", "indomitable", "flash_of_genius", "favored_by_the_gods":
			return res_left(c, id) > 0
		"opportunity_attack":
			# Only in a fight (out of one, nobody's leaving reach is worth a question).
			return bool(s.get("in_combat", false)) and can_react(c)
		"guided_strike":
			return c.features.has("guided_strike") and res_left(c, "channel_divinity") > 0
		"war_gods_blessing":
			return c.features.has("war_gods_blessing") and res_left(c, "channel_divinity") > 0 and can_react(c)
		"destructive_wrath":
			return c.features.has("destructive_wrath") and res_left(c, "channel_divinity") > 0
		"sentinel_at_deaths_door":
			return res_left(c, "sentinel_at_deaths_door") > 0 and can_react(c)
		"protective_bond":
			return has_tag(c, "bonded") and _bond_src(c).features.has("protective_bond") and can_react(c)
		"precision":
			return "precision" in c.get("maneuvers", []) and res_left(c, "superiority") > 0
		"bardic_inspiration":
			return has_tag(c, "bardic_inspiration")
		"guidance":
			return has_tag(c, "guidance")
		"emboldening_bond":
			return _bond_available(c)
		"relentless_avenger", "soul_of_vengeance", "aura_of_the_guardian":
			return c.features.has(id) and can_react(c)
		"rebuke_the_violent":
			return c.features.has(id) and can_react(c) and res_left(c, "channel_divinity") > 0
		"glorious_defense":
			return c.features.has(id) and can_react(c) and res_left(c, "glorious_defense") > 0
		"inspiring_smite":
			return c.features.has(id) and res_left(c, "channel_divinity") > 0
		"living_legend":
			return has_tag(c, "living_legend")
		"fanatical_focus":
			return c.features.has(id) and has_tag(c, "rage") and not c.get("ff_used", false)
		"projected_ward":
			return c.features.has(id) and can_react(c) and int(c.get("ward", 0)) > 0
		"combat_inspiration":
			return c.effects.any(func(e): return e.get("tag", "") == "bardic_inspiration" and e.get("valor", false))
		"song_of_defense":
			return c.features.has(id) and has_tag(c, "bladesong") and can_react(c) and lowest_slot(c, 1) > 0
		"portent":
			return c.features.has(id) and not c.get("portent", []).is_empty()
		"counterstrike":
			return c.get("tags", {}).has("sword_of_answering") and can_react(c)
		# The DM's questions for the monsters they run (DM_FIX). Legendary Resistance is no action: it is ready while
		# uses are left, even to a paralyzed monster. A lair action needs the creature in its lair and able to act.
		"legendary_resistance":
			return int(c.get("legendary_res", 0)) > 0
		"lair_action":
			return c.get("in_lair", false) and c.get("lair_acts", null) is Array and not c.lair_acts.is_empty() \
				and not is_incapacitated(c) and int(c.get("hp", 0)) > 0
	if FIX_SPELLS.has(id):
		if not can_react_spell(c) or not c.get("form", {}).is_empty():
			return false
		var own: bool = knows_spell(c, id) and not (c.get("word_lost", null) is Dictionary and c.word_lost.has(id)) \
			and (lowest_slot(c, int(FIX_SPELLS[id])) > 0 or (id == "hellish_rebuke" and res_left(c, "innate_hellish_rebuke") > 0) or free_cast_level(c, id) > 0)
		# Or a scroll of it, read as the reaction (pay_reaction_spell).
		return own or not reaction_scroll(c, id).is_empty()
	var fr: Dictionary = FIX_RULES.get(id, {})
	if fr.is_empty():
		return false
	if fr.has("feat") and not c.get("features", {}).has(fr.feat):
		return false
	if fr.has("res") and res_left(c, fr.res) < int(fr.get("n", 1)):
		return false
	if fr.has("tag") and not has_tag(c, fr.tag):
		return false
	if fr.get("react", false) and not can_react(c):
		return false
	return true

## True when `c` is a player's character who gets asked before `id` is used.
func fix_manual(c: Dictionary, id: String) -> bool:
	# A monster's lair action or Legendary Resistance: the DM decides for the monsters they run (the game decides for
	# the ones it plays, and for a monster a player runs that player is asked). Legendary Resistance is no action: a
	# paralyzed dragon still decides (an incapacitated one takes no lair action at all, see CombatEngine._lair_count20).
	if id in DM_FIX:
		return fix_ask and c.get("kind", "") != "pc" and (not s.get("legendary_auto", true) or int(c.get("owner", 1)) != 1) \
			and fix_mode(c, id) == "ask"
	return fix_ask and c.get("kind", "") == "pc" and not c.get("ai", false) and conscious(c) and fix_mode(c, id) == "ask"

## Is there any player's character who might be asked something? (The Session only keeps a snapshot to
## roll back to when this is true.)
func fix_any_manual() -> bool:
	for c in all_combatants():
		# A monster the DM runs, with lair actions or Legendary Resistance to decide on.
		if c.get("kind", "") != "pc" and alive(c) and (not s.get("legendary_auto", true) or int(c.get("owner", 1)) != 1) \
				and ((c.get("in_lair", false) and c.has("lair_acts")) or int(c.get("legendary_res", 0)) > 0):
			return true
		if c.get("kind", "") != "pc" or c.get("ai", false) or not conscious(c):
			continue
		for id in FIX_NAMES:
			if fix_mode(c, id) == "ask" and fix_ready(c, id):
				return true
	return false

## Should `c` use `id` now? For an automatic user that is `auto_rule` (the old behaviour: use it when it
## turns the roll around). For a player's character it is their answer, asked with `detail` as context.
## A character with the ability switched off never uses it.
func fix_use(c: Dictionary, id: String, auto_rule: bool, detail: String) -> bool:
	if fix_never(c, id):
		return false
	if not fix_manual(c, id):
		return auto_rule
	if _fix_muted(c, id):
		return false
	if _fix_autoed(c, id):
		return auto_rule
	if fix_n < fix_answers.size():
		fix_n += 1
		var a = fix_answers[fix_n - 1]
		return a != 0 if (a is int or a is float) else bool(a)
	if fix_wait.is_empty():
		fix_wait = {"cid": c.id, "key": id, "answers": fix_answers.duplicate(),
			"title": ("%s: make an opportunity attack?" % c.name) if id == "opportunity_attack" else "%s: use %s?" % [c.name, FIX_NAMES[id]], "detail": detail}
	return false

## Like fix_use for a choice among several ways to use `id` (Counterspell: which slot). `options` is
## [[label, value], ...] with whole numbers above 0; the answer is one of those values, or 0 for "no". An
## automatic user gets `auto_value`.
func fix_pick(c: Dictionary, id: String, options: Array, auto_value: int, detail: String) -> int:
	if fix_never(c, id) or options.is_empty():
		return 0
	if not fix_manual(c, id):
		return auto_value
	if _fix_muted(c, id):
		return 0
	if _fix_autoed(c, id):
		return auto_value
	if fix_n < fix_answers.size():
		fix_n += 1
		var a = fix_answers[fix_n - 1]
		var v: int = int(a) if (a is int or a is float) else (int(options[0][1]) if bool(a) else 0)
		return v if options.any(func(o): return int(o[1]) == v) else 0
	if fix_wait.is_empty():
		fix_wait = {"cid": c.id, "key": id, "answers": fix_answers.duplicate(),
			"title": "%s: use %s?" % [c.name, FIX_NAMES[id]], "detail": detail, "options": options.duplicate(true)}
	return 0

func _fix_muted(c: Dictionary, id: String) -> bool:
	var mk := "%s|%s" % [str(c.id), id]
	return fix_mutes.has(mk) and fix_n >= int(fix_mutes[mk])

## Answered "always" (FIX_ALWAYS) earlier in this request: from there on the ability is automatic.
func _fix_autoed(c: Dictionary, id: String) -> bool:
	var mk := "%s|%s|auto" % [str(c.id), id]
	return fix_mutes.has(mk) and fix_n >= int(fix_mutes[mk])

## The result of using a roll-fixing ability: an automatic user always stops there (as before); a player's
## character stops only if the roll now succeeds and otherwise may try another ability.
## Returns {} to carry on.
func _fix_result(c: Dictionary, id: String, ok: bool, notes: PackedStringArray, out: Dictionary) -> Dictionary:
	if ok or not fix_manual(c, id):
		out.note = ", ".join(notes)
		return out
	return {}

# ================================================================ saving throws

## The ability `t` picks to save with when it gets the choice (Nature's Wrath: STR or DEX): the higher bonus,
## counting the disadvantage a restrained creature has on DEX saves as -5.
func best_save(t: Dictionary, abilities: Array) -> String:
	var best: String = str(abilities[0])
	var bv := -999
	for ab in abilities:
		var v: int = int(t.get("save_bonus", {}).get(ab, ability_mod(t, ab)))
		if ab == "dex" and (has_cond(t, "restrained") or squeezed(t)):
			v -= 5
		if v > bv:
			bv = v
			best = str(ab)
	return best

## Returns true on success. src may be {} for environmental effects.
## Advantage on a save against being turned: a ghast and the ghouls within 30 ft of it (Turning Defiance, MM p.148),
## and a death knight and the undead of its side within 60 ft of it while it isn't incapacitated (Marshal Undead,
## MM p.47).
func turn_save_advantage(t: Dictionary) -> bool:
	# Turn Resistance (a lich, MM p.202), or a mummy lord's lair action (until initiative count 20 next round).
	if t.get("tags", {}).has("turn_resistance") or mod_any(t, "turn_adv"):
		return true
	for o in all_combatants():
		if not alive(o) or int(o.get("hp", 0)) <= 0 or not same_space(o, t):
			continue
		var tg = o.get("tags", {})
		if tg.has("turning_defiance") and (o.id == t.id or (str(t.get("monster_id", "")) == "ghoul" and dist(o, t) <= 30)):
			return true
		if tg.has("marshal_undead") and not is_incapacitated(o) \
				and (o.id == t.id or (str(t.get("type", "")) == "undead" and not hostile(o, t) and dist(o, t) <= 60)):
			return true
	return false

func saving_throw(t: Dictionary, ability: String, dc: int, src: Dictionary, opts := {}) -> bool:
	if not src.is_empty():
		adv_struck(src, t)
	var spell: bool = opts.get("spell", false)
	var magic: bool = spell or opts.get("magic", false)
	if ability in ["str", "dex"]:
		for cond in ["paralyzed", "stunned", "unconscious", "petrified"]:
			if has_cond(t, cond):
				log_line("  %s automatically fails the %s save (%s)." % [nm(t), ability.to_upper(), cond])
				return _legendary_or_fail(t)
	var adv = false
	var dis = false
	if t.tags.has("magic_resistance") and magic: adv = true
	# Charm Person and its kin: advantage if the caster or their companions are fighting the target (PHB p.221, 235).
	if str(opts.get("spell_id", "")) in ["charm_person", "charm_monster", "dominate_person", "dominate_beast", "dominate_monster", "modify_memory"] \
			and s.in_combat and not src.is_empty() and hostile(src, t):
		adv = true
	if magic and _holy_avenger_aura(t): adv = true
	if WM.candle_adv(self, t): adv = true   # a Candle of Invocation of their alignment
	# Armory chat 14: Euryale's curse, Demon Armor against demons, a curse or artifact on saves.
	var csm: Dictionary = CS.save_mods(self, t, src, ability, opts)
	if csm.get("adv", false): adv = true
	if csm.get("dis", false): dis = true
	if spell and not src.is_empty() and str(t.get("spell_turn", "")) == str(src.get("id", "?")): adv = true   # Ring of Spell Turning
	if t.tags.has("spellguard") and spell: adv = true   # Spellguard Shield   (also a Mantle of Spell Resistance, a Scarab of Protection)
	if t.tags.has("poison_save_adv") and (opts.get("dmg_type", "") == "poison" or opts.get("cond", "") == "poisoned"): adv = true   # Belt of Dwarvenkind
	if t.tags.has("adaptation") and (opts.get("dmg_type", "") == "poison" or opts.get("cond", "") == "poisoned" or opts.get("gas", false)): adv = true   # Necklace of Adaptation
	if t.tags.has("dragon_mail") and not src.is_empty() and str(src.get("type", "")) == "dragon" and (opts.get("cond", "") == "frightened" or ability in ["dex", "con"] and opts.has("dmg_type")): adv = true   # Dragon Scale Mail: Frightful Presence and breath
	if t.tags.has("gnome_cunning") and magic and ability in ["int", "wis", "cha"]: adv = true
	if ability == "dex" and t.features.has("danger_sense") and not has_cond(t, "blinded"): adv = true
	if ability == "str" and has_tag(t, "rage"): adv = true
	if ability == "dex" and has_tag(t, "dodge"): adv = true
	if ability == "dex" and (has_cond(t, "restrained") or squeezed(t)): dis = true   # squeezing: PHB p.192
	var cc: String = opts.get("cond", "")
	if cc == "charmed" and t.tags.has("fey_ancestry"): adv = true
	if cc == "frightened" and t.tags.has("brave"): adv = true
	if cc in ["charmed", "frightened"] and t.tags.has("dark_devotion"): adv = true
	if cc == "turned" and turn_save_advantage(t): adv = true
	# Among the Dead (Undying warlock 1st): advantage on saves against disease.
	if opts.get("disease", false) and t.get("features", {}).has("among_the_dead"): adv = true
	# Steel Will (Hunter 7th), Psychic Defenses (Aberrant Mind 6th): advantage against fear (and charm).
	if cc == "frightened" and str(t.get("choices", {}).get("defensive_tactics", "")) == "steel_will" and t.get("features", {}).has("defensive_tactics"): adv = true
	if cc in ["charmed", "frightened"] and t.get("features", {}).has("psychic_defenses"): adv = true
	# Beguiling Twist (Fey Wanderer 7th): advantage on saves against being charmed or frightened.
	if cc in ["charmed", "frightened"] and t.get("features", {}).has("beguiling_twist"): adv = true
	# Tokens of the Departed (Phantom 9th): holding a soul trinket, advantage on Constitution saves.
	if ability == "con" and int(t.get("soul_trinkets", 0)) > 0: adv = true
	# Magical Ambush (Arcane Trickster 9th): a creature saves at disadvantage against a spell the hidden trickster cast.
	if spell and not src.is_empty() and src.get("features", {}).has("magical_ambush") and src.get("turn", {}).get("ambush_cast", false) and hostile(src, t):
		dis = true
	# Spell Resistance (Abjuration 14th): advantage on saves against spells.
	if spell and t.get("features", {}).has("spell_resistance"): adv = true
	# Countercharm (bard 6th): advantage on saves against being frightened or charmed.
	if cc in ["charmed", "frightened"] and has_tag(t, "countercharm"): adv = true
	if (cc == "poisoned" or opts.get("dmg_type", "") == "poison") and t.tags.has("dwarven_resilience"): adv = true
	if opts.get("concentration", false) and (t.get("feats", []).has("war_caster") or "eldritch_mind" in t.get("invocations", [])): adv = true
	if opts.get("heightened", false) or opts.get("dis", false): dis = true
	# The roll box's advantage / disadvantage switch (Session._group_roll).
	if int(opts.get("adv", 0)) > 0: adv = true
	if int(opts.get("adv", 0)) < 0: dis = true
	# Holy Nimbus (Oath of Devotion 20th): advantage on saves against spells cast by fiends and undead.
	if spell and has_tag(t, "holy_nimbus") and str(src.get("type", "")) in ["fiend", "undead"]: adv = true
	# Elder Champion (Oath of the Ancients 20th): enemies within 10 ft save at disadvantage against the paladin's
	# spells and Channel Divinity options.
	if not src.is_empty() and src.has("pos") and has_tag(src, "elder_champion") and hostile(src, t) and dist(src, t) <= 10 \
			and (opts.get("cd", false) or (spell and str(src.get("casting_class", "")) == "paladin")):
		dis = true
	# Armor or a shield worn without proficiency: disadvantage on STR and DEX saves.
	if ability in ["str", "dex"] and t.get("armor_unproficient", false): dis = true
	if ability in ["str", "dex", "con"] and Inventory.encumbrance_of(s, t).get("dis", false): dis = true
	# Antitoxin: advantage on saves against poison.
	if (cc == "poisoned" or opts.get("dmg_type", "") == "poison") and mod_any(t, "poison_save_adv"): adv = true
	# Effects granting advantage on some saves (Beacon of Hope: WIS; Circle of Power: against spells).
	for v in mod_list(t, "save_adv"):
		if v is Array and ability in v:
			adv = true
	if spell and mod_any(t, "save_adv_spell"): adv = true
	# Circle of Power (PHB p.221): advantage on saves against spells and other magical effects inside the aura.
	if magic and in_circle_of_power(t): adv = true
	# Disadvantage on some saves (Power Word Pain, Reduce, Blinding Sickness); exhaustion 3+ on all.
	for v in mod_list(t, "save_dis"):
		if v is Array and ability in v:
			dis = true
	if exhaustion(t) >= 3: dis = true
	# Eldritch Strike (Eldritch Knight 10th): hit by the knight's weapon since the end of its last turn, the creature
	# saves at disadvantage against the knight's next spell.
	if spell and not src.is_empty() and t.has("effects"):
		for e in t.effects:
			if e.get("tag", "") == "eldritch_strike" and str(e.get("src", "")) == str(src.get("id", "?")):
				dis = true
				t.effects.erase(e)
				log_line("  (Eldritch Strike: %s saves at disadvantage.)" % nm(t))
				break
	# Unbreakable Majesty: a creature that saved against the bard's majesty resists the bard's spells at disadvantage.
	if spell and not src.is_empty() and t.has("effects") and t.effects.any(func(x): return x.get("tag", "") == "majesty_dis" and str(x.get("src", "")) == str(src.get("id", "?"))):
		dis = true
	# Hill Rune (Rune Knight 7th), known: advantage on saves against being poisoned.
	if cc == "poisoned" and "hill" in Rules.runes_known(t.get("features", {}), t.get("choices", {})): adv = true
	# Storm Rune (Rune Knight): a knight in its prophetic state turns a save its way with its reaction.
	var sk := _storm_rune_by(t, src, "%s makes a %s save (DC %d)." % [t.get("name", "?"), ability.to_upper(), dc])
	if not sk.is_empty():
		if hostile(sk, t): dis = true
		else: adv = true
	# Wild Magic Surge: the next spell the sorcerer casts that calls for a save is resisted at disadvantage.
	if spell and not src.is_empty() and src.has("effects") and has_tag(src, "surge_save_dis"): dis = true
	# Hound of Ill Omen (Shadow Magic 6th): with the sorcerer's hound beside it, the quarry saves at disadvantage
	# against the sorcerer's spells.
	if spell and not src.is_empty() and t.has("pos") and all_combatants().any(func(o): return alive(o) and int(o.get("hp", 0)) > 0 \
			and str(o.get("hound_of", "")) == str(src.get("id", "?")) and str(o.get("hound_target", "")) == str(t.id) and o.has("pos") and dist(o, t) <= 5):
		dis = true
	# Corona of Light: enemies of the cleric in its bright light save at disadvantage against spells dealing fire or radiant.
	if spell and str(opts.get("dmg_type", "")) in ["fire", "radiant"] and _in_corona(t):
		dis = true
	# Silvery Barbs' gift: advantage on the next roll.
	for e in t.effects:
		if e.get("one_roll", false):
			adv = true
	remove_effects_where(t, func(e): return e.get("one_roll", false))
	if spend_inspiration(t, "%s save" % ability.to_upper()):
		adv = true
	# Wand of Binding: the reaction and a charge for advantage against being paralyzed or restrained.
	if not adv and WS.binding_adv(self as CombatEngine, t, cc):
		adv = true
	var a = 1 if adv and not dis else (-1 if dis and not adv else 0)
	# Drunkard's Luck (Drunken Master 11th): 2 ki cancel the disadvantage.
	if a < 0 and drunkards_luck(t, "%s makes a %s save (DC %d) with disadvantage." % [str(t.get("name", "?")), ability.to_upper(), dc], true):
		a = 0
	var bonus = int(t.save_bonus.get(ability, 0))
	# Antimagic Field: a magic item's bonus to saves (a Ring or Cloak of Protection) is suppressed in the sphere.
	if t.get("amf_base", null) is Dictionary and amf_on() and in_antimagic(t):
		bonus = int(t.amf_base.get("save_bonus", {}).get(ability, bonus))
	if not t.form.is_empty() and ability in ["str", "dex", "con"]:
		bonus = ability_mod(t, ability)
	bonus += score_shift(t, ability)
	bonus += _aura_of_protection(t)
	bonus += int(csm.get("bonus", 0))
	# Flat bonuses to some saves (Frost Rune: +2 to STR and CON).
	for v in mod_list(t, "save_flat"):
		if v is Dictionary:
			bonus += int(v.get(ability, 0))
	# Durable Magic (War Magic 10th): +2 to saves while concentrating on a spell.
	if t.get("features", {}).has("durable_magic") and not t.get("conc", {}).is_empty():
		bonus += 2
	# Soul of Artifice (artificer 20th): +1 to all saves per magic item the artificer is attuned to.
	if t.get("features", {}).has("soul_of_artifice") and t.get("inventory", null) is Array:
		bonus += Inventory.attuned_count(t)
	# Cover (the DM's half or three-quarters, Twilight Shroud): +2 or +5 to DEX saves.
	# Walls between the effect's point of origin and the creature (opts.cover_from, a point in squares) count too.
	if ability == "dex" and not opts.get("no_cover", false):
		bonus += cover_bonus(t)
		if opts.get("cover_from", null) is Vector2:
			bonus += maxi(0, wall_cover_from(opts.cover_from, t) - cover_bonus(t))
		elif opts.get("cover_by", null) is Dictionary:
			bonus += maxi(0, wall_cover(opts.cover_by, t) - cover_bonus(t))
	if opts.get("concentration", false) and has_tag(t, "bladesong"):
		bonus += maxi(1, int(t.mods.int))
	# The roll box's flat modifier (a DM ruling: +2 for a good idea, -2 for a slippery ledge).
	bonus += int(opts.get("mod", 0))
	var extra = ""
	for dexp in mod_list(t, "save_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus += r
		extra += " +%d" % r
	for dexp in mod_list(t, "save_penalty_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus -= r
		extra += " -%d" % r
	# One-shot save modifiers (Resistance cantrip, Mind Sliver).
	remove_effects_where(t, func(e): return e.get("one_save", false))
	var rr = Dice.roll_d20(a, t.tags.has("halfling_lucky"))
	# Portent (Divination 2nd): a diviner who can see the creature swaps the d20 for a foretelling roll.
	var pv: int = _portent_roll(t, ability, dc, bonus, src)
	if pv > 0:
		rr = {"roll": pv, "rolls": [pv]}
	# Starry Form, Dragon (Stars 2nd): a d20 of 9 or lower counts as 10 on a save to keep concentration.
	# Trance of Order (Clockwork Soul 14th): a d20 of 9 or lower counts as 10 on every save.
	if ((opts.get("concentration", false) and has_tag(t, "starry_dragon")) or has_tag(t, "trance_of_order")) and int(rr.roll) < 10:
		rr = {"roll": 10, "rolls": [10]}
	var total: int = int(rr.roll) + bonus
	var ok = total >= dc
	var how = " (adv)" if a > 0 else (" (dis)" if a < 0 else "")
	var line = "  %s %s save: %d%s = %d vs DC %d" % [nm(t), ability.to_upper(), rr.roll, how, total, dc]
	if not ok:
		var res = _save_helpers(t, ability, dc, total, a, bonus, rr.get("rolls", [rr.roll]))
		ok = res.ok
		total = res.total
		if res.note != "":
			line += " → " + res.note + " = %d" % total
	elif _silvery_barbs(t, src, 60, not src.is_empty() and hostile(src, t) and spell,
			"%s passed a %s save: %d against DC %d." % [t.name, ability.to_upper(), total, dc]):
		var r3 = Dice.roll_d20(a)
		var low: int = mini(int(r3.roll) + bonus, total)
		line += " → Silvery Barbs forces a reroll: %d" % low
		total = low
		ok = total >= dc
	elif not src.is_empty() and hostile(src, t):
		# Chronurgist allies of the caster can force an enemy to reroll a successful save.
		for p in allies_of(src):
			if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, t) <= 30 and opts.get("spell", false):
				spend_res(p, "chronal_shift")
				use_reaction(p)
				var r2 = Dice.roll_d20(a)
				total = int(r2.roll) + bonus
				ok = total >= dc
				line += " → %s's Chronal Shift forces a reroll: %d" % [nm(p), total]
				break
		# Cosmic Omen (Stars 6th), woe: a druid within 30 ft of the creature subtracts a d6 from its save.
		if ok:
			for p in allies_of(src):
				if res_left(p, "cosmic_omen") <= 0 or not can_react(p) or _omen(p) != "woe" or dist(p, t) > 30 or not can_see(p, t):
					continue
				if fix_use(p, "cosmic_omen", total - dc < 3, "%s made a %s save: %d against DC %d. Cosmic Omen (woe): subtract a d6?" % [t.name, ability.to_upper(), total, dc]):
					spend_res(p, "cosmic_omen")
					use_reaction(p)
					var wd: int = Dice.d(6)
					total -= wd
					ok = total >= dc
					line += " → %s's Cosmic Omen -%d = %d" % [nm(p), wd, total]
				break
		# Convergent Future (Chronurgy 14th): a chronurgist on the other side decides the save fails.
		if ok:
			var cfp: Dictionary = _convergent_future(t, false, "%s made a %s save: %d against DC %d." % [t.name, ability.to_upper(), total, dc], spell and str(src.get("id", "")) != "")
			if not cfp.is_empty():
				total = dc - 1
				ok = false
				line += " → %s's Convergent Future: it fails" % nm(cfp)
	# A Staff of Charming against an enchantment aimed at its holder alone (armory chat 10).
	if t.has("charm_ward"):
		var was_ok: bool = ok
		ok = WS.save_hook(self as CombatEngine, t, src, ok, spell)
		if ok and not was_ok:
			line += " → Staff of Charming"
	# A Scarab of Protection against a necromancy spell or an undead (armory chat 11).
	if not ok and t.tags.has("scarab") and WW.scarab_hook(self as CombatEngine, t, src, spell):
		ok = true
		line += " → Scarab of Protection"
	# Astromancy Archive (armory chat 17): a wizard nearby adds a d4 to an ally's save that just missed.
	if not ok:
		var astro: int = Inventory.FN.save_assist(self, t, total, dc)
		if astro > 0:
			total += astro
			ok = total >= dc
			line += " → Astromancy Archive +%d = %d" % [astro, total]
	t.last_save_margin = total - dc   # how badly a save failed (Drow Poison)
	line += "  [color=%s]%s[/color]" % ["#7fdc7f" if ok else "#ff7f7f", "SUCCESS" if ok else "FAIL"]
	dice_event(t.id, "%s save · DC %d" % [ability.to_upper(), dc], d20_faces(rr), bonus, total, "SUCCESS" if ok else "FAIL", str(src.get("id", "")))
	log_line(line)
	if not ok and spell and opts.get("dmg_type", "") == "fire" and t.tags.has("helm_gems"):
		WW.backlash(self as CombatEngine, t)   # a Helm of Brilliance under a fire spell
	if not ok:
		var lres := _legendary_or_fail(t)
		if not lres and has_method("_unstable_backlash"):
			call("_unstable_backlash", t, "failed a %s save" % ability.to_upper())
		return lres
	if cc in ["charmed", "frightened"]:
		_beguiling_twist(t, cc, src)
	return true

## Beguiling Twist (Fey Wanderer 7th): when a creature within 120 ft of the ranger succeeds on a save against being
## charmed or frightened, the ranger's reaction turns the magic on another creature within 120 ft: a WIS save
## against the ranger's spell DC or it is charmed or frightened (the ranger's pick) by the ranger for 1 minute,
## repeating the save at the end of each of its turns.
func _beguiling_twist(saver: Dictionary, cond: String, src: Dictionary) -> void:
	if not s.get("in_combat", false):
		return
	for p in all_combatants():
		if not p.get("features", {}).has("beguiling_twist") or not can_react(p) or is_incapacitated(p) or not p.has("pos") or dist(p, saver) > 120:
			continue
		var best: Dictionary = {}
		for o in enemies_of(p):
			if o.id == saver.id or not alive(o) or o.hp <= 0 or dist(p, o) > 120 or not can_see(p, o) or has_cond(o, "charmed") or has_cond(o, "frightened"):
				continue
			if best.is_empty() or int(o.hp) > int(best.hp):
				best = o
		if best.is_empty():
			continue
		if not fix_use(p, "beguiling_twist", true, "%s resisted being %s. Beguiling Twist: turn the magic on %s?" % [saver.get("name", "?"), cond, best.name]):
			continue
		use_reaction(p)
		var dc: int = best_spell_dc(p)
		var pick: String = cond   # the same condition the saver shook off
		log_line("%s twists the fey magic toward %s (Beguiling Twist)." % [nm(p), nm(best)])
		if not saving_throw(best, "wis", dc, p, {"magic": true, "cond": pick}):
			add_effect(best, {"name": "Beguiling Twist", "cond": pick, "src": p.id, "rounds": 10, "tick_cid": best.id, "tick_on": "end",
				"save_ends": {"ability": "wis", "dc": dc}})
			log_line("  %s is %s by %s for a minute." % [nm(best), pick, nm(p)])
		return

## Silvery Barbs (reaction, 60 ft): a creature hostile to `roller` that knows the spell spends a slot
## and its reaction to make `roller` reroll a success and keep the lower roll, then gives an ally
## (the creature `roller` was acting against, if it's on the caster's side) advantage on its next
## attack roll or save. Returns true when the reroll is forced.
## The spell answers any success by a creature the caster can see: a player is asked each time (`what` says
## what just happened), until they switch the question off; an automatic caster uses it when `auto_ok`.
func _silvery_barbs(roller: Dictionary, against: Dictionary, rng: int, auto_ok := true, what := "") -> bool:
	for p in all_combatants():
		if not alive(p) or not hostile(p, roller) or not fix_ready(p, "silvery_barbs"):
			continue
		if dist(p, roller) > rng or not can_see(p, roller):
			continue
		if not fix_use(p, "silvery_barbs", auto_ok, (what + " " if what != "" else "") + "Cast Silvery Barbs? It rerolls and must use the lower roll, and an ally gets advantage on its next roll."):
			continue
		pay_reaction_spell(p, "silvery_barbs")
		use_reaction(p)
		log_line("  %s casts [b]Silvery Barbs[/b] on %s!" % [nm(p), nm(roller)])
		var friend: Dictionary = against if not against.is_empty() and not hostile(p, against) and alive(against) else p
		add_effect(friend, {"name": "Silvery Barbs", "src": p.id, "spell": "silvery_barbs", "one_roll": true, "mods": {"advantage_attack": true}, "rounds": 10, "tick_cid": p.id})
		return true
	return false

## Temporal Shunt (reaction, 120 ft): when `actor` attacks or casts against the shunter's side, it makes
## a WIS save or vanishes until the end of the shunter's next turn, wasting the attack or spell.
## Only worth a slot for a leveled spell or an attack on a badly hurt ally. Returns true if it vanished.
func temporal_shunt(actor: Dictionary, victim: Dictionary, spell_level: int) -> bool:
	var worth: bool = spell_level > 0 or (not victim.is_empty() and victim.hp <= victim.max_hp / 2)
	for p in all_combatants():
		if not alive(p) or not hostile(p, actor) or not fix_ready(p, "temporal_shunt"):
			continue
		if dist(p, actor) > 120 or not can_see(p, actor):
			continue
		var doing: String = "%s is casting a spell." % actor.name if spell_level > 0 else "%s is attacking %s." % [actor.name, victim.get("name", "someone")]
		if not fix_use(p, "temporal_shunt", worth, doing + " Cast Temporal Shunt (5th-level slot)? On a failed WIS save it vanishes and the effort is wasted."):
			continue
		var by_scroll: bool = not knows_spell(p, "temporal_shunt") or lowest_slot(p, 5) <= 0
		var dc: int = best_spell_dc(p)
		if by_scroll:
			var sc: Dictionary = reaction_scroll(p, "temporal_shunt")
			dc = int(Inventory.def(sc).get("scroll", {}).get("dc", dc))
			Inventory.read_scroll(self, p, sc)
		else:
			spend_slot(p, lowest_slot(p, 5))
		use_reaction(p)
		log_line("  %s casts [b]Temporal Shunt[/b] at %s!" % [nm(p), nm(actor)])
		if saving_throw(actor, "wis", dc, p, {"spell": true}):
			return false
		add_effect(actor, {"name": "Shunted", "cond": "banished", "src": p.id, "spell": "temporal_shunt", "rounds": 1, "tick_cid": p.id, "tick_on": "end"})
		log_line("  %s blinks out of time; its effort is wasted." % nm(actor))
		return true
	return false

## Legendary Resistance (MM p.11): "If the creature fails a saving throw, it can choose to succeed instead." The game
## always does for the monsters it plays; a DM running the monster is asked.
func _legendary_or_fail(t: Dictionary) -> bool:
	if int(t.get("legendary_res", 0)) > 0 and fix_use(t, "legendary_resistance", true,
			"%s failed a saving throw. Spend one of its %d Legendary Resistances to succeed instead?" % [str(t.get("name", "")), int(t.legendary_res)]):
		t.legendary_res = int(t.legendary_res) - 1
		log_line("  %s uses Legendary Resistance to succeed instead! (%d left)" % [nm(t), t.legendary_res])
		float_text(t.id, "Legendary Resistance", "#ffd166")
		return true
	return false

## Corona of Light (Light Domain 17th): `t` stands in the bright light (60 ft) of a hostile cleric's corona.
func _in_corona(t: Dictionary) -> bool:
	for o in all_combatants():
		if alive(o) and o.id != t.id and has_tag(o, "corona_of_light") and hostile(o, t) and dist(o, t) <= 60 and los(o, t):
			return true
	return false

## Cover the DM (or the creature's player) set by hand: 0, 2 (half) or 5 (three-quarters), kept on the creature
## as "cover" until it moves (CombatEngine.move) or the cover is cleared.
const COVER_NAMES := {0: "no cover", 2: "half cover", 5: "three-quarters cover"}

func manual_cover(t: Dictionary) -> int:
	var v: int = int(t.get("cover", 0))
	return v if v in [2, 5] else 0

## The cover bonus to AC and DEX saves: the better of the hand-set cover and Half cover from an aura (covers
## don't add up: only the best one counts, PHB p.196).
func cover_bonus(t: Dictionary) -> int:
	return maxi(manual_cover(t), half_cover_bonus(t))

# ---------------------------------------------------------------- cover from walls
# DMG p.251: the attacker picks a corner of one of its squares and traces lines to the four corners of one square
# the target is in. One or two lines cut by a wall (a closed door, a solid object: anything that blocks sight) give
# half cover (+2), three or four three-quarters cover (+5). The attacker gets the best corner and square. Total
# cover is no line of sight at all, which targeting already refuses. Creatures in the way don't count (the user's
# call). The DM's "Automatic cover" switch (state.auto_cover, default on) turns it off.

func auto_cover_on() -> bool:
	return bool(s.get("auto_cover", true))

## Cover the walls give `t` against an attack from `a`: 0, 2 (half) or 5 (three-quarters).
func wall_cover(a: Dictionary, t: Dictionary) -> int:
	if not auto_cover_on() or a.is_empty() or not a.has("pos") or not t.has("pos") or a.get("id", "") == t.get("id", "") or not same_space(a, t):
		return 0
	# Armory chat 26: standing in a trench is half cover from anyone not beside it (Digging).
	var tc: int = MapObjects.DIG.trench_cover(self, a, t)
	# Armory chat 27: crouched beside a barricade, half cover from across it (Building).
	tc = maxi(tc, MapObjects.BLD.barricade_cover(self, a, t))
	# Combat test chat 13: a Blade Barrier between them is three-quarters cover.
	if s.get("zones", []).any(func(z): return int(z.get("data", {}).get("cover", 0)) > 0):
		tc = maxi(tc, zone_cover(center_of(a), t, occupied_cells(a)))
	if tc > 0:
		return maxi(tc, _cover_value(_best_wall_lines(a, t)))
	return _cover_value(_best_wall_lines(a, t))

func _best_wall_lines(a: Dictionary, t: Dictionary) -> int:
	var corners := {}
	for p in occupied_cells(a):
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			corners[p + d] = true
	# The walls that could stand in the way are gathered once for every corner (_walls_near); each corner's own
	# search box (see _blocked_lines) lies inside theirs, and a wall outside a corner's box can't cross its lines.
	var tc: Array = occupied_cells(t)
	var skip := {}
	for q in tc:
		skip[q] = true
	for q in occupied_cells(a):
		skip[q] = true
	var lo := Vector2i(tc[0])
	var hi := lo
	for q in tc + corners.keys():
		lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
		hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
	var walls := _walls_near(lo, hi, skip)
	var best := 4
	for k in corners:
		best = mini(best, _lines_blocked_by(Vector2(k), tc, walls))
		if best == 0:
			break
	return best

## The squares that block sight in the box lo..hi grown by one, less those in `skip` (see _blocked_lines).
func _walls_near(lo: Vector2i, hi: Vector2i, skip: Dictionary) -> Array:
	var walls: Array = []
	var plain: bool = not s.get("force_on", false) and not s.get("opaque_on", false)
	var w: int = s.w
	var h: int = s.h
	var cells: PackedByteArray = s.cells
	for x in range(lo.x - 1, hi.x + 2):
		for y in range(lo.y - 1, hi.y + 2):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var wc := Vector2i(x, y)
			if skip.has(wc):
				continue
			# (With no Wall of Force or opaque zone switched on, only walls block sight: see los_cells.)
			if (cells[y * w + x] == WALL) if plain else blocks_sight(wc):
				walls.append(wc)
	return walls

## _blocked_lines from corner `p` to the target squares `tc`, given the walls around them. A wall whose inside
## (the square less _seg_hits_cell's 0.02 margin) lies wholly to one side of a line's extent can't cross it.
func _lines_blocked_by(p: Vector2, tc: Array, walls: Array) -> int:
	if walls.is_empty():
		return 0
	var best := 4
	for q in tc:
		var n := 0
		for d in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var e: Vector2 = Vector2(q) + d
			var x0: float = minf(p.x, e.x)
			var x1: float = maxf(p.x, e.x)
			var y0: float = minf(p.y, e.y)
			var y1: float = maxf(p.y, e.y)
			for wc in walls:
				if x1 <= wc.x + 0.02 or x0 >= wc.x + 0.98 or y1 <= wc.y + 0.02 or y0 >= wc.y + 0.98:
					continue
				if _seg_hits_cell(p, e, wc):
					n += 1
					break
		best = mini(best, n)
		if best == 0:
			break
	return best

## Cover the walls give `t` against an effect spreading from point `p` (in squares: a Fireball's centre).
func wall_cover_from(p: Vector2, t: Dictionary) -> int:
	if not auto_cover_on() or not t.has("pos"):
		return 0
	var zc := 0
	if s.get("zones", []).any(func(z): return int(z.get("data", {}).get("cover", 0)) > 0):
		zc = zone_cover(p, t, [Vector2i(floori(p.x), floori(p.y))])
	return maxi(zc, _cover_value(_blocked_lines(p, t, {})))

## Is effect `e` a Help (PHB p.192) that gives attacker `a` advantage? Only for the helper's allies: "your ally",
## never the helper itself (so a Mastermind's bonus-action Help can't set up its own Sneak Attack).
func helped_by(e: Dictionary, a: Dictionary) -> bool:
	return e.get("tag", "") == "helped" and str(e.get("for_team", "")) == str(a.get("team", "")) and str(e.get("src", "")) != str(a.get("id", ""))

## Cover creature `o` gives `t` against an attack from `a` (0, 2 or 5), traced like wall cover (DMG p.251): the
## attacker's best corner to the corners of t's square, counting the lines that pass through o's squares. Creatures
## don't add to wall cover in this game (the user's call); this is for features that ask whether a creature gives
## cover, like Misdirection.
func creature_cover(a: Dictionary, t: Dictionary, o: Dictionary) -> int:
	if not a.has("pos") or not t.has("pos") or not o.has("pos"):
		return 0
	var oc: Array = occupied_cells(o)
	var corners := {}
	for p in occupied_cells(a):
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			corners[p + d] = true
	var best := 4
	for k in corners:
		for q in occupied_cells(t):
			var n := 0
			for d in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				var e: Vector2 = Vector2(q) + d
				for w in oc:
					if _seg_hits_cell(Vector2(k), e, w):
						n += 1
						break
			best = mini(best, n)
	return _cover_value(best)

## Misdirection (Mastermind 13th, XGtE p.46): when `t` is targeted by an attack while a creature within 5 ft of it
## gives it cover against that attack, its reaction makes the attack target that creature instead. Asks first; an
## automatic mastermind only turns it on an enemy. Returns the creature the attack now targets.
func _misdirection(a: Dictionary, t: Dictionary) -> Dictionary:
	if not t.get("features", {}).has("misdirection") or not fix_ready(t, "misdirection") or not conscious(t) or not a.has("pos"):
		return t
	var best: Dictionary = {}
	for o in all_combatants():
		if o.id == a.id or o.id == t.id or not alive(o) or not o.has("pos") or not same_space(o, t) or dist(o, t) > 5:
			continue
		if creature_cover(a, t, o) <= 0:
			continue
		# An enemy of the mastermind first, then the nearest to the attacker.
		if best.is_empty() or (hostile(t, o) and not hostile(t, best)) or (hostile(t, o) == hostile(t, best) and dist(a, o) < dist(a, best)):
			best = o
	if best.is_empty():
		return t
	if not fix_use(t, "misdirection", hostile(t, best), "%s attacks %s, but %s stands in the way. Misdirection: turn the attack on %s?" % [a.name, t.name, best.name, best.name]):
		return t
	use_reaction(t)
	log_line("  %s slips behind %s: the attack goes to %s instead (Misdirection)." % [nm(t), nm(best), nm(best)])
	return best

func _cover_value(blocked: int) -> int:
	return 0 if blocked <= 0 else (2 if blocked <= 2 else 5)

## The fewest of the four lines from point `p` to the corners of one of t's squares that a wall cuts.
func _blocked_lines(p: Vector2, t: Dictionary, a: Dictionary) -> int:
	var tc: Array = occupied_cells(t)
	var skip := {}
	for q in tc:
		skip[q] = true
	if not a.is_empty():
		for q in occupied_cells(a):
			skip[q] = true
	var lo := Vector2i(floori(p.x), floori(p.y))
	var hi := lo
	for q in tc:
		lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
		hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
	var walls: Array = []
	for x in range(lo.x - 1, hi.x + 2):
		for y in range(lo.y - 1, hi.y + 2):
			var w := Vector2i(x, y)
			if not skip.has(w) and in_bounds(w) and blocks_sight(w):
				walls.append(w)
	if walls.is_empty():
		return 0
	var best := 4
	for q in tc:
		var n := 0
		for d in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var e: Vector2 = Vector2(q) + d
			for w in walls:
				if _seg_hits_cell(p, e, w):
					n += 1
					break
		best = mini(best, n)
		if best == 0:
			break
	return best

## Does the segment p-e pass through the inside of square w? (A line that only grazes a wall's edge or corner
## doesn't count, so two walls touching at a corner leave a gap a line can pass.)
static func _seg_hits_cell(p: Vector2, e: Vector2, w: Vector2i) -> bool:
	const EPS := 0.02
	var t0 := 0.0
	var t1 := 1.0
	var d := e - p
	for i in 2:
		var pp: float = p.x if i == 0 else p.y
		var dd: float = d.x if i == 0 else d.y
		var lo: float = (w.x if i == 0 else w.y) + EPS
		var hi: float = (w.x if i == 0 else w.y) + 1.0 - EPS
		if absf(dd) < 0.000001:
			if pp <= lo or pp >= hi:
				return false
			continue
		var ta: float = (lo - pp) / dd
		var tb: float = (hi - pp) / dd
		if ta > tb:
			var sw := ta
			ta = tb
			tb = sw
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
		if t0 >= t1:
			return false
	return true

## Inspiration (PHB p.125, 2014): a character with it who ticked "use it on my next roll" (toggle use_insp) gets
## advantage on that d20 roll, an attack, a save or a check, and the inspiration is spent. Returns true if spent.
func spend_inspiration(c: Dictionary, what: String) -> bool:
	if not c.get("inspiration", false) or not c.get("toggles", {}).get("use_insp", false):
		return false
	c.inspiration = false
	c.toggles.erase("use_insp")
	log_line("  [color=#ffd166]%s spends Inspiration: advantage on the %s.[/color]" % [nm(c), what])
	float_text(c.id, "Inspired!", "#ffd166")
	return true

## Half cover's +2 (AC and DEX saves) from an aura: Twilight Shroud inside a Twilight Sanctuary.
func half_cover_bonus(t: Dictionary) -> int:
	# Bulwark of Force (Psi Warrior 15th): a shimmering field of force.
	if has_tag(t, "bulwark_of_force"):
		return 2
	for a in _auras_affecting(t):
		if a.aura.get("half_cover", false) and not is_incapacitated(a.src):
			return 2
	# Fortified Position (Artillerist 15th): the artificer and its allies within 10 ft of its Eldritch Cannon.
	if t.has("pos"):
		for o in all_combatants():
			if str(o.get("cannon", "")) == "" or not alive(o) or not o.has("pos"):
				continue
			var art := C(str(o.get("summoner", "")))
			if not art.is_empty() and art.get("features", {}).has("fortified_position") and not hostile(art, t) and dist(o, t) <= 10:
				return 2
	return 0

## Aura of Protection (paladin 6th, PHB p.85): + the paladin's CHA modifier (at least +1) to the saves of the
## paladin and friendly creatures within 10 ft (30 ft at 18th), while the paladin is conscious. Two paladins'
## auras don't add up: only the best one counts (DMG p.252, the same feature twice).
func _aura_of_protection(t: Dictionary) -> int:
	var best = 0
	for p in allies_of(t):
		if p.features.has("aura_of_protection") and aura_awake(p):
			if p.id == t.id or (same_space(p, t) and dist(p, t) <= paladin_aura(p)):
				best = maxi(best, maxi(1, int(p.mods.cha)))
	return best

## The damage `t` takes from an effect it saved against (`ok`) with `ability`, of `amt` rolled. `half`: a success
## halves the damage (false: a success avoids it). `magical`: the effect is a spell or other magic.
## Evasion (monk and rogue 7th, PHB p.79, 96): against a DEX save for half damage, none on a success and half on a
## failure. Circle of Power (PHB p.221): a creature in the aura that succeeds on a save against a spell or magical
## effect for half damage takes none.
func save_dmg(t: Dictionary, ability: String, ok: bool, amt: int, half := true, magical := true) -> int:
	var evade: bool = half and ability == "dex" and t.get("features", {}).has("evasion")
	if ok:
		if not half or evade or (magical and in_circle_of_power(t)):
			return 0
		return amt / 2
	return amt / 2 if evade else amt

## save_dmg over damage of several types (Destructive Wave's thunder and radiant): the total is halved, rounded down once
## (PHB p.197: half of 10 is 5, not 2 + 2). Each part keeps its type; the odd point goes to the first part. In place.
func save_dmg_parts(t: Dictionary, ability: String, ok: bool, parts: Array, half := true, magical := true) -> void:
	var total := 0
	for p in parts:
		total += int(p.amount)
	var want: int = save_dmg(t, ability, ok, total, half, magical)
	var got := 0
	for p in parts:
		p.amount = save_dmg(t, ability, ok, int(p.amount), half, magical)
		got += int(p.amount)
	if want > got and not parts.is_empty():
		parts[0].amount = int(parts[0].amount) + want - got

## Circle of Power (PHB p.221): `t` stands within 30 ft of a creature friendly to it that keeps the circle up.
func in_circle_of_power(t: Dictionary) -> bool:
	if t.is_empty() or not t.has("pos"):
		return false
	for a in _auras_affecting(t):
		if a.aura.get("circle_of_power", false):
			return true
	return false

## `rolls`: the d20s rolled for the save (Lucky may use any of them).
func _save_helpers(t: Dictionary, ability: String, dc: int, total: int, adv: int, bonus: int, rolls: Array = []) -> Dictionary:
	var need = dc - total
	var notes: PackedStringArray = []
	var ctx := "%s failed a %s save: %d against DC %d." % [t.name, ability.to_upper(), total, dc]
	if res_left(t, "indomitable") > 0 and fix_use(t, "indomitable", true, ctx):
		spend_res(t, "indomitable")
		var r = Dice.roll_d20(adv)
		var nt: int = int(r.roll) + bonus
		notes.append("Indomitable reroll")
		var out = _fix_result(t, "indomitable", nt >= dc, notes, {"ok": nt >= dc, "total": nt})
		if not out.is_empty():
			return out
		total = nt
		need = dc - total
		ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Living Legend (Oath of Glory 20th): the paladin's reaction rerolls a failed save; the new roll stands.
	if has_tag(t, "living_legend") and can_react(t) and fix_use(t, "living_legend", true, ctx + " Use your reaction (Living Legend) to reroll it?"):
		use_reaction(t)
		var rl = Dice.roll_d20(adv)
		var ntl: int = int(rl.roll) + bonus
		notes.append("Living Legend reroll")
		var outl = _fix_result(t, "living_legend", ntl >= dc, notes, {"ok": ntl >= dc, "total": ntl})
		if not outl.is_empty():
			return outl
		total = ntl
		need = dc - total
		ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Diamond Soul (monk 14th): 1 ki to reroll a failed save. Fanatical Focus (Zealot 6th): once per rage.
	for rid in ["fanatical_focus", "diamond_soul"]:
		if fix_ready(t, rid) and fix_use(t, rid, true, ctx + " Reroll it (%s)?" % FIX_NAMES[rid]):
			if rid == "diamond_soul":
				spend_res(t, "ki")
			else:
				t.ff_used = true
			var rd = Dice.roll_d20(adv)
			var ntd: int = int(rd.roll) + bonus
			notes.append("%s reroll" % FIX_NAMES[rid])
			var outd = _fix_result(t, rid, ntd >= dc, notes, {"ok": ntd >= dc, "total": ntd})
			if not outd.is_empty():
				return outd
			total = ntd
			need = dc - total
			ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Dark One's Own Luck (Fiend 6th): add a d10, once per short rest.
	if res_left(t, "dark_ones_own_luck") > 0 and fix_use(t, "dark_ones_own_luck", need <= 6, ctx + " Add a d10 (Dark One's Own Luck)?"):
		spend_res(t, "dark_ones_own_luck")
		var dl: int = Dice.d(10)
		notes.append("Dark One's Own Luck +%d" % dl)
		var outl2 = _fix_result(t, "dark_ones_own_luck", total + dl >= dc, notes, {"ok": total + dl >= dc, "total": total + dl})
		if not outl2.is_empty():
			return outl2
		total += dl
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	if res_left(t, "lucky") > 0 and fix_use(t, "lucky", true, ctx):
		spend_res(t, "lucky")
		# PHB p.167: another d20, and the creature uses whichever it likes (with disadvantage, any of the three: SAC).
		var r2 = Dice.roll_d20(0)
		var best2: int = int(r2.roll)
		for x in rolls:
			best2 = maxi(best2, int(x))
		var nt2: int = maxi(best2 + bonus, total)
		notes.append("Lucky d20: %d" % int(r2.roll))
		var out2 = _fix_result(t, "lucky", nt2 >= dc, notes, {"ok": nt2 >= dc, "total": nt2})
		if not out2.is_empty():
			return out2
		total = nt2
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	for e in t.effects:
		if e.get("tag", "") == "bardic_inspiration":
			# An automatic user peeks at the die and only spends it when it is enough; a player decides first.
			var manual := fix_manual(t, "bardic_inspiration")
			var bi: int = 0 if manual else bardic_roll(e, "save")
			if fix_use(t, "bardic_inspiration", bi >= need, ctx):
				if manual:
					bi = bardic_roll(e, "save")
				bardic_spent(t, e, "save", bi, total + bi >= dc)
				notes.append("Bardic Inspiration +%d" % bi)
				var out3 = _fix_result(t, "bardic_inspiration", total + bi >= dc, notes, {"ok": true, "total": total + bi})
				if not out3.is_empty():
					return out3
				total += bi
				need = dc - total
				ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
				break
	if _bond_available(t) and fix_use(t, "emboldening_bond", need <= 4, ctx):
		var b: int = Dice.d(4)
		_spend_bond(t)
		if b >= need or fix_manual(t, "emboldening_bond"):
			notes.append("Emboldening Bond +%d" % b)
			var out4 = _fix_result(t, "emboldening_bond", total + b >= dc, notes, {"ok": true, "total": total + b})
			if not out4.is_empty():
				return out4
			total += b
			need = dc - total
			ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	# Protection of the Talisman: the wearer adds a d4 to a failed save (used when it could help).
	if need > 0:
		var td: int = talisman_d4(t, need, true)
		if td > 0:
			notes.append("Talisman +%d" % td)
			total += td
			need = dc - total
			if need <= 0:
				return {"ok": true, "total": total, "note": ", ".join(notes)}
			ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	if res_left(t, "favored_by_the_gods") > 0 and fix_use(t, "favored_by_the_gods", need <= 8, ctx):
		spend_res(t, "favored_by_the_gods")
		var fg: int = Dice.roll("2d4").total
		notes.append("Favored by the Gods +%d" % fg)
		var out5 = _fix_result(t, "favored_by_the_gods", total + fg >= dc, notes, {"ok": total + fg >= dc, "total": total + fg})
		if not out5.is_empty():
			return out5
		total += fg
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	for p in allies_of(t):
		if p.features.has("flash_of_genius") and can_react(p) and res_left(p, "flash_of_genius") > 0 and dist(p, t) <= 30:
			var add: int = maxi(1, int(p.mods.int))
			if fix_use(p, "flash_of_genius", add >= need, "%s (adds +%d)" % [ctx, add]):
				spend_res(p, "flash_of_genius")
				use_reaction(p)
				notes.append("%s's Flash of Genius +%d" % [p.name, add])
				var out6 = _fix_result(p, "flash_of_genius", total + add >= dc, notes, {"ok": total + add >= dc, "total": total + add})
				if not out6.is_empty():
					return out6
				total += add
				need = dc - total
				break
	# Bend Luck (Wild Magic 6th): a sorcerer's reaction and 2 sorcery points add a d4. Cosmic Omen (Stars 6th),
	# weal: a druid's reaction adds a d6. Both reach creatures within 30 ft the helper can see.
	for p in allies_of(t):
		if need <= 0:
			break
		if dist(p, t) > 30 or (p.id != t.id and not can_see(p, t)):
			continue
		for hid in ["bend_luck", "cosmic_omen"]:
			if need <= 0 or not fix_ready(p, hid) or (hid == "cosmic_omen" and _omen(p) != "weal"):
				continue
			var hd: int = 4 if hid == "bend_luck" else 6
			if fix_use(p, hid, need <= hd / 2, "%s (adds 1d%d)" % [ctx, hd]):
				if hid == "bend_luck":
					spend_res(p, "sorcery_points", 2)
				else:
					spend_res(p, "cosmic_omen")
				use_reaction(p)
				var hv: int = Dice.d(hd)
				notes.append("%s's %s +%d" % [p.name, FIX_NAMES[hid], hv])
				var outh = _fix_result(p, hid, total + hv >= dc, notes, {"ok": total + hv >= dc, "total": total + hv})
				if not outh.is_empty():
					return outh
				total += hv
				need = dc - total
	if t.features.has("arcane_deflection") and can_react(t) and need <= 4:
		use_reaction(t)
		_deflecting_shroud(t)
		return {"ok": true, "total": total + 4, "note": "Arcane Deflection +4"}
	for p in allies_of(t):
		if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, t) <= 30:
			spend_res(p, "chronal_shift")
			use_reaction(p)
			var r3 = Dice.roll_d20(adv)
			var nt3: int = int(r3.roll) + bonus
			notes.append("%s's Chronal Shift reroll" % p.name)
			if nt3 >= dc:
				return {"ok": true, "total": nt3, "note": ", ".join(notes)}
			total = nt3
			ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
			break
	# Convergent Future (Chronurgy 14th): a chronurgist decides the save succeeds, for a level of exhaustion.
	var cf: Dictionary = _convergent_future(t, true, ctx, int(t.hp) * 2 <= int(t.max_hp))
	if not cf.is_empty():
		notes.append("%s's Convergent Future" % cf.name)
		return {"ok": true, "total": maxi(total, dc), "note": ", ".join(notes)}
	return {"ok": false, "total": total, "note": ", ".join(notes)}

## Portent (Divination 2nd; three dice with Greater Portent at 14th): a diviner who can see `t` replaces its d20
## with one of the rolls foretold at the last long rest. On an enemy saving against the diviner's side it uses a
## die low enough to fail; on itself or an ally, one high enough to succeed when the save is a real risk.
## Returns the d20 to use, or 0.
func _portent_roll(t: Dictionary, ability: String, dc: int, bonus: int, src: Dictionary) -> int:
	for p in all_combatants():
		if not p.get("features", {}).has("portent") or p.get("portent", []).is_empty() or not alive(p) or is_incapacitated(p):
			continue
		if p.id != t.id and not can_see(p, t):
			continue
		var dice: Array = p.portent
		var pick := -1
		var auto := false
		if hostile(p, t):
			# Only against an effect from the diviner's side.
			if src.is_empty() or hostile(p, src):
				continue
			for i in dice.size():
				if int(dice[i]) + bonus < dc and (pick < 0 or int(dice[i]) > int(dice[pick])):
					pick = i
			auto = dc - bonus <= 12   # it would likely have succeeded
		else:
			for i in dice.size():
				if int(dice[i]) + bonus >= dc and (pick < 0 or int(dice[i]) < int(dice[pick])):
					pick = i
			auto = dc - bonus >= 9
		if pick < 0:
			continue
		if fix_use(p, "portent", auto, "%s is about to make a %s save (DC %d, %+d). Use your Portent roll of %d?" % [t.name, ability.to_upper(), dc, bonus, int(dice[pick])]):
			var v: int = int(dice[pick])
			dice.remove_at(pick)
			log_line("  %s's Portent: the d20 is a %d." % [nm(p), v])
			return v
	return 0

## A Stars druid's Cosmic Omen for the day: "weal" (even) or "woe" (odd), rolled once per long rest.
func _omen(p: Dictionary) -> String:
	if not p.has("omen"):
		p.omen = "weal" if Dice.d20() % 2 == 0 else "woe"
	return str(p.omen)

## Rolled after a long rest (and the first time a diviner fights): the Portent dice.
func roll_portent(c: Dictionary) -> void:
	if not c.get("features", {}).has("portent"):
		return
	var dice: Array = []
	for i in (3 if c.features.has("greater_portent") else 2):
		dice.append(Dice.d20())
	c.portent = dice
	log_line("%s foresees the day: Portent rolls %s." % [nm(c), str(dice)])

func spend_res_if(c: Dictionary, id: String) -> bool:
	return spend_res(c, id) if res_left(c, id) > 0 else false

## Emboldening Bond: the d4 can be added once per turn (anyone's turn) while another creature of the same
## bond is within 30 ft (60 ft with Expansive Bond).
func _bond_available(t: Dictionary) -> bool:
	if not has_tag(t, "bonded") or int(t.get("bond_serial", -1)) == _turn_key():
		return false
	return not bond_partners(t).is_empty()

## The serial of the turn being played (out of combat: -2, so the d4 is always ready between fights).
func _turn_key() -> int:
	return int(s.get("turn_serial", 0)) if s.get("in_combat", false) else -2

## Note that `t` added its bond d4 this turn.
func _spend_bond(t: Dictionary) -> void:
	t.bond_serial = _turn_key()

## The cleric whose Emboldening Bond `t` carries ({} if none).
func _bond_src(t: Dictionary) -> Dictionary:
	for e in t.effects:
		if e.get("tag", "") == "bonded":
			return C(str(e.get("src", "")))
	return {}

## How far a bond reaches: 30 ft, 60 ft with Expansive Bond (Peace Domain 17th).
func bond_range(t: Dictionary) -> int:
	var src := _bond_src(t)
	return 60 if not src.is_empty() and src.features.has("expansive_bond") else 30

## The other living creatures of `t`'s bond within its range.
func bond_partners(t: Dictionary) -> Array:
	var src := _bond_src(t)
	if src.is_empty():
		return []
	var rng := bond_range(t)
	var out: Array = []
	for o in all_combatants():
		if o.id == t.id or not alive(o) or (o.get("kind", "") == "pc" and o.hp <= 0 and o.death.dead):
			continue
		for e in o.effects:
			if e.get("tag", "") == "bonded" and str(e.get("src", "")) == str(src.id) and dist(o, t) <= rng:
				out.append(o)
				break
	return out

# ================================================================ attack rolls

## Resolve the d20 part of an attack. atk needs to_hit; opts: melee, spell, adv (extra), bonus.
## If Sanctuary makes the attacker switch targets, the result carries the new one as "target" (callers
## should resolve damage against res.get("target", t)).
func roll_attack(a: Dictionary, t: Dictionary, atk: Dictionary, opts := {}) -> Dictionary:
	var melee: bool = opts.get("melee", atk.get("melee", true))
	var reach: int = int(atk.get("reach", 5)) if melee else int(atk.get("long_range", atk.get("range", 0)))
	if opts.get("fixed_target", false):
		reach = -1  # reactions aimed at one creature (opportunity attack, Riposte) can't switch
	_sanct_attack = true
	var aimed: Dictionary = sanctuary_target(a, t, reach)
	_sanct_attack = false
	if aimed.is_empty():
		return {"hit": false, "crit": false, "nat": 0, "total": 0, "ac": eff_ac(t), "adv": 0, "sanctuary": true, "target": t}
	t = aimed
	adv_struck(a, t)
	_break_sanctuary(a, t)
	duel_turns_on(a, t, "attacked")
	if hostile(a, t) and not opts.get("fixed_target", false) and temporal_shunt(a, t, 0):
		return {"hit": false, "crit": false, "nat": 0, "total": 0, "ac": eff_ac(t), "adv": 0, "target": t}
	# Instinctive Charm (Enchantment 6th): the enchanter turns the attack on the creature nearest the attacker.
	if hostile(a, t) and not opts.get("fixed_target", false):
		t = _instinctive_charm(a, t, reach, melee)
	# Shadow Martyr (Echo Knight 10th): the knight's echo leaps in front of the attack and takes it instead.
	if hostile(a, t):
		t = _shadow_martyr(a, t)
	# Misdirection (Mastermind 13th): a creature giving the mastermind cover takes the attack instead.
	if hostile(a, t):
		t = _misdirection(a, t)
	# Armory chat 14: a cursed Shield of Missile Attraction pulls in ranged attacks aimed near its bearer.
	if not melee and hostile(a, t) and not opts.get("fixed_target", false):
		t = CS.missile_attraction(self, a, t)
	if underwater_miss(a, t, melee, atk):
		log_line("%s's %s can't reach %s through the water: beyond its normal range, it misses." % [nm(a), str(atk.get("name", "shot")), nm(t)])
		return {"hit": false, "crit": false, "nat": 0, "total": 0, "ac": eff_ac(t), "adv": 0, "target": t}
	var res := _roll_attack_at(a, t, atk, melee, opts)
	# Cloud Rune: the hit went to another creature, with the same roll.
	if str(res.get("redirect", "")) != "" and not C(str(res.redirect)).is_empty():
		t = C(str(res.redirect))
	res.target = t
	return res

## Instinctive Charm (Enchantment 6th): when a creature the enchanter can see within 30 ft makes an attack roll
## against it, and another creature is within the attack's range, its reaction makes the attacker save (WIS against
## the wizard's spell DC) or turn the attack on the creature closest to the attacker (not the enchanter, not
## itself). On a success the enchanter can't try it on that attacker again until a long rest. Creatures that can't
## be charmed are immune. Decided before the roll. An automatic enchanter only uses it when the attack would land
## on one of its enemies. Returns the creature the attack now targets.
func _instinctive_charm(a: Dictionary, t: Dictionary, reach: int, _melee: bool) -> Dictionary:
	if not t.get("features", {}).has("instinctive_charm") or not fix_ready(t, "instinctive_charm") or not conscious(t) or is_incapacitated(t):
		return t
	if not a.has("pos") or dist(a, t) > 30 or not can_see(t, a) or reach < 0:
		return t
	if "charmed" in a.get("cond_immune", []) or _effect_cond_immune(a, "charmed"):
		return t
	if t.get("ic_immune", null) is Array and str(a.id) in t.ic_immune:
		return t
	var best: Dictionary = {}
	for o in all_combatants():
		if o.id == a.id or o.id == t.id or not alive(o) or int(o.hp) <= 0 or not o.has("pos") or not same_space(a, o):
			continue
		if dist(a, o) > maxi(5, reach) or not los(a, o):
			continue
		if best.is_empty() or dist(a, o) < dist(a, best):
			best = o
	if best.is_empty():
		return t
	if not fix_use(t, "instinctive_charm", hostile(t, best), "%s attacks %s. Instinctive Charm: make it save (WIS) or turn the attack on %s, the creature closest to it?" % [a.name, t.name, best.name]):
		return t
	use_reaction(t)
	log_line("  %s tries to turn the attack aside (Instinctive Charm)." % nm(t))
	if saving_throw(a, "wis", int(caster_entry(t, "wizard").get("dc", best_spell_dc(t))), t, {"magic": true, "cond": "charmed"}):
		if not t.get("ic_immune", null) is Array:
			t.ic_immune = []
		t.ic_immune.append(str(a.id))
		log_line("  %s shrugs it off, and can't be swayed this way again until %s has had a long rest." % [nm(a), nm(t)])
		return t
	log_line("  %s's attack veers toward %s!" % [nm(a), nm(best)])
	return best

## Convergent Future (Chronurgy 14th): when the chronurgist, or a creature it can see within 60 ft, makes an attack
## roll or a saving throw, its reaction ignores the die: the roll is the lowest number that succeeds or one less
## (`want_success`). The chronurgist gains a level of exhaustion. It only helps its own side: allies' rolls
## succeed, enemies' rolls fail. `auto_ok`: whether an automatic chronurgist would spend it here (and then only
## with no exhaustion yet). Never taken to a sixth level of exhaustion. Returns the chronurgist, or {}.
func _convergent_future(roller: Dictionary, want_success: bool, detail: String, auto_ok: bool) -> Dictionary:
	if not roller.has("pos") or not roller.has("team"):
		return {}
	for p in all_combatants():
		if not p.get("features", {}).has("convergent_future") or not alive(p) or int(p.hp) <= 0 or is_incapacitated(p) or not fix_ready(p, "convergent_future"):
			continue
		if hostile(p, roller) == want_success:
			continue
		if p.id != roller.id and (dist(p, roller) > 60 or not can_see(p, roller)):
			continue
		if exhaustion(p) >= 5 or "exhaustion" in p.get("cond_immune", []):
			continue
		if fix_use(p, "convergent_future", auto_ok and exhaustion(p) == 0, "%s Convergent Future: decide that the roll %s? You gain a level of exhaustion (you have %d)." % [detail, "succeeds" if want_success else "fails", exhaustion(p)]):
			use_reaction(p)
			log_line("  %s bends time to the future they want (Convergent Future): the roll %s." % [nm(p), "succeeds" if want_success else "fails"])
			add_effect(p, {"name": "Exhaustion", "src": p.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
			return p
	return {}

## Deflecting Shroud (War Magic 14th): when the war mage uses Arcane Deflection, up to three creatures within 60 ft
## take force damage equal to half its wizard level (the three nearest enemies it can see).
func _deflecting_shroud(t: Dictionary) -> void:
	if not t.get("features", {}).has("deflecting_shroud") or not alive(t):
		return
	var foes: Array = enemies_of(t).filter(func(o): return alive(o) and int(o.hp) > 0 and dist(o, t) <= 60 and can_see(t, o))
	if foes.is_empty():
		return
	foes.sort_custom(func(x, y): return dist(t, x) < dist(t, y))
	var amt: int = maxi(1, int(t.get("class_levels", {}).get("wizard", 14)) / 2)
	log_line("  Arcane force lashes out from %s's deflection (Deflecting Shroud)." % nm(t))
	for o in foes.slice(0, 3):
		apply_damage(o, [{"amount": amt, "type": "force"}], t, {"magic": true})

## One with the Word (Order of Scribes 14th): the price of unmaking the damage. 3d6 levels of spells vanish from
## the spellbook (unprepared ones first, wasting as few levels as it can) for 1d6 long rests: they can't be cast
## or prepared until then (c.word_lost {spell: long rests left}). A book too thin to pay drops the wizard to 0 HP.
func _word_price(t: Dictionary) -> void:
	remove_effects_where(t, func(e): return e.get("tag", "") == "manifest_mind")
	var need: int = Dice.roll("3d6").total
	var rests: int = Dice.d(6)
	var e: Dictionary = caster_entry(t, "wizard")
	var lost: Dictionary = t.get("word_lost", {}) if t.get("word_lost", null) is Dictionary else {}
	var pool: Array = []
	for sid in e.get("spellbook", []):
		if int(Data.spell(str(sid)).get("level", 0)) > 0 and not lost.has(str(sid)) and not str(sid) in pool:
			pool.append(str(sid))
	var gone: PackedStringArray = []
	var left: int = need
	while left > 0 and not pool.is_empty():
		var spare: Array = pool.filter(func(x): return not x in e.get("spells", []))
		var from: Array = spare if not spare.is_empty() else pool
		var pick := ""
		for x in from:
			var lv: int = int(Data.spell(x).level)
			if lv <= left and (pick == "" or lv > int(Data.spell(pick).level)):
				pick = x
		if pick == "":
			for x in from:
				if pick == "" or int(Data.spell(x).level) < int(Data.spell(pick).level):
					pick = x
		pool.erase(pick)
		lost[pick] = rests
		left -= int(Data.spell(pick).level)
		gone.append(str(Data.spell(pick).name))
	t.word_lost = lost
	log_line("  [color=#c8a0ff]The spellbook's mind takes the blow: %d spell levels burn out of the book for %d long rest%s (%s).[/color]" % [need, rests, "" if rests == 1 else "s", ", ".join(gone) if not gone.is_empty() else "nothing left to burn"])
	if left > 0:
		log_line("  [color=#ff9c8f]The book hasn't enough spells left to pay: %s drops to 0 hit points.[/color]" % nm(t))
		t.word_empty = true

## Shadow Martyr (Echo Knight 10th), once per short rest: before an attack roll against a creature the knight can
## see, its reaction teleports its echo beside that creature and the attack targets the echo instead. The
## combat engine moves the echo (CombatEngine overrides this); returns the creature the attack now targets.
func _shadow_martyr(_a: Dictionary, t: Dictionary) -> Dictionary:
	return t

## Storm Rune (Rune Knight), in its prophetic state: a knight within 60 ft who can see `roller` (not itself) uses
## its reaction on a save, giving an ally advantage or an enemy disadvantage. Only when `src` is on the other
## side from the roller (an enemy's spell on an ally, the knight's side's effect on an enemy). Returns the knight.
func _storm_rune_by(roller: Dictionary, src: Dictionary, ctx: String) -> Dictionary:
	if src.is_empty() or not src.has("team") or not roller.has("pos") or not s.get("in_combat", false):
		return {}
	for p in all_combatants():
		if p.id == roller.id or not has_tag(p, "storm_rune") or not fix_ready(p, "storm_rune"):
			continue
		if dist(p, roller) > 60 or not can_see(p, roller):
			continue
		var foe: bool = hostile(p, roller)
		if foe == hostile(p, src):
			continue
		if fix_use(p, "storm_rune", true, ctx + " Storm Rune: %s?" % ("disadvantage on it" if foe else "advantage on it")):
			use_reaction(p)
			log_line("  %s's Storm Rune flashes: %s on the save." % [nm(p), "disadvantage" if foe else "advantage"])
			return p
	return {}

## Storm Rune on an attack roll by `a` against `t`: +1 (an ally of the knight attacking its enemy) or -1 (an
## enemy attacking the knight's ally), 0 when no knight reacts.
func _storm_rune_attack(a: Dictionary, t: Dictionary, adv: int) -> int:
	if not hostile(a, t) or not s.get("in_combat", false):
		return 0
	for p in all_combatants():
		if p.id == a.id or not has_tag(p, "storm_rune") or not fix_ready(p, "storm_rune"):
			continue
		if dist(p, a) > 60 or not can_see(p, a):
			continue
		var foe: bool = hostile(p, a)
		if (foe and adv < 0) or (not foe and adv > 0):
			continue
		if fix_use(p, "storm_rune", true, "%s attacks %s. Storm Rune: %s?" % [a.name, t.name, "disadvantage on the roll" if foe else "advantage on the roll"]):
			use_reaction(p)
			log_line("  %s's Storm Rune flashes: %s." % [nm(p), "disadvantage" if foe else "advantage"])
			return -1 if foe else 1
	return 0

## Cloud Rune (Rune Knight 3rd), once per short rest: `a` hit `t` (the knight, or a creature within 30 ft of it);
## the knight's reaction turns the attack on another creature within 30 ft of the knight (not the attacker),
## with the same roll. The knight picks an enemy the roll still hits if it can, else the one with the lowest AC.
## Returns the new target, or {}.
func _cloud_rune(a: Dictionary, t: Dictionary, total: int, crit: bool) -> Dictionary:
	for p in [t] + allies_of(t, false):
		if not fix_ready(p, "cloud_rune") or dist(p, t) > 30 or dist(p, a) > 30 or not can_see(p, a):
			continue
		var best: Dictionary = {}
		var best_v := -999
		for o in all_combatants():
			if o.id == a.id or o.id == t.id or not alive(o) or int(o.hp) <= 0 or not hostile(p, o) or dist(p, o) > 30 or not can_see(p, o):
				continue
			var oac: int = eff_ac(o)
			var v: int = (100 if crit or total >= oac else 0) - oac
			if v > best_v:
				best_v = v
				best = o
		if best.is_empty():
			continue
		if fix_use(p, "cloud_rune", true, "%s hits %s. Cloud Rune: turn the attack on %s (same roll, %d against AC %d)?" % [a.name, t.name, best.name, total, eff_ac(best)]):
			spend_res(p, "rune_cloud")
			use_reaction(p)
			log_line("  %s's Cloud Rune turns the attack on %s!" % [nm(p), nm(best)])
			return best
		return {}
	return {}

## Reclaim Potential (Echo Knight 15th): an echo destroyed by damage gives its knight 2d6 + CON temporary hit
## points (if it has none), CON modifier times per long rest.
func _echo_destroyed(o: Dictionary) -> void:
	var k: Dictionary = C(str(o.get("summoner", "")))
	if k.is_empty() or not alive(k) or int(k.hp) <= 0 or not k.get("features", {}).has("reclaim_potential"):
		return
	if int(k.temp_hp) > 0 or res_left(k, "reclaim_potential") <= 0:
		return
	spend_res(k, "reclaim_potential")
	grant_temp_hp(k, Dice.roll("2d6").total + int(k.mods.get("con", 0)), "Reclaim Potential")

func _roll_attack_at(a: Dictionary, t: Dictionary, atk: Dictionary, melee: bool, opts: Dictionary) -> Dictionary:
	# Attacking a hostile creature keeps a rage going (see CombatEngine.end_turn).
	if hostile(a, t):
		a.rage_kept = true
	_oath_swear(a, t, atk)
	attack_advantage(a, t, melee, atk)
	# Any number of sources of advantage and of disadvantage cancel to a straight roll (PHB p.173): keep
	# whether there is any of each, not a sum. af = [advantage, disadvantage].
	var af: Array = adv_flags.duplicate()
	var adv: int = _adv_shift(af, int(opts.get("adv", 0)))
	# Inspiration: advantage, which any disadvantage cancels out (PHB p.173).
	if spend_inspiration(a, "attack"):
		adv = _adv_add(af, true)
	# Pre-roll defensive reactions that impose disadvantage.
	if adv >= 0 and hostile(a, t):
		var flare := _warding_flare_by(a, t)
		if not flare.is_empty():
			spend_res(flare, "warding_flare")
			use_reaction(flare)
			adv = _adv_add(af, false)
			if flare.id == t.id:
				log_line("  %s flares with divine light (Warding Flare)." % nm(t))
			else:
				log_line("  %s flares with divine light to shield %s (Improved Flare)." % [nm(flare), nm(t)])
		else:
			var shielded := false
			for p in allies_of(t, false):
				if "protection" in p.get("styles", []) and p.get("has_shield", false) and can_react(p) and dist(p, t) <= 5 and can_see(p, a):
					use_reaction(p)
					adv = _adv_add(af, false)
					shielded = true
					log_line("  %s interposes their shield (Protection)." % nm(p))
					break
			# Deflect Attack (Battle Smith's Steel Defender): an attacker within 5 ft of the defender has disadvantage
			# against anyone but the defender. Improved Defender (15th): the attacker takes 1d4 + INT force damage.
			if not shielded:
				for p in allies_of(t, false):
					if not p.get("steel_defender", false) or not can_react(p) or not p.has("pos") or dist(p, a) > 5 or not can_see(p, a):
						continue
					use_reaction(p)
					adv = _adv_add(af, false)
					log_line("  %s deflects the attack (Deflect Attack)." % nm(p))
					var own: Dictionary = C(str(p.get("summoner", "")))
					if not own.is_empty() and own.get("features", {}).has("improved_defender"):
						apply_damage(a, [{"amount": int(Dice.roll("1d4").total) + int(own.get("mods", {}).get("int", 0)), "type": "force"}], p, {"magic": true})
					break
	# Pre-roll reactions of the target: Entropic Ward (Great Old One 6th, once per short rest; a miss gives the
	# warlock advantage on its next attack against the attacker), Shadowy Dodge (Gloom Stalker 15th, an attacker
	# without advantage). Restore Balance (Clockwork Soul): a sorcerer within 60 ft cancels the attacker's advantage.
	var ew := false
	if hostile(a, t) and conscious(t) and can_see(t, a):
		if adv >= 0 and fix_ready(t, "entropic_ward") and fix_use(t, "entropic_ward", true, "%s attacks %s. Use Entropic Ward (disadvantage on the roll)?" % [a.name, t.name]):
			spend_res(t, "entropic_ward")
			use_reaction(t)
			adv = _adv_add(af, false)
			ew = true
			log_line("  %s twists fate with an Entropic Ward." % nm(t))
		elif adv == 0 and fix_ready(t, "shadowy_dodge") and fix_use(t, "shadowy_dodge", true, "%s attacks %s. Use Shadowy Dodge (disadvantage on the roll)?" % [a.name, t.name]):
			use_reaction(t)
			adv = _adv_add(af, false)
			log_line("  %s slips into the shadows (Shadowy Dodge)." % nm(t))
	if adv > 0 and hostile(a, t):
		for p in allies_of(t):
			if fix_ready(p, "restore_balance") and dist(p, t) <= 60 and can_see(p, t) \
					and fix_use(p, "restore_balance", true, "%s attacks %s with advantage. Use Restore Balance to cancel it?" % [a.name, t.name]):
				spend_res(p, "restore_balance")
				use_reaction(p)
				adv = _adv_clear(af, true, true)   # no advantage or disadvantage at all
				log_line("  %s restores the balance: no advantage." % nm(p))
				break
	# Perfected Armor (Infiltrator 15th): a creature glowing from the Lightning Launcher is attacked with advantage,
	# and the hit deals 1d6 lightning more (CombatEngine: glow_bonus).
	t.erase("glow_bonus")
	if hostile(a, t) and t.has("effects"):
		for ge in t.effects:
			if ge.get("tag", "") == "infil_glow":
				t.effects.erase(ge)
				adv = _adv_add(af, true)
				t.glow_bonus = str(a.get("id", ""))
				log_line("  %s glows with crackling light: the attack has advantage (Perfected Armor)." % nm(t))
				break
	# Trance of Order (Clockwork Soul 14th): attack rolls against the sorcerer can't have advantage.
	if has_tag(t, "trance_of_order") and af[0]:
		adv = _adv_clear(af, true, false)
	adv = _adv_shift(af, _storm_rune_attack(a, t, adv))
	if has_tag(t, "trance_of_order") and af[0]:
		adv = _adv_clear(af, true, false)
	# Drunkard's Luck (Drunken Master 11th): 2 ki cancel the disadvantage (a monk the game plays keeps 2 ki back).
	if adv < 0 and drunkards_luck(a, "%s attacks %s with disadvantage." % [str(a.get("name", "?")), str(t.get("name", "?"))], res_left(a, "ki") >= 4):
		adv = _adv_clear(af, false, true)
	# Elusive (rogue 18th): no attack roll against the rogue has advantage while it isn't incapacitated.
	if t.get("features", {}).has("elusive") and not is_incapacitated(t):
		adv = _adv_clear(af, true, false)
	# Mirror Image (PHB p.260): before the attack roll, a d20 decides whether the attack goes at a duplicate instead
	# (6+ with three, 8+ with two, 11+ with one). An attacker that can't see, or has blindsight or truesight, isn't fooled.
	var dup_e: Dictionary = {}
	for me in t.get("effects", []):
		if me.get("tag", "") != "mirror_image" or int(me.get("images", 0)) <= 0:
			continue
		if not has_cond(a, "blinded") and not _has_sense(a, "blindsight") and not _has_sense(a, "truesight") \
				and not obscured_between(a, t) and not Lighting.hidden_by_dark(self, a, t):
			var img_need: int = 6 if int(me.images) >= 3 else (8 if int(me.images) == 2 else 11)
			var img: int = Dice.d20()
			if img >= img_need:
				dup_e = me
				log_line("  The attack turns on one of %s's illusory duplicates (%d, needing %d)!" % [nm(t), img, img_need])
		break
	var rr = Dice.roll_d20(adv, a.tags.has("halfling_lucky"))
	# Trance of Order: the sorcerer's own d20 of 9 or lower counts as 10.
	if has_tag(a, "trance_of_order") and int(rr.roll) < 10:
		rr = {"roll": 10, "rolls": [10]}
	# Armory chat 15: a wound Clockwork Amulet makes the die a 10.
	if int(rr.roll) != 10 and Inventory.XG.clockwork_roll(self, a):
		rr = {"roll": 10, "rolls": [10]}
	var nat: int = rr.roll
	var bonus: int = int(atk.get("to_hit", 0)) + int(opts.get("bonus", 0)) - defender_shift(a, atk)
	var extra = ""
	for dexp in mod_list(a, "attack_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus += r
		extra += " +%d" % r
	for dexp in mod_list(a, "attack_penalty_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus -= r
		extra += " -%d" % r
	var weapon_atk: bool = is_weapon_attack(atk) and not opts.get("spell", false)
	# Sacred Weapon: + CHA to attack rolls with the weapon (not unarmed strikes or spell attacks).
	if has_tag(a, "sacred_weapon") and weapon_atk:
		bonus += maxi(1, int(a.mods.cha))
	var ac = eff_ac(t)
	# Walls, closed doors and solid objects in the way (DMG p.251): half or three-quarters cover. eff_ac already
	# counts the DM's hand-set cover and Twilight Shroud; only the best cover counts.
	var cov_txt := ""
	# Sharpshooter: ranged weapon attacks ignore half and three-quarters cover (walls, and cover set by hand).
	var sharp: bool = ignores_cover(a, atk, melee, opts.get("spell", false))
	if sharp and cover_bonus(t) > 0:
		ac -= cover_bonus(t)
		cov_txt = " (cover ignored: Sharpshooter)"
	var wc: int = 0 if sharp or opts.get("ignore_cover", false) or (str(atk.get("item", "")) == "oathbow" and oath_target(a) in ["", str(t.get("id", ""))]) else wall_cover(a, t)
	# Wand of the War Mage: half cover doesn't count against the holder's spell attacks.
	if wc == 2 and (opts.get("spell", false) or atk.get("spell_attack", false)) and a.get("tags", {}).has("war_mage_wand"):
		wc = 0
	if wc > cover_bonus(t):
		ac += wc - cover_bonus(t)
		cov_txt = " (%s cover)" % ("half" if wc == 2 else "three-quarters")
	# Multiattack Defense (Hunter 7th): +4 AC against a creature's later attacks this turn once it has hit.
	var mad_key := "%s:%d" % [str(a.get("id", "")), int(s.get("turn_serial", 0))]
	if str(t.get("mad", "")) == mad_key:
		ac += 4
	# Arrow-Catching Shield: +2 AC against ranged attacks.
	if not melee and t.get("tags", {}).has("arrow_catching"):
		ac += 2
	var crit_range: int = int(a.get("vals", {}).get("crit_range", 20)) if not opts.get("spell", false) else 20
	if not opts.get("spell", false):
		crit_range = mini(crit_range, CS.crit_from(atk))   # the Sword of Kas: 19-20
	for e in t.effects:
		if e.get("tag", "") == "hexblade_curse" and e.get("src", "") == a.id:
			crit_range = mini(crit_range, 19)
	# Invincible Conqueror (Oath of Conquest 20th): melee weapon attacks score a critical hit on 19 or 20.
	if has_tag(a, "invincible_conqueror") and melee and weapon_atk:
		crit_range = mini(crit_range, 19)
	var total = nat + bonus
	var crit = nat >= crit_range
	var hit = nat != 1 and (crit or total >= ac)
	var note = ""
	var how = " (adv %s)" % str(rr.rolls) if adv > 0 else (" (dis %s)" % str(rr.rolls) if adv < 0 else "")
	# Against a duplicate: AC 10 + the caster's DEX modifier; a hit (even a critical one) destroys it, and the caster
	# isn't hit. The spell ends with the last duplicate.
	var vs_dup: bool = not dup_e.is_empty()
	if vs_dup:
		ac = 10 + int(t.get("mods", {}).get("dex", 0))
		cov_txt = " (duplicate)"
		if nat != 1 and (crit or total >= ac):
			dup_e.images = int(dup_e.images) - 1
			note = "the duplicate is destroyed, %d left" % int(dup_e.images)
			if int(dup_e.images) <= 0:
				remove_effect(t, str(dup_e.get("eid", "")))
				note += ": Mirror Image ends"
		else:
			note = "the duplicate is missed"
		hit = false
		crit = false
	# Attacker helpers when missing. On a natural 1 only a new d20 can help (Lucky, PHB p.167).
	if not hit and not vs_dup:
		var need = ac - total
		var fix = _attack_miss_helpers(a, t, need, adv, bonus, atk, ac, rr.get("rolls", [nat]), nat == 1)
		if fix.hit:
			hit = true
			total = fix.total
			note = fix.note
			if fix.get("crit", false):
				crit = true
		elif str(fix.get("note", "")) != "":
			# A player's character tried to fix the roll and it still missed.
			total = int(fix.total)
			note = str(fix.note)
	# Unerring Accuracy (Kensei 17th): once on each of its turns, reroll a missed weapon attack.
	# Master Duelist (Swashbuckler 17th): once per short rest, reroll a miss with advantage.
	# Stroke of Luck (rogue 20th): once per short rest, turn a miss into a hit.
	if not hit and hostile(a, t) and not vs_dup:
		var once_t: Dictionary = a.get("turn", {}).get("once", {}) if a.get("turn", {}) is Dictionary else {}
		var rerolls: Array = []
		if a.get("features", {}).has("unerring_accuracy") and is_current(a) and weapon_atk and not once_t.get("unerring", false):
			rerolls.append(["unerring", 0, "Unerring Accuracy"])
		if fix_ready(a, "master_duelist") and fix_use(a, "master_duelist", true, "%s missed %s: %d against AC %d. Reroll with advantage (Master Duelist)?" % [a.name, t.name, total, ac]):
			rerolls.append(["master_duelist", 1, "Master Duelist"])
		for rrw in rerolls:
			if hit:
				break
			if rrw[0] == "unerring":
				if not a.turn.has("once"):
					a.turn.once = {}
				a.turn.once.unerring = true
			else:
				spend_res(a, "master_duelist")
			var rx = Dice.roll_d20(int(rrw[1]))
			nat = int(rx.roll)
			total = nat + bonus
			crit = nat >= crit_range
			hit = nat != 1 and (crit or total >= ac)
			note = (note + "; " if note != "" else "") + "%s reroll: %d" % [rrw[2], total]
		if not hit and fix_ready(a, "stroke_of_luck") and fix_use(a, "stroke_of_luck", true, "%s missed %s: %d against AC %d. Turn the miss into a hit (Stroke of Luck)?" % [a.name, t.name, total, ac]):
			spend_res(a, "stroke_of_luck")
			hit = true
			note = (note + "; " if note != "" else "") + "Stroke of Luck turns the miss into a hit"
	# Defender helpers when hit.
	var counter: String = ""
	# A monster's Parry reaction (stat block "reactions": kind "parry"): +N AC against one melee attack that
	# would hit, if it can see the attacker and wields a melee weapon. Used only when it turns the hit aside.
	if hit and not crit and hostile(a, t) and bool(atk.get("melee", true)) and not atk.get("spell_attack", false):
		var pr: int = parry_bonus(t, a)
		if pr > 0 and total < ac + pr:
			use_reaction(t)
			hit = false
			note = (note + "; " if note != "" else "") + "%s parries (+%d AC)" % [t.name, pr]
			log_line("  %s parries the blow! (+%d AC)" % [nm(t), pr])
	if hit and not crit and hostile(a, t):
		var fx2 = _attack_hit_defense(a, t, total, ac, adv, bonus)
		if not fx2.hit:
			hit = false
			note = fx2.note
			# Glorious Defense: the paladin who turned the blow aside may strike back.
			counter = str(fx2.get("counter", ""))
		elif fx2.note != "":
			note = fx2.note
		total = fx2.total
		ac = fx2.ac
	# Silvery Barbs answers a critical hit too: the attacker rerolls the d20 and uses the lower roll.
	elif hit and crit and hostile(a, t) and _silvery_barbs(a, t, 60, true, "%s scores a critical hit on %s." % [a.name, t.name]):
		var rcb: int = int(Dice.roll_d20(0).roll)
		if rcb < nat:
			nat = rcb
			total = nat + bonus
			crit = nat >= crit_range
			hit = nat != 1 and (crit or total >= ac)
		note = (note + "; " if note != "" else "") + "Silvery Barbs reroll: %d" % rcb
	# Lucky (PHB p.167) answers a critical hit too: the defender rolls a d20 and the attack may use it instead.
	if hit and crit and hostile(a, t) and res_left(t, "lucky") > 0 \
			and fix_use(t, "lucky", true, "%s scores a critical hit on %s. Roll a d20 for the attack to use instead (Lucky)?" % [a.name, t.name]):
		spend_res(t, "lucky")
		var rlk: int = int(Dice.roll_d20(0).roll)
		if rlk < nat:
			nat = rlk
			total = nat + bonus
			crit = nat >= crit_range
			hit = nat != 1 and (crit or total >= ac)
		note = (note + "; " if note != "" else "") + "%s's Lucky d20: %d" % [t.name, rlk]
	# Living Legend (Oath of Glory 20th): once on each of its turns, a weapon attack the paladin misses hits instead.
	if not hit and not vs_dup and weapon_atk and has_tag(a, "living_legend") and is_current(a) and a.get("turn", {}) is Dictionary \
			and not a.turn.get("once", {}).get("living_legend", false) \
			and fix_use(a, "living_legend", true, "%s missed %s: %d against AC %d. Use Living Legend to hit instead (once a turn)?" % [a.name, t.name, total, ac]):
		if not a.turn.has("once"):
			a.turn.once = {}
		a.turn.once.living_legend = true
		hit = true
		counter = ""
		note = (note + "; " if note != "" else "") + "Living Legend turns the miss into a hit"
	# Any hit on a paralysed or unconscious creature from within 5 ft is a critical (melee or ranged).
	if hit and dist(a, t) <= 5 and (has_cond(t, "paralyzed") or has_cond(t, "unconscious")):
		crit = true
	# Adamantine armor: a critical hit against the wearer becomes a normal hit.
	if crit and hit and t.get("tags", {}).has("adamantine"):
		crit = false
		note = (note + "; " if note != "" else "") + "adamantine armor turns the critical hit"
	# Guardian Emblem (Tasha): a charge and a reaction turn a critical hit on the wearer or a creature within 30 ft into a normal hit.
	if crit and hit:
		var emblem: String = Inventory.TC.guardian_crit(self, t, a)
		if emblem != "":
			crit = false
			note = (note + "; " if note != "" else "") + emblem
	# Armory chat 17: a Scroll of Protection's barrier, or the Atlas of Endless Horizons stepping out of reach.
	if hit:
		var fnote: String = Inventory.FN.hit_defense(self, a, t, atk)
		if fnote != "":
			hit = false
			crit = false
			note = (note + "; " if note != "" else "") + fnote
	# Fungal Body (Spores 10th): critical hits against the druid count as normal hits.
	if crit and hit and t.get("features", {}).has("fungal_body"):
		crit = false
		note = (note + "; " if note != "" else "") + "Fungal Body turns the critical hit"
	# Multiattack Defense: remember who hit, for this turn.
	if hit and t.get("features", {}).has("defensive_tactics") and str(t.get("choices", {}).get("defensive_tactics", "multiattack_defense")) == "multiattack_defense":
		t.mad = mad_key
	# Entropic Ward: the attack missed, so the warlock's next attack against the attacker has advantage.
	if ew and not hit:
		add_effect(t, {"name": "Entropic Ward", "tag": "entropic_edge", "src": a.id, "rounds": 2, "tick_cid": t.id, "tick_on": "end", "one_own_attack": true})
	# Sentinel at Death's Door (Grave Domain): a reaction turns a crit on the cleric or a creature it can see
	# within 30 ft into a normal hit.
	if crit and hit:
		for p in [t] + allies_of(t, false):
			if res_left(p, "sentinel_at_deaths_door") <= 0 or not can_react(p):
				continue
			if p.id != t.id and (dist(p, t) > 30 or not can_see(p, t)):
				continue
			if fix_use(p, "sentinel_at_deaths_door", true, "%s scores a critical hit on %s. Turn it into a normal hit?" % [a.name, t.name]):
				spend_res(p, "sentinel_at_deaths_door")
				use_reaction(p)
				crit = false
				note = (note + "; " if note != "" else "") + "%s's Sentinel at Death's Door turns the critical hit" % p.name
			break
	var redirect := ""
	if hit and hostile(a, t):
		var cr: Dictionary = _cloud_rune(a, t, total, crit)
		if not cr.is_empty():
			redirect = str(cr.id)
			ac = eff_ac(cr)
			hit = crit or total >= ac
			note = (note + "; " if note != "" else "") + "Cloud Rune: the attack turns on %s" % cr.name
	var res_txt = "[color=#ffd166]CRIT![/color]" if crit and hit else ("[color=#7fdc7f]HIT[/color]" if hit else "[color=#aaaaaa]MISS[/color]")
	dice_event(a.id, "%s · AC %d" % [str(atk.get("name", "Attack")), ac], d20_faces(rr), bonus, total,
		"CRIT" if crit and hit else ("HIT" if hit else "MISS"), t.id)
	log_line("  %s → %s: %d%s%s = %d vs AC %d%s %s%s" % [nm(a), nm(t), nat, how, (" " + Rules.fmt_mod(int(atk.get("to_hit", 0))) if extra == "" else " " + Rules.fmt_mod(int(atk.get("to_hit", 0))) + extra), total, ac, cov_txt, res_txt, (" (" + note + ")") if note != "" else ""])
	if not hit:
		float_text(t.id, "Miss", "#bbbbbb")
	# Breaking invisibility / hiding.
	if a.get("hidden", false):
		a.hidden = false
	remove_effects_where(a, func(e): return e.get("cond", "") == "invisible" and e.get("breaks", false))
	remove_effects_where(t, func(e): return (e.get("tag", "") in ["true_strike", "distracted"] and (e.get("src", "") == a.id or e.get("for_team", "") == a.team)) or helped_by(e, a))
	# "The next attack roll against the target" effects (Guiding Bolt) are spent by any attack.
	remove_effects_where(t, func(e): return e.get("one_attack", false))
	# The attacker's own one-roll effects: Frostbite's disadvantage, Silvery Barbs' advantage.
	remove_effects_where(a, func(e): return e.get("one_own_attack", false) or e.get("one_roll", false))
	return {"hit": hit, "crit": crit and hit, "nat": nat, "total": total, "ac": ac, "adv": adv, "counter": counter, "redirect": redirect}

## Warding Flare (Light Domain): a cleric who can see attacker `a` within 30 ft flares to give its attack on
## `t` disadvantage: on an attack against itself, or (Improved Flare, 6th) against another creature. Creatures
## immune to blindness ignore it. Spent on an ally only when that ally is badly hurt or concentrating.
## Returns the cleric who flares, or {}.
func _warding_flare_by(a: Dictionary, t: Dictionary) -> Dictionary:
	if "blinded" in a.get("cond_immune", []) or _effect_cond_immune(a, "blinded"):
		return {}
	for p in [t] + allies_of(t, false):
		if not p.features.has("warding_flare") or not can_react(p) or res_left(p, "warding_flare") <= 0:
			continue
		if p.id != t.id and not p.features.has("improved_flare"):
			continue
		if dist(p, a) > 30 or not can_see(p, a):
			continue
		if p.id != t.id:
			if not can_see(p, t):
				continue
			var worth: bool = int(t.hp) <= int(t.max_hp) / 2 or not t.get("conc", {}).is_empty()
			if not worth:
				continue
		return p
	return {}

## Lucky (PHB p.167) on the attacker's own roll: a luck point rolls another d20, and the attacker uses whichever d20
## it likes (with disadvantage that is the best of three, SAC). Returns {} when no luck point is spent, else
## {"used": true, "hit", "total", "note", "crit"}.
func _lucky_attack(a: Dictionary, ac: int, bonus: int, rolls: Array, ctx: String, notes: PackedStringArray) -> Dictionary:
	if res_left(a, "lucky") <= 0 or not fix_use(a, "lucky", true, ctx):
		return {}
	spend_res(a, "lucky")
	var nr: int = int(Dice.roll_d20(0).roll)
	var best: int = nr
	for x in rolls:
		best = maxi(best, int(x))
	var tot: int = best + bonus
	notes.append("Lucky d20: %d" % nr)
	var crit_range: int = int(a.get("vals", {}).get("crit_range", 20))
	# A natural 1 misses and a natural 20 hits, whatever the totals.
	var hit: bool = best != 1 and (best >= mini(20, crit_range) or tot >= ac)
	return {"used": true, "hit": hit, "total": tot, "note": ", ".join(notes), "crit": hit and best >= crit_range}

## `ac_in`: the AC the attack was rolled against (walls, Multiattack Defense...; eff_ac when -1). `rolls`: the
## d20s rolled (both with advantage or disadvantage). `nat1`: the attack is a natural 1, which nothing but a new
## d20 (Lucky) can save.
func _attack_miss_helpers(a: Dictionary, t: Dictionary, need: int, adv: int, bonus: int, atk: Dictionary = {}, ac_in := -1, rolls: Array = [], nat1 := false) -> Dictionary:
	var ac: int = eff_ac(t) if ac_in < 0 else ac_in
	var total: int = ac - need
	var notes: PackedStringArray = []
	var ctx := "%s missed %s: %d against AC %d." % [a.name, t.name, total, ac]
	if nat1:
		var lk1: Dictionary = _lucky_attack(a, ac, bonus, rolls, "%s rolled a natural 1 attacking %s." % [a.name, t.name], notes)
		if lk1.get("hit", false):
			return lk1
		return {"hit": false, "total": int(lk1.get("total", total)), "note": ", ".join(notes)}
	# Homing Strikes (Soulknife 9th): a missed psychic blade adds a Psionic Energy die, spent only if it then hits.
	if atk.get("psychic_blade", false) and a.get("features", {}).has("soul_blades") and res_left(a, "psi_dice") > 0:
		var hs: int = Dice.d(int(a.get("vals", {}).get("psi_die", 6)))
		if hs >= need:
			spend_res(a, "psi_dice")
			return {"hit": true, "total": total + hs, "note": "Homing Strikes +%d" % hs}
	if "precision" in a.get("maneuvers", []) and res_left(a, "superiority") > 0 \
			and fix_use(a, "precision", need <= int(a.vals.get("superiority_die", 8)) and need <= 5, ctx):
		spend_res(a, "superiority")
		var r: int = Dice.d(int(a.vals.superiority_die))
		notes.append("Precision Attack +%d" % r)
		total += r
		need = ac - total
		if need <= 0:
			return {"hit": true, "total": total, "note": ", ".join(notes)}
		ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	if a.features.has("guided_strike") and res_left(a, "channel_divinity") > 0 \
			and fix_use(a, "guided_strike", need <= 10 and need >= 3, ctx):
		spend_res(a, "channel_divinity")
		notes.append("Guided Strike +10")
		total += 10
		need = ac - total
		if need <= 0:
			return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
		ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	# War God's Blessing (War Domain 6th): a war cleric within 30 ft spends its reaction and Channel Divinity
	# to give the attack +10.
	for p in allies_of(a, false):
		if not p.features.has("war_gods_blessing") or not can_react(p) or res_left(p, "channel_divinity") <= 0 or dist(p, a) > 30:
			continue
		if fix_use(p, "war_gods_blessing", need <= 10 and need >= 3, "%s (+10 from War God's Blessing)" % ctx):
			spend_res(p, "channel_divinity")
			use_reaction(p)
			notes.append("%s's War God's Blessing +10" % p.name)
			total += 10
			need = ac - total
			if need <= 0:
				return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
			ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
		break
	var lk: Dictionary = _lucky_attack(a, ac, bonus, rolls if not rolls.is_empty() else [total - bonus], ctx, notes)
	if lk.get("hit", false):
		return lk
	if lk.get("used", false):
		if not fix_manual(a, "lucky"):
			return {"hit": false, "total": maxi(total, int(lk.total)), "note": ", ".join(notes)}
		total = maxi(total, int(lk.total))
		need = ac - total
		ctx = "%s's new d20 still misses: %d against AC %d." % [a.name, total, ac]
	for e in a.effects:
		if e.get("tag", "") == "bardic_inspiration":
			# An automatic user peeks at the die and only spends it when it is enough; a player decides first.
			var manual := fix_manual(a, "bardic_inspiration")
			var bi: int = 0 if manual else bardic_roll(e, "attack")
			if fix_use(a, "bardic_inspiration", bi >= need, ctx):
				if manual:
					bi = bardic_roll(e, "attack")
				bardic_spent(a, e, "attack", bi, bi >= need, t)
				notes.append("Bardic Inspiration +%d" % bi)
				total += bi
				need = ac - total
				if need <= 0:
					return {"hit": true, "total": total, "note": ", ".join(notes)}
				ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
				break
	if _bond_available(a) and fix_use(a, "emboldening_bond", need <= 4, ctx):
		_spend_bond(a)
		var b: int = Dice.d(4)
		if b >= need or fix_manual(a, "emboldening_bond"):
			notes.append("Emboldening Bond +%d" % b)
			total += b
			need = ac - total
			if need <= 0:
				return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
			ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	if res_left(a, "favored_by_the_gods") > 0 and fix_use(a, "favored_by_the_gods", need <= 8 and need >= 2, ctx):
		spend_res(a, "favored_by_the_gods")
		var fg: int = Dice.roll("2d4").total
		notes.append("Favored by the Gods +%d" % fg)
		if fg >= need:
			return {"hit": true, "total": maxi(total + fg, ac), "note": ", ".join(notes)}
	# Convergent Future (Chronurgy 14th): a chronurgist decides the attack hits, for a level of exhaustion.
	if hostile(a, t):
		var cf: Dictionary = _convergent_future(a, true, ctx, false)
		if not cf.is_empty():
			notes.append("%s's Convergent Future" % cf.name)
			return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
	return {"hit": false, "total": total, "note": ", ".join(notes)}

func _attack_hit_defense(a: Dictionary, t: Dictionary, total: int, ac: int, adv: int, bonus: int) -> Dictionary:
	var margin = total - ac
	# Shield spell.
	if margin < 5 and fix_ready(t, "shield") and fix_use(t, "shield", true,
			"%s hits %s: %d against AC %d. Cast Shield? +5 AC until your next turn turns this hit into a miss." % [a.name, t.name, total, ac]):
		pay_reaction_spell(t, "shield")
		use_reaction(t)
		add_effect(t, {"name": "Shield", "tag": "shield", "src": t.id, "mods": {"ac": 5}, "rounds": 1, "tick_cid": t.id, "tick_on": "start"})
		log_line("  %s casts [b]Shield[/b]! (+5 AC)" % nm(t))
		return {"hit": false, "total": total, "ac": ac + 5, "note": "blocked by Shield"}
	# Cutting Words.
	for p in allies_of(t):
		if p.features.has("cutting_words") and can_react(p) and res_left(p, "bardic_inspiration") > 0 and dist(p, a) <= 60:
			var die = int(p.vals.get("bardic_die", 6))
			if margin < die / 2 + 1:
				spend_res(p, "bardic_inspiration")
				use_reaction(p)
				var r: int = Dice.d(die)
				if total - r < ac:
					return {"hit": false, "total": total - r, "ac": ac, "note": "%s's Cutting Words -%d" % [p.name, r]}
				total -= r
				margin = total - ac
				break
	# Chronal Shift: force the attacker to reroll.
	for p in allies_of(t):
		if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, a) <= 30:
			spend_res(p, "chronal_shift")
			use_reaction(p)
			var r2 = Dice.roll_d20(adv)
			var nt: int = int(r2.roll) + bonus
			if int(r2.roll) == 1 or nt < ac:
				return {"hit": false, "total": nt, "ac": ac, "note": "%s's Chronal Shift reroll: %d" % [p.name, nt]}
			return {"hit": true, "total": nt, "ac": ac, "note": "Chronal Shift reroll still hits"}
	# Runic Shield (Rune Knight 7th): a knight within 60 ft who sees another creature hit forces the attacker to
	# reroll the d20 and use the new roll (proficiency bonus times per long rest).
	for p in allies_of(t, false):
		if p.id == t.id or not fix_ready(p, "runic_shield") or dist(p, t) > 60 or not can_see(p, t):
			continue
		if fix_use(p, "runic_shield", margin < 8, "%s hits %s: %d against AC %d. Runic Shield: make %s reroll the d20?" % [a.name, t.name, total, ac, a.name]):
			spend_res(p, "runic_shield")
			use_reaction(p)
			var rs = Dice.roll_d20(adv)
			var ns: int = int(rs.roll) + bonus
			if int(rs.roll) == 1 or ns < ac:
				return {"hit": false, "total": ns, "ac": ac, "note": "%s's Runic Shield reroll: %d" % [p.name, ns]}
			total = ns
			margin = total - ac
			log_line("  %s's Runic Shield reroll still hits (%d)." % [nm(p), ns])
		break
	if t.features.has("arcane_deflection") and can_react(t) and margin < 2:
		use_reaction(t)
		_deflecting_shroud(t)
		return {"hit": false, "total": total, "ac": ac + 2, "note": "Arcane Deflection +2 AC"}
	# Glorious Defense (Oath of Glory 15th): the paladin (or one within 10 ft that can see the target) adds its CHA
	# modifier to the target's AC against this attack; if it then misses, the paladin can strike the attacker.
	for p in allies_of(t):
		if not p.get("features", {}).has("glorious_defense") or not can_react(p) or res_left(p, "glorious_defense") <= 0:
			continue
		if p.id != t.id and (dist(p, t) > 10 or not can_see(p, t)):
			continue
		var gb: int = maxi(1, int(p.mods.cha))
		if fix_use(p, "glorious_defense", margin < gb, "%s hits %s: %d against AC %d. Glorious Defense: +%d AC against it (%s)?" % [a.name, t.name, total, ac, gb,
				"that turns it into a miss" if margin < gb else "it would still hit"]):
			spend_res(p, "glorious_defense")
			use_reaction(p)
			if margin < gb:
				return {"hit": false, "total": total, "ac": ac + gb, "note": "%s's Glorious Defense +%d AC" % [p.name, gb], "counter": p.id}
			ac += gb
			margin = total - ac
		break
	if _silvery_barbs(a, t, 60, true, "%s hits %s: %d against AC %d." % [a.name, t.name, total, ac]):
		var rb = Dice.roll_d20(0)
		var nb: int = mini(int(rb.roll) + bonus, total)
		if int(rb.roll) == 1 or nb < ac:
			return {"hit": false, "total": nb, "ac": ac, "note": "Silvery Barbs reroll: %d" % nb}
		total = nb
	if res_left(t, "lucky") > 0 and fix_use(t, "lucky", margin < 6, "%s hits %s: %d against AC %d. Lucky makes the attacker reroll and you take the lower roll." % [a.name, t.name, total, ac]):
		spend_res(t, "lucky")
		var r3 = Dice.roll_d20(0)
		var nt3: int = mini(int(r3.roll) + bonus, total)
		if int(r3.roll) == 1 or nt3 < ac:
			return {"hit": false, "total": nt3, "ac": ac, "note": "%s's Lucky" % t.name}
		log_line("  %s's Lucky d20 (%d) still hits." % [nm(t), int(r3.roll)])
	var hit_ctx := "%s hits %s: %d against AC %d." % [a.name, t.name, total, ac]
	# Convergent Future (Chronurgy 14th): a chronurgist decides the attack misses, for a level of exhaustion.
	var cfd: Dictionary = _convergent_future(a, false, hit_ctx, int(t.hp) * 4 <= int(t.max_hp))
	if not cfd.is_empty():
		return {"hit": false, "total": ac - 1, "ac": ac, "note": "%s's Convergent Future" % cfd.name}
	# Armor of Hexes (Hexblade 10th): the target of the warlock's curse hits it; on a d6 roll of 4+ the attack misses.
	if fix_ready(t, "armor_of_hexes") and a.effects.any(func(e): return e.get("tag", "") == "hexblade_curse" and e.get("src", "") == t.id) \
			and fix_use(t, "armor_of_hexes", true, hit_ctx + " Use Armor of Hexes (a d6 of 4+ makes it miss)?"):
		use_reaction(t)
		var hx: int = Dice.d(6)
		if hx >= 4:
			return {"hit": false, "total": total, "ac": ac, "note": "%s's Armor of Hexes (%d)" % [t.name, hx]}
		log_line("  %s's Armor of Hexes fails (%d)." % [nm(t), hx])
	# Warding Maneuver (Cavalier 7th): a cavalier within 5 ft adds 1d8 to the target's AC; if it still hits, the
	# target resists the attack's damage. Combat Inspiration (Valor 3rd): a Bardic Inspiration die added to AC.
	for p in allies_of(t):
		if not fix_ready(p, "warding_maneuver") or dist(p, t) > 5 or not can_see(p, t):
			continue
		var wm_manual := fix_manual(p, "warding_maneuver")
		var wm: int = 0 if wm_manual else Dice.d(8)
		if fix_use(p, "warding_maneuver", wm > margin or margin < 8, hit_ctx + " Warding Maneuver: +1d8 AC (resistance if it still hits)?"):
			if wm_manual:
				wm = Dice.d(8)
			spend_res(p, "warding_maneuver")
			use_reaction(p)
			if total < ac + wm:
				return {"hit": false, "total": total, "ac": ac + wm, "note": "%s's Warding Maneuver +%d AC" % [p.name, wm]}
			ac += wm
			margin = total - ac
			t.ward_resist = true
			log_line("  %s's Warding Maneuver (+%d AC) isn't enough; %s will resist the damage." % [nm(p), wm, nm(t)])
		break
	for e in t.effects:
		if e.get("tag", "") == "bardic_inspiration" and e.get("valor", false):
			var ci_manual := fix_manual(t, "combat_inspiration")
			var ci: int = 0 if ci_manual else Dice.roll(str(e.die)).total
			if fix_use(t, "combat_inspiration", ci > margin, hit_ctx + " Add your Bardic Inspiration die to your AC (Combat Inspiration)?"):
				if ci_manual:
					ci = Dice.roll(str(e.die)).total
				remove_effect(t, e.eid)
				use_reaction(t)
				if total < ac + ci:
					return {"hit": false, "total": total, "ac": ac + ci, "note": "Combat Inspiration +%d AC" % ci}
				ac += ci
				margin = total - ac
			break
	# Illusory Self (Illusion 10th): an illusory duplicate takes the attack, which misses (once per short rest).
	if fix_ready(t, "illusory_self") and fix_use(t, "illusory_self", t.hp <= t.max_hp / 2, hit_ctx + " Use Illusory Self to make it miss?"):
		spend_res(t, "illusory_self")
		use_reaction(t)
		return {"hit": false, "total": total, "ac": ac, "note": "%s's Illusory Self takes the blow" % t.name}
	# (Mirror Image is rolled before the attack, in _roll_attack_at.)
	return {"hit": true, "total": total, "ac": ac, "note": ""}

# ================================================================ damage

## parts: [{"amount": int, "type": String}]. Returns the HP actually lost.
## Storm Aura damage types by environment (Storm Soul, Shielding Storm).
const STORM_TYPES := {"desert": "fire", "sea": "lightning", "tundra": "cold"}

## Shielding Storm (Storm Herald 10th): an ally inside a raging storm herald's aura (10 ft) resists the aura's damage
## type. Returns that type, or "".
func shielding_storm_type(t: Dictionary) -> String:
	if not t.has("pos"):
		return ""
	for o in all_combatants():
		if o.id != t.id and o.get("features", {}).has("shielding_storm") and o.get("team", "") == t.get("team", "?") and o.has("pos") \
				and dist(o, t) <= 10 and has_tag(o, "rage") and alive(o):
			return str(STORM_TYPES.get(str(o.get("choices", {}).get("storm_aura", "desert")), "fire"))
	return ""

func apply_damage(t: Dictionary, parts: Array, src: Dictionary, opts := {}) -> int:
	if not alive(t):
		return 0
	# A Deck of Illusions creature: whatever touches it shows it up, and it fades (armory chat 13).
	if t.get("illusion", false) and WM.pop_illusion(self, t):
		return 0
	# Nothing gets through a Bead of Force's sphere, in or out (armory chat 8).
	if not src.is_empty() and src.has("id") and t.has("effects") and src.get("id", "") != t.get("id", "") and sphere_of(src) != sphere_of(t):
		log_line("  [color=#aaaaaa]The sphere of force keeps it from %s.[/color]" % nm(t))
		return 0
	# Harm with no attack roll or save (Magic Missile) gives its source away too.
	if not src.is_empty():
		adv_struck(src, t)
	# Panache (Swashbuckler 9th): the spell on a goaded creature ends when the swashbuckler's allies harm it.
	if not src.is_empty() and t.has("effects"):
		for e in t.effects.duplicate():
			var pown: Dictionary = C(str(e.get("src", ""))) if e.get("tag", "") == "panache" else {}
			if not pown.is_empty() and pown.id != str(src.get("id", "")) and src.has("team") and not hostile(pown, src):
				t.effects.erase(e)
				log_line("  %s is no longer goaded (an ally of the swashbuckler struck it)." % nm(t))
	var magic: bool = opts.get("magic", false) or opts.get("spell", false)
	var total = 0
	var breakdown: PackedStringArray = []
	var resist: Array = t.resist.duplicate()
	# Antimagic Field: resistances and immunities a magic item gives are suppressed in the sphere.
	var amf_b = t.get("amf_base", null) if amf_on() and in_antimagic(t) else null
	if amf_b is Dictionary:
		resist = amf_b.get("resist", resist).duplicate()
	for r in mod_list(t, "resist"):
		if r is Array:
			resist.append_array(r)
		else:
			resist.append(r)
	var raging = has_tag(t, "rage")
	if raging:
		resist.append_array(["bludgeoning", "piercing", "slashing"])
		if t.features.has("totem_spirit_bear"):
			resist.append_array(["acid", "cold", "fire", "force", "lightning", "necrotic", "poison", "radiant", "thunder"])
	var shield_t := shielding_storm_type(t)
	if shield_t != "":
		resist.append(shield_t)
	# Fully immersed in water (PHB p.198).
	if underwater(t):
		resist.append("fire")
	var immune: Array = t.immune.duplicate() if not amf_b is Dictionary else amf_b.get("immune", t.immune).duplicate()
	for r in mod_list(t, "immune"):
		if r is Array:
			immune.append_array(r)
		else:
			immune.append(r)
	# Petrified (PHB p.291): resistance to all damage, immunity to poison.
	if has_cond(t, "petrified"):
		resist.append_array(Data.DAMAGE_TYPES)
		immune.append("poison")
	# Silence: nothing inside can take thunder damage.
	if in_zone_flag(t, "silence"):
		immune.append("thunder")
	var vulnerable: Array = t.vulnerable.duplicate()
	for r in mod_list(t, "vulnerable"):
		if r is Array:
			vulnerable.append_array(r)
		else:
			vulnerable.append(r)
	# Path to the Grave (Grave Domain): the next attack from the cleric or an ally that hits the cursed creature
	# deals damage it is vulnerable to (so resistance and vulnerability cancel out, PHB p.197).
	if opts.get("attack", false) and not src.is_empty():
		for e in t.effects:
			if e.get("tag", "") == "path_to_grave":
				var curser := C(str(e.get("src", "")))
				if curser.is_empty() or not hostile(curser, src):
					vulnerable = Data.DAMAGE_TYPES.duplicate()
					remove_effect(t, e.eid)
					log_line("  Path to the Grave: %s is vulnerable to this attack!" % nm(t))
				break
	# Avatar of Battle; Saint of Forge and Fire in heavy armor: resistance to nonmagical bludgeoning,
	# piercing and slashing.
	var mundane_bps_res: bool = t.get("features", {}).has("avatar_of_battle") \
		or (t.get("features", {}).has("saint_of_forge_and_fire") and t.get("heavy_armor", false))
	# Protective Bond with Expansive Bond: the protector resists the damage it took over.
	if opts.get("resist_all", false):
		resist.append_array(Data.DAMAGE_TYPES)
	# Aura of Warding (Oath of the Ancients 7th): resistance to damage from spells.
	if opts.get("spell", false) and _aura_of_warding(t):
		resist.append_array(Data.DAMAGE_TYPES)
	# Emissary of Redemption (Oath of Redemption 20th): resistance to all damage other creatures deal, unless the
	# paladin has turned on that creature.
	var redeem: bool = _redemption_shields(t, src)
	if redeem:
		resist.append_array(Data.DAMAGE_TYPES)
	# The paladin harming a creature (other than by Emissary of Redemption's own radiance) gives up the protection.
	if not src.is_empty() and src.id != t.id and not opts.get("redemption", false):
		redemption_broken(src, t)
	var ignore_res: String = opts.get("ignore_resist", "")
	parts = parts.duplicate(true)
	# Protective Bond (Peace Domain 6th): another creature of the bond teleports in and takes it all instead.
	var raw_total := 0
	for p in parts:
		raw_total += maxi(0, int(p.amount))
	if raw_total > 0 and not opts.get("bond", false) and not opts.get("protected", false):
		var guard: Dictionary = _protective_bond_guard(t, src, raw_total)
		if not guard.is_empty():
			use_reaction(guard)
			var spot: Vector2i = guard.pos
			if has_method("_free_cell_near") and dist(guard, t) > 5:
				spot = call("_free_cell_near", t.pos)
			if spot != guard.pos and has_method("teleport"):
				call("teleport", guard, spot)
			var wide: bool = _bond_src(guard).features.has("expansive_bond")
			log_line("  %s teleports beside %s and takes the blow (Protective Bond%s)." % [nm(guard), nm(t), ", with resistance" if wide else ""])
			var gopts: Dictionary = opts.duplicate()
			gopts.protected = true
			if wide:
				gopts.resist_all = true
			return apply_damage(guard, parts, src, gopts)
	# Absorb Elements: resist the triggering elemental damage and charge the next melee hit with it.
	var absorbed: String = _absorb_elements(t, parts, src)
	if absorbed != "":
		resist.append(absorbed)
	# Elemental Bane: the chosen type ignores resistance and, once a turn, deals 2d6 extra.
	for e in t.effects:
		var eb = e.get("mods", {}).get("elemental_bane", null)
		if not eb is Dictionary:
			continue
		var bt: String = str(eb.get("type", "fire"))
		resist.erase(bt)
		while bt in resist:
			resist.erase(bt)
		var key := "%s:%d" % [bt, int(s.get("turn_serial", 0))]
		if _has_type(parts, bt) and e.get("bane_turn", "") != key:
			e.bane_turn = key
			parts.append({"amount": Dice.roll(str(eb.get("dice", "2d6"))).total, "type": bt})
			log_line("  Elemental Bane flares (+%s %s)." % [str(eb.get("dice", "2d6")), bt])
	# Deflect Missiles (PHB p.78) is a modifier to the damage, so it comes off before resistance and vulnerability
	# (PHB p.197). A missile brought to 0 is caught: see CombatEngine.deflect_return.
	var deflected := false
	t.erase("deflect_caught")
	if raw_total > 0 and opts.get("attack", false) and opts.get("ranged_weapon", false) and t.features.has("deflect_missiles") \
			and conscious(t) and can_react(t):
		deflected = true
		var red: int = maxi(0, Dice.d(10) + int(t.mods.dex) + t.class_levels.get("monk", 0))
		use_reaction(t)
		log_line("  %s deflects the missile (-%d)." % [nm(t), red])
		if red >= raw_total:
			t.deflect_caught = true
		for p in parts:
			var cut: int = mini(red, maxi(0, int(p.amount)))
			p.amount = maxi(0, int(p.amount)) - cut
			red -= cut
	# Resistance, immunity and vulnerability apply to all the damage of one type together (PHB p.197): a weapon's
	# slashing and its Sneak Attack's slashing are halved as one amount, rounding down once.
	var by_type: Array = []
	var type_at: Dictionary = {}
	for p in parts:
		var pt: String = str(p.type)
		if type_at.has(pt):
			by_type[type_at[pt]].amount = int(by_type[type_at[pt]].amount) + maxi(0, int(p.amount))
		else:
			type_at[pt] = by_type.size()
			by_type.append({"amount": maxi(0, int(p.amount)), "type": pt})
	var absorbed_hp := 0
	t.last_by_type = {}
	for p in by_type:
		var amt: int = maxi(0, int(p.amount))
		var typ: String = p.type
		# A golem's absorption (MM p.167-170): no damage of that type, and it regains that many hit points instead.
		if typ in t.get("absorbs", []):
			absorbed_hp += amt
			breakdown.append("0 %s" % typ)
			continue
		var bps = typ in ["bludgeoning", "piercing", "slashing"]
		var mundane_only: bool = t.get("mundane_resist", false) and bps
		# "Nonmagical attacks that aren't silvered": a silvered weapon gets through too (Inventory: silvered weapons).
		# It is damage from attacks that is turned away: a fall hurts a werewolf as much as anyone.
		var gets_past: bool = magic or opts.get("fall", false) or (opts.get("silver", false) and t.get("mundane_silver", false))
		# Flat reductions (Heavy Armor Master) come before resistance and vulnerability (PHB p.197).
		if bps and not magic and t.get("heavy_armor", false) and t.get("feats", []).has("heavy_armor_master"):
			amt = maxi(0, amt - 3)
		if typ in immune and not (mundane_only and gets_past):
			amt = 0
		elif not magic and has_tag(t, "mundane_imm"):
			amt = 0   # Armor of Invulnerability, switched on
		elif not magic and (t.get("tags", {}).has("mundane_res") or has_tag(t, "gaseous") or has_tag(t, "ghost_step")) and not typ in vulnerable:
			amt = amt / 2
		elif opts.get("ranged_weapon", false) and t.get("tags", {}).has("missile_attraction"):
			amt = amt / 2   # Shield of Missile Attraction
		elif typ in resist and typ != ignore_res and not (mundane_only and gets_past and typ in t.resist):
			amt = amt / 2
		elif mundane_bps_res and bps and not magic:
			amt = amt / 2
		if typ in vulnerable:
			amt *= 2
		total += amt
		t.last_by_type[typ] = amt
		if amt > 0 and typ in t.get("regen_stop", []):
			t.regen_off = true
		if amt > 0 and typ == "fire" and t.get("tags", {}).has("aversion_of_fire"):
			remove_effects_where(t, func(e): return e.get("tag", "") == "fire_aversion")
			add_effect(t, {"name": "Aversion of Fire", "tag": "fire_aversion", "src": t.id, "rounds": 2 if s.get("in_combat", false) and int(s.get("turn", -1)) == s.get("order", []).find(t.id) else 1, "tick_cid": t.id, "tick_on": "end",
				"mods": {"disadvantage_attack": true, "check_dis": ["str", "dex", "con", "int", "wis", "cha"]}})
		breakdown.append("%d %s" % [amt, typ])
	if absorbed_hp > 0:
		log_line("  %s absorbs the energy." % nm(t))
		heal_creature(t, absorbed_hp, t, "absorption")
	# Damage-reducing reactions against attacks.
	if opts.get("attack", false) and total > 0 and conscious(t):
		if deflected:
			pass   # the reaction went on Deflect Missiles, above
		elif opts.get("ranged_weapon", false) and t.get("tags", {}).has("missile_snaring") and can_react(t):
			# Gloves of Missile Snaring: 1d10 + Dexterity modifier off a ranged weapon hit.
			var red3: int = maxi(0, Dice.d(10) + int(t.mods.dex))
			use_reaction(t)
			total = maxi(0, total - red3)
			log_line("  %s snatches at the missile with the gloves (-%d)." % [nm(t), red3])
		# Uncanny Dodge (PHB p.96): an attacker the rogue can see; a player is asked.
		elif t.features.has("uncanny_dodge") and can_react(t) and (src.is_empty() or not src.has("pos") or can_see(t, src)) \
				and fix_use(t, "uncanny_dodge", total >= 8 or total >= t.hp, "%s hits %s for %d damage. Use your reaction to halve it (Uncanny Dodge)?" % [str(src.get("name", "An attacker")), t.name, total]):
			use_reaction(t)
			total = total / 2
			log_line("  %s uses Uncanny Dodge (half damage)." % nm(t))
		elif t.tags.has("stones_endurance") and can_react(t) and res_left(t, "stones_endurance") > 0 and total >= 8:
			spend_res(t, "stones_endurance")
			use_reaction(t)
			var red2: int = Dice.d(12) + int(t.mods.con)
			total = maxi(0, total - red2)
			log_line("  %s uses Stone's Endurance (-%d)." % [nm(t), red2])
		else:
			for p in allies_of(t, false):
				if "interception" in p.get("styles", []) and can_react(p) and dist(p, t) <= 5:
					use_reaction(p)
					var red3: int = Dice.d(10) + int(p.prof)
					total = maxi(0, total - red3)
					log_line("  %s intercepts the blow (-%d)." % [nm(p), red3])
					break
	# Absorbing Tattoo, Shadowfell Brand (Tasha): reactions that cut the damage.
	if total > 0 and conscious(t) and t.get("inventory", null) is Array:
		total = Inventory.TC.damage_taken(self, t, parts, total)
	if total > 0 and conscious(t) and not opts.get("bond", false):
		total = _damage_shields(t, src, total, opts)
	# Scornful Rebuke (Oath of Conquest 15th): whoever hits the paladin with an attack takes psychic damage.
	if opts.get("attack", false) and t.get("features", {}).has("scornful_rebuke") and not src.is_empty() and src.id != t.id \
			and alive(src) and conscious(t) and not is_incapacitated(t):
		log_line("  %s's scorn lashes %s (Scornful Rebuke)." % [nm(t), nm(src)])
		apply_damage(src, [{"amount": maxi(1, int(t.mods.cha)), "type": "psychic"}], t, {"magic": true})
	# Aura of the Guardian (Oath of Redemption 7th): a paladin nearby takes the damage instead, unreduced.
	if total > 0 and not opts.get("bond", false) and not opts.get("protected", false):
		var guard: Dictionary = _guardian_for(t, src, total)
		if not guard.is_empty():
			use_reaction(guard)
			log_line("  %s takes the blow meant for %s (Aura of the Guardian)." % [nm(guard), nm(t)])
			return apply_damage(guard, [{"amount": total, "type": "guardian"}], src, {"bond": true, "protected": true, "guardian": true})
	if total <= 0:
		log_line("  %s takes no damage." % nm(t))
		float_text(t.id, "0", "#bbbbbb")
		return 0
	var dealt = total
	# Arcane Ward.
	if int(t.get("ward", 0)) > 0:
		var absorb = mini(int(t.ward), total)
		t.ward = int(t.ward) - absorb
		total -= absorb
		log_line("  Arcane Ward absorbs %d." % absorb)
	if t.temp_hp > 0 and total > 0:
		var tabs = mini(int(t.temp_hp), total)
		t.temp_hp -= tabs
		total -= tabs
	# Wild Shape absorbs into the beast form.
	if not t.form.is_empty() and total > 0:
		var fh: int = t.form.hp
		if total < fh:
			t.form.hp = fh - total
			total = 0
		else:
			total -= fh
			end_wild_shape(t)
	# Taking damage keeps a rage going.
	t.rage_kept = true
	# Cloak of Displacement: the illusion falters after the wearer is hurt, until its next turn.
	if total > 0 and t.get("tags", {}).has("displacement"):
		t.displace_off = true
	# Armory chat 14: the Fates (Deck of Many Things) unmake the blow that would drop their chosen.
	if total > 0 and AF.fates_save(self, t, total):
		return 0
	var was_up: bool = t.hp > 0
	t.hp -= total
	# Harm can't drop a creature below 1 hit point.
	if opts.has("min_hp") and was_up and t.hp < int(opts.min_hp):
		t.hp = int(opts.min_hp)
	log_line("  %s takes [color=#ff8a7a]%d[/color] damage (%s)." % [nm(t), dealt, ", ".join(breakdown)])
	float_text(t.id, "-%d" % dealt, "#ff6b5b" if not opts.get("crit", false) else "#ffd166")
	# Damage ends some effects.
	remove_effects_where(t, func(e): return e.get("end_on_damage", false) and (not e.get("end_by_side", false) or _from_side_of(e, src)))
	# Phantom Steed: "the spell ends if the steed takes any damage" (it fades over the next minute).
	if t.get("phantom", false) and t.hp > 0 and has_method("_summon_expires"):
		log_line("  The blow unravels the Phantom Steed's magic.")
		call("_summon_expires", t)
	_break_sanctuary(src, t)
	if total > 0:
		CS.on_damaged(self, t, src, total)   # armory chat 14: the Berserker Axe's call, an avatar of death's rule
	# Enemies Abound: each time the target takes damage it repeats the save.
	for e in t.effects.duplicate():
		var sod = e.get("save_on_damage", null)
		if sod is Dictionary and e in t.effects and t.hp > 0:
			# Hideous Laughter: damage gives the new save advantage.
			var sod_opts := {"spell": true}
			if e.get("save_on_damage_adv", false):
				t.effects.append({"eid": "tmp_adv", "mods": {"save_adv": [str(sod.ability)]}, "name": ""})
			var shook: bool = saving_throw(t, str(sod.ability), int(sod.dc), C(e.get("src", "")), sod_opts)
			remove_effects_where(t, func(x): return x.get("eid", "") == "tmp_adv")
			if shook:
				t.effects.erase(e)
				log_line("  %s shakes off %s." % [nm(t), e.get("name", "the effect")])
				if e.get("tag", "") == "dominated":
					refresh_teams()
	# Armor of Agathys.
	if opts.get("melee", false) and not src.is_empty():
		for e in t.effects:
			if e.get("tag", "") == "armor_of_agathys" and t.temp_hp > 0:
				log_line("  Frost lashes out from %s's Armor of Agathys!" % nm(t))
				apply_damage(src, [{"amount": int(e.value), "type": "cold"}], t, {"spell": true})
		# Fire Shield: a melee hit from within 5 ft burns (or chills) the attacker.
		for e in t.effects.duplicate():
			var rt = e.get("retaliate", null)
			if rt is Dictionary and alive(src) and src.id != t.id and dist(src, t) <= 5:
				log_line("  %s's %s lashes back at %s!" % [nm(t), e.get("name", "shield"), nm(src)])
				apply_damage(src, [{"amount": Dice.roll(str(rt.get("dice", "2d8"))).total, "type": str(rt.get("type", "fire"))}], t, {"spell": true})
	# Warding Bond: the caster takes the same damage as the warded creature.
	if not opts.get("bond", false):
		for e in t.effects.duplicate():
			if e.get("tag", "") == "warding_bond":
				var cst = C(str(e.get("src", "")))
				if not cst.is_empty() and alive(cst) and cst.id != t.id and cst.hp > 0:
					log_line("  The Warding Bond passes the pain to %s." % nm(cst))
					apply_damage(cst, [{"amount": dealt, "type": "bond"}], {}, {"bond": true})
	if t.hp <= 0:
		var zopts: Dictionary = opts
		if not opts.get("radiant", false) and _has_type(parts, "radiant"):
			zopts = opts.duplicate()
			zopts.radiant = true
		_on_zero(t, src, total, zopts, was_up)
		# A rider that drops leaves the saddle; a mount that drops takes its rider down with it.
		if (t.has("mount") or t.has("rider")) and t.hp <= 0 and has_method("_mount_casualty"):
			call("_mount_casualty", t)
	elif not t.conc.is_empty() and dealt > 0:
		var dc = maxi(10, dealt / 2)
		# Focused Conjuration (Conjuration 10th): damage can't break concentration on a conjuration spell.
		if t.get("features", {}).has("focused_conjuration") and str(Data.spell(str(t.conc.get("spell", ""))).get("school", "")) == "conjuration":
			log_line("  %s's concentration on %s can't be broken by damage (Focused Conjuration)." % [nm(t), str(t.conc.get("name", "the spell"))])
		# Grasping Tentacles (Fathomless 10th): damage can't break concentration on Evard's Black Tentacles.
		elif t.get("features", {}).has("grasping_tentacles") and str(t.conc.get("spell", "")) == "evards_black_tentacles":
			log_line("  %s's hold on Evard's Black Tentacles can't be broken by damage (Grasping Tentacles)." % nm(t))
		else:
			log_line("  %s must maintain concentration (DC %d)." % [nm(t), dc])
			if not saving_throw(t, "con", dc, {}, {"concentration": true}) and not _mind_sharpener(t):
				end_concentration(t)
	# Thunderbolt Strike (Tempest Domain 6th): lightning damage pushes a Large or smaller foe up to 10 ft away.
	if not src.is_empty() and src.get("features", {}).has("thunderbolt_strike") and _has_type(parts, "lightning") and not "lightning" in immune \
			and alive(t) and hostile(src, t) and size_rank(t) <= 3 and src.has("pos") and has_method("push_creature"):
		log_line("  The thunderbolt hurls %s back." % nm(t))
		call("push_creature", t, center_of(src), 10)
	# Emissary of Redemption: a creature that hits the paladin with an attack takes radiant damage equal to half
	# the damage the paladin took.
	if opts.get("attack", false) and redeem and alive(src) and dealt / 2 > 0:
		log_line("  Radiance answers %s's blow (Emissary of Redemption)." % nm(src))
		apply_damage(src, [{"amount": dealt / 2, "type": "radiant"}], t, {"magic": true, "redemption": true})
	# Rebuke the Violent (Oath of Redemption 3rd).
	if opts.get("attack", false) and not src.is_empty() and src.id != t.id and alive(src):
		_rebuke_the_violent(t, src, dealt)
	# Compelled Duel ends when a creature friendly to its caster damages the target.
	if dealt > 0 and not src.is_empty() and src.get("id", "") != t.id:
		for e in t.effects.duplicate():
			if str(e.get("spell", "")) != "compelled_duel":
				continue
			var dueler: Dictionary = C(str(e.get("src", "")))
			if not dueler.is_empty() and dueler.id != src.get("id", "") and not hostile(src, dueler):
				end_duel(dueler, "%s damaged %s" % [str(src.get("name", "an ally")), str(t.name)])
	# Hellish Rebuke & Wrath of the Storm.
	if not src.is_empty() and src.id != t.id and conscious(t) and hostile(src, t) and alive(src):
		_damage_reactions(t, src, opts)
	# Swarming Dispersal: the swarm reforms up to 30 ft away.
	if t.get("disperse_now", false):
		t.erase("disperse_now")
		if alive(t) and has_method("_escape_to_safety"):
			call("_escape_to_safety", t, 30)
	return dealt

## Reactions that shrink damage `t` is about to take (`total`, after resistances). Returns what is left.
##   Warding Maneuver that didn't stop the hit: resistance (half). Spectral Defense (Horizon Walker 15th): the
##   ranger resists an attack's damage. Swarming Dispersal (Swarmkeeper 11th): resistance, then teleports 30 ft.
##   Song of Defense (Bladesinging 10th): a slot of level L absorbs 5 x L. Spirit Shield (Ancestral Guardian 6th):
##   a raging barbarian within 30 ft absorbs 2d6-4d6 (Vengeful Ancestors, 14th: the attacker takes that as force).
##   Protective Field (Psi Warrior 3rd): a Psionic Energy die + INT. Projected Ward (Abjuration 6th): the
##   abjurer's Arcane Ward soaks it up.
## Soul of Artifice (Cheat Death): end one of `c`'s infusions (an armor part first, else the first infused item; a
## replicated item vanishes). Returns what was lost, for the log.
func _end_one_infusion(c: Dictionary) -> String:
	for e in Inventory.list(c):
		if e.get("parts", null) is Dictionary and not e.parts.is_empty():
			var k: String = str(e.parts.keys()[0])
			var what := "the %s on the armor's weapon" % Data.pretty(str(e.parts[k]))
			e.parts.erase(k)
			if e.parts.is_empty():
				e.erase("parts")
			c.gear_dirty = true
			return what
	for e in Inventory.infused(c):
		var what2 := "%s on %s" % [Data.pretty(str(e.infused)), Inventory.display_name(e)]
		if str(e.infused) == "replicate_magic_item":
			Inventory.take(c, str(e.uid))
		else:
			if str(e.infused) == "mind_sharpener":
				e.erase("charges")
			e.erase("infused")
		c.gear_dirty = true
		return what2
	return "nothing"

func _damage_shields(t: Dictionary, src: Dictionary, total: int, opts: Dictionary) -> int:
	var ctx := "%s is about to take %d damage." % [t.name, total]
	var att: bool = opts.get("attack", false)
	# Bastion of Law (Clockwork Soul 6th): the warded creature spends some of its d8s and takes that much less.
	# An automatic user spends enough for the average to cover the hit, and every die when it would drop.
	if total > 0 and fix_ready(t, "bastion_of_law"):
		var bw: Dictionary = {}
		for e in t.effects:
			if e.get("tag", "") == "bastion":
				bw = e
		var have: int = int(bw.get("dice", 0))
		if have > 0:
			var auto_n: int = have if total >= int(t.hp) + int(t.get("temp_hp", 0)) else mini(have, ceili(total / 4.5))
			var opts_b: Array = []
			for k in range(1, have + 1):
				opts_b.append(["%d d8" % k, k])
			var nb: int = fix_pick(t, "bastion_of_law", opts_b, auto_n, ctx + " Bastion of Law: spend how many of your %d ward dice?" % have)
			if nb > 0:
				var red: int = int(Dice.roll("%dd8" % nb).total)
				bw.dice = have - nb
				bw.name = "Bastion of Law (%dd8)" % int(bw.dice)
				total = maxi(0, total - red)
				log_line("  %s's ward of law turns aside %d damage (%d d8 spent, %d left)." % [nm(t), red, nb, int(bw.dice)])
				if int(bw.dice) <= 0:
					t.effects.erase(bw)
				if total <= 0:
					return 0
	# One with the Word (Order of Scribes 14th): the Manifest Mind is dismissed and takes all of it; spells burn
	# out of the spellbook for a few days.
	if fix_ready(t, "one_with_the_word") and fix_use(t, "one_with_the_word", total >= int(t.hp) + int(t.get("temp_hp", 0)) or total * 2 >= int(t.max_hp),
			ctx + " One with the Word: dismiss your Manifest Mind to take none of it? 3d6 levels of spells vanish from your spellbook for 1d6 long rests."):
		spend_res(t, "one_with_the_word")
		use_reaction(t)
		log_line("  %s's Manifest Mind throws itself in the way and is gone (One with the Word): no damage." % nm(t))
		_word_price(t)
		if t.get("word_empty", false):
			t.erase("word_empty")
			return maxi(total, int(t.hp) + int(t.get("temp_hp", 0)))
		return 0
	if att and t.get("ward_resist", false):
		t.erase("ward_resist")
		total = total / 2
		log_line("  %s resists the blow (Warding Maneuver)." % nm(t))
	if att and fix_ready(t, "spectral_defense") and fix_use(t, "spectral_defense", total >= 8, ctx + " Use Spectral Defense (resistance)?"):
		use_reaction(t)
		total = total / 2
		log_line("  %s shifts partly into the Ethereal (Spectral Defense)." % nm(t))
	elif fix_ready(t, "swarming_dispersal") and not src.is_empty() and src.id != t.id \
			and fix_use(t, "swarming_dispersal", total >= 8, ctx + " Use Swarming Dispersal (resistance, then teleport 30 ft)?"):
		spend_res(t, "swarming_dispersal")
		use_reaction(t)
		total = total / 2
		log_line("  %s dissolves into the swarm (Swarming Dispersal)." % nm(t))
		t.disperse_now = true   # the teleport happens after the damage (CombatEngine)
	if total > 0 and fix_ready(t, "song_of_defense"):
		var lv := 0
		for L in range(1, 10):
			if slots_free(t, L) > 0:
				lv = L
				if 5 * L >= total:
					break
		if lv > 0 and fix_use(t, "song_of_defense", total >= 10 or total >= t.hp, ctx + " Spend a level %d slot on Song of Defense (-%d)?" % [lv, 5 * lv]):
			spend_slot(t, lv)
			use_reaction(t)
			log_line("  %s's blade turns the harm (Song of Defense, -%d)." % [nm(t), 5 * lv])
			total = maxi(0, total - 5 * lv)
	if total <= 0:
		return 0
	for p in allies_of(t, false):
		if total <= 0:
			break
		if dist(p, t) > 30 or not can_see(p, t):
			continue
		if fix_ready(p, "spirit_shield") and not src.is_empty() and src.id != p.id \
				and fix_use(p, "spirit_shield", total >= 6, "%s Spirit Shield: reduce it by %dd6?" % [ctx, int(p.vals.get("spirit_shield", 2))]):
			use_reaction(p)
			var red: int = mini(total, Dice.roll("%dd6" % int(p.vals.get("spirit_shield", 2))).total)
			total -= red
			log_line("  %s's guardian spirits shield %s (-%d)." % [nm(p), nm(t), red])
			if p.features.has("vengeful_ancestors") and alive(src) and red > 0:
				log_line("  The ancestors take vengeance on %s." % nm(src))
				apply_damage(src, [{"amount": red, "type": "force"}], p, {"magic": true})
			continue
		if fix_ready(p, "projected_ward") and fix_use(p, "projected_ward", total >= 5, "%s Projected Ward: let your Arcane Ward (%d) take it?" % [ctx, int(p.ward)]):
			use_reaction(p)
			var soak: int = mini(int(p.ward), total)
			p.ward = int(p.ward) - soak
			total -= soak
			log_line("  %s's Arcane Ward shields %s (-%d)." % [nm(p), nm(t), soak])
	for p in allies_of(t):
		if total <= 0 or dist(p, t) > 30 or not fix_ready(p, "protective_field") or (p.id != t.id and not can_see(p, t)):
			continue
		var pf_bonus: int = maxi(1, int(p.mods.int))
		if fix_use(p, "protective_field", total >= 6, "%s Protective Field: spend a Psionic Energy die to reduce it by 1d%d+%d?" % [ctx, int(p.vals.get("psi_die", 6)), pf_bonus]):
			spend_res(p, "psi_dice")
			use_reaction(p)
			var pr: int = Dice.d(int(p.vals.get("psi_die", 6))) + pf_bonus
			total = maxi(0, total - pr)
			log_line("  %s's psionic field shields %s (-%d)." % [nm(p), nm(t), pr])
		break
	# Guardian Coil (Fathomless 6th): a creature within 10 ft of the warlock's spectral tentacle takes damage; the
	# warlock's reaction reduces it by 1d8 (2d8 from 10th level).
	for p in allies_of(t):
		if total <= 0 or not fix_ready(p, "guardian_coil") or is_incapacitated(p) or (p.id != t.id and not can_see(p, t)):
			continue
		var tent: Dictionary = {}
		for e in p.get("effects", []):
			if e.get("tag", "") == "tentacle" and e.get("pos", null) is Vector2i:
				tent = e
		if tent.is_empty() or dist_to_cell(t, tent.pos) > 10:
			continue
		var gd: String = "2d8" if int(p.get("class_levels", {}).get("warlock", 6)) >= 10 else "1d8"
		if fix_use(p, "guardian_coil", total >= 5, "%s Guardian Coil: use your reaction to reduce it by %s?" % [ctx, gd]):
			use_reaction(p)
			var gr: int = Dice.roll(gd).total
			total = maxi(0, total - gr)
			log_line("  %s's spectral tentacle coils around %s (Guardian Coil, -%d)." % [nm(p), nm(t), gr])
		break
	return total

## A weapon attack: not a spell attack and not an unarmed strike (a monster's claws and bites count).
func is_weapon_attack(atk: Dictionary) -> bool:
	return not atk.get("spell_attack", false) and not atk.get("unarmed", false)

## Aura of Warding (Oath of the Ancients 7th): a conscious paladin's aura (10 ft, 30 ft at 18th level) gives it
## and friendly creatures resistance to damage from spells.
func _aura_of_warding(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.get("features", {}).has("aura_of_warding") and conscious(p) and (p.id == t.id or dist(p, t) <= paladin_aura(p)):
			return true
	return false

## Defender: how much of the sword's bonus is on AC this turn instead of the attack and damage rolls with `atk`.
func defender_shift(c: Dictionary, atk: Dictionary) -> int:
	if str(atk.get("item", "")) != "defender":
		return 0
	var n := 0
	for e in c.get("effects", []):
		if str(e.get("tag", "")) == "defender":
			n += int(e.get("shift", 0))
	return n

## Oathbow: the id of the creature `c` has sworn as its enemy while that creature lives ("" when none).
func oath_target(c: Dictionary) -> String:
	var sid := str(c.get("sworn", ""))
	if sid == "":
		return ""
	var o: Dictionary = C(sid)
	if o.is_empty() or not alive(o):
		c.erase("sworn")
		return ""
	return sid

## The first shot with an Oathbow at a creature swears it as the archer's enemy.
func _oath_swear(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	if str(atk.get("item", "")) != "oathbow" or oath_target(a) != "" or not hostile(a, t):
		return
	a.sworn = str(t.id)
	log_line("  [color=#ffd166]\"Swift death to you who have wronged me!\" %s swears %s an enemy.[/color]" % [nm(a), nm(t)])

## Holy Avenger: friendly creatures within the aura of a held Holy Avenger (10 ft, 30 ft at paladin level 17)
## have advantage on saving throws against spells and other magical effects.
func _holy_avenger_aura(t: Dictionary) -> bool:
	for p in allies_of(t):
		if not p.get("tags", {}).has("holy_avenger") or not conscious(p):
			continue
		var r: int = 30 if int(p.get("class_levels", {}).get("paladin", 0)) >= 17 else 10
		if p.id == t.id or dist(p, t) <= r:
			return true
	return false

## A paladin's aura radius: 10 ft, 30 ft from 18th level.
func paladin_aura(p: Dictionary) -> int:
	return 30 if int(p.get("class_levels", {}).get("paladin", 0)) >= 18 else 10

## Emissary of Redemption: does `t` resist damage from `src`? Not from itself, and not from a creature `t`
## attacked, cast a spell on or damaged since its last long rest (c.redeem_off).
func _redemption_shields(t: Dictionary, src: Dictionary) -> bool:
	return t.get("features", {}).has("emissary_of_redemption") and not src.is_empty() and src.get("id", "") != t.id \
		and not str(src.get("id", "")) in t.get("redeem_off", [])

## Emissary of Redemption: paladin `p` turned on `o` (attacked it, cast a spell on it, damaged it), so neither
## benefit works against `o` until `p`'s next long rest.
func redemption_broken(p: Dictionary, o: Dictionary) -> void:
	if not p.get("features", {}).has("emissary_of_redemption") or o.is_empty() or o.get("id", "") == p.get("id", ""):
		return
	if not p.has("redeem_off"):
		p.redeem_off = []
	if not o.id in p.redeem_off:
		p.redeem_off.append(o.id)
		log_line("  %s's Emissary of Redemption no longer shields them from %s." % [nm(p), nm(o)])

## Aura of the Guardian (Oath of Redemption 7th): which paladin (other than `t`) within its aura of `t` uses its
## reaction to take `amount` damage instead, or {}. Automatic users step in to keep `t` standing (or concentrating)
## when they would survive it; a player is asked whenever the blow matters.
func _guardian_for(t: Dictionary, src: Dictionary, amount: int) -> Dictionary:
	if not alive(t):
		return {}
	var drops: bool = int(t.hp) > 0 and amount >= int(t.hp) + int(t.temp_hp)
	var conc: bool = not t.get("conc", {}).is_empty()
	if not (drops or conc or amount >= 10):
		return {}
	for p in allies_of(t, false):
		if not p.get("features", {}).has("aura_of_the_guardian") or p.id == str(src.get("id", "")) or not can_react(p) \
				or is_incapacitated(p) or p.hp <= 0 or dist(p, t) > paladin_aura(p):
			continue
		var survives: bool = int(p.hp) + int(p.temp_hp) > amount
		var auto_rule: bool = survives and (drops or (conc and p.get("conc", {}).is_empty()))
		if fix_use(p, "aura_of_the_guardian", auto_rule, "%s is about to take %d damage%s. Take it yourself instead (it can't be reduced)?" % [t.name, amount, " (it would drop them)" if drops else ""]):
			return p
	return {}

## Rebuke the Violent (Oath of Redemption 3rd, Channel Divinity): when `src` deals damage with an attack to a
## creature other than the paladin, a paladin within 30 ft of `src` can use its reaction: `src` makes a WIS save
## and takes radiant damage equal to the damage it dealt (half on a success).
func _rebuke_the_violent(t: Dictionary, src: Dictionary, dealt: int) -> void:
	if dealt <= 0:
		return
	for p in allies_of(t, false):
		if not p.get("features", {}).has("rebuke_the_violent") or res_left(p, "channel_divinity") <= 0 or not can_react(p) \
				or p.id == src.id or not hostile(p, src) or not p.has("pos") or dist(p, src) > 30:
			continue
		if not fix_use(p, "rebuke_the_violent", dealt >= 8, "%s dealt %d damage to %s. Rebuke the Violent (Channel Divinity): WIS save, %d radiant damage (half on a success)?" % [src.name, dealt, t.name, dealt]):
			continue
		spend_res(p, "channel_divinity")
		use_reaction(p)
		log_line("%s rebukes %s's violence!" % [nm(p), nm(src)])
		var ok: bool = saving_throw(src, "wis", int(p.vals.get("cd_dc_cha", 10)), p, {"magic": true, "cd": true})
		apply_damage(src, [{"amount": save_dmg(src, "wis", ok, dealt), "type": "radiant"}], p, {"magic": true})
		return

## Protective Bond: who of `t`'s bond (within 30 ft, 60 with Expansive Bond) will use its reaction to take
## `raw` damage for it, or {}. Automatic users step in when the blow would drop `t` (or break its
## concentration) and they can take it; a player is asked whenever the hit matters.
func _protective_bond_guard(t: Dictionary, src: Dictionary, raw: int) -> Dictionary:
	if not has_tag(t, "bonded") or not alive(t):
		return {}
	var bsrc := _bond_src(t)
	if bsrc.is_empty() or not bsrc.features.has("protective_bond"):
		return {}
	var wide: bool = bsrc.features.has("expansive_bond")
	var drops: bool = raw >= maxi(0, int(t.hp)) + int(t.temp_hp)
	var conc: bool = not t.get("conc", {}).is_empty()
	var matters: bool = drops or conc or raw >= 10
	if not matters:
		return {}
	for p in bond_partners(t):
		if p.id == str(src.get("id", "")) or not can_react(p) or is_incapacitated(p) or p.hp <= 0:
			continue
		var takes: int = raw / 2 if wide else raw
		var survives: bool = int(p.hp) + int(p.temp_hp) > takes
		var auto_rule: bool = survives and (drops or (conc and p.get("conc", {}).is_empty()))
		if fix_use(p, "protective_bond", auto_rule, "%s is about to take %d damage%s. Teleport beside them and take it instead%s?" % [t.name, raw,
				" (it would drop them)" if drops else "", " (with resistance)" if wide else ""]):
			return p
	return {}

func _has_type(parts: Array, typ: String) -> bool:
	for p in parts:
		if p.type == typ:
			return true
	return false

const ABSORB_TYPES := ["acid", "cold", "fire", "lightning", "thunder"]

## Absorb Elements (reaction): when `t` takes acid, cold, fire, lightning or thunder damage it can cast
## the spell to resist that type until the start of its next turn, and its next melee hit deals an extra
## 1d6 of it per slot level. A player is asked whenever such damage comes in, whatever its source; an automatic
## caster uses it (like Shield) when an enemy's hit is worth a slot.
## Returns the absorbed type, or "".
func _absorb_elements(t: Dictionary, parts: Array, src: Dictionary = {}) -> String:
	if not fix_ready(t, "absorb_elements"):
		return ""
	var best: String = ""
	var best_amt: int = 0
	for p in parts:
		if p.type in ABSORB_TYPES and int(p.amount) > best_amt:
			best = p.type
			best_amt = int(p.amount)
	if best == "" or best in t.resist or best in t.immune:
		return ""
	var worth: bool = best_amt >= 6 and not src.is_empty() and hostile(src, t)
	if not fix_use(t, "absorb_elements", worth, "%s is about to take %d %s damage%s. Cast Absorb Elements? You take half, and your next melee hit deals 1d6 more %s." % [
			t.name, best_amt, best, (" from %s" % src.name) if src.has("name") else "", best]):
		return ""
	var lv: int = maxi(1, pay_reaction_spell(t, "absorb_elements"))
	use_reaction(t)
	log_line("  %s casts [b]Absorb Elements[/b], drinking in the %s!" % [nm(t), best])
	add_effect(t, {"name": "Absorb Elements", "src": t.id, "spell": "absorb_elements", "mods": {"resist": [best]}, "rounds": 1, "tick_cid": t.id, "tick_on": "start"})
	add_effect(t, {"name": "Absorbed %s" % best.capitalize(), "src": t.id, "spell": "absorb_elements", "one_hit": true, "melee_only": true,
		"mods": {"extra_damage": {"dice": "%dd6" % lv, "type": best}}, "rounds": 2 if is_current(t) else 1, "tick_cid": t.id, "tick_on": "end"})
	return best

func _damage_reactions(t: Dictionary, src: Dictionary, opts: Dictionary) -> void:
	var near: bool = src.has("pos") and dist(t, src) <= 5
	# Retaliation (Berserker 14th): a creature within 5 ft that damages the barbarian draws a melee weapon attack.
	if near and fix_ready(t, "retaliation") and has_method("_retaliate") \
			and fix_use(t, "retaliation", true, "%s damaged %s. Strike back (Retaliation)?" % [src.name, t.name]):
		use_reaction(t)
		call("_retaliate", t, src)
		return
	# Sword of Answering: a creature within 5 ft that damages the wielder draws a melee attack with the sword, with advantage.
	if near and alive(src) and fix_ready(t, "counterstrike") and has_method("_counterstrike") \
			and fix_use(t, "counterstrike", true, "%s damaged %s. Answer with the sword (a melee attack with advantage)?" % [src.name, t.name]):
		use_reaction(t)
		call("_counterstrike", t, src)
		return
	# Raging Storm (Storm Herald 14th), desert: a creature in the raging barbarian's aura (10 ft) that hits it with an
	# attack makes a DEX save (the reaction) or takes fire damage equal to half the barbarian level.
	if opts.get("attack", false) and src.has("pos") and dist(t, src) <= 10 and alive(src) and str(t.get("choices", {}).get("storm_aura", "desert")) == "desert" \
			and fix_ready(t, "raging_storm") and fix_use(t, "raging_storm", true, "%s hit %s inside the storm. Use your reaction to scorch it (Raging Storm: DEX save or %d fire)?" % [src.name, t.name, int(t.class_levels.get("barbarian", 14)) / 2]):
		use_reaction(t)
		log_line("  The desert storm around %s scorches %s (Raging Storm)." % [nm(t), nm(src)])
		if not saving_throw(src, "dex", int(t.vals.get("con_dc", 10)), t, {"magic": true}):
			apply_damage(src, [{"amount": int(t.class_levels.get("barbarian", 14)) / 2, "type": "fire"}], t, {"magic": true})
		return
	# Storm's Fury (Storm Sorcery 14th): hit by a melee attack, the sorcerer deals lightning damage equal to its
	# sorcerer level, and the attacker makes a STR save or is pushed up to 20 ft away.
	if near and opts.get("melee", false) and fix_ready(t, "storms_fury") \
			and fix_use(t, "storms_fury", true, "%s hit %s in melee. Answer with Storm's Fury?" % [src.name, t.name]):
		use_reaction(t)
		log_line("%s lashes out with Storm's Fury!" % nm(t))
		apply_damage(src, [{"amount": int(t.class_levels.get("sorcerer", 14)), "type": "lightning"}], t, {"magic": true})
		if alive(src) and not saving_throw(src, "str", best_spell_dc(t), t, {"magic": true}) and has_method("push_creature"):
			call("push_creature", src, center_of(t), 20)
		return
	# Sun Shield (Sun Soul 17th): a creature that hits the monk with a melee attack takes 5 + WIS radiant damage.
	if near and opts.get("melee", false) and t.get("features", {}).has("sun_shield") and can_react(t):
		use_reaction(t)
		log_line("%s's radiance sears %s (Sun Shield)." % [nm(t), nm(src)])
		apply_damage(src, [{"amount": 5 + maxi(0, int(t.mods.wis)), "type": "radiant"}], t, {"magic": true})
		return
	# Misty Escape (Archfey 6th): after taking damage, turn invisible and teleport up to 60 ft (once per short rest).
	if fix_ready(t, "misty_escape") and has_method("_escape_to_safety") \
			and fix_use(t, "misty_escape", t.hp <= t.max_hp / 2, "%s took damage. Vanish and teleport 60 ft (Misty Escape)?" % t.name):
		spend_res(t, "misty_escape")
		use_reaction(t)
		call("_escape_to_safety", t, 60)
		add_effect(t, {"name": "Misty Escape", "cond": "invisible", "src": t.id, "breaks": true, "rounds": 2, "tick_cid": t.id, "tick_on": "start"})
		log_line("%s vanishes in a swirl of mist (Misty Escape)." % nm(t))
		return
	# Wrath of the Storm: a creature within 5 ft that the cleric can see hits it with an attack (melee or ranged).
	if t.features.has("wrath_of_the_storm") and opts.get("attack", false) and can_react(t) and res_left(t, "wrath_of_the_storm") > 0 \
			and dist(t, src) <= 5 and can_see(t, src):
		spend_res(t, "wrath_of_the_storm")
		use_reaction(t)
		# Lightning or thunder, the cleric's choice: whichever the attacker resists less.
		var typ := "lightning"
		var worst := func(k: String) -> int:
			if k in src.get("immune", []) or k in mod_list(src, "immune"): return 2
			if k in src.get("resist", []) or k in mod_list(src, "resist"): return 1
			return 0
		if int(worst.call("thunder")) < int(worst.call("lightning")):
			typ = "thunder"
		log_line("%s unleashes the Wrath of the Storm (%s)!" % [nm(t), typ])
		var ok = saving_throw(src, "dex", int(t.vals.cd_dc_wis), t, {"magic": true})
		var dmg: int = roll_storm(t, "2d8", typ, false)
		apply_damage(src, [{"amount": save_dmg(src, "dex", ok, dmg), "type": typ}], t, {"magic": true})
		return
	if fix_ready(t, "hellish_rebuke") and dist(t, src) <= 60 and can_see(t, src) \
			and fix_use(t, "hellish_rebuke", true, "%s damaged %s. Cast Hellish Rebuke? 2d10 fire, DEX save for half." % [src.name, t.name]):
		# A tiefling's racial casting (once per long rest, as a 2nd-level spell, Charisma) goes first: it costs no slot.
		var e = caster_entry(t, "warlock")
		var lv: int = lowest_slot(t, 1)
		if res_left(t, "innate_hellish_rebuke") > 0:
			spend_res(t, "innate_hellish_rebuke")
			e = caster_entry(t, "race")
			lv = int(e.get("innate_slot", {}).get("hellish_rebuke", 2))
		elif knows_spell(t, "hellish_rebuke") and lv > 0:
			spend_slot(t, lv)
		else:
			# A scroll of it: the scroll's level, save DC and all.
			var sc: Dictionary = reaction_scroll(t, "hellish_rebuke")
			e = Inventory.def(sc).get("scroll", {})
			lv = int(e.get("level", 1))
			Inventory.read_scroll(self, t, sc)
		use_reaction(t)
		log_line("%s casts [b]Hellish Rebuke[/b] at %s!" % [nm(t), nm(src)])
		fx("bolt", t.pos, src.pos, "#ff6a2a")
		var ok2 = saving_throw(src, "dex", int(e.get("dc", 13)), t, {"spell": true})
		var dmg2: int = Dice.roll("%dd10" % (lv + 1)).total
		apply_damage(src, [{"amount": save_dmg(src, "dex", ok2, dmg2), "type": "fire"}], t, {"spell": true})
	# Unstable Backlash (Wild Magic barbarian 10th): a new Wild Surge for the reaction.
	if has_method("_unstable_backlash") and alive(t) and int(t.hp) > 0:
		call("_unstable_backlash", t, "took damage")

## Roll `expr` of damage type `typ`. Destructive Wrath (Tempest Domain 2nd): for lightning or thunder the
## cleric can spend Channel Divinity to deal the maximum instead of rolling. Automatic users do it for a big
## roll (9+ more than average); a player is asked when it would add 6 or more.
func roll_storm(c: Dictionary, expr: String, typ: String, crit: bool) -> int:
	if typ in ["lightning", "thunder"] and destructive_wrath_ok(c, expr, crit):
		var mx: int = Dice.roll(expr, {"crit": crit, "max": true}).total
		log_line("  %s calls on Destructive Wrath: %d %s damage." % [nm(c), mx, typ])
		return mx
	return Dice.roll(expr, {"crit": crit}).total

## Whether `c` spends Channel Divinity on Destructive Wrath for a roll of `expr` (asks a player first).
func destructive_wrath_ok(c: Dictionary, expr: String, crit: bool) -> bool:
	if not c.get("features", {}).has("destructive_wrath") or res_left(c, "channel_divinity") <= 0:
		return false
	var mx: int = Dice.roll(expr, {"crit": crit, "max": true}).total
	var gain: float = mx - Dice.average(Dice.scale_dice(expr, 2) if crit else expr)
	if gain < 6.0:
		return false
	if not fix_use(c, "destructive_wrath", gain >= 9.0, "%s is about to roll %s%s lightning/thunder damage. Deal the maximum (%d) instead?" % [c.name, expr, " (critical)" if crit else "", mx]):
		return false
	spend_res(c, "channel_divinity")
	return true

## Destroy a creature outright (Destroy Undead): no damage roll, and nothing like Undead Fortitude or Relentless
## Endurance keeps it standing. Death Ward does: it negates an effect that kills without dealing damage.
func destroy_creature(t: Dictionary, src: Dictionary, why := "destroyed") -> void:
	if not alive(t) or death_ward_negates(t):
		return
	t.hp = 0
	_on_zero(t, src, 0, {"destroy": true, "why": why}, true)
	if (t.has("mount") or t.has("rider")) and has_method("_mount_casualty"):
		call("_mount_casualty", t)

## Death Ward (PHB p.230): an effect that would kill `t` outright without dealing damage (Power Word Kill, Destroy
## Undead) is negated, and the spell ends. Returns true if it was.
func death_ward_negates(t: Dictionary) -> bool:
	for e in t.get("effects", []):
		if e.get("mods", {}).get("death_ward", false):
			t.effects.erase(e)
			log_line("  %s's Death Ward flares: the killing magic is turned aside, and the ward is spent." % nm(t))
			float_text(t.id, "Death Ward", "#ffd166")
			return true
	return false

func _on_zero(t: Dictionary, src: Dictionary, overflow: int, opts: Dictionary, was_up: bool) -> void:
	RR.on_zero(self as CombatEngine, t, src)
	WS.on_zero(self as CombatEngine, t, src)
	if opts.get("destroy", false):
		if t.kind == "pc":
			_kill(t, str(opts.get("why", "destroyed")))
			return
	# Lifewell Tattoo (Tasha): once between dawns, 1 hit point instead of 0.
	if not opts.get("destroy", false) and was_up and t.hp > -t.max_hp and Inventory.TC.lifewell(self, t):
		return
	# Abilities that keep a creature standing.
	for e in (t.effects if not opts.get("destroy", false) else []):
		if was_up and e.get("mods", {}).get("death_ward", false):
			t.effects.erase(e)
			t.hp = 1
			log_line("  %s is saved by Death Ward and drops to 1 HP instead!" % nm(t))
			float_text(t.id, "Death Ward", "#ffd166")
			return
	var can_cling: bool = not opts.get("destroy", false)
	if can_cling and was_up and t.tags.has("relentless_endurance") and res_left(t, "relentless_endurance") > 0 and t.hp > -t.max_hp:
		spend_res(t, "relentless_endurance")
		t.hp = 1
		log_line("  %s refuses to fall! (Relentless Endurance)" % nm(t))
		float_text(t.id, "Relentless!", "#ffd166")
		return
	# Undying Sentinel (Oath of the Ancients 15th): once per long rest, drop to 1 HP instead (not if killed outright).
	if can_cling and was_up and t.get("features", {}).has("undying_sentinel") and res_left(t, "undying_sentinel") > 0 and t.hp > -t.max_hp:
		spend_res(t, "undying_sentinel")
		t.hp = 1
		log_line("  %s will not fall! (Undying Sentinel)" % nm(t))
		float_text(t.id, "Undying!", "#ffd166")
		return
	# Blazing Revival (Wildfire 14th): the wildfire spirit burns out and the druid is back up at half its hit points.
	if can_cling and was_up and t.kind == "pc" and t.hp > -t.max_hp and _blazing_revival(t):
		return
	# Soul of Artifice (artificer 20th), Cheat Death: the artificer's reaction ends one of its infusions to drop to
	# 1 HP instead (not if killed outright).
	if can_cling and was_up and t.get("features", {}).has("soul_of_artifice") and t.hp > -t.max_hp and t.get("inventory", null) is Array \
			and Inventory.infusions_in_use(t) > 0 and t.get("turn", {}).get("reaction", true) and not mod_any(t, "no_reactions") and not t.get("surprised", false):
		var hp_s: int = t.hp
		t.hp = 1
		var cheat: bool = fix_use(t, "soul_of_artifice", true, "%s drops to 0 hit points. Soul of Artifice: end one of your infusions to drop to 1 HP instead?" % t.name)
		t.hp = hp_s
		if cheat:
			use_reaction(t)
			t.hp = 1
			log_line("  %s burns out an infusion to stay standing (Soul of Artifice): %s." % [nm(t), _end_one_infusion(t)])
			float_text(t.id, "Cheat Death!", "#c8a0ff")
			return
	# Gift of the Protectors (Pact of the Tome invocation): an ally named in the Book of Shadows drops to 1 HP instead.
	if can_cling and was_up and t.get("kind", "") == "pc" and t.hp > -t.max_hp and protectors_gift(t):
		float_text(t.id, "Protected!", "#c8a0ff")
		return
	if can_cling and t.features.has("relentless_rage") and has_tag(t, "rage"):
		var dc = 10 + 5 * int(t.get("rr_uses", 0))
		t.rr_uses = int(t.get("rr_uses", 0)) + 1
		if saving_throw(t, "con", dc, {}, {}):
			t.hp = 1
			log_line("  %s keeps fighting through sheer rage!" % nm(t))
			return
	# Strength of the Grave (Shadow Magic 1st): once per long rest, a CHA save (DC 5 + the damage) to drop to 1 HP
	# instead, unless the damage was radiant or a critical hit.
	if can_cling and was_up and res_left(t, "strength_of_the_grave") > 0 and not opts.get("crit", false) and not opts.get("radiant", false):
		spend_res(t, "strength_of_the_grave")
		if saving_throw(t, "cha", 5 + overflow, {}, {}):
			t.hp = 1
			log_line("  %s clings to life (Strength of the Grave)!" % nm(t))
			float_text(t.id, "Grave!", "#b48cff")
			return
	# Rage Beyond Death (Zealot 14th): a raging zealot drops to 0 HP but keeps fighting.
	if can_cling and was_up and t.kind == "pc" and t.features.has("rage_beyond_death") and has_tag(t, "rage") and -t.hp < t.max_hp:
		t.hp = 0
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		t.beyond = true
		log_line("  [color=#ffd166]%s is at 0 HP but rages on (Rage Beyond Death)![/color]" % nm(t))
		float_text(t.id, "Beyond Death!", "#ffd166")
		return
	# Strength before Death (Samurai 18th), once per long rest: the samurai's reaction delays falling unconscious
	# and it takes an extra turn (right after the current one: CombatEngine._advance). It falls at the end of that
	# turn if it is still at 0 hit points.
	# (Asked while the samurai is still counted as standing: its hit points are below 1 by now.)
	var sbd := false
	if can_cling and was_up and t.kind == "pc" and s.get("in_combat", false) and -t.hp < t.max_hp and res_left(t, "strength_before_death") > 0 \
			and t.get("turn", {}).get("reaction", true) and not mod_any(t, "no_reactions") and not t.get("surprised", false):
		var hp_now: int = t.hp
		t.hp = 1
		sbd = not is_incapacitated(t) and fix_use(t, "strength_before_death", true, "%s drops to 0 hit points. Use Strength before Death (delay falling and take an extra turn)?" % t.name)
		t.hp = hp_now
	if sbd:
		spend_res(t, "strength_before_death")
		use_reaction(t)
		t.hp = 0
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		t.beyond = true
		add_effect(t, {"name": "Strength before Death", "tag": "strength_before_death", "src": t.id, "rounds": 9999, "tick_cid": "none"})
		if not s.get("extra_turns", null) is Array:
			s.extra_turns = []
		s.extra_turns.append(str(t.id))
		log_line("  [color=#ffd166]%s refuses to fall (Strength before Death) and acts again![/color]" % nm(t))
		float_text(t.id, "Not yet!", "#ffd166")
		return
	# Undead Fortitude: not against radiant damage (from a spell or a weapon) or a critical hit.
	if can_cling and t.tags.has("undead_fortitude") and not opts.get("crit", false) and not opts.get("radiant", false):
		if saving_throw(t, "con", 5 + overflow, {}, {}):
			t.hp = 1
			log_line("  %s staggers but rises again (Undead Fortitude)!" % nm(t))
			return
	# An orc pit bout (TownRules): nobody dies in the pit. Whoever drops is knocked out, whatever hit them.
	if was_up and not t.get("vanishes", false) and str(s.get("bout", {}).get("pc", "")) != "" and str(t.id) in [str(s.bout.pc), str(s.bout.get("foe", ""))]:
		_knock_out(t, src if not src.is_empty() else t)
		return
	# Knocking a creature out (PHB p.198): an attacker set to "Knock out" who drops it with a melee attack leaves it
	# unconscious and stable at 0 hit points instead of dying. Nothing to knock out in a familiar or a steed.
	if was_up and can_cling and opts.get("attack", false) and opts.get("melee", false) and not src.is_empty() \
			and src.get("toggles", {}).get("knockout", false) and not t.get("vanishes", false):
		_knock_out(t, src)
		_on_kill(src, t, opts)
		return
	end_concentration(t, true)
	AF.on_zero(self, t, src)   # armory chat 14: avatars of death, the devil of the Flames, the Comet
	# Vow of Enmity lasts until its target drops to 0 hit points.
	remove_effects_where(t, func(e): return e.get("tag", "") == "vow_of_enmity")
	if t.kind == "pc":
		if not was_up:
			# Damage while already down: death save failures.
			if -t.hp >= t.max_hp:
				_kill(t, "massive damage")
				return
			t.death.f += 2 if opts.get("crit", false) else 1
			# Taking damage ends stability: the creature is dying again.
			t.death.stable = false
			t.hp = 0
			log_line("  %s suffers a death save failure (%d/3)." % [nm(t), t.death.f])
			if t.death.f >= 3:
				_kill(t, "death saves")
			return
		if -t.hp >= t.max_hp:
			_kill(t, "massive damage")
			return
		t.hp = 0
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		t.erase("wake_at")
		t.form = {}
		# Sacred Weapon ends when the paladin falls unconscious.
		remove_effects_where(t, func(e): return e.get("tag", "") in ["rage", "bladesong", "wild_shape", "sacred_weapon"])
		log_line("  [color=#ff5050]%s falls unconscious![/color]" % nm(t))
		# Falling unconscious knocks a creature prone, and it is still prone when it comes round.
		add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 9999, "tick_cid": "none"})
		drop_held_stones(t)
		float_text(t.id, "Down!", "#ff5050")
		_faithful_summons(t)
	else:
		t.hp = 0
		t.dead = true
		# Ranger's Companion: a new beast only after the ranger's next long rest.
		if t.get("beast_companion", false):
			var rgr: Dictionary = C(str(t.get("summoner", "")))
			if not rgr.is_empty():
				rgr.companion_lost = true
		if t.get("echo", false):
			_echo_destroyed(t)
		if t.get("vanishes", false):
			# A familiar or conjured steed has no body to leave: it is gone (and taken off the map: `gone`).
			t.gone = true
			log_line("  [color=#c8a0ff]%s vanishes.[/color]" % nm(t))
			float_text(t.id, "Vanishes", "#c8a0ff")
		else:
			log_line("  [color=#ff5050]%s is slain![/color]" % nm(t))
			float_text(t.id, "Slain", "#ff5050")
		drop_held_stones(t)
		end_concentration(t, true)
		_monster_returns(t, opts)
		for o in all_combatants():
			if o.get("summoner", "") == t.id:
				drop_held_stones(o)
				o.dead = true
		_keeper_of_souls(t)
		_tokens_of_the_departed(t)
		_mantle_of_whispers(t)
		_master_of_hexes(t)
		_fungal_infestation(t)
		_cauterizing_flame(t)
		# A lair creature's lasting lair effects go with it (CombatEngine "lair actions").
		if t.has("lair_acts") and has_method("lair_died"):
			call("lair_died", t)
		if has_method("swallow_died"):
			call("swallow_died", t)
	if not src.is_empty():
		_on_kill(src, t, opts)

## A slain lich's Rejuvenation (a new body in 1d10 days) and a vampire's Misty Escape (mist, unless it dropped in sunlight
## or was destroyed outright): out of the fight now, back when the clock reaches rejuv_at (CombatEngine.pass_time).
func _monster_returns(t: Dictionary, opts: Dictionary) -> void:
	var tags: Dictionary = t.get("tags", {})
	if tags.has("rejuvenation"):
		t.rejuv_at = int(s.get("clock", 0)) + Dice.d(10) * 14400
		t.rejuv_hp = int(t.max_hp)
		log_line("  [color=#b48cff]%s crumbles to dust. While its phylactery exists it will gain a new body in %d days.[/color]" % [nm(t), (int(t.rejuv_at) - int(s.get("clock", 0))) / 14400])
	elif tags.has("vampire_mist") and not Lighting.sunlit(s) and not opts.get("destroy", false) and not (amf_on() and in_antimagic(t)):
		# An hour paralyzed in its coffin after up to 2 hours of drifting there, then 1 hit point.
		t.rejuv_at = int(s.get("clock", 0)) + 1800
		t.rejuv_hp = 1
		t.misted = true
		log_line("  [color=#b48cff]%s bursts into a cloud of mist and flees to its coffin (Misty Escape).[/color]" % nm(t))

## Knocked out at 0 hit points: unconscious and stable. A character makes no death saves; a monster or NPC lies
## there (its turns are skipped) until healed, which wakes it ("until_healed").
## Is `c` a monster lying knocked out (see _knock_out)? A rest wakes it (CombatEngine.begin_short_rest / long_rest).
func knocked_out(c: Dictionary) -> bool:
	return c.get("effects", []).any(func(e): return e.get("tag", "") == "knocked_out")

func _knock_out(t: Dictionary, src: Dictionary) -> void:
	t.hp = 0
	end_concentration(t, true)
	remove_effects_where(t, func(e): return e.get("tag", "") == "vow_of_enmity")
	t.wake_at = int(s.get("clock", 0)) + Dice.d(4) * 600   # comes to after 1d4 hours (PHB p.198)
	if t.kind == "pc":
		t.death = {"s": 0, "f": 0, "stable": true, "dead": false}
		t.form = {}
		remove_effects_where(t, func(e): return e.get("tag", "") in ["rage", "bladesong", "wild_shape", "sacred_weapon"])
	else:
		add_effect(t, {"name": "Knocked out", "cond": "unconscious", "tag": "knocked_out", "src": src.id, "rounds": 99999, "tick_cid": "none", "until_healed": true})
	add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 9999, "tick_cid": "none"})
	drop_held_stones(t)
	log_line("  [color=#ffb347]%s knocks %s out: unconscious, but stable.[/color]" % [nm(src), nm(t)])
	float_text(t.id, "Knocked out", "#ffb347")

## Keeper of Souls (Grave Domain 17th): once a round, when an enemy the cleric can see dies within 60 ft, the
## cleric or a creature of its choice within 60 ft (the most hurt ally) regains HP equal to the dead creature's
## number of Hit Dice. Not from constructs or undead, and not while the cleric is incapacitated.
## Tokens of the Departed (Phantom 9th): when a creature the phantom can see dies within 30 ft, its reaction catches
## a soul trinket (no more than its proficiency bonus at once).
func _tokens_of_the_departed(t: Dictionary) -> void:
	if t.get("vanishes", false) or t.get("echo", false):
		return
	for p in all_combatants():
		if p.id == t.id or not p.get("features", {}).has("tokens_of_the_departed") or not can_react(p) or is_incapacitated(p):
			continue
		if int(p.get("soul_trinkets", 0)) >= int(p.get("prof", 2)) or dist(p, t) > 30 or not can_see(p, t):
			continue
		if fix_use(p, "tokens_of_the_departed", true, "%s dies within 30 ft of %s. Use your reaction to make a soul trinket (Tokens of the Departed)?" % [nm(t), p.name]):
			use_reaction(p)
			p.soul_trinkets = int(p.get("soul_trinkets", 0)) + 1
			log_line("  %s catches %s's departing soul in a trinket (%d held)." % [nm(p), nm(t), int(p.soul_trinkets)])

## Mantle of Whispers (College of Whispers 6th): when a humanoid dies within 30 ft, the bard's reaction captures its
## shadow (once per short rest), to wear later as a disguise (the Wear Shadow action). A new shadow replaces an old one.
func _mantle_of_whispers(t: Dictionary) -> void:
	if t.get("vanishes", false) or t.get("echo", false) or str(t.get("type", "humanoid")) != "humanoid" or not t.has("pos"):
		return
	for p in all_combatants():
		if p.id == t.id or not fix_ready(p, "mantle_of_whispers") or is_incapacitated(p) or not p.has("pos") or dist(p, t) > 30:
			continue
		if fix_use(p, "mantle_of_whispers", true, "%s dies within 30 ft of %s. Use your reaction to capture its shadow (Mantle of Whispers)?" % [str(t.name), p.name]):
			use_reaction(p)
			spend_res(p, "mantle_of_whispers")
			p.shadow = {"name": str(t.name)}
			log_line("  %s catches %s's shadow as it slips away (Mantle of Whispers)." % [nm(p), nm(t)])
			return

func _keeper_of_souls(t: Dictionary) -> void:
	if str(t.get("type", "")) in ["construct", "undead"]:
		return
	for p in all_combatants():
		if not p.get("features", {}).has("keeper_of_souls") or not conscious(p) or is_incapacitated(p) or not hostile(p, t):
			continue
		if int(p.get("keeper_round", -1)) == int(s.get("round", 0)) and s.get("in_combat", false):
			continue
		if dist(p, t) > 60 or not can_see(p, t):
			continue
		var hd: int = hit_dice_count(t)
		var best: Dictionary = {}
		for o in allies_of(p):
			if alive(o) and not o.death.get("dead", false) and dist(p, o) <= 60 and int(o.hp) < eff_max_hp(o) \
					and (best.is_empty() or float(maxi(0, o.hp)) / maxi(1, o.max_hp) < float(maxi(0, best.hp)) / maxi(1, best.max_hp)):
				best = o
		if best.is_empty() or hd <= 0:
			continue
		p.keeper_round = int(s.get("round", 0))
		log_line("  %s draws the departing life of %s into %s (Keeper of Souls)." % [nm(p), nm(t), nm(best)])
		heal_creature(best, hd, p, "Keeper of Souls")

## A creature's number of Hit Dice: a monster's from its stat block, a character's level.
func hit_dice_count(t: Dictionary) -> int:
	if str(t.get("monster_id", "")) != "":
		var expr := str(Data.monster(str(t.monster_id)).get("hit_dice", ""))
		var n := 0
		for term in Dice.parse(expr):
			if term.has("n"):
				n += absi(int(term.n))
		if n > 0:
			return n
	return maxi(1, int(t.get("level", 1)))

func _kill(t: Dictionary, why: String) -> void:
	# Rage Beyond Death: failed death saves don't kill a raging zealot until its rage ends.
	if beyond_death(t) and why.contains("death saves"):
		t.death.f = 3
		log_line("  %s should be dead, but the rage holds death back!" % nm(t))
		return
	# Wild Magic Surge (second life): back at once, as if by Reincarnate.
	if has_tag(t, "surge_reincarnate"):
		remove_effects_where(t, func(e): return e.get("tag", "") == "surge_reincarnate")
		t.hp = eff_max_hp(t)
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		log_line("[color=#c8a0ff]%s dies, and wild magic weaves them a new body (Reincarnate)![/color]" % nm(t))
		return
	t.hp = 0
	t.death.dead = true
	t.death.died_at = int(s.get("clock", 0))
	if t.get("avatar_doom", false):
		t.no_raise = true   # the Skull: slain by its avatar of death, beyond any raising
	log_line("  [color=#ff3030]%s has died (%s).[/color]" % [nm(t), why])
	float_text(t.id, "Dead", "#ff3030")
	_cauterizing_flame(t)

## Druid circle hooks the combat engine fills in (it owns summoning): Blazing Revival (true = the druid stays up),
## Faithful Summons, Fungal Infestation, Cauterizing Flames.
func _blazing_revival(_t: Dictionary) -> bool:
	return false

func _faithful_summons(_t: Dictionary) -> void:
	pass

func _fungal_infestation(_t: Dictionary) -> void:
	pass

func _cauterizing_flame(_t: Dictionary) -> void:
	pass

## Accursed Specter (Hexblade 6th): filled in by CombatEngine, which owns summoning.
func _accursed_specter(_c: Dictionary, _t: Dictionary) -> void:
	pass

## Master of Hexes (Hexblade 14th): the creature under a Hexblade's Curse dies; the warlock may move the curse to
## another creature it can see within 30 ft (the healthiest), and then regains no hit points from the death.
func _master_of_hexes(t: Dictionary) -> void:
	for e in t.get("effects", []).duplicate():
		if e.get("tag", "") != "hexblade_curse":
			continue
		var p: Dictionary = C(str(e.get("src", "")))
		if p.is_empty() or not p.get("features", {}).has("master_of_hexes") or not alive(p) or int(p.hp) <= 0 or is_incapacitated(p) or not p.has("pos"):
			continue
		var best: Dictionary = {}
		for o in enemies_of(p):
			if o.id == t.id or int(o.hp) <= 0 or not o.has("pos") or dist(p, o) > 30 or not can_see(p, o):
				continue
			if o.effects.any(func(x): return x.get("tag", "") == "hexblade_curse" and str(x.get("src", "")) == str(p.id)):
				continue
			if best.is_empty() or int(o.hp) > int(best.hp):
				best = o
		if best.is_empty():
			continue
		if not fix_use(p, "master_of_hexes", true, "%s dies under your Hexblade's Curse. Master of Hexes: move the curse to %s (you regain no hit points from this death)?" % [t.name, best.name]):
			continue
		t.effects.erase(e)
		var ne: Dictionary = e.duplicate(true)
		add_effect(best, ne)
		log_line("  [color=#b38cff]%s's curse leaps from %s to %s (Master of Hexes).[/color]" % [nm(p), nm(t), nm(best)])

## Drunkard's Luck (Drunken Master 11th): `c` is about to roll with disadvantage; 2 ki cancel it. `auto_ok`: whether
## a monk the game plays spends the ki here. True when the disadvantage is cancelled.
func drunkards_luck(c: Dictionary, detail: String, auto_ok: bool) -> bool:
	if not c.get("features", {}).has("drunkards_luck") or not fix_ready(c, "drunkards_luck"):
		return false
	if not fix_use(c, "drunkards_luck", auto_ok, detail + " Drunkard's Luck: spend 2 ki to cancel the disadvantage?"):
		return false
	spend_res(c, "ki", 2)
	log_line("  %s sways, and the bad luck slides off (Drunkard's Luck: no disadvantage)." % nm(c))
	return true

func _on_kill(src: Dictionary, t: Dictionary, opts: Dictionary) -> void:
	if not hostile(src, t):
		return
	if src.features.has("dark_ones_blessing"):
		var thp: int = maxi(1, int(src.mods.cha) + src.class_levels.get("warlock", 0))
		if thp > src.temp_hp:
			src.temp_hp = thp
			log_line("  %s gains %d temp HP (Dark One's Blessing)." % [nm(src), thp])
	if src.features.has("grim_harvest") and opts.get("spell_level", 0) > 0:
		var lvl: int = opts.spell_level
		var heal: int = lvl * (3 if opts.get("school", "") == "necromancy" else 2)
		heal_creature(src, heal, src, "Grim Harvest")
	for e in t.effects:
		if e.get("tag", "") == "hexblade_curse" and e.get("src", "") == src.id:
			heal_creature(src, maxi(1, src.class_levels.get("warlock", 0) + int(src.mods.cha)), src, "Hexblade's Curse")
	_accursed_specter(src, t)
	if src.get("turn", {}).size() > 0:
		src.turn["killed"] = true

## Revivify: a creature that died within the last minute (10 rounds of game time).
func revivable(t: Dictionary) -> bool:
	if t.is_empty() or t.get("dead", false) or not t.death.get("dead", false):
		return false
	if t.get("body_gone", false) or t.get("no_raise", false):
		return false   # armory chat 14: devoured, swallowed by a fissure, taken by the Skull's avatar
	return int(s.get("clock", 0)) - int(t.death.get("died_at", s.get("clock", 0))) <= 10

func heal_creature(t: Dictionary, amount: int, src: Dictionary, why := "") -> int:
	if t.death.dead or t.dead:
		return 0
	if mod_any(t, "no_heal"):
		log_line("  %s can't regain hit points right now." % nm(t))
		return 0
	var before: int = t.hp
	t.hp = mini(eff_max_hp(t), maxi(t.hp, 0) + amount)
	var gained: int = t.hp - maxi(before, 0)
	if before <= 0 and t.hp > 0:
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		log_line("  %s regains consciousness!" % nm(t))
	# Effects that last until the creature regains a hit point (a caltrop in the foot).
	if gained > 0:
		remove_effects_where(t, func(e): return e.get("until_healed", false))
	log_line("  %s regains [color=#7fdc7f]%d[/color] HP%s." % [nm(t), gained, (" (" + why + ")") if why != "" else ""])
	float_text(t.id, "+%d" % gained, "#7fdc7f")
	return gained

func grant_temp_hp(t: Dictionary, amount: int, why := "") -> void:
	if amount > t.temp_hp:
		t.temp_hp = amount
		log_line("  %s gains %d temporary HP%s." % [nm(t), amount, (" (" + why + ")") if why != "" else ""])
		float_text(t.id, "+%d temp" % amount, "#8fd0ff")

# ---------------------------------------------------------------- Bardic Inspiration (bard colleges, 2026-12 audit)

## Bard `c` gives `t` a Bardic Inspiration die (the action, and Infectious Inspiration).
func give_bardic(c: Dictionary, t: Dictionary) -> void:
	var die: int = int(c.get("vals", {}).get("bardic_die", 6))
	add_effect(t, {"name": "Bardic Inspiration (d%d)" % die, "tag": "bardic_inspiration", "die": "1d%d" % die, "src": c.id, "rounds": 100,
		"tick_cid": c.id, "valor": c.get("features", {}).has("combat_inspiration")})

## A Bardic Inspiration die from effect e, rolled for a "check", "attack" or "save". Mote of Potential (College of
## Creation 3rd): on an ability check the die is rolled twice and the higher roll counts.
func bardic_roll(e: Dictionary, kind: String) -> int:
	var r: int = Dice.roll(str(e.get("die", "1d6"))).total
	if kind == "check" and C(str(e.get("src", ""))).get("features", {}).has("mote_of_potential"):
		r = maxi(r, Dice.roll(str(e.get("die", "1d6"))).total)
	return r

## After u added the die of Bardic Inspiration effect e (rolled bi) to a "check", "attack" or "save" that now
## succeeds (ok) or still fails. The die is used up, except: Unfailing Inspiration (College of Eloquence 6th) keeps
## it when the roll fails. Mote of Potential (College of Creation 3rd): on an attack the target and the bard's
## enemies within 5 ft of it make a CON save or take thunder damage equal to the die; on a save, u gains temporary
## HP equal to the die + the bard's CHA. Infectious Inspiration (College of Eloquence 14th): on a success the bard
## may use its reaction to give another creature within 60 ft a die without spending a use. tgt: the attack's target.
func bardic_spent(u: Dictionary, e: Dictionary, kind: String, bi: int, ok: bool, tgt: Dictionary = {}) -> void:
	var bard: Dictionary = C(str(e.get("src", "")))
	var bf: Dictionary = bard.get("features", {})
	if bf.has("unfailing_inspiration") and not ok:
		log_line("  %s keeps the Bardic Inspiration die (Unfailing Inspiration)." % nm(u))
	else:
		remove_effect(u, str(e.get("eid", "")))
	if bf.has("mote_of_potential"):
		if kind == "attack" and not tgt.is_empty() and tgt.has("pos"):
			log_line("  The mote of potential bursts with a thunderous crack (Mote of Potential)!")
			var mdc: int = best_spell_dc(bard)
			for o in all_combatants():
				if not alive(o) or int(o.hp) <= 0 or not o.has("pos") or o.id == u.id:
					continue
				if o.id == tgt.id or (dist(o, tgt) <= 5 and hostile(bard, o)):
					if not saving_throw(o, "con", mdc, bard, {"magic": true}):
						apply_damage(o, [{"amount": bi, "type": "thunder"}], bard, {"magic": true})
		elif kind == "save":
			grant_temp_hp(u, bi + maxi(1, int(bard.get("mods", {}).get("cha", 0))), "Mote of Potential")
	if ok and bf.has("infectious_inspiration") and res_left(bard, "infectious_inspiration") > 0 and can_react(bard) and conscious(bard) and bard.has("pos"):
		var pick: Dictionary = {}
		for o in allies_of(bard, false):
			if o.id == u.id or not conscious(o) or not o.has("pos") or dist(o, bard) > 60 or has_tag(o, "bardic_inspiration"):
				continue
			if pick.is_empty() or (str(o.get("kind", "")) == "pc" and str(pick.get("kind", "")) != "pc"):
				pick = o
		if not pick.is_empty() and fix_use(bard, "infectious_inspiration", true,
				"%s succeeded with %s's Bardic Inspiration. Use your reaction to inspire %s too (Infectious Inspiration)?" % [u.name, bard.name, pick.name]):
			spend_res(bard, "infectious_inspiration")
			use_reaction(bard)
			give_bardic(bard, pick)
			log_line("  %s's success spreads: %s inspires %s (Infectious Inspiration)." % [nm(u), nm(bard), nm(pick)])

# ---------------------------------------------------------------- pact boons: talisman, Gift of the Protectors
# (the rest is in CombatEngine "pact boons")

## The warlock whose talisman `t` wears ({} if none).
func talisman_of(t: Dictionary) -> Dictionary:
	for w in all_combatants():
		if str(w.get("pact_boon", "")) == "talisman" and str(w.get("talisman_on", w.id)) == str(t.get("id", "")) and alive(w):
			return w
	return {}

## The talisman on a failed ability check (or, with Protection of the Talisman, a failed save): add a d4 when it
## could turn the roll around (need: what the roll is short by). Returns the d4 added, 0 if none was used.
func talisman_d4(t: Dictionary, need: int, save := false) -> int:
	if need <= 0 or need > 4:
		return 0
	var w: Dictionary = talisman_of(t)
	var rid := "talisman_protection" if save else "talisman"
	if w.is_empty() or res_left(w, rid) <= 0:
		return 0
	spend_res(w, rid)
	var d: int = Dice.d(4)
	log_line("  %s's talisman adds %d (%s)." % [nm(t), d, "Protection of the Talisman" if save else "Pact of the Talisman"])
	return d

## Gift of the Protectors: a creature (an ally of the warlock: their names are in its Book of Shadows) dropping to
## 0 hit points without being killed outright drops to 1 instead, once per long rest. Returns true if it saved them.
func protectors_gift(t: Dictionary) -> bool:
	for w in all_combatants():
		if not "gift_of_the_protectors" in w.get("invocations", []) or res_left(w, "gift_of_the_protectors") <= 0 or hostile(w, t) or not alive(w):
			continue
		spend_res(w, "gift_of_the_protectors")
		t.hp = 1
		log_line("[color=#c8a0ff]%s's name in %s's Book of Shadows holds: %s drops to 1 hit point instead (Gift of the Protectors).[/color]" % [nm(t), nm(w), nm(t)])
		return true
	return false


# ---------------------------------------------------------------- monster reactions: Parry
# (Legendary actions and the other reactions are in CombatEngine "legendary actions and monster reactions".)

## The AC a creature's Parry reaction would add against attacker `a` now (0 if it has none or can't use it): it
## needs its reaction, to see the attacker, and a melee weapon attack of its own. Stat blocks say
## {"kind": "parry", "ac": N}; older ones name it "Parry" with "Adds N to AC" in the text.
func parry_bonus(t: Dictionary, a: Dictionary) -> int:
	if not can_react(t) or int(t.get("hp", 0)) <= 0:
		return 0
	var n := 0
	for r in t.get("reactions_desc", []):
		if not r is Dictionary:
			continue
		if str(r.get("kind", "")) == "parry":
			n = maxi(n, int(r.get("ac", 2)))
		elif str(r.get("name", "")).to_lower() == "parry":
			var m := RegEx.create_from_string("[Aa]dds ([0-9]+) to (its )?AC").search(str(r.get("desc", "")))
			if m != null:
				n = maxi(n, int(m.get_string(1)))
	if n <= 0 or not can_see(t, a):
		return 0
	if not t.get("attacks", []).any(func(x): return x.get("melee", false)):
		return 0
	return n

# ---------------------------------------------------------------- alignment changes (armory chat 3)
# Alignment changes only where a rule says so (user's poll 2026-12-05: rules as written, nothing nudges it for
# what a character does). Each cause is kept in c.align_shift = {"was": the alignment before any, "by": {cause:
# code}}, so lifting one cause (Remove Curse on lycanthropy) gives back what was there. The server copies a changed
# alignment onto the character sheet (c.align_dirty, Session._sync_gear).

## A rule (`cause`, e.g. "lycanthropy") sets creature c's alignment to `code`. `why` is the log's wording.
func shift_alignment(c: Dictionary, code: String, cause: String, why := "") -> void:
	if not Rules.is_alignment(code):
		return
	var sh = c.get("align_shift", {})
	if not sh is Dictionary or sh.is_empty():
		sh = {"was": str(c.get("alignment", "")), "by": {}}
	sh.by[cause] = code
	c.align_shift = sh
	if str(c.get("alignment", "")) != code:
		c.alignment = code
		log_line("[color=#c9a0ff]⚖ %s's alignment becomes %s%s.[/color]" % [nm(c), Rules.alignment_name(code).to_lower(), (" (%s)" % why) if why != "" else ""])
	c.align_dirty = true

## Cause `cause` no longer holds creature c: back to the alignment of any cause still holding it, or else the one
## it had before.
func restore_alignment(c: Dictionary, cause: String) -> void:
	var sh = c.get("align_shift", {})
	if not sh is Dictionary or not sh.get("by", {}).has(cause):
		return
	sh.by.erase(cause)
	var code := str(sh.get("was", ""))
	if not sh.by.is_empty():
		code = str(sh.by.values()[-1])
	else:
		c.erase("align_shift")
	if code != str(c.get("alignment", "")):
		c.alignment = code
		if code != "":
			log_line("[color=#c9a0ff]⚖ %s's alignment returns to %s.[/color]" % [nm(c), Rules.alignment_name(code).to_lower()])
	c.align_dirty = true

# Lycanthropy (Monster Manual p.206-207): a humanoid hit by a lycanthrope's bite that fails the save is cursed. Its
# alignment becomes the lycanthrope's and it gains the lycanthrope's immunity to bludgeoning, piercing and slashing
# damage from nonmagical attacks not made with silvered weapons. Remove Curse (or a unicorn's touch) lifts it. The
# shapechanging itself and the DM's option of taking the character over are not automated.
const LYCAN_IMMUNE := ["bludgeoning", "piercing", "slashing"]

## Whether creature c carries the curse of lycanthropy.
static func lycanthrope(c: Dictionary) -> bool:
	return c.get("lycanthropy", null) is Dictionary and not c.lycanthropy.is_empty()

## Lycanthrope `by` passes its curse to `t` (it failed the save). Only player characters keep it.
func curse_lycanthropy(t: Dictionary, by: Dictionary) -> bool:
	if str(t.get("kind", "")) != "pc" or str(t.get("type", "humanoid")) != "humanoid" or lycanthrope(t) or not alive(t):
		return false
	var mid := str(by.get("monster_id", ""))
	var m: Dictionary = Data.monster(mid)
	if m.is_empty():
		return false
	t.lycanthropy = {"mid": mid, "name": str(m.get("name", "lycanthrope")).to_lower()}
	lycan_traits(t)
	log_line("[color=#c9a0ff][b]🐺 %s is cursed with %s lycanthropy![/b] Remove Curse can lift it.[/color]" % [nm(t), str(t.lycanthropy.name)])
	float_text(str(t.id), "Lycanthropy!", "#c9a0ff")
	shift_alignment(t, Rules.monster_alignment(m, mid), "lycanthropy", "the curse of the %s" % str(t.lycanthropy.name))
	return true

## A cursed creature's immunities (also put back when the sheet is rebuilt: CombatantFactory.from_character).
static func lycan_traits(t: Dictionary) -> void:
	var imm: Array = t.get("immune", []).duplicate()
	var added: Array = t.lycanthropy.get("added", [])
	for d in LYCAN_IMMUNE:
		if not d in imm:
			imm.append(d)
			if not d in added:
				added.append(d)
	t.immune = imm
	t.lycanthropy.added = added
	t.mundane_resist = true
	t.mundane_silver = true

## The curse is lifted: the immunities go, and the alignment comes back. Returns whether there was one.
func cure_lycanthropy(t: Dictionary) -> bool:
	if not lycanthrope(t):
		return false
	var imm: Array = t.get("immune", []).duplicate()
	for d in t.lycanthropy.get("added", []):
		imm.erase(d)
	t.immune = imm
	t.mundane_resist = false
	t.mundane_silver = false
	t.erase("lycanthropy")
	restore_alignment(t, "lycanthropy")
	t.align_dirty = true
	return true
