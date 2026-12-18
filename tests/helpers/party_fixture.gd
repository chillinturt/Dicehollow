extends RefCounted
## The combat RAW test plan's party, at any level from 1 to 20, on a clean test map with fixed dice.
## Every raw_*_test uses it:   const PF = preload("res://tests/helpers/party_fixture.gd")
##
## The party (the user's table, 2026-12-15):
##   wizard  - Artificer 1, then Order of Scribes wizard (artificer level first: CON/INT saves, d8 at level 1).
##             Built like the Quill premade: variant human, Lucky, scale mail and a shield.
##   monk    - wood elf. Monastic Way still open: opts.way (default "open_hand", a placeholder).
##   paladin - human. Sacred Oath still open: opts.oath (default "devotion", a placeholder). Dueling style.
##   cleric  - hill dwarf, Trickery Domain.
##   rogue   - variant human, charlatan, Mastermind (added in combat test plan chat 3: tests/mastermind_test).
##
## opts (all optional): way, oath, rogue_sub, ("wizard"|"monk"|...): Dictionary merged into that sheet last.
## Point buy 27 for every sheet; ASIs follow each class's own levels.

const ROLES := ["wizard", "monk", "paladin", "cleric", "rogue"]

# Spells each caster wants, best first. The fixture keeps the ones the class can take at that level.
const WIZ_CANTRIPS := ["fire_bolt", "mind_sliver", "toll_the_dead", "minor_illusion", "mage_hand", "ray_of_frost"]
const ART_CANTRIPS := ["guidance", "magic_stone"]
const ART_SPELLS := ["cure_wounds", "faerie_fire", "sanctuary", "absorb_elements", "grease"]
const WIZ_BOOK := [
	"shield", "magic_missile", "sleep", "absorb_elements", "find_familiar", "mage_armor", "burning_hands", "thunderwave", "detect_magic",
	"misty_step", "hold_person", "mirror_image", "invisibility",
	"fireball", "counterspell", "haste", "hypnotic_pattern", "dispel_magic", "blink",
	"polymorph", "banishment", "greater_invisibility", "wall_of_fire", "dimension_door",
	"wall_of_force", "hold_monster", "animate_objects",
	"disintegrate", "chain_lightning", "globe_of_invulnerability",
	"forcecage", "teleport", "etherealness",
	"maze", "mind_blank", "feeblemind",
	"wish", "time_stop", "meteor_swarm", "power_word_kill", "foresight"]
const CLERIC_CANTRIPS := ["sacred_flame", "toll_the_dead", "guidance", "thaumaturgy", "spare_the_dying"]
const CLERIC_SPELLS := ["bless", "healing_word", "cure_wounds", "guiding_bolt", "inflict_wounds", "command", "shield_of_faith",
	"spiritual_weapon", "hold_person", "aid", "spirit_guardians", "revivify", "dispel_magic", "death_ward", "banishment",
	"greater_restoration", "raise_dead", "heal", "harm", "blade_barrier", "divine_word", "plane_shift", "etherealness",
	"antimagic_field", "mass_heal", "true_resurrection"]
const PALADIN_SPELLS := ["bless", "cure_wounds", "shield_of_faith", "divine_favor", "compelled_duel", "heroism", "searing_smite",
	"branding_smite", "aid", "find_steed", "revivify", "dispel_magic", "death_ward", "banishing_smite", "destructive_wave",
	"circle_of_power"]

# ---------------------------------------------------------------- sheets

## One party member's character sheet at `level` (1-20).
static func sheet(role: String, level: int, opts := {}) -> Dictionary:
	level = clampi(level, 1, 20)
	var ch: Dictionary = Rules.new_character()
	match role:
		"wizard":
			var cls: Array = [{"id": "artificer", "level": 1, "subclass": ""}]
			if level > 1:
				cls.append({"id": "wizard", "level": level - 1, "subclass": "scribes" if level >= 3 else ""})
			ch.merge({"name": "Wizard", "race": "variant_human", "race_asi_choice": ["con", "int"], "background": "sage",
				"base_scores": {"str": 8, "dex": 14, "con": 15, "int": 15, "wis": 10, "cha": 8}, "feats": ["lucky"],
				"classes": cls, "skills": ["investigation", "perception", "insight", "arcana", "history"],
				"asi": _asis("wizard", level - 1, [["int", "int"], ["int", "con"], ["con", "dex"], ["con", "dex"], ["dex", "dex"]]),
				"equipment": {"armor": "scale_mail", "shield": true, "weapons": ["light_crossbow", "dagger"], "weapon_bonus": 0, "armor_bonus": 0},
				"color": "#c08a3e"}, true)
		"monk":
			ch.merge({"name": "Monk", "race": "elf", "subrace": "wood", "background": "hermit",
				"base_scores": {"str": 10, "dex": 15, "con": 14, "int": 8, "wis": 15, "cha": 8},
				"classes": [{"id": "monk", "level": level, "subclass": str(opts.get("way", "open_hand")) if level >= 3 else ""}],
				"skills": ["acrobatics", "insight", "medicine", "religion"],
				"asi": _asis("monk", level, [["dex", "dex"], ["dex", "wis"], ["wis", "wis"], ["wis", "con"], ["con", "con"]]),
				"equipment": {"armor": "", "shield": false, "weapons": ["shortsword", "dart"], "weapon_bonus": 0, "armor_bonus": 0},
				"color": "#3f9a6a"}, true)
		"paladin":
			ch.merge({"name": "Paladin", "race": "human", "background": "noble",
				"base_scores": {"str": 15, "dex": 8, "con": 14, "int": 8, "wis": 10, "cha": 15},
				"classes": [{"id": "paladin", "level": level, "subclass": str(opts.get("oath", "devotion")) if level >= 3 else ""}],
				"fighting_styles": ["dueling"] if level >= 2 else [],
				"skills": ["athletics", "persuasion", "history", "religion"],
				"asi": _asis("paladin", level, [["str", "str"], ["cha", "cha"], ["str", "str"], ["cha", "cha"], ["con", "con"]]),
				"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin"], "weapon_bonus": 0, "armor_bonus": 0},
				"color": "#d8b040"}, true)
		"cleric":
			ch.merge({"name": "Cleric", "race": "dwarf", "subrace": "hill", "background": "acolyte",
				"base_scores": {"str": 14, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 10},
				"classes": [{"id": "cleric", "level": level, "subclass": "trickery"}],
				"skills": ["insight", "religion", "medicine", "persuasion"],
				"asi": _asis("cleric", level, [["wis", "wis"], ["wis", "wis"], ["con", "con"], ["dex", "dex"], ["dex", "str"]]),
				"equipment": {"armor": "scale_mail", "shield": true, "weapons": ["mace", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0},
				"color": "#7a5cff"}, true)
		"rogue":
			var sub: String = str(opts.get("rogue_sub", "mastermind"))
			if sub != "" and Data.subclass("rogue", sub).is_empty():
				sub = ""   # an archetype the game data lacks: no subclass
			ch.merge({"name": "Rogue", "race": "variant_human", "race_asi_choice": ["dex", "int"], "background": "charlatan",
				"base_scores": {"str": 8, "dex": 15, "con": 14, "int": 13, "wis": 12, "cha": 10}, "feats": ["observant"],
				"classes": [{"id": "rogue", "level": level, "subclass": sub if level >= 3 else ""}],
				"skills": ["stealth", "perception", "investigation", "insight", "deception", "sleight_of_hand", "acrobatics"],
				"expertise": ["stealth", "perception"] + (["deception", "investigation"] if level >= 6 else []),
				"asi": _asis("rogue", level, [["dex", "dex"], ["dex", "dex"], ["con", "con"], ["int", "int"], ["wis", "wis"], ["con", "int"], ["int", "wis"]]),
				"equipment": {"armor": "leather", "shield": false, "weapons": ["rapier", "shortbow", "dagger"], "weapon_bonus": 0, "armor_bonus": 0},
				"color": "#5a6a80"}, true)
		_:
			push_error("party_fixture: no role " + role)
			return ch
	ch.alignment = "ng"
	ch.id = ""   # never saved to the user's characters
	_spells(ch)
	if opts.get(role, null) is Dictionary:
		ch.merge(opts[role], true)
	return ch

## The whole party's sheets at `level`, in ROLES order.
static func sheets(level: int, opts := {}) -> Array:
	var out: Array = []
	for r in ROLES:
		out.append(sheet(r, level, opts))
	return out

## ASI rows for the class's ASI levels up to `class_level` (picks[i] = [a, b] for the i-th one).
static func _asis(cls: String, class_level: int, picks: Array) -> Array:
	var out: Array = []
	var i := 0
	for lv in Data.cls(cls).get("asi_levels", []):
		if int(lv) > class_level or i >= picks.size():
			break
		out.append({"class": cls, "level": int(lv), "type": "asi", "a": picks[i][0], "b": picks[i][1]})
		i += 1
	return out

## Cantrips, spellbook and prepared spells the sheet may legally have at its level.
static func _spells(ch: Dictionary) -> void:
	var spells: Dictionary = {}
	var st: Dictionary = Rules.derive(ch)
	var counts: Dictionary = {}
	for e in st.get("casting", []):
		counts[str(e["class"])] = e.get("counts", {})
	var wl: int = Rules.class_level(ch, "wizard")
	if wl > 0:
		var top: int = mini(9, (wl + 1) / 2)
		var book: Array = WIZ_BOOK.filter(func(x): return Data.spells.has(x) and int(Data.spell(x).get("level", 0)) <= top)
		ch.spellbook = book.slice(0, Rules.spellbook_free_spells(wl))
		ch.book_extra = 0
	for cid in counts:
		var want_c: Array = []
		match cid:
			"wizard": want_c = WIZ_CANTRIPS
			"artificer": want_c = ART_CANTRIPS
			"cleric": want_c = CLERIC_CANTRIPS
		var list: Array = want_c.filter(func(x): return Data.spells.has(x)).slice(0, int(counts[cid].get("cantrips", 0)))
		spells[cid] = list
	ch.spells = spells
	# Prepared spells: the wanted ones the class may prepare now, best first.
	for info in Rules.prepare_info(ch):
		var cid: String = str(info["class"])
		var want: Array = []
		match cid:
			"wizard": want = ch.get("spellbook", [])
			"artificer": want = ART_SPELLS
			"cleric": want = CLERIC_SPELLS
			"paladin": want = PALADIN_SPELLS
		var picked: Array = want.filter(func(x): return x in info.pool and not x in info.always).slice(0, int(info.limit))
		spells[cid] = spells.get(cid, []) + picked
	ch.spells = spells

# ---------------------------------------------------------------- the board

## A clean engine: an open floor w x h, bright light, no walls, no fight yet.
static func engine(w := 24, h := 16) -> CombatEngine:
	var st = EngineBase.new_state(w, h)
	st.light = "bright"
	var eng := CombatEngine.new(st)
	return eng

## Put a sheet on the board as a player character (team "party").
static func add_pc(eng: CombatEngine, ch: Dictionary, at: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
	c.pos = at
	eng.s.combatants[c.id] = c
	return c

## The whole party at `level`, side by side from `at` (one square apart). Returns {role: combatant}.
static func add_party(eng: CombatEngine, level: int, at := Vector2i(2, 2), opts := {}) -> Dictionary:
	var out := {}
	var i := 0
	for r in ROLES:
		out[r] = add_pc(eng, sheet(r, level, opts), at + Vector2i(0, 2 * i))
		i += 1
	return out

## A monster from the data, on `team` ("enemy" by default).
static func add_mon(eng: CombatEngine, mid: String, at: Vector2i, team := "enemy") -> Dictionary:
	var m = CombatantFactory.from_monster(eng.new_id("m"), mid)
	m.team = team
	m.pos = at
	eng.s.combatants[m.id] = m
	return m

## Make it `c`'s turn (in a fight: start_combat first) with a fresh action, bonus action, reaction and move.
static func give_turn(eng: CombatEngine, c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

## A fight with everyone on the board; then it is `first`'s turn.
static func fight(eng: CombatEngine, first: Dictionary) -> void:
	eng.start_combat()
	give_turn(eng, first)

# ---------------------------------------------------------------- dice

## Every die of every size comes up `v` (d20 included) until changed. rig() queues exact faces before it.
static func all_dice(v: int) -> void:
	Dice.unrig()
	for s in [4, 6, 8, 10, 12, 20, 100]:
		Dice.fix(s, v)

## The next d20s come up `faces`, then `then` (0 = real dice).
static func d20(faces: Array, then := 10) -> void:
	Dice.rigged.erase(20)
	Dice.rig(20, faces)
	Dice.fix(20, then)

## Real dice again.
static func real_dice() -> void:
	Dice.unrig()

# ---------------------------------------------------------------- log

static func clear_log(eng: CombatEngine) -> void:
	eng.s.log = []

static func log_text(eng: CombatEngine) -> String:
	return "\n".join(eng.s.get("log", []))
