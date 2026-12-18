class_name Rules
extends RefCounted
## Pure 5e (2014) rules helpers. `derive(character)` turns a saved character into combat-ready stats.

## Genie patrons (Genie warlock): the damage type of Genie's Wrath and Elemental Gift's resistance.
const GENIE_TYPES := {"dao": "bludgeoning", "djinni": "thunder", "efreeti": "fire", "marid": "cold"}

## Rune Knight runes (Rune Carver, TCoE p.44). Hill and Storm need 7th level.
const RUNES := {"cloud": "Cloud Rune", "fire": "Fire Rune", "frost": "Frost Rune", "stone": "Stone Rune", "hill": "Hill Rune", "storm": "Storm Rune"}
const RUNE_DEFAULTS := ["fire", "stone", "frost", "cloud", "hill"]

## The runes a Rune Knight knows: 2 at 3rd level (Rune Carver), 3 at 7th, 4 at 10th, 5 at 15th, from the sheet's
## choices rune_1..rune_5 (a rune picked twice, or Hill/Storm before 7th, falls back to the next default).
static func runes_known(features, choices) -> Array:
	var f: Dictionary = {}
	if features is Dictionary:
		f = features
	elif features is Array:
		for x in features:
			f[str(x)] = true
	if not f.has("rune_carver"):
		return []
	var n := 2
	if f.has("runic_shield"): n = 3
	if f.has("great_stature"): n = 4
	if f.has("master_of_runes"): n = 5
	var high: bool = f.has("runic_shield")
	var chs: Dictionary = choices if choices is Dictionary else {}
	var out: Array = []
	for i in n:
		var r := str(chs.get("rune_%d" % (i + 1), ""))
		if not RUNES.has(r) or r in out or (r in ["hill", "storm"] and not high):
			r = ""
			for d in RUNE_DEFAULTS:
				if not d in out and (high or not d in ["hill", "storm"]):
					r = d
					break
		if r != "":
			out.append(r)
	return out

static func mod(score: int) -> int:
	return floori((score - 10) / 2.0)

static func prof_bonus(level: int) -> int:
	return 2 + int((maxi(level, 1) - 1) / 4)

static func fmt_mod(n: int) -> String:
	return ("+%d" % n) if n >= 0 else str(n)

static func new_character() -> Dictionary:
	return {
		"version": 1, "id": "", "name": "New Hero", "player": "",
		"race": "human", "subrace": "", "race_asi_choice": [],
		"background": "soldier", "alignment": "",
		"score_method": "point_buy",
		"base_scores": {"str": 8, "dex": 8, "con": 8, "int": 8, "wis": 8, "cha": 8},
		"classes": [{"id": "fighter", "level": 1, "subclass": ""}],
		"skills": [], "expertise": [],
		"feats": [], "feat_choices": {}, "feat_spells": {}, "asi": [],
		"fighting_styles": [], "maneuvers": [], "metamagic": [], "invocations": [], "infusions": [],
		"choices": {},
		"spells": {},
		"equipment": {"armor": "", "shield": false, "weapons": [], "weapon_bonus": 0, "armor_bonus": 0},
		"portrait": "", "portrait_template": "", "color": "#7a5cff", "notes": "",
		"xp": 0, "level_cap": 0, "level_log": [], "level_plan": [], "hp_rolls": {}, "history": [],
	}

# ---------------------------------------------------------------- alignment
# A sheet or creature's alignment is a code: the nine of the PHB grid (law-chaos letter, then good-evil letter;
# true neutral is "nn") or "u" for unaligned creatures (beasts, most constructs). Old sheets kept free text, and
# monster data keeps the Monster Manual's words ("any non-lawful alignment"): alignment_code reads both.

const ALIGNMENTS := ["lg", "ng", "cg", "ln", "nn", "cn", "le", "ne", "ce"]   # the 3×3 grid, row by row
const ALIGN_NAMES := {"lg": "Lawful good", "ng": "Neutral good", "cg": "Chaotic good", "ln": "Lawful neutral",
	"nn": "Neutral", "cn": "Chaotic neutral", "le": "Lawful evil", "ne": "Neutral evil", "ce": "Chaotic evil", "u": "Unaligned"}
const ALIGN_SHORT := {"lg": "LG", "ng": "NG", "cg": "CG", "ln": "LN", "nn": "N", "cn": "CN", "le": "LE", "ne": "NE", "ce": "CE", "u": "U"}
## One line each from the PHB's descriptions (p.122), shown on the picker.
const ALIGN_TIPS := {
	"lg": "Does the right thing as society expects: keeps their word, protects the weak.",
	"ng": "Does the best they can to help others, as their conscience leads.",
	"cg": "Follows their conscience, kind-hearted but with little regard for rules.",
	"ln": "Acts by law, tradition or a personal code above all else.",
	"nn": "Steers clear of moral questions and takes no sides; does what seems best at the time.",
	"cn": "Follows their whims, holding their own freedom above everything.",
	"le": "Takes what they want, within the limits of a code, tradition or loyalty.",
	"ne": "Does whatever they can get away with, without compassion or qualms.",
	"ce": "Acts with arbitrary violence, spurred by greed, hatred or bloodlust.",
}

static func is_alignment(code) -> bool:
	return code is String and (code in ALIGNMENTS or code == "u")

## The code a text names ("" when it names none). Codes pass through; "Chaotic Good-ish" is cg, "N" or
## "true neutral" is nn, "Lawful" alone is ln, "Good" alone is ng. "any …" texts name no single code.
static func alignment_code(text) -> String:
	var t := str(text).strip_edges().to_lower()
	if is_alignment(t):
		return t
	if t == "" or t.begins_with("any") or " or " in t:
		return ""
	if "unaligned" in t:
		return "u"
	var letters := ""
	for ch in t:
		if ch >= "a" and ch <= "z":
			letters += ch
	if letters in ["n", "tn", "nn"]:
		return "nn"
	if letters.length() == 2 and is_alignment(letters):
		return letters
	var law := "l" if "lawful" in t or t.begins_with("law") else ("c" if "chaotic" in t or t.begins_with("chao") else "")
	var moral := "g" if "good" in t else ("e" if "evil" in t else "")
	if law == "" and moral == "" and not "neutral" in t:
		return ""
	return (law if law != "" else "n") + (moral if moral != "" else "n")

## The best guess at a code for an old sheet's free text ("" when it can't be read): the picker preselects it.
static func alignment_guess(text) -> String:
	var a := alignment_code(text)
	return a if a != "u" else ""

static func alignment_name(code) -> String:
	return str(ALIGN_NAMES.get(str(code), ""))

## The law-chaos letter ("l", "n", "c") and the good-evil letter ("g", "n", "e") of a code; "" for unaligned/none.
static func law_axis(code: String) -> String:
	return code.substr(0, 1) if code in ALIGNMENTS else ""

static func moral_axis(code: String) -> String:
	return code.substr(1, 1) if code in ALIGNMENTS else ""

## Steps apart on the grid (PHB: a cleric "within one step" of their god): LG to NG is 1, LG to NN 2, LG to CE 4.
## -1 when either side has no alignment (unaligned or unknown).
static func alignment_steps(a: String, b: String) -> int:
	if not (a in ALIGNMENTS and b in ALIGNMENTS):
		return -1
	var col := func(x: String) -> int: return "lnc".find(x)
	var row := func(x: String) -> int: return "gne".find(x)
	return absi(col.call(law_axis(a)) - col.call(law_axis(b))) + absi(row.call(moral_axis(a)) - row.call(moral_axis(b)))

## The codes an "any …" text allows (Monster Manual wording): "any alignment", "any non-good alignment",
## "any chaotic alignment", "neutral good (50%) or neutral evil (50%)". A fixed text gives just its code.
static func alignment_choices(text) -> Array:
	var t := str(text).strip_edges().to_lower()
	var one := alignment_code(t)
	if one != "":
		return [one]
	if " or " in t:
		var listed: Array = []
		for part in t.split(" or "):
			var p := alignment_code(part.split("(")[0])
			if p != "" and not p in listed:
				listed.append(p)
		return listed
	if not t.begins_with("any"):
		return []
	var out: Array = []
	for a in ALIGNMENTS:
		var ok := true
		for w in [["non-good", "g", false], ["non-evil", "e", false], ["non-lawful", "l", false], ["non-chaotic", "c", false],
				["good", "g", true], ["evil", "e", true], ["lawful", "l", true], ["chaotic", "c", true]]:
			var word: String = w[0]
			var hit: bool = (" " + word) in t and not (not word.begins_with("non-") and ("non-" + word) in t)
			if hit:
				var has: bool = law_axis(a) == w[1] or moral_axis(a) == w[1]
				if has != bool(w[2]):
					ok = false
		if ok:
			out.append(a)
	return out

## A monster's code at spawn: its fixed alignment, or one fitting pick for an "any …" text, chosen from `seed`
## (`key`, the creature's id) so the same creature keeps it and nothing else's dice move. No text: beasts, plants and
## oozes are unaligned, anything else neutral.
static func monster_alignment(m: Dictionary, key := "") -> String:
	var text := str(m.get("alignment", ""))
	var opts := alignment_choices(text)
	if opts.is_empty():
		return "u" if str(m.get("type", "")) in ["beast", "plant", "ooze"] else "nn"
	if opts.size() == 1:
		return str(opts[0])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("align:" + key + ":" + str(m.get("id", "")))
	rng.randi()   # a fresh hash-seeded generator's first draws run low; burn one
	return str(opts[rng.randi_range(0, opts.size() - 1)])

## The code of a creature (combatant) or sheet: its own field when that reads as one, else the monster data's
## fixed alignment ("" for none, unknown, or an "any …" monster that was never rolled).
static func alignment_of(c: Dictionary) -> String:
	var a := alignment_code(c.get("alignment", ""))
	if a == "":
		var mid := str(c.get("monster_id", c.get("mid", "")))
		if mid != "":
			a = alignment_code(Data.monster(mid).get("alignment", ""))
	return a

static func is_good(c: Dictionary) -> bool:
	return moral_axis(alignment_of(c)) == "g"

static func is_evil(c: Dictionary) -> bool:
	return moral_axis(alignment_of(c)) == "e"

static func is_lawful(c: Dictionary) -> bool:
	return law_axis(alignment_of(c)) == "l"

static func is_chaotic(c: Dictionary) -> bool:
	return law_axis(alignment_of(c)) == "c"

## Neutral on either axis (NG, LN, N, CN, NE all count); unaligned creatures are not neutral, they have none.
static func is_neutral(c: Dictionary) -> bool:
	var a := alignment_of(c)
	return a in ALIGNMENTS and (law_axis(a) == "n" or moral_axis(a) == "n")

## Whether a sheet still needs its alignment picked (an old sheet with free text or nothing).
static func alignment_missing(ch: Dictionary) -> bool:
	return not str(ch.get("alignment", "")) in ALIGNMENTS


# ---------------------------------------------------------------- alignment in play (armory chat 3)
# What alignment changes in the world (user's polls 2026-12-05): prices shift by at most ALIGN_PRICE percent and a
# few quests are offered by alignment, nobody is ever refused service; Detect Evil and Good keeps its creature
# types; alignment itself changes only where a rule says so (lycanthropy, an item or curse that does).

const ALIGN_PRICE := 10

## How well alignments `a` and `b` sit together: 1 (kindred), -1 (opposed) or 0. The good-evil axis counts twice
## the law-chaos one; the same alignment is always kindred; unaligned or unknown is 0.
static func align_favour(a: String, b: String) -> int:
	if not a in ALIGNMENTS or not b in ALIGNMENTS:
		return 0
	if a == b:
		return 1
	var score := 0
	for i in 2:
		var x := a[i]
		var y := b[i]
		var w := 2 if i == 1 else 1
		if x != "n" and x == y:
			score += w
		elif x != "n" and y != "n" and x != y:
			score -= w
	return signi(score)

## The price change in percent for a character of alignment `who` dealing with a temple or order of alignment
## `of`: -ALIGN_PRICE kindred, +ALIGN_PRICE opposed, 0 otherwise.
static func align_price(who: String, of: String) -> int:
	return -ALIGN_PRICE * align_favour(who, of)

## A place run by one side of the good-evil axis (`lean` "g" or "e", as drow cities and hag markets are "e"):
## 1 for a character on that side, -1 for one on the other, 0 for anyone else.
static func lean_favour(who: String, lean: String) -> int:
	if not who in ALIGNMENTS or not lean in ["g", "e"]:
		return 0
	var m := moral_axis(who)
	if m == lean:
		return 1
	return -1 if m != "n" else 0

## The deity behind a shrine or temple (NameGen.DEITIES): its alignment code, "" for a name the game doesn't know.
static func deity_alignment(name: String) -> String:
	return str(NameGen.DEITY_ALIGN.get(name.strip_edges(), ""))

## Whether sheet `ch` has a level in one of `classes` (default: the classes that serve a god, cleric and paladin).
static func follows_deity(ch: Dictionary, classes: Array = ["cleric", "paladin"]) -> bool:
	var cl = ch.get("classes", [])
	return cl is Array and cl.any(func(k): return k is Dictionary and str(k.get("id", "")) in classes)

## Every deity a cleric or paladin can follow, sorted by name, each once: [[name, code], ...].
static func deities() -> Array:
	var seen := {}
	for style in NameGen.DEITIES:
		for d in NameGen.DEITIES[style]:
			seen[str(d)] = deity_alignment(str(d))
	var names := seen.keys()
	names.sort_custom(func(x, y): return str(x).trim_prefix("the ").naturalnocasecmp_to(str(y).trim_prefix("the ")) < 0)
	return names.map(func(n): return [n, seen[n]])

## A warning for a cleric far from their deity's alignment (PHB p.56: usually within one step), else "".
## Paladins swear to ideals, not to a god's alignment, so they get none.
static func deity_warning(ch: Dictionary) -> String:
	var deity := str(ch.get("deity", ""))
	if deity == "" or not follows_deity(ch, ["cleric"]):
		return ""
	var da := deity_alignment(deity)
	var mine := str(ch.get("alignment", ""))
	if da == "" or not mine in ALIGNMENTS:
		return ""
	if alignment_steps(mine, da) > 1:
		return "%s is %s. A cleric's alignment is usually within one step of their deity's (PHB): allowed, but talk it over with your DM." % [
			deity.substr(0, 1).to_upper() + deity.substr(1), alignment_name(da).to_lower()]
	return ""

# Glyph of Warding and Symbol (PHB): the caster may refine who sets the glyph off, by alignment. A ward is a short
# string: "" (anyone), "skip:<x>" (creatures of that kind pass safely) or "only:<x>" (only they set it off), where
# <x> is "g", "e", "l", "c" or "n" (neutral on either axis).
const WARDS := [["", "Anyone (but your party)"], ["skip:g", "Spares good creatures"], ["skip:e", "Spares evil creatures"],
	["skip:l", "Spares lawful creatures"], ["skip:c", "Spares chaotic creatures"], ["only:e", "Only evil creatures"],
	["only:g", "Only good creatures"], ["only:l", "Only lawful creatures"], ["only:c", "Only chaotic creatures"]]

static func ward_ok(ward: String) -> bool:
	return WARDS.any(func(w): return str(w[0]) == ward)

static func ward_name(ward: String) -> String:
	for w in WARDS:
		if str(w[0]) == ward:
			return str(w[1])
	return "Anyone"

## Whether creature `c` sets off a glyph with ward `ward`.
static func ward_lets(ward: String, c: Dictionary) -> bool:
	if ward == "" or not ":" in ward:
		return true
	var mode := ward.get_slice(":", 0)
	var x := ward.get_slice(":", 1)
	var kind := false
	match x:
		"g": kind = is_good(c)
		"e": kind = is_evil(c)
		"l": kind = is_lawful(c)
		"c": kind = is_chaotic(c)
		"n": kind = is_neutral(c)
	return kind if mode == "only" else not kind

static func total_level(ch: Dictionary) -> int:
	var t = 0
	for c in ch.get("classes", []):
		t += int(c.level)
	return maxi(t, 1)

static func class_level(ch: Dictionary, class_id: String) -> int:
	for c in ch.get("classes", []):
		if c.id == class_id:
			return int(c.level)
	return 0

static func subclass_of(ch: Dictionary, class_id: String) -> String:
	for c in ch.get("classes", []):
		if c.id == class_id:
			return str(c.get("subclass", ""))
	return ""

static func class_summary(ch: Dictionary) -> String:
	var parts: PackedStringArray = []
	for c in ch.get("classes", []):
		var cd = Data.cls(c.id)
		var sub = Data.subclass(c.id, str(c.get("subclass", "")))
		var label: String = cd.get("name", c.id)
		if not sub.is_empty():
			label = "%s (%s)" % [label, sub.name]
		parts.append("%s %d" % [label, int(c.level)])
	return " / ".join(parts)

## ASI opportunities: [{class, level}] for every class level that grants one.
static func asi_slots(ch: Dictionary) -> Array:
	var out: Array = []
	for c in ch.get("classes", []):
		for lv in Data.cls(c.id).get("asi_levels", []):
			if int(lv) <= int(c.level):
				out.append({"class": c.id, "level": int(lv)})
	return out

static func final_scores(ch: Dictionary) -> Dictionary:
	var s: Dictionary = {}
	for a in Data.ABILITIES:
		s[a] = int(ch.get("base_scores", {}).get(a, 10))
	var r = Data.race(ch.get("race", ""))
	var sr = Data.subrace(ch.get("race", ""), ch.get("subrace", ""))
	for src in [r.get("asi", {}), sr.get("asi", {})]:
		for a in src:
			s[a] += int(src[a])
	var choice: Dictionary = r.get("asi_choice", {})
	if not choice.is_empty():
		var amt = int(choice.get("amount", 1))
		var picked: Array = ch.get("race_asi_choice", [])
		for i in mini(picked.size(), int(choice.get("count", 0))):
			if s.has(picked[i]):
				s[picked[i]] += amt
	for a in ch.get("asi", []):
		if a.get("type", "asi") == "asi":
			if s.has(a.get("a", "")): s[a.a] += 1
			if s.has(a.get("b", "")): s[a.b] += 1
	for f in all_feats(ch):
		var fd = Data.feat(f)
		var abil: Array = fd.get("ability", [])
		if abil.size() == 1:
			s[abil[0]] += 1
		elif abil.size() > 1:
			var pick: String = ch.get("feat_choices", {}).get(f, abil[0])
			if s.has(pick):
				s[pick] += 1
	var manual: Dictionary = Inventory.WW.manual_bonus(ch)   # manuals and tomes: score and maximum +2 each (30 at most)
	var cap = 20
	for a in s:
		var c = cap
		c = mini(30, cap + int(manual.get(a, 0)))
		s[a] += int(manual.get(a, 0))
		if class_level(ch, "barbarian") >= 20 and a in ["str", "con"]:
			s[a] += 4
			c = mini(30, 24 + int(manual.get(a, 0)))
		s[a] = mini(s[a], c)
	# Armory chat 14: the Deck of Many Things (Star: +2, past 20 but not 24; Idiot: Intelligence lost for good).
	var lgd = ch.get("legend", null)
	if lgd is Dictionary and lgd.get("scores", null) is Dictionary:
		for a in lgd.scores:
			if s.has(a):
				var dl := int(lgd.scores[a])
				s[a] = maxi(int(s[a]), mini(24, int(s[a]) + dl)) if dl > 0 else maxi(1, int(s[a]) + dl)
	return s

static func all_feats(ch: Dictionary) -> Array:
	var out: Array = []
	for f in ch.get("feats", []):
		out.append(f)
	for a in ch.get("asi", []):
		if a.get("type", "") == "feat" and a.get("feat", "") != "":
			out.append(a.feat)
	return out

## Caster contribution of a class entry ("full", "half", "artificer", "third", "pact" or "").
static func caster_type(c: Dictionary) -> String:
	var cd = Data.cls(c.id)
	var t = cd.get("caster", null)
	if t == null:
		var sub = Data.subclass(c.id, str(c.get("subclass", "")))
		t = sub.get("caster", null)
	return "" if t == null else str(t)

static func _single_caster_level(t: String, lv: int) -> int:
	match t:
		"full": return lv
		"half": return 0 if lv < 2 else ceili(lv / 2.0)
		"artificer": return ceili(lv / 2.0)
		"third": return 0 if lv < 3 else ceili(lv / 3.0)
	return 0

static func pact_slots(lv: int) -> Dictionary:
	if lv <= 0:
		return {"count": 0, "level": 0}
	var count = 1 if lv == 1 else (2 if lv < 11 else (3 if lv < 17 else 4))
	var level = mini(5, ceili(lv / 2.0))
	return {"count": count, "level": level}

static func spell_slots(ch: Dictionary) -> Dictionary:
	var casters: Array = []
	var pact_lv = 0
	for c in ch.get("classes", []):
		var t = caster_type(c)
		if t == "pact":
			pact_lv += int(c.level)
		elif t != "":
			casters.append({"t": t, "lv": int(c.level)})
	var cl = 0
	if casters.size() == 1:
		cl = _single_caster_level(casters[0].t, casters[0].lv)
	else:
		for k in casters:
			match k.t:
				"full": cl += k.lv
				"half": cl += int(k.lv / 2)
				"artificer": cl += ceili(k.lv / 2.0)
				"third": cl += int(k.lv / 3)
	cl = clampi(cl, 0, 20)
	return {"slots": Data.SLOT_TABLE[cl].duplicate(), "pact": pact_slots(pact_lv), "caster_level": cl}

## Highest spell level a class can learn on its own progression.
static func max_spell_level_for(c: Dictionary) -> int:
	var t = caster_type(c)
	var lv = int(c.level)
	if t == "pact":
		return pact_slots(lv).level
	var cl = _single_caster_level(t, lv)
	return Data.SLOT_TABLE[cl].size()

## Dunamancy spells (EGtW ch. 4): on the lists of Chronurgy and Graviturgy wizards only. Any other wizard can
## still learn one by copying it from a spell scroll or a spellbook (Inventory.copy_problem); a copied one then stays in their
## book and can be prepared like the rest. Not on the wizard list other casters borrow (Eldritch Knight, Arcane
## Trickster, Magic Initiate and other feats) unless the character is a dunamancer.
const DUNAMANCY := ["sapping_sting", "gift_of_alacrity", "magnify_gravity", "fortunes_favor", "immovable_object", "wristpocket",
	"pulse_wave", "gravity_sinkhole", "temporal_shunt", "gravity_fissure", "tether_essence", "dark_star", "reality_break",
	"ravenous_void", "time_ravage"]
const DUNAMANCERS := ["chronurgy", "graviturgy"]

static func is_dunamancy(sid: String) -> bool:
	return sid in DUNAMANCY

## Whether class entry `c` is a Chronurgy or Graviturgy wizard.
static func is_dunamancer(c: Dictionary) -> bool:
	return str(c.get("id", "")) == "wizard" and str(c.get("subclass", "")) in DUNAMANCERS

static func has_dunamancer(ch: Dictionary) -> bool:
	for c in ch.get("classes", []):
		if c is Dictionary and is_dunamancer(c):
			return true
	return false

static func spell_list_id(c: Dictionary) -> String:
	var sub = Data.subclass(c.id, str(c.get("subclass", "")))
	return str(sub.get("spell_list", c.id))

## The wizard's spellbook: leveled spells written in it. Characters saved before spellbooks existed
## have no "spellbook" key; their chosen leveled spells count as the book.
static func wizard_spellbook(ch: Dictionary) -> Array:
	if ch.has("spellbook"):
		return (ch.spellbook as Array).filter(func(x): return Data.spells.has(x))
	return ch.get("spells", {}).get("wizard", []).filter(func(x): return int(Data.spell(x).get("level", 0)) > 0)

## Spells a wizard writes into the spellbook for free: six at 1st level and two more each level.
## Spells copied from scrolls and other books come on top of this.
static func spellbook_free_spells(wizard_level: int) -> int:
	return 6 + 2 * (maxi(1, wizard_level) - 1)

## How many cantrips / leveled spells this class entry may select.
static func spell_counts(ch: Dictionary, c: Dictionary, scores: Dictionary) -> Dictionary:
	var cd = Data.cls(c.id)
	var sub = Data.subclass(c.id, str(c.get("subclass", "")))
	var src: Dictionary = cd if cd.get("caster", null) != null else sub
	var lv = int(c.level)
	var idx = clampi(lv - 1, 0, 19)
	var ab: String = src.get("spell_ability", "int")
	var m = mod(int(scores.get(ab, 10)))
	var cantrips = 0
	if src.has("cantrips"):
		cantrips = int(src.cantrips[idx])
	# Bonus Cantrip (Circle of the Land 2nd): one more druid cantrip.
	if c.id == "druid" and str(c.get("subclass", "")) == "land" and lv >= 2:
		cantrips += 1
	var spells = 0
	var prep: String = src.get("prepare", "known")
	if src.has("known"):
		spells = int(src.known[idx])
	elif prep == "level":
		spells = maxi(1, m + lv)
	elif prep == "half":
		spells = maxi(1, m + int(lv / 2))
	if c.id == "wizard":
		spells = maxi(1, m + lv)  # prepared from spellbook
	# Magical Secrets (bard 10th+): the spells picked from other classes take places among the spells known.
	if c.id == "bard":
		spells = maxi(0, spells - magical_secrets(ch, "base").size())
	# A class with no spell slots yet (a 1st-level paladin) has no spells to prepare.
	if _single_caster_level(caster_type(c), lv) == 0 and caster_type(c) != "pact":
		spells = 0
	return {"cantrips": cantrips, "spells": spells, "prepare": prep, "ability": ab}

# ---------------------------------------------------------------- the spellbook's size

## How many spells the wizard's spellbook has beyond the free ones: copied from scrolls and other books, or
## found. Sheets from before this was counted have no "book_extra": whatever they hold above the free number
## counts as copied, so no old character loses a spell.
static func spellbook_extra(ch: Dictionary) -> int:
	if ch.has("book_extra"):
		return maxi(0, int(ch.book_extra))
	var lv := class_level(ch, "wizard")
	return maxi(0, wizard_spellbook(ch).size() - spellbook_free_spells(lv)) if lv > 0 else 0

## The most leveled spells the spellbook may hold: six, two more per wizard level after the first, and the
## ones copied or found.
static func spellbook_cap(ch: Dictionary) -> int:
	var lv := class_level(ch, "wizard")
	return (spellbook_free_spells(lv) + spellbook_extra(ch)) if lv > 0 else 0

## "" when the spellbook is no bigger than it may be, else what to do about it.
static func spellbook_problem(ch: Dictionary) -> String:
	if class_level(ch, "wizard") <= 0:
		return ""
	var n: int = wizard_spellbook(ch).size()
	var cap := spellbook_cap(ch)
	if n > cap:
		return "The spellbook holds %d spells but only %d are allowed (%d from wizard levels, %d copied or found): take %d out, or raise the number copied." % [
			n, cap, spellbook_free_spells(class_level(ch, "wizard")), spellbook_extra(ch), n - cap]
	return ""

# ---------------------------------------------------------------- preparing spells in play

## The lists `ch` prepares anew after a long rest, one per class that prepares spells (cleric, druid, paladin,
## artificer, wizard): [{class, name, limit, max_level, pool, always, prepared}] with spell ids. `pool` is what
## may be prepared (the class list up to the highest slot level the class gives; a wizard's spellbook), without
## the always-prepared ones. Cantrips and the spells of classes that learn them (bard, sorcerer...) don't change.
static func prepare_info(ch: Dictionary) -> Array:
	var out: Array = []
	for e in derive(ch).casting:
		var counts: Dictionary = e.get("counts", {})
		if counts.is_empty() or str(counts.get("prepare", "known")) == "known" or int(counts.get("spells", 0)) <= 0:
			continue
		var c: Dictionary = {}
		for k in ch.get("classes", []):
			if k.id == e["class"]:
				c = k
		if c.is_empty():
			continue
		var max_lv: int = int(e.max_level)
		var always: Array = (e.bonus_spells as Array).duplicate()
		var pool: Array = []
		if e.has("spellbook"):
			for sid in e.spellbook:
				var lv: int = int(Data.spell(sid).get("level", 0))
				if lv > 0 and lv <= max_lv and not sid in pool:
					pool.append(sid)
		else:
			for s in class_spell_pool(ch, c, max_lv):
				if int(s.level) > 0 and not s.id in pool:
					pool.append(s.id)
		pool = pool.filter(func(x): return not x in always)
		pool.sort_custom(func(a, b): return [int(Data.spell(a).level), str(Data.spell(a).name)] < [int(Data.spell(b).level), str(Data.spell(b).name)])
		var mine: Array = ch.get("spells", {}).get(c.id, [])
		out.append({"class": str(c.id), "name": str(e.name), "limit": int(counts.spells), "max_level": max_lv, "pool": pool, "always": always,
			"prepared": mine.filter(func(x): return Data.spells.has(x) and int(Data.spell(x).get("level", 0)) > 0 and not x in always and (not e.has("spellbook") or x in e.spellbook))})
	return out

## "" when `lists` ({class id: [leveled spell ids]}) is a legal new set of prepared spells for `ch`, else why not.
static func prepare_problem(ch: Dictionary, lists: Dictionary) -> String:
	var by: Dictionary = {}
	for i in prepare_info(ch):
		by[i["class"]] = i
	if lists.is_empty():
		return "nothing was chosen."
	for cid in lists:
		var cname: String = str(Data.cls(str(cid)).get("name", cid))
		if not by.has(str(cid)):
			return "%s doesn't prepare spells from a list." % cname
		if not lists[cid] is Array:
			return "the %s list isn't a list." % cname
		var i: Dictionary = by[str(cid)]
		var seen: Dictionary = {}
		for x in lists[cid]:
			var sid := str(x)
			var sp: Dictionary = Data.spell(sid)
			if sp.is_empty() or int(sp.get("level", 0)) <= 0:
				return "only spells of 1st level or higher are prepared (cantrips stay as they are)."
			if seen.has(sid):
				return "%s is on the %s list twice." % [str(sp.name), cname]
			seen[sid] = true
			if sid in i.always:
				return "%s is always prepared and doesn't take a place." % str(sp.name)
			# A spell the character already had prepared stays allowed (a DM-approved pick at a level-up).
			if not sid in i.pool and not sid in i.prepared:
				return "%s can't be prepared as a %s spell%s." % [str(sp.name), cname, " (it isn't in the spellbook)" if str(cid) == "wizard" else ""]
		if seen.size() > int(i.limit):
			return "%s: %d spells chosen, %d allowed." % [cname, seen.size(), int(i.limit)]
	return ""

## `ch` with the prepared lists `lists` in place of the old ones (cantrips kept, other classes untouched).
static func with_prepared(ch: Dictionary, lists: Dictionary) -> Dictionary:
	var d: Dictionary = ch.duplicate(true)
	var spells: Dictionary = d.get("spells", {})
	for cid in lists:
		var keep: Array = spells.get(str(cid), []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
		for x in lists[cid]:
			keep.append(str(x))
		spells[str(cid)] = keep
	d.spells = spells
	return d

# ---------------------------------------------------------------- derive

static func derive(ch: Dictionary) -> Dictionary:
	var st: Dictionary = {}
	var lvl = total_level(ch)
	var pb = prof_bonus(lvl) + int(Inventory.magic_mods(ch).get("prof", 0))   # an Ioun Stone of Mastery
	var scores = final_scores(ch)
	# Magic items (Inventory): Gauntlets of Ogre Power and the like set a score unless it's already higher.
	var mm: Dictionary = Inventory.magic_mods(ch)
	st.magic = mm
	for a in mm.set_score:
		if scores.has(a) and int(mm.set_score[a]) > int(scores[a]):
			scores[a] = int(mm.set_score[a])
	# A Hammer of Thunderbolts at full power adds to Strength (not past 30).
	for a in mm.get("add_score", {}):
		if scores.has(a):
			scores[a] = mini(30, int(scores[a]) + int(mm.add_score[a]))
	# An Ioun Stone of Agility, a Belt of Dwarvenkind...: +2 to a score, to 20 at most (never lowering a higher one).
	for a in mm.get("add20", {}):
		if scores.has(a):
			scores[a] = maxi(int(scores[a]), mini(20, int(scores[a]) + int(mm.add20[a])))
	# Armory chat 14: an artifact's +2, or a read Book's: to 24 at most.
	for a in mm.get("add24", {}):
		if scores.has(a):
			scores[a] = maxi(int(scores[a]), mini(24, int(scores[a]) + int(mm.add24[a])))
	var mods: Dictionary = {}
	for a in scores:
		mods[a] = mod(scores[a])
	st.level = lvl
	st.prof = pb
	st.scores = scores
	st.mods = mods
	var race = Data.race(ch.get("race", ""))
	var sub_race = Data.subrace(ch.get("race", ""), ch.get("subrace", ""))

	# --- class levels, features
	var cl: Dictionary = {}
	var subs: Dictionary = {}
	var feats_set: Dictionary = {}
	var feature_info: Array = []
	for c in ch.get("classes", []):
		cl[c.id] = int(c.level)
		subs[c.id] = str(c.get("subclass", ""))
		var cd = Data.cls(c.id)
		var sd = Data.subclass(c.id, subs[c.id])
		for src in [cd.get("features", {}), sd.get("features", {})]:
			for k in src:
				if int(k) <= int(c.level):
					for fid in src[k]:
						if not feats_set.has(fid):
							feats_set[fid] = true
							var fd = Data.feature(fid)
							feature_info.append({"id": fid, "name": fd.get("name", fid), "desc": fd.get("desc", ""), "src": "%s %s" % [cd.get("name", ""), k], "auto": fd.get("auto", false)})
	var tags: Dictionary = {}
	for t in race.get("traits", []) + sub_race.get("traits", []):
		if t.has("tag"):
			tags[t.tag] = true
		feature_info.append({"id": t.get("tag", ""), "name": t.name, "desc": t.desc, "src": race.get("name", "Race"), "auto": t.has("tag") or bool(t.get("auto", false))})
	var feat_list = all_feats(ch)
	for f in feat_list:
		feats_set["feat_" + f] = true
		var fd = Data.feat(f)
		feature_info.append({"id": "feat_" + f, "name": fd.get("name", f), "desc": fd.get("desc", ""), "src": "Feat", "auto": fd.get("auto", false)})
	st.class_levels = cl
	st.subclasses = subs
	# Superior Hunter's Defense (Hunter 15th) picks Evasion or Uncanny Dodge: the same features as the rogue's.
	if feats_set.has("superior_hunters_defense"):
		var shd: String = str((ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}).get("superior_hunters_defense", "uncanny_dodge"))
		if shd in ["evasion", "uncanny_dodge"]:
			feats_set[shd] = true
	# Ranger: Tasha's optional features take the place of the PHB ones unless the sheet picks the PHB ones.
	var rchs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var rl: int = int(cl.get("ranger", 0))
	var swap_info = func(old_id: String, new_ids: Array) -> void:
		for i in feature_info.size():
			if str(feature_info[i].id) == old_id:
				var src: String = str(feature_info[i].src)
				feature_info.remove_at(i)
				var at: int = i
				for nid in new_ids:
					var fd2 = Data.feature(nid)
					feature_info.insert(at, {"id": nid, "name": fd2.get("name", nid), "desc": fd2.get("desc", ""), "src": src, "auto": true})
					at += 1
				return
	if feats_set.has("favored_enemy") and str(rchs.get("ranger_favored", "foe")) != "enemy":
		feats_set["favored_foe"] = true
		swap_info.call("favored_enemy", ["favored_foe"])
	if feats_set.has("natural_explorer") and str(rchs.get("ranger_explorer", "deft")) != "natural":
		var deft: Array = ["deft_explorer"]
		if rl >= 6: deft.append("roving")
		if rl >= 10: deft.append("tireless")
		for d in deft:
			feats_set[d] = true
		swap_info.call("natural_explorer", deft)
	if "ring_evasion" in mm.tags:
		feats_set["evasion"] = true   # Ring of Evasion
	st.features = feats_set
	st.feature_info = feature_info
	for t in mm.tags:
		tags[t] = true
	st.tags = tags
	st.feats = feat_list

	# --- proficiencies
	var first: Dictionary = ch.classes[0] if ch.get("classes", []).size() > 0 else {"id": "fighter", "level": 1}
	var first_cd = Data.cls(first.id)
	var saves: Array = first_cd.get("saves", []).duplicate()
	for f in feat_list:
		var sv = Data.feat(f).get("save", "")
		if sv != "" and not sv in saves:
			saves.append(sv)
	var armor_prof: Array = []
	var weapon_prof: Array = []
	var ci = 0
	for c in ch.get("classes", []):
		var cd = Data.cls(c.id)
		var sd = Data.subclass(c.id, str(c.get("subclass", "")))
		var ap: Array = cd.get("armor", []) if ci == 0 else cd.get("mc_armor", [])
		var wp: Array = cd.get("weapons", []) if ci == 0 else cd.get("mc_weapons", [])
		for x in ap + sd.get("armor", []):
			if not x in armor_prof: armor_prof.append(x)
		for x in wp + sd.get("weapons", []):
			if not x in weapon_prof: weapon_prof.append(x)
		ci += 1
	# Racial training: dwarf and elf weapons, a mountain dwarf's or hobgoblin's armor, a hobgoblin's two martial weapons.
	for x in race.get("armor_prof", []) + sub_race.get("armor_prof", []):
		if not x in armor_prof: armor_prof.append(x)
	for x in race.get("weapon_prof", []) + sub_race.get("weapon_prof", []) + race_martial_weapons(ch):
		if not x in weapon_prof: weapon_prof.append(x)
	if feats_set.has("battle_ready") and not "martial" in weapon_prof:
		weapon_prof.append("martial")
	# Training in War and Song (Bladesinging 2nd, TCoE): one one-handed melee weapon of the wizard's choice.
	if feats_set.has("training_in_war_and_song"):
		var bw := bladesinger_weapon(ch)
		if not bw in weapon_prof:
			weapon_prof.append(bw)
	# Path of the Kensei (Kensei 3rd, XGtE): proficiency with the chosen kensei weapons.
	if feats_set.has("path_of_the_kensei"):
		for kw in kensei_weapons(ch):
			if not kw in weapon_prof:
				weapon_prof.append(kw)
	# Diamond Soul (monk 14th): proficiency in every saving throw. Slippery Mind (rogue 15th): Wisdom saves.
	# Iron Mind (Gloom Stalker 7th): Wisdom saves, or Charisma if the character already has Wisdom.
	if feats_set.has("diamond_soul"):
		saves = Data.ABILITIES.duplicate()
	if feats_set.has("slippery_mind") and not "wis" in saves:
		saves.append("wis")
	if feats_set.has("iron_mind"):
		saves.append("cha" if "wis" in saves and not "cha" in saves else "wis")
	# Transmuter's Stone (Transmutation 6th) set to "constitution": proficiency in Constitution saves.
	if feats_set.has("transmuters_stone") and str(ch.get("choices", {}).get("transmuters_stone", "speed")) == "con_save" and not "con" in saves:
		saves.append("con")
	# Elegant Courtier (Samurai 7th): Wisdom saves, or Intelligence or Charisma if the character already has Wisdom.
	if feats_set.has("elegant_courtier"):
		if not "wis" in saves:
			saves.append("wis")
		elif not "int" in saves:
			saves.append("int")
		elif not "cha" in saves:
			saves.append("cha")
	st.saves = saves
	st.armor_prof = armor_prof
	if "bracers_archery" in mm.tags:
		for bw2 in ["longbow", "shortbow"]:
			if not bw2 in weapon_prof: weapon_prof.append(bw2)   # Bracers of Archery
	st.weapon_prof = weapon_prof
	st.tools = Inventory.tool_profs(ch)
	st.tool_exp = Crafting.tool_expertise(ch, st.tools)   # double proficiency (rogue Expertise, artificer Tool Expertise)
	var save_bonus: Dictionary = {}
	for a in Data.ABILITIES:
		save_bonus[a] = mods[a] + (pb if a in saves else 0) + int(mm.saves)
	st.save_bonus = save_bonus

	# --- skills
	var skill_prof: Array = []
	var dom: Dictionary = domain_skills(ch)
	for s in ch.get("skills", []) + Crafting.bg_skills(ch) + race.get("skills", []) + dom.prof + race_choice_skills(ch):
		if not s in skill_prof:
			skill_prof.append(s)
	# Otherworldly Glamour (Fey Wanderer 3rd): proficiency in Deception, Performance or Persuasion (glamour_skill).
	if feats_set.has("otherworldly_glamour"):
		var gs := str(rchs.get("glamour_skill", "persuasion"))
		if not gs in skill_prof:
			skill_prof.append(gs)
	# Whispers of the Dead (Phantom 3rd): a skill the ghosts lend until the next rest (whispers_skill on the sheet).
	if feats_set.has("whispers_of_the_dead"):
		var ws := str(rchs.get("whispers_skill", "perception"))
		if not ws in skill_prof:
			skill_prof.append(ws)
	# Bonus Proficiencies (College of Lore 3rd): three skills of the bard's choice (lore_bonus_1..3).
	if feats_set.has("bonus_proficiencies"):
		for i in 3:
			var lsk := str(rchs.get("lore_bonus_%d" % (i + 1), LORE_BONUS_DEFAULT[i]))
			if Data.SKILLS.has(lsk) and not lsk in skill_prof:
				skill_prof.append(lsk)
	# Survivalist (Scout 3rd): proficiency in Nature and Survival (expertise added below).
	if feats_set.has("survivalist"):
		for sv in ["nature", "survival"]:
			if not sv in skill_prof:
				skill_prof.append(sv)
	var expertise: Array = ch.get("expertise", []) + dom.exp
	# Armory chat 14: the Throne card: proficiency in Persuasion, doubled.
	if ch.get("legend", {}) is Dictionary and ch.get("legend", {}).get("throne", false):
		if not "persuasion" in skill_prof:
			skill_prof.append("persuasion")
		if not "persuasion" in expertise:
			expertise.append("persuasion")
	if feats_set.has("survivalist"):
		for sv in ["nature", "survival"]:
			if not sv in expertise:
				expertise.append(sv)
	# Deft Explorer (Canny): expertise in one skill the ranger is proficient in.
	if feats_set.has("deft_explorer"):
		var canny := str(rchs.get("canny_skill", "survival"))
		if canny in skill_prof and not canny in expertise:
			expertise.append(canny)
	var skills: Dictionary = {}
	var jack = feats_set.has("jack_of_all_trades")
	for s in Data.SKILLS:
		var b: int = mods[Data.SKILLS[s]]
		if s in expertise:
			b += pb * 2
		elif s in skill_prof:
			b += pb
		elif feats_set.has("remarkable_athlete") and Data.SKILLS[s] in ["str", "dex", "con"]:
			b += ceili(pb / 2.0)   # Remarkable Athlete (Champion 7th): half proficiency, rounded up
		elif jack:
			b += int(pb / 2)
		# Elegant Courtier (Samurai 7th): Persuasion checks add the Wisdom modifier too.
		if s == "persuasion" and feats_set.has("elegant_courtier"):
			b += int(mods.wis)
		# Otherworldly Glamour: Charisma checks add the Wisdom modifier (minimum +1).
		if Data.SKILLS[s] == "cha" and feats_set.has("otherworldly_glamour"):
			b += maxi(1, int(mods.wis))
		skills[s] = b + int(mm.checks)
	st.skill_prof = skill_prof
	st.skills = skills
	st.passive_perception = 10 + skills.perception + (5 if "observant" in feat_list else 0) + int(mm.passive)
	# Observant (PHB p.168): +5 to passive Wisdom (Perception) and passive Intelligence (Investigation).
	st.passive_investigation = 10 + skills.investigation + (5 if "observant" in feat_list else 0)
	st.passive_insight = 10 + skills.insight

	# --- hit points
	# The first character level takes the die's maximum; later levels use the HP the player rolled
	# when levelling up (hp_rolls) or the fixed average.
	var hp = 0
	ci = 0
	var rolls: Dictionary = ch.get("hp_rolls", {})
	for c in ch.get("classes", []):
		var hd = int(Data.cls(c.id).get("hit_die", 8))
		var got: Array = rolls.get(c.id, [])
		for i in int(c.level):
			if ci == 0 and i == 0:
				hp += hd
			else:
				var idx: int = i - (1 if ci == 0 else 0)
				hp += clampi(int(got[idx]), 1, hd) if idx < got.size() else int(hd / 2) + 1
		ci += 1
	hp += mods.con * lvl
	if "tough" in feat_list: hp += 2 * lvl
	if tags.has("dwarven_toughness"): hp += lvl
	if feats_set.has("draconic_resilience"): hp += cl.get("sorcerer", 0)
	hp += int(mm.get("hp_level", 0)) * lvl   # Berserker Axe
	st.max_hp = maxi(1, hp)
	# Hit dice are kept per die size: a multiclass character has one pool per class's die.
	var hd_pool: Dictionary = {}
	for c in ch.get("classes", []):
		var die = int(Data.cls(c.id).get("hit_die", 8))
		hd_pool[die] = int(hd_pool.get(die, 0)) + int(c.level)
	if hd_pool.is_empty():
		hd_pool[int(first_cd.get("hit_die", 8))] = lvl
	st.hit_dice_pool = hd_pool
	var hd_txt: PackedStringArray = []
	var dies: Array = hd_pool.keys()
	dies.sort()
	dies.reverse()
	for die in dies:
		hd_txt.append("%dd%d" % [int(hd_pool[die]), int(die)])
	st.hit_dice = " + ".join(hd_txt)

	# --- armor class
	# What is worn and wielded comes from the inventory (Inventory.equipment_of); old sheets keep their equipment block.
	var eq: Dictionary = Inventory.equipment_of(ch)
	var armor = Data.item(eq.get("armor", ""))
	var shield: bool = eq.get("shield", false)
	var ac: int = 10 + mods.dex
	var ac_note = "unarmored"
	if not armor.is_empty():
		# Heavy armor (dex_max 0) ignores Dexterity entirely, a penalty as well as a bonus; light and medium take a
		# negative modifier in full.
		var dex_max := int(armor.get("dex_max", 99))
		var dex_part: int = 0 if dex_max == 0 else mini(mods.dex, dex_max)
		ac = int(armor.base) + dex_part + int(eq.get("armor_bonus", 0))
		ac_note = str(eq.get("armor_name", "")) if str(eq.get("armor_name", "")) != "" else armor.name
	else:
		var opts = [[10 + mods.dex, "unarmored"]]
		if feats_set.has("unarmored_defense_barbarian"): opts.append([10 + mods.dex + mods.con, "Unarmored Defense"])
		if feats_set.has("unarmored_defense_monk") and not shield: opts.append([10 + mods.dex + mods.wis, "Unarmored Defense"])
		if feats_set.has("draconic_resilience"): opts.append([13 + mods.dex, "Draconic Resilience"])
		if tags.has("natural_armor_13"): opts.append([13 + mods.dex, "Natural Armor"])
		if tags.has("natural_armor_17"): opts.append([17, "Natural Armor"])
		if tags.has("archmagi_ac"): opts.append([15 + mods.dex, "Robe of the Archmagi"])
		if tags.has("barrier_12"): opts.append([12 + mods.dex, "Barrier Tattoo"])
		if tags.has("barrier_15"): opts.append([15 + mini(mods.dex, 2), "Barrier Tattoo"])
		if tags.has("barrier_18"): opts.append([18, "Barrier Tattoo"])
		for o in opts:
			if o[0] > ac or ac_note == "unarmored" and o[0] >= ac:
				ac = o[0]
				ac_note = o[1]
	if shield:
		ac += 2 + int(eq.get("shield_bonus", 0))
		ac_note += " + shield" if int(eq.get("shield_bonus", 0)) == 0 else " + shield +%d" % int(eq.shield_bonus)
	var styles: Array = ch.get("fighting_styles", [])
	if "defense" in styles and not armor.is_empty(): ac += 1
	if tags.has("integrated_protection"): ac += 1
	# Blessing of the Forge: the cleric's nonmagical armor becomes +1 (or a weapon does: build_weapon_attacks).
	if feats_set.has("blessing_of_the_forge") and forge_blessing(ch) == "armor" and not armor.is_empty() and int(eq.get("armor_bonus", 0)) == 0:
		ac += 1
	# Soul of the Forge: +1 AC in heavy armor.
	if feats_set.has("soul_of_the_forge") and str(armor.get("category", "")) == "heavy":
		ac += 1
	# Enhanced Defense: on the infused armor or shield (Inventory "infused"); older sheets always have it.
	if "enhanced_defense" in ch.get("infusions", []) and cl.get("artificer", 0) >= 2 and (not ch.get("inventory", null) is Array or eq.get("defense_infused", false)) and not Inventory.mundane:
		ac += 2 if cl.artificer >= 10 else 1
	# Dual Wielder: +1 AC while wielding a separate melee weapon in each hand (so no shield).
	if "dual_wielder" in feat_list and not shield:
		var melee_n = 0
		for wid in eq.get("weapons", []):
			if Data.item(wid).get("melee", false):
				melee_n += 1
		if melee_n >= 2: ac += 1
	# Cloak / Ring of Protection; Bracers of Defense only without armor or a shield.
	ac += int(mm.ac)
	if armor.is_empty() and not shield:
		ac += int(mm.ac_unarmored)
	st.ac = ac
	st.ac_note = ac_note
	# Armor or a shield you aren't proficient with: no spellcasting, disadvantage on STR/DEX rolls.
	st.armor_unproficient = (not eq.get("armor_prof_grant", false) and not armor.is_empty() and not str(armor.get("category", "")) in armor_prof) or (shield and not "shield" in armor_prof)
	st.heavy_armor = armor.get("category", "") == "heavy"
	st.armored = not armor.is_empty()
	st.armor_cat = str(armor.get("category", ""))   # light / medium / heavy, "" with no armor (Bladesong)
	st.shield = shield

	# --- speed
	var speed = int(sub_race.get("speed", race.get("speed", 30)))
	if feats_set.has("fast_movement") and not st.heavy_armor: speed += 10
	if feats_set.has("unarmored_movement") and armor.is_empty() and not shield:
		var ml: int = cl.get("monk", 0)
		speed += 10 if ml < 6 else (15 if ml < 10 else (20 if ml < 14 else (25 if ml < 18 else 30)))
	if "mobile" in feat_list: speed += 10
	# Aura of Alacrity (Oath of Glory 7th): +10 ft walking speed.
	if feats_set.has("aura_of_alacrity"): speed += 10
	# Arcane Armor (Armorer 3rd): the armor's Strength requirement doesn't apply.
	if st.heavy_armor and int(armor.get("str", 0)) > scores.str and not tags.has("dwarf_armor_speed") and not eq.get("no_str_req", false) and int(mm.speed_min) <= 0 and not feats_set.has("arcane_armor"): speed -= 10
	if feats_set.has("armor_model") and ch.get("choices", {}).get("armor_model", "guardian") == "infiltrator": speed += 5
	# Superior Mobility (Scout 9th) and a Transmuter's Stone of speed: +10 ft walking speed.
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	if feats_set.has("superior_mobility"): speed += 10
	if feats_set.has("transmuters_stone") and str(chs.get("transmuters_stone", "speed")) == "speed": speed += 10
	# Roving (Deft Explorer, ranger 6th): +5 ft walking speed (climbing and swimming speeds below).
	if feats_set.has("roving"): speed += 5
	speed += int(mm.get("speed_bonus", 0))   # armory chat 14: an artifact's swiftness
	# Boots of Striding and Springing: at least 30 ft.
	speed = maxi(speed, int(mm.speed_min))
	st.speed = speed
	st.darkvision = int(sub_race.get("darkvision", race.get("darkvision", 0)))
	# Goggles of Night: darkvision 60 ft, or 60 ft further.
	if int(mm.darkvision) > 0:
		st.darkvision = int(st.darkvision) + int(mm.darkvision) if int(st.darkvision) > 0 else int(mm.darkvision)
	# Eyes of Night (Twilight Domain): darkvision out to 300 ft.
	if feats_set.has("eyes_of_night"):
		st.darkvision = maxi(int(st.darkvision), 300)
	# Umbral Sight (Gloom Stalker 3rd): darkvision 60 ft, or 30 ft more. Eyes of the Dark (Shadow sorcerer):
	# 120 ft. A Transmuter's Stone of darkvision: 60 ft.
	if feats_set.has("umbral_sight"):
		st.darkvision = int(st.darkvision) + 30 if int(st.darkvision) > 0 else 60
	if feats_set.has("eyes_of_the_dark"):
		st.darkvision = maxi(int(st.darkvision), 120)
	if feats_set.has("transmuters_stone") and str(chs.get("transmuters_stone", "speed")) == "darkvision":
		st.darkvision = maxi(int(st.darkvision), 60)
	# Flying speeds that are always on: Wind Soul (Storm sorcerer 18th) 60 ft.
	st.fly = 60 if feats_set.has("wind_soul") else 0
	# Roving: climbing and swimming speeds equal to the walking speed.
	st.climb = speed if feats_set.has("roving") else 0
	st.swim = speed if feats_set.has("roving") else 0
	# Racial climbing and swimming speeds (tabaxi; sea elf, lizardfolk, water genasi), Gift of the Sea (Fathomless 1st).
	st.climb = maxi(int(st.climb), int(sub_race.get("climb", race.get("climb", 0))))
	if mm.get("climb_walk", false): st.climb = maxi(int(st.climb), speed)   # Cloak of Arachnida
	if mm.get("swim_walk", false): st.swim = maxi(int(st.swim), speed)   # Gloves of Swimming and Climbing
	# Second-Story Work (Thief 3rd): climbing costs no extra movement, as with a climbing speed.
	if feats_set.has("second_story_work"):
		st.climb = maxi(int(st.climb), speed)
	st.swim = maxi(int(st.swim), int(sub_race.get("swim", race.get("swim", 0))))
	if feats_set.has("gift_of_the_sea"):
		st.swim = maxi(int(st.swim), 40)
	if tags.has("swim_30"):
		st.swim = maxi(int(st.swim), 30)
	st.swim = maxi(int(st.swim), int(mm.get("swim", 0)))   # Ring of Swimming
	st.fly = maxi(int(st.fly), int(mm.get("fly", 0)))      # Ring of Air Elemental Command, once earned
	st.stealth_dis = bool(armor.get("stealth_dis", false)) and not eq.get("no_stealth_dis", false)

	# --- initiative
	var init: int = mods.dex
	if "alert" in feat_list: init += 5
	if jack: init += int(pb / 2)
	if feats_set.has("temporal_awareness") or feats_set.has("tactical_wit"): init += mods.int
	if feats_set.has("dread_ambusher"): init += mods.wis
	if feats_set.has("rakish_audacity"): init += mods.cha
	# Remarkable Athlete (Champion 7th): half proficiency, rounded up, on STR/DEX/CON checks (initiative too).
	if feats_set.has("remarkable_athlete"):
		init += ceili(pb / 2.0) - (int(pb / 2) if jack else 0)
	# A magic item that adds to every ability check (Stone of Good Luck) adds to initiative too: it is a DEX check.
	init += int(mm.checks)
	st.initiative = init
	st.check_item = int(mm.checks)
	# (Vigilant Blessing is an action that blesses one creature's next initiative roll: see CombatEngine.)
	st.init_advantage = feats_set.has("feral_instinct") or bool(mm.init_adv)

	# --- resistances
	var resist: Array = []
	for x in race.get("resist", []) + sub_race.get("resist", []):
		if not x in resist: resist.append(x)
	for x in mm.resist:
		if not x in resist: resist.append(x)
	# Soul of the Forge: fire resistance; Saint of Forge and Fire: fire immunity.
	if feats_set.has("soul_of_the_forge") and not "fire" in resist:
		resist.append("fire")
	# Subclass resistances. Some depend on a choice made on the sheet (ch.choices).
	var add_resist = func(typ: String) -> void:
		if typ != "" and not typ in resist: resist.append(typ)
	if feats_set.has("heart_of_the_storm"):
		add_resist.call("lightning")
		add_resist.call("thunder")
	if feats_set.has("storm_soul"): add_resist.call({"desert": "fire", "sea": "lightning", "tundra": "cold"}.get(str(chs.get("storm_aura", "desert")), "fire"))
	if feats_set.has("thought_shield") or feats_set.has("psychic_defenses") or feats_set.has("guarded_mind"): add_resist.call("psychic")
	# Hill Rune (Rune Knight 7th), known: resistance to poison damage.
	if "hill" in runes_known(feats_set, chs): add_resist.call("poison")
	if feats_set.has("radiant_soul_warlock"): add_resist.call("radiant")
	if feats_set.has("inured_to_undeath"): add_resist.call("necrotic")
	if feats_set.has("oceanic_soul"): add_resist.call("cold")
	if feats_set.has("chemical_mastery"):
		add_resist.call("acid")
		add_resist.call("poison")
	if feats_set.has("elemental_gift"): add_resist.call(GENIE_TYPES.get(str(chs.get("genie_kind", "efreeti")), "fire"))
	if feats_set.has("fiendish_resilience"): add_resist.call(str(chs.get("fiendish_resilience", "")))
	if feats_set.has("transmuters_stone") and str(chs.get("transmuters_stone", "speed")).begins_with("resist_"):
		add_resist.call(str(chs.transmuters_stone).trim_prefix("resist_"))
	st.resist = resist
	st.immune = ["poison"] if tags.has("poison_immunity") else []
	for x in mm.immune:
		if not x in st.immune: st.immune.append(x)
	st.vulnerable = mm.vulnerable.duplicate()
	if feats_set.has("saint_of_forge_and_fire"):
		st.immune.append("fire")
	st.condition_immune = ["poisoned"] if tags.has("poison_immunity") else []
	# Purity of Body (monk 10th), Nature's Ward (Land 10th): immune to poison and disease. Chemical Mastery
	# (Alchemist 15th): immune to the poisoned condition. Fungal Body (Spores 10th): can't be blinded, deafened,
	# frightened or poisoned. Psychic Defenses / Beguiling Defenses: charm (Beguiling Defenses only).
	if feats_set.has("purity_of_body") or feats_set.has("natures_ward"):
		if not "poison" in st.immune: st.immune.append("poison")
	var cimm: Array = st.condition_immune
	var add_ci = func(cond: String) -> void:
		if not cond in cimm: cimm.append(cond)
	if feats_set.has("purity_of_body") or feats_set.has("natures_ward") or feats_set.has("chemical_mastery"): add_ci.call("poisoned")
	if feats_set.has("fungal_body"):
		for cond in ["blinded", "deafened", "frightened", "poisoned"]: add_ci.call(cond)
	if feats_set.has("beguiling_defenses"): add_ci.call("charmed")
	st.disease_immune = feats_set.has("purity_of_body") or feats_set.has("natures_ward") or tags.has("sentrys_rest")

	# --- pact boon (warlock 3rd): blade, chain, tome or talisman (Progression.pact_boon_of)
	st.pact_boon = Progression.pact_boon_of(ch, feats_set)
	# Invocations whose prerequisites are met (an older sheet may hold one it no longer qualifies for).
	var invs: Array = ch.get("invocations", []).filter(func(k): return Progression.invocation_unmet(str(k), int(cl.get("warlock", 0)), st.pact_boon, Progression.knows_eldritch_blast(ch)) == "")
	st.invocations = invs

	# --- spellcasting
	var slot_info = spell_slots(ch)
	st.slots = slot_info.slots
	st.pact = slot_info.pact
	st.caster_level = slot_info.caster_level
	var casting: Array = []
	var focus_bonus = 0
	if "enhanced_arcane_focus" in ch.get("infusions", []) and cl.get("artificer", 0) >= 2 and (not ch.get("inventory", null) is Array or ch.inventory.any(func(e): return str(e.get("infused", "")) == "enhanced_arcane_focus")):
		focus_bonus = 2 if cl.artificer >= 10 else 1
	for c in ch.get("classes", []):
		var t = caster_type(c)
		if t == "":
			continue
		var counts = spell_counts(ch, c, scores)
		var ab: String = counts.ability
		var m: int = mods[ab]
		var chosen: Array = ch.get("spells", {}).get(c.id, []).duplicate()
		var book: Array = []
		if c.id == "wizard":
			# A wizard can only prepare leveled spells that are written in the spellbook.
			book = wizard_spellbook(ch)
			# Undead Thralls (Necromancy 6th) and Shapechanger (Transmutation 10th) write a spell into the book for free.
			for gift in wizard_gift_spells(c):
				if not gift in book:
					book.append(gift)
			chosen = chosen.filter(func(x): return int(Data.spell(x).get("level", 0)) == 0 or x in book)
		var sd = Data.subclass(c.id, str(c.get("subclass", "")))
		var bonus: Array = []
		for k in sd.get("bonus_spells", {}):
			if int(k) <= int(c.level):
				for sid in sd.bonus_spells[k]:
					bonus.append(sid)
		for sid in sd.get("bonus_cantrips", []):
			bonus.append(sid)
		for sid in extra_subclass_spells(ch, c):
			if not sid in bonus:
				bonus.append(sid)
		var all_ids: Array = []
		for sid in chosen + bonus:
			if Data.spells.has(sid) and not sid in all_ids:
				all_ids.append(sid)
		casting.append({
			"class": c.id, "name": Data.cls(c.id).get("name", c.id), "ability": ab, "mod": m,
			"dc": 8 + pb + m + (int(mm.spell_dc_warlock) if c.id == "warlock" else 0) + int(mm.get("spell_dc", 0)), "attack": pb + m + focus_bonus + int(mm.spell_attack), "spells": all_ids, "bonus_spells": bonus,
			"pact": t == "pact", "max_level": max_spell_level_for(c), "counts": counts, "expanded": expanded_spells(ch, c),
		})
		if c.id == "wizard":
			casting[-1].spellbook = book
			# Spell Mastery (18th): a prepared 1st- and 2nd-level spell cast at their lowest level without a slot.
			# Signature Spells (20th): two 3rd-level spells, always prepared, each free once per short rest.
			if int(c.level) >= 18:
				casting[-1].mastery = mastery_spells(ch, book)
			if int(c.level) >= 20:
				casting[-1].signature = signature_spells(ch, book)
		# Pact of the Chain: Find Familiar is known (not counted) and can be cast as a ritual.
		if c.id == "warlock" and st.pact_boon == "chain":
			if not "find_familiar" in casting[-1].spells:
				casting[-1].spells.append("find_familiar")
				casting[-1].bonus_spells = casting[-1].bonus_spells + ["find_familiar"]
			casting[-1].rituals = ["find_familiar"]
		# Restorative Reagents (Alchemist 9th): Lesser Restoration without preparing it (free INT times a long rest).
		if c.id == "artificer" and str(c.get("subclass", "")) == "alchemist" and int(c.level) >= 9 and not "lesser_restoration" in casting[-1].spells and Data.spells.has("lesser_restoration"):
			casting[-1].spells.append("lesser_restoration")
			casting[-1].bonus_spells = casting[-1].bonus_spells + ["lesser_restoration"]
		# Thief of Five Fates: Bane with a warlock spell slot, once per long rest (unless the warlock knows it anyway).
		if c.id == "warlock" and "thief_of_five_fates" in invs and not "bane" in casting[-1].spells:
			casting[-1].spells.append("bane")
			casting[-1].bonus_spells = casting[-1].bonus_spells + ["bane"]
			casting[-1].thief = ["bane"]
	# Pact of the Tome: the Book of Shadows holds three cantrips from any class (Charisma); with Book of Ancient
	# Secrets, rituals from any class too, cast only as rituals, up to half the warlock level (rounded up).
	if st.pact_boon == "tome":
		var wm: int = mods.cha
		var tome_c: Array = ch.get("spells", {}).get("tome", []).filter(func(x): return Data.spells.has(x) and int(Data.spell(x).get("level", 0)) == 0).slice(0, 3)
		var tome_r: Array = []
		if "book_of_ancient_secrets" in invs:
			tome_r = ch.get("spells", {}).get("tome_rituals", []).filter(func(x): return Data.spells.has(x) and bool(Data.spell(x).get("ritual", false)))
		casting.append({"class": "tome", "name": "Book of Shadows", "ability": "cha", "mod": wm, "dc": 8 + pb + wm + int(mm.spell_dc_warlock) + int(mm.get("spell_dc", 0)),
			"attack": pb + wm + int(mm.spell_attack), "spells": tome_c, "bonus_spells": [], "pact": false,
			"max_level": ceili(int(cl.get("warlock", 0)) / 2.0), "counts": {}, "rituals": tome_r})
	# Invocations that cast a spell at will: Armor of Shadows (Mage Armor), Chains of Carceri (Hold Monster).
	var at_will: Array = []
	if "armor_of_shadows" in invs: at_will.append("mage_armor")
	if "fiendish_vigor" in invs: at_will.append("false_life")
	if "misty_visions" in invs: at_will.append("silent_image")
	if "beast_speech" in invs: at_will.append("speak_with_animals")
	if "mask_of_many_faces" in invs: at_will.append("disguise_self")
	if "eldritch_sight" in invs: at_will.append("detect_magic")
	if "chains_of_carceri" in invs: at_will.append("hold_monster")
	if not at_will.is_empty():
		casting.append({"class": "invocation", "name": "Eldritch Invocations", "ability": "cha", "mod": mods.cha, "dc": 8 + pb + mods.cha + int(mm.spell_dc_warlock) + int(mm.get("spell_dc", 0)),
			"attack": pb + mods.cha + int(mm.spell_attack), "spells": [], "at_will": at_will, "bonus_spells": [], "pact": false, "max_level": 0, "counts": {}})
	# Consult the Spirits (Ancestral Guardian 10th): Augury or Clairvoyance with no slot and no components, WIS,
	# once per short rest between them (resource consult_the_spirits; CombatEngine makes it free).
	if feats_set.has("consult_the_spirits"):
		casting.append({"class": "consult", "name": "Consult the Spirits", "ability": "wis", "mod": mods.wis, "dc": 8 + pb + mods.wis,
			"attack": pb + mods.wis, "spells": ["augury", "clairvoyance"], "bonus_spells": ["augury", "clairvoyance"], "pact": false,
			"max_level": 3, "counts": {}})
	# Racial spells: a high elf's chosen wizard cantrip (INT), and the innate magic of drow, tieflings, genasi,
	# forest gnomes, aasimar, firbolg and yuan-ti (race_spells). Leveled ones are cast without a slot, once per
	# rest (resources "innate_<id>", below), at the slot level the trait names.
	var rsp: Dictionary = race_spells(ch)
	var chosen_rc: Array = []
	if sub_race.get("bonus_cantrip", "") != "" and ch.get("spells", {}).has("race"):
		chosen_rc = ch.spells.race.filter(func(x): return Data.spells.has(x))
	if not chosen_rc.is_empty() or not rsp.spells.is_empty() or not rsp.at_will.is_empty():
		var rab: String = "int" if not chosen_rc.is_empty() and rsp.spells.is_empty() and rsp.at_will.is_empty() else str(rsp.ability)
		var rm: int = int(mods.get(rab, 0))
		casting.append({"class": "race", "name": race.get("name", "Race"), "ability": rab, "mod": rm,
			"dc": 8 + pb + rm, "attack": pb + rm, "spells": chosen_rc + rsp.spells.filter(func(x): return not x in chosen_rc),
			"at_will": rsp.at_will, "innate_slot": rsp.slots, "target_name": rsp.target_name,
			"bonus_spells": rsp.spells + rsp.at_will, "pact": false, "max_level": 0, "counts": {}})
	# Feats that grant spells (SPELL_FEATS): each is its own entry with its own ability. Leveled spells are cast free
	# once per long rest (resources "innate_<id>", below), at their lowest level; some feats also allow spell slots.
	var fsp: Array = feat_spells(ch)
	for f in fsp:
		if (f.cantrips as Array).is_empty() and (f.spells as Array).is_empty() and (f.rituals as Array).is_empty():
			continue
		var fm: int = int(mods.get(str(f.ability), 0))
		var inn := {}
		for sid in f.spells:
			inn[sid] = int(Data.spell(sid).get("level", 1))
		casting.append({"class": "feat_" + str(f.feat), "feat": str(f.feat), "name": str(f.name), "ability": str(f.ability), "mod": fm,
			"dc": 8 + pb + fm, "attack": pb + fm + int(mm.spell_attack), "spells": f.cantrips + f.spells, "innate_slot": inn, "slot_cast": bool(f.slots),
			"bonus_spells": f.cantrips + f.spells, "rituals": f.rituals, "pact": false,
			"max_level": maxi(1, ceili(total_level(ch) / 2.0)) if not (f.rituals as Array).is_empty() else 0, "counts": {}})
	# Star Map (Circle of Stars 2nd): Guiding Bolt without a slot, proficiency bonus times per long rest
	# (resource "innate_guiding_bolt"). The druid entry has it prepared for slots too.
	if feats_set.has("star_map"):
		var sm: int = mods.wis
		casting.append({"class": "feat_star_map", "feat": "star_map", "name": "Star Map", "ability": "wis", "mod": sm,
			"dc": 8 + pb + sm, "attack": pb + sm + int(mm.spell_attack), "spells": ["guiding_bolt"], "innate_slot": {"guiding_bolt": 1},
			"slot_cast": false, "bonus_spells": ["guiding_bolt"], "rituals": [], "pact": false, "max_level": 0, "counts": {},
			"free_text": "free %d times per long rest" % pb})
	# Telekinetic Master (Psi Warrior 18th): Telekinesis without a slot or components, INT, once per long rest
	# (resource "innate_telekinesis"). While concentrating on it, a bonus-action weapon attack (CombatEngine).
	if feats_set.has("telekinetic_master"):
		var tm: int = mods.int
		casting.append({"class": "feat_telekinetic_master", "feat": "telekinetic_master", "name": "Telekinetic Master", "ability": "int", "mod": tm,
			"dc": 8 + pb + tm, "attack": pb + tm + int(mm.spell_attack), "spells": ["telekinesis"], "innate_slot": {"telekinesis": 5},
			"slot_cast": false, "bonus_spells": ["telekinesis"], "rituals": [], "pact": false, "max_level": 0, "counts": {},
			"free_text": "free once per long rest"})
	# Mystic Arcanum (warlock 11th, 13th, 15th, 17th): one 6th-, 7th-, 8th- and 9th-level warlock spell picked on the
	# sheet, each cast once per long rest without a slot (resources "innate_<id>").
	var arcana: Array = mystic_arcana(ch)
	if not arcana.is_empty():
		var am: int = mods.cha
		var ainn := {}
		for sid in arcana:
			ainn[sid] = int(Data.spell(sid).get("level", 6))
		casting.append({"class": "feat_mystic_arcanum", "feat": "mystic_arcanum", "name": "Mystic Arcanum", "ability": "cha", "mod": am,
			"dc": 8 + pb + am + int(mm.spell_dc_warlock) + int(mm.get("spell_dc", 0)), "attack": pb + am + int(mm.spell_attack), "spells": arcana, "innate_slot": ainn,
			"slot_cast": false, "bonus_spells": arcana, "rituals": [], "pact": false, "max_level": 0, "counts": {},
			"free_text": "each once per long rest, no slot"})
	# Grasping Tentacles (Fathomless 10th): Evard's Black Tentacles always prepared, once per long rest without a slot
	# (resource "innate_evards_black_tentacles"), and with warlock slots as well.
	if feats_set.has("grasping_tentacles") and Data.spells.has("evards_black_tentacles"):
		var gm: int = mods.cha
		casting.append({"class": "feat_grasping_tentacles", "feat": "grasping_tentacles", "name": "Grasping Tentacles", "ability": "cha", "mod": gm,
			"dc": 8 + pb + gm + int(mm.spell_dc_warlock) + int(mm.get("spell_dc", 0)), "attack": pb + gm + int(mm.spell_attack), "spells": ["evards_black_tentacles"],
			"innate_slot": {"evards_black_tentacles": 4}, "slot_cast": true, "bonus_spells": ["evards_black_tentacles"], "rituals": [], "pact": false,
			"max_level": 0, "counts": {}, "free_text": "free once per long rest, then warlock slots"})
	# Thousand Forms (Circle of the Moon 14th): Alter Self at will.
	if feats_set.has("thousand_forms") and Data.spells.has("alter_self"):
		casting.append({"class": "thousand_forms", "name": "Thousand Forms", "ability": "wis", "mod": mods.wis, "dc": 8 + pb + mods.wis,
			"attack": pb + mods.wis + int(mm.spell_attack), "spells": [], "at_will": ["alter_self"], "bonus_spells": [], "pact": false, "max_level": 0, "counts": {}})
	# Shadow Arts (Way of Shadow 3rd): Darkness, Darkvision, Pass without Trace or Silence for 2 ki each, without
	# material components, and the Minor Illusion cantrip. "ki": the cost of each leveled spell (CombatEngine).
	if feats_set.has("shadow_arts"):
		casting.append({"class": "shadow_arts", "name": "Shadow Arts", "ability": "wis", "mod": mods.wis, "dc": 8 + pb + mods.wis,
			"attack": pb + mods.wis + int(mm.spell_attack), "spells": ["minor_illusion", "darkness", "darkvision", "pass_without_trace", "silence"].filter(func(x): return Data.spells.has(x)),
			"bonus_spells": [], "pact": false, "max_level": 2, "counts": {}, "ki": 2, "ki_max_level": 2, "free_text": "2 ki each"})
	# Searing Arc Strike (Way of the Sun Soul 6th): Burning Hands as a bonus action right after the Attack action, for
	# 2 ki, plus 1 ki per level above 1st; no more ki in all than half the monk level.
	if feats_set.has("searing_arc_strike") and Data.spells.has("burning_hands"):
		casting.append({"class": "searing_arc_strike", "name": "Searing Arc Strike", "ability": "wis", "mod": mods.wis, "dc": 8 + pb + mods.wis,
			"attack": pb + mods.wis + int(mm.spell_attack), "spells": ["burning_hands"], "bonus_spells": [], "pact": false,
			"max_level": 1, "counts": {}, "ki": 2, "ki_max_level": maxi(1, int(cl.get("monk", 6)) / 2 - 1), "after_attack": true, "free_text": "2 ki, +1 per level"})
	st.casting = casting

	# --- scaling values used by the combat engine
	var v: Dictionary = {}
	var barb: int = cl.get("barbarian", 0)
	var monk: int = cl.get("monk", 0)
	var rogue: int = cl.get("rogue", 0)
	var bard: int = cl.get("bard", 0)
	var fighter: int = cl.get("fighter", 0)
	v.attacks = 1
	if feats_set.has("extra_attack"): v.attacks = 2
	if feats_set.has("extra_attack_2"): v.attacks = 3
	if feats_set.has("extra_attack_3"): v.attacks = 4
	if cl.get("warlock", 0) >= 5 and "thirsting_blade" in ch.get("invocations", []) and st.pact_boon == "blade": v.attacks = maxi(v.attacks, 2)
	v.crit_range = 18 if feats_set.has("superior_critical") else (19 if feats_set.has("improved_critical") else 20)
	v.rage_damage = 2 if barb < 9 else (3 if barb < 16 else 4)
	v.brutal_dice = 0 if barb < 9 else (1 if barb < 13 else (2 if barb < 17 else 3))
	v.martial_die = 4 if monk < 5 else (6 if monk < 11 else (8 if monk < 17 else 10))
	v.sneak_dice = ceili(rogue / 2.0)
	v.bardic_die = 6 if bard < 5 else (8 if bard < 10 else (10 if bard < 15 else 12))
	v.superiority_die = 8 if fighter < 10 else (10 if fighter < 18 else 12)
	v.divine_strike_dice = 2 if cl.get("cleric", 0) >= 14 else 1
	v.cd_dc_wis = 8 + pb + mods.wis
	v.cd_dc_cha = 8 + pb + mods.cha
	v.ki_dc = 8 + pb + mods.wis + int(mm.get("ki_dc", 0))
	v.int_dc = 8 + pb + mods.int
	v.maneuver_dc = 8 + pb + maxi(mods.str, mods.dex)
	v.breath_dc = 8 + pb + mods.con
	v.breath_dice = "%dd6" % (2 if lvl < 6 else (3 if lvl < 11 else (4 if lvl < 16 else 5)))
	# Psionic Energy die (Psi Warrior / Soulknife): d6, d8 at 5th, d10 at 11th, d12 at 17th level of that class.
	var psi_lv: int = maxi(cl.get("fighter", 0) if subs.get("fighter", "") == "psi_warrior" else 0, rogue if subs.get("rogue", "") == "soulknife" else 0)
	v.psi_die = 6 if psi_lv < 5 else (8 if psi_lv < 11 else (10 if psi_lv < 17 else 12))
	# Storm Aura (Storm Herald): damage / temp HP by barbarian level (2, 3 at 5th, 4 at 10th, 5 at 15th, 6 at 20th).
	v.storm_aura = 2 + int(barb / 5)
	v.storm_aura_dice = 1 + (1 if barb >= 10 else 0) + (1 if barb >= 15 else 0) + (1 if barb >= 20 else 0)   # the sea aura's lightning d6s
	v.spirit_shield = 2 if barb < 10 else (3 if barb < 14 else 4)
	v.cha_dc = 8 + pb + mods.cha
	v.wis_dc = 8 + pb + mods.wis
	v.con_dc = 8 + pb + mods.con
	v.str_dc = 8 + pb + mods.str
	st.vals = v

	# --- limited-use resources
	var res: Dictionary = {}
	var add_res = func(id: String, name: String, mx: int, reset: String) -> void:
		if mx > 0:
			res[id] = {"name": name, "max": mx, "reset": reset}
	if feats_set.has("rage"): add_res.call("rage", "Rage", [2, 2, 3, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 6, 6, 6, 99][barb - 1], "long")
	if feats_set.has("bardic_inspiration"): add_res.call("bardic_inspiration", "Bardic Inspiration", maxi(1, mods.cha), "short" if bard >= 5 else "long")
	var cd_uses = 0
	var cleric: int = cl.get("cleric", 0)
	if cleric >= 2: cd_uses = 1 if cleric < 6 else (2 if cleric < 18 else 3)
	if cl.get("paladin", 0) >= 3: cd_uses = maxi(cd_uses, 1)
	add_res.call("channel_divinity", "Channel Divinity", cd_uses, "short")
	# Harness Divine Power (TCoE): once per long rest; twice from cleric 6th / paladin 7th, three times from cleric 18th / paladin 15th.
	if feats_set.has("harness_divine_power"):
		var pal: int = cl.get("paladin", 0)
		var hdp: int = maxi(0 if cleric < 2 else (1 if cleric < 6 else (2 if cleric < 18 else 3)), 0 if pal < 3 else (1 if pal < 7 else (2 if pal < 15 else 3)))
		add_res.call("harness_divine_power", "Harness Divine Power", hdp, "long")
	# Archdruid (druid 20th): unlimited Wild Shape.
	if feats_set.has("wild_shape"): add_res.call("wild_shape", "Wild Shape", 99 if feats_set.has("archdruid") else 2, "short")
	if feats_set.has("second_wind"): add_res.call("second_wind", "Second Wind", 1, "short")
	if feats_set.has("action_surge"): add_res.call("action_surge", "Action Surge", 2 if fighter >= 17 else 1, "short")
	if feats_set.has("indomitable"): add_res.call("indomitable", "Indomitable", 1 if fighter < 13 else (2 if fighter < 17 else 3), "long")
	if feats_set.has("combat_superiority"): add_res.call("superiority", "Superiority Dice", 4 if fighter < 7 else (5 if fighter < 15 else 6), "short")
	if feats_set.has("ki"): add_res.call("ki", "Ki", monk, "short")
	if feats_set.has("lay_on_hands"): add_res.call("lay_on_hands", "Lay on Hands", 5 * cl.get("paladin", 0), "long")
	# Paladin features with their own uses.
	if feats_set.has("divine_sense"): add_res.call("divine_sense", "Divine Sense", 1 + mods.cha, "long")
	if feats_set.has("cleansing_touch"): add_res.call("cleansing_touch", "Cleansing Touch", maxi(1, mods.cha), "long")
	if feats_set.has("glorious_defense"): add_res.call("glorious_defense", "Glorious Defense", maxi(1, mods.cha), "long")
	for once_id in ["holy_nimbus", "undying_sentinel", "elder_champion", "avenging_angel", "invincible_conqueror", "living_legend"]:
		if feats_set.has(once_id): add_res.call(once_id, Data.feature(once_id).get("name", once_id), 1, "long")
	if feats_set.has("font_of_magic"): add_res.call("sorcery_points", "Sorcery Points", cl.get("sorcerer", 0), "long")
	if feats_set.has("warding_flare"): add_res.call("warding_flare", "Warding Flare", maxi(1, mods.wis), "long")
	if feats_set.has("war_priest"): add_res.call("war_priest", "War Priest", maxi(1, mods.wis), "long")
	if feats_set.has("wrath_of_the_storm"): add_res.call("wrath_of_the_storm", "Wrath of the Storm", maxi(1, mods.wis), "long")
	if feats_set.has("emboldening_bond"): add_res.call("emboldening_bond", "Emboldening Bond", pb, "long")
	if feats_set.has("divine_intervention"): add_res.call("divine_intervention", "Divine Intervention", 1, "long")
	if feats_set.has("corona_of_light"): add_res.call("corona_of_light", "Corona of Light", 1, "long")
	if feats_set.has("eyes_of_night"): add_res.call("eyes_of_night", "Eyes of Night", 1, "long")
	if feats_set.has("steps_of_night"): add_res.call("steps_of_night", "Steps of Night", pb, "long")
	if feats_set.has("eyes_of_the_grave"): add_res.call("eyes_of_the_grave", "Eyes of the Grave", maxi(1, mods.wis), "long")
	if feats_set.has("sentinel_at_deaths_door"): add_res.call("sentinel_at_deaths_door", "Sentinel at Death's Door", maxi(1, mods.wis), "long")
	if feats_set.has("embodiment_of_the_law"): add_res.call("embodiment_of_the_law", "Embodiment of the Law", maxi(1, mods.wis), "long")
	if feats_set.has("flash_of_genius"): add_res.call("flash_of_genius", "Flash of Genius", maxi(1, mods.int), "long")
	if feats_set.has("arcane_jolt"): add_res.call("arcane_jolt", "Arcane Jolt", maxi(1, mods.int), "long")
	if feats_set.has("momentary_stasis"): add_res.call("momentary_stasis", "Momentary Stasis", maxi(1, mods.int), "long")
	if feats_set.has("chronal_shift"): add_res.call("chronal_shift", "Chronal Shift", 2, "long")
	if feats_set.has("awakened_spellbook"): add_res.call("awakened_ritual", "Quick Ritual (Awakened Spellbook)", 1, "long")
	if "thief_of_five_fates" in invs: add_res.call("thief_of_five_fates", "Thief of Five Fates (Bane)", 1, "long")
	if feats_set.has("bladesong"): add_res.call("bladesong", "Bladesong", pb, "long")
	if feats_set.has("fighting_spirit"): add_res.call("fighting_spirit", "Fighting Spirit", 3, "long")
	if feats_set.has("hexblades_curse"): add_res.call("hexblades_curse", "Hexblade's Curse", 1, "short")
	if feats_set.has("healing_light"): add_res.call("healing_light", "Healing Light (d6)", 1 + cl.get("warlock", 0), "long")
	if feats_set.has("fey_presence"): add_res.call("fey_presence", "Fey Presence", 1, "short")
	if feats_set.has("eldritch_cannon"): add_res.call("eldritch_cannon", "Eldritch Cannon", 1, "long")
	if feats_set.has("arcane_recovery"): add_res.call("arcane_recovery", "Arcane Recovery", 1, "long")
	if feats_set.has("favored_by_the_gods"): add_res.call("favored_by_the_gods", "Favored by the Gods", 1, "short")
	# Pact of the Talisman and its invocations; Gift of the Protectors.
	if st.pact_boon == "talisman": add_res.call("talisman", "Talisman (d4 on a failed check)", pb, "long")
	if "protection_of_the_talisman" in invs: add_res.call("talisman_protection", "Protection of the Talisman", pb, "long")
	if "bond_of_the_talisman" in invs: add_res.call("bond_of_the_talisman", "Bond of the Talisman", pb, "long")
	if "gift_of_the_protectors" in invs: add_res.call("gift_of_the_protectors", "Gift of the Protectors", 1, "long")
	if feats_set.has("armor_model") and ch.get("choices", {}).get("armor_model", "guardian") == "guardian":
		add_res.call("defensive_field", "Defensive Field", pb, "long")
	# Subclass features with their own uses: [feature, name, uses, reset].
	var con_m: int = maxi(1, mods.con)
	for row in [["wholeness_of_body", "Wholeness of Body", 1, "long"], ["stroke_of_luck", "Stroke of Luck", 1, "short"],
			["master_duelist", "Master Duelist", 1, "short"], ["tides_of_chaos", "Tides of Chaos", 1, "long"],
			["zealous_presence", "Zealous Presence", 1, "long"], ["giants_might", "Giant's Might", pb, "long"],
			["warding_maneuver", "Warding Maneuver", con_m, "long"], ["unwavering_mark", "Unwavering Strike", maxi(1, mods.str), "long"],
			["rend_mind", "Rend Mind", 1, "long"], ["wails_from_the_grave", "Wails from the Grave", pb, "long"],
			["unearthly_recovery", "Unearthly Recovery", 1, "long"], ["strength_of_the_grave", "Strength of the Grave", 1, "long"],
			["warping_implosion", "Warping Implosion", 1, "long"], ["restore_balance", "Restore Balance", pb, "long"],
			["dark_ones_own_luck", "Dark One's Own Luck", 1, "short"], ["misty_escape", "Misty Escape", 1, "short"],
			["entropic_ward", "Entropic Ward", 1, "short"], ["hurl_through_hell", "Hurl Through Hell", 1, "long"],
			["searing_vengeance", "Searing Vengeance", 1, "long"], ["defy_death", "Defy Death", 1, "long"],
			["indestructible_life", "Indestructible Life", 1, "short"], ["illusory_self", "Illusory Self", 1, "short"],
			["benign_transposition", "Benign Transposition", 1, "long"], ["violent_attraction", "Violent Attraction", pb, "long"],
			["elemental_gift", "Elemental Gift (flight)", pb, "long"], ["cosmic_omen", "Cosmic Omen", pb, "long"],
			["spirit_totem", "Spirit Totem", 1, "short"], ["tentacle_of_the_deeps", "Tentacle of the Deeps", pb, "long"],
			["power_surge", "Power Surge", maxi(1, mods.int), "long"],
			["fey_reinforcements", "Fey Reinforcements", 1, "long"],
			["misty_wanderer", "Misty Wanderer", maxi(1, mods.wis), "long"], ["swarming_dispersal", "Swarming Dispersal", pb, "long"],
			["writhing_tide", "Writhing Tide", pb, "long"], ["natural_recovery", "Natural Recovery", 1, "long"],
			["mantle_of_majesty", "Mantle of Majesty", 1, "long"], ["favored_foe", "Favored Foe", pb, "long"],
			["tireless", "Tireless", pb, "long"]]:
		if feats_set.has(row[0]):
			add_res.call(row[0], row[1], int(row[2]), row[3])
	# Fighter archetypes (2026-12 audit): Echo Knight, Rune Knight, Samurai, Psi Warrior.
	# Druid circles and monastic traditions (2026-12 audit).
	if feats_set.has("fungal_infestation"): add_res.call("fungal_infestation", "Fungal Infestation", maxi(1, mods.wis), "long")
	if feats_set.has("faithful_summons"): add_res.call("faithful_summons", "Faithful Summons", 1, "long")
	if feats_set.has("cauterizing_flames"): add_res.call("cauterizing_flames", "Cauterizing Flames", pb, "long")
	if feats_set.has("blazing_revival"): add_res.call("blazing_revival", "Blazing Revival", 1, "long")
	if feats_set.has("hand_of_ultimate_mercy"): add_res.call("hand_of_ultimate_mercy", "Hand of Ultimate Mercy", 1, "long")
	# Warlock patrons and the warlock's own features (2026-12 audit).
	for sid in mystic_arcana(ch):
		add_res.call("innate_" + sid, "%s (Mystic Arcanum)" % str(Data.spell(sid).get("name", sid)), 1, "long")
	if feats_set.has("grasping_tentacles"): add_res.call("innate_evards_black_tentacles", "Evard's Black Tentacles (Grasping Tentacles, free)", 1, "long")
	for row in [["eldritch_master", "Eldritch Master", 1, "long"], ["dark_delirium", "Dark Delirium", 1, "short"],
			["accursed_specter", "Accursed Specter", 1, "long"], ["limited_wish", "Limited Wish", 1, "long"],
			["fathomless_plunge", "Fathomless Plunge", 1, "short"], ["genies_vessel", "Bottled Respite", 1, "long"]]:
		if feats_set.has(row[0]):
			add_res.call(row[0], row[1], int(row[2]), row[3])
	var con1: int = maxi(1, mods.con)
	if feats_set.has("unleash_incarnation"): add_res.call("unleash_incarnation", "Unleash Incarnation", con1, "long")
	if feats_set.has("shadow_martyr"): add_res.call("shadow_martyr", "Shadow Martyr", 1, "short")
	if feats_set.has("reclaim_potential"): add_res.call("reclaim_potential", "Reclaim Potential", con1, "long")
	for rk in runes_known(feats_set, ch.get("choices", {})):
		add_res.call("rune_" + rk, RUNES[rk], 2 if feats_set.has("master_of_runes") else 1, "short")
	if feats_set.has("runic_shield"): add_res.call("runic_shield", "Runic Shield", pb, "long")
	if feats_set.has("strength_before_death"): add_res.call("strength_before_death", "Strength before Death", 1, "long")
	if feats_set.has("telekinetic_adept"): add_res.call("psi_leap", "Psi-Powered Leap", 1, "short")
	if feats_set.has("bulwark_of_force"): add_res.call("bulwark_of_force", "Bulwark of Force", 1, "long")
	if feats_set.has("telekinetic_master"): add_res.call("innate_telekinesis", "Telekinesis (Telekinetic Master, 1/day)", 1, "long")
	if feats_set.has("ghost_walk"): add_res.call("ghost_walk", "Ghost Walk", 1, "long")
	if feats_set.has("ethereal_step"): add_res.call("ethereal_step", "Ethereal Step", 1, "short")
	if feats_set.has("spell_thief"): add_res.call("spell_thief", "Spell Thief", 1, "long")
	# Barbarian and bard (2026-12 audit).
	for row in [["consult_the_spirits", "Consult the Spirits", 1, "short"], ["infectious_fury", "Infectious Fury", pb, "long"],
			["call_the_hunt", "Call the Hunt", pb, "long"], ["magic_awareness", "Magic Awareness", pb, "long"],
			["bolstering_magic", "Bolstering Magic", pb, "long"], ["enthralling_performance", "Enthralling Performance", 1, "short"],
			["unbreakable_majesty", "Unbreakable Majesty", 1, "short"], ["words_of_terror", "Words of Terror", 1, "short"],
			["mantle_of_whispers", "Mantle of Whispers", 1, "short"], ["shadow_lore", "Shadow Lore", 1, "long"],
			["universal_speech", "Universal Speech", 1, "long"], ["infectious_inspiration", "Infectious Inspiration", maxi(1, mods.cha), "long"],
			["performance_of_creation", "Performance of Creation", 1, "long"], ["animating_performance", "Animating Performance", 1, "long"]]:
		if feats_set.has(row[0]):
			add_res.call(row[0], row[1], int(row[2]), row[3])
	# Artificer and sorcerer (2026-12 audit).
	for row in [["trance_of_order", "Trance of Order", 1, "long"], ["clockwork_cavalcade", "Clockwork Cavalcade", 1, "long"],
			["restorative_reagents", "Lesser Restoration (Restorative Reagents)", maxi(1, mods.int), "long"], ["spell_storing_item", "Spell-Storing Item", 1, "long"]]:
		if feats_set.has(row[0]):
			add_res.call(row[0], row[1], int(row[2]), row[3])
	if feats_set.has("perfected_armor") and ch.get("choices", {}).get("armor_model", "guardian") == "guardian":
		add_res.call("perfected_armor", "Perfected Armor (Guardian pull)", pb, "long")
	# Wizard (2026-12 audit).
	if feats_set.has("signature_spells"):
		add_res.call("signature_1", "Signature Spell (first)", 1, "short")
		add_res.call("signature_2", "Signature Spell (second)", 1, "short")
	if feats_set.has("the_third_eye"): add_res.call("the_third_eye", "The Third Eye", 1, "short")
	if feats_set.has("shapechanger"): add_res.call("shapechanger", "Shapechanger (free Polymorph)", 1, "short")
	if feats_set.has("master_transmuter"): add_res.call("master_transmuter", "Master Transmuter", 1, "long")
	if feats_set.has("manifest_mind"):
		add_res.call("manifest_mind", "Manifest Mind (free)", 1, "long")
		add_res.call("mind_cast", "Spells cast through the Manifest Mind", pb, "long")
	if feats_set.has("one_with_the_word"): add_res.call("one_with_the_word", "One with the Word", 1, "long")
	if feats_set.has("arcane_abeyance"): add_res.call("arcane_abeyance", "Arcane Abeyance", 1, "short")
	if feats_set.has("event_horizon"): add_res.call("event_horizon", "Event Horizon (free)", 1, "long")
	# Psionic Power (Psi Warrior, Soulknife): Psionic Energy dice, twice the proficiency bonus.
	if feats_set.has("psionic_power") or feats_set.has("psionic_power_soulknife"):
		add_res.call("psi_dice", "Psionic Energy Dice", 2 * pb, "long")
	# The Lucky feat's three Luck Points, and the one a Luck Blade lends (reroll once a day, used like the feat).
	var luck_pts: int = (3 if "lucky" in feat_list else 0) + (1 if "luck_blade" in mm.tags else 0)
	if luck_pts > 0: add_res.call("lucky", "Luck Points", luck_pts, "long")
	if tags.has("relentless_endurance"): add_res.call("relentless_endurance", "Relentless Endurance", 1, "long")
	if tags.has("breath_weapon"): add_res.call("breath_weapon", "Breath Weapon", 1, "short")
	if tags.has("healing_hands"): add_res.call("healing_hands", "Healing Hands", 1, "long")
	if tags.has("stones_endurance"): add_res.call("stones_endurance", "Stone's Endurance", 1, "short")
	if tags.has("fury_of_the_small"): add_res.call("fury_of_the_small", "Fury of the Small", 1, "short")
	if tags.has("hidden_step"): add_res.call("hidden_step", "Hidden Step", 1, "short")
	if tags.has("fey_step"): add_res.call("fey_step", "Fey Step", 1, "short")
	if tags.has("radiant_soul") and lvl >= 3: add_res.call("radiant_soul", "Celestial Revelation", 1, "long")
	if tags.has("hungry_jaws"): add_res.call("hungry_jaws", "Hungry Jaws", 1, "short")
	if tags.has("grovel"): add_res.call("grovel", "Grovel, Cower, and Beg", 1, "short")
	for k in rsp.per:
		add_res.call("innate_" + k, "%s (%s)" % [str(Data.spell(k).get("name", k)), "racial, 1/short rest" if rsp.per[k] == "short" else "racial, 1/day"], 1, str(rsp.per[k]))
	for f in fsp:
		for k in f.spells:
			if res.has("innate_" + k):
				res["innate_" + k].max = int(res["innate_" + k].max) + 1   # the same spell from a race and a feat
			else:
				add_res.call("innate_" + k, "%s (%s, 1/day)" % [str(Data.spell(k).get("name", k)), str(f.name)], 1, "long")
	if feats_set.has("star_map"):
		if res.has("innate_guiding_bolt"):
			res.innate_guiding_bolt.max = int(res.innate_guiding_bolt.max) + pb
		else:
			add_res.call("innate_guiding_bolt", "Guiding Bolt (Star Map, free)", pb, "long")
	st.resources = res

	# --- attacks
	st.weapons = build_weapon_attacks(ch, st)
	# --- carrying (PHB p.176): what the inventory weighs against Strength × 15, scaled by size.
	st.load_lb = Inventory.carried_lb(ch) if ch.get("inventory", null) is Array else 0.0
	st.carry_mult = Inventory.size_mult(str(race.get("size", "medium")), tags)
	# Aspect of the Beast (Totem Warrior 6th, bear): carrying capacity doubles.
	if feats_set.has("aspect_of_the_beast") and feats_set.has("totem_spirit_bear"):
		st.carry_mult *= 2.0
	st.capacity = int(int(scores.str) * 15 * st.carry_mult)
	st.fighting_styles = styles
	st.maneuvers = ch.get("maneuvers", [])
	st.metamagic = ch.get("metamagic", [])
	st.invocations = invs
	st.infusions = ch.get("infusions", [])
	st.choices = ch.get("choices", {})
	return st

static func is_proficient_weapon(w: Dictionary, profs: Array) -> bool:
	return w.category in profs or w.id in profs

## Weapons a monk may dedicate (TCoE p.49): simple or martial, without the heavy or special property.
static func dedicatable_weapons() -> Array:
	var out: Array = []
	for w in Data.items.values():
		if str(w.get("kind", "")) == "weapon" and str(w.get("category", "")) in ["simple", "martial"] and not "heavy" in w.get("props", []) \
				and not "special" in w.get("props", []) and not str(w.id) in ["lance", "net"] and not w.has("base") and not bool(w.get("firearm", false)):
			out.append(str(w.id))
	out.sort()
	return out

## The monk's dedicated weapon (sheet choices.dedicated_weapon), if it may be dedicated and the monk is proficient
## with it; "" otherwise.
static func dedicated_weapon(ch: Dictionary, st: Dictionary) -> String:
	var w := str(ch.get("choices", {}).get("dedicated_weapon", "")) if ch.get("choices", null) is Dictionary else ""
	if w == "" or not w in dedicatable_weapons():
		return ""
	return w if is_proficient_weapon(Data.item(w), st.get("weapon_prof", [])) else ""

static func is_monk_weapon(w: Dictionary) -> bool:
	if w.id == "shortsword":
		return true
	return w.category == "simple" and w.melee and not "heavy" in w.props and not "two_handed" in w.props

## Divine Domain skills picked on the sheet (ch.choices): Knowledge (two of Arcana, History, Nature, Religion,
## with expertise), Peace (Insight, Performance or Persuasion), Order (Intimidation or Persuasion).
## Returns {"prof": [...], "exp": [...]}.
const KNOWLEDGE_SKILLS := ["arcana", "history", "nature", "religion"]
static func domain_skills(ch: Dictionary) -> Dictionary:
	var out := {"prof": [], "exp": []}
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	for c in ch.get("classes", []):
		if str(c.get("id", "")) != "cleric" or int(c.get("level", 0)) < 1:
			continue
		match str(c.get("subclass", "")):
			"knowledge":
				for k in [["knowledge_skill_a", "arcana"], ["knowledge_skill_b", "history"]]:
					var sk := str(chs.get(k[0], k[1]))
					if not sk in KNOWLEDGE_SKILLS:
						sk = k[1]
					if not sk in out.prof:
						out.prof.append(sk)
						out.exp.append(sk)
			"peace":
				var p := str(chs.get("peace_skill", "persuasion"))
				out.prof.append(p if p in ["insight", "performance", "persuasion"] else "persuasion")
			"order":
				var o := str(chs.get("order_skill", "persuasion"))
				out.prof.append(o if o in ["intimidation", "persuasion"] else "persuasion")
	# Training in War and Song (Bladesinging 2nd): Performance.
	for c in ch.get("classes", []):
		if str(c.get("id", "")) == "wizard" and str(c.get("subclass", "")) == "bladesinging" and int(c.get("level", 0)) >= 2 and not "performance" in out.prof:
			out.prof.append("performance")
	# Beguiling Influence (invocation): Deception and Persuasion.
	if "beguiling_influence" in ch.get("invocations", []) and class_level(ch, "warlock") >= 2:
		for sk in ["deception", "persuasion"]:
			if not sk in out.prof:
				out.prof.append(sk)
	return out

## One-handed melee weapons a Bladesinger may train with (TCoE p.76): simple or martial, melee, not two-handed.
static func bladesinger_weapons() -> Array:
	var out: Array = []
	for w in Data.items.values():
		if str(w.get("kind", "")) == "weapon" and w.get("melee", false) and not "two_handed" in w.get("props", []) and str(w.get("category", "")) in ["simple", "martial"] and not w.has("base"):
			out.append(str(w.id))
	out.sort()
	return out

## Beasts Faithful Summons (Shepherd 14th) can call: challenge rating 2 or lower, able to move on land; the
## strongest first.
static func faithful_beasts() -> Array:
	var rows: Array = []
	for m in Data.monsters.values():
		if str(m.get("type", "")) == "beast" and float(m.get("cr", 0)) <= 2.0 and float(m.get("cr", 0)) >= 0.25 and int(m.get("speed", 30)) >= 20 and not str(m.get("id", "")).begins_with("swarm"):
			rows.append(m)
	rows.sort_custom(func(a, b):
		if float(a.cr) != float(b.cr):
			return float(a.cr) > float(b.cr)
		if int(a.get("hp", 0)) != int(b.get("hp", 0)):
			return int(a.get("hp", 0)) > int(b.get("hp", 0))
		return str(a.name) < str(b.name))
	return rows.map(func(m): return str(m.id))

## The beast on the sheet for Faithful Summons (choices.faithful_beast), or the strongest one.
static func faithful_beast(choices: Dictionary) -> String:
	var all: Array = faithful_beasts()
	var pick := str(choices.get("faithful_beast", ""))
	return pick if pick in all else (str(all[0]) if not all.is_empty() else "")

## Mystic Arcanum (warlock 11th): the warlock spells of `lv` (6-9) it can pick from, by name.
static func arcanum_choices(lv: int) -> Array:
	var out: Array = []
	for sp in Data.spells.values():
		if int(sp.get("level", 0)) == lv and "warlock" in sp.get("classes", []):
			out.append(str(sp.id))
	out.sort_custom(func(a, b): return str(Data.spell(a).name) < str(Data.spell(b).name))
	return out

const ARCANUM_DEFAULT := {6: "circle_of_death", 7: "finger_of_death", 8: "dominate_monster", 9: "power_word_kill"}

## The Mystic Arcanum spells of sheet `ch`: one per level the warlock has reached (6th at 11, 7th at 13, 8th at 15,
## 9th at 17), from choices.arcanum_6..9, else a default.
static func mystic_arcana(ch: Dictionary) -> Array:
	var wl: int = class_level(ch, "warlock")
	var out: Array = []
	for lv in [6, 7, 8, 9]:
		if wl < 11 + 2 * (lv - 6):
			break
		var opts: Array = arcanum_choices(lv)
		if opts.is_empty():
			continue
		var pick := str(ch.get("choices", {}).get("arcanum_%d" % lv, ""))
		if not pick in opts:
			pick = str(ARCANUM_DEFAULT[lv]) if str(ARCANUM_DEFAULT[lv]) in opts else str(opts[0])
		out.append(pick)
	return out

## Weapons a kensei may choose (XGtE p.34): simple or martial, without the heavy or special property; the longbow
## is allowed too. `ranged`: -1 any, 0 melee only, 1 ranged only.
static func kensei_choices(ranged := -1) -> Array:
	var out: Array = []
	for w in Data.items.values():
		if str(w.get("kind", "")) != "weapon" or not str(w.get("category", "")) in ["simple", "martial"] or w.has("base") or str(w.id) in ["lance", "net"]:
			continue
		if ("heavy" in w.get("props", []) or "special" in w.get("props", [])) and str(w.id) != "longbow":
			continue
		if ranged >= 0 and bool(w.get("melee", true)) == (ranged == 1):
			continue
		out.append(str(w.id))
	out.sort()
	return out

## The kensei weapons on the sheet: one melee and one ranged at 3rd level (choices.kensei_melee / kensei_ranged, a
## longsword and a longbow unless others are picked), one more of any kind at 6th, 11th and 17th (kensei_3..5).
static func kensei_weapons(ch: Dictionary) -> Array:
	var lv := 0
	for row in ch.get("classes", []):
		if str(row.get("id", "")) == "monk" and str(row.get("subclass", "")) == "kensei":
			lv = int(row.get("level", 0))
	if lv < 3:
		return []
	var picks: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var out: Array = []
	var m := str(picks.get("kensei_melee", "longsword"))
	out.append(m if m in kensei_choices(0) else "longsword")
	var r := str(picks.get("kensei_ranged", "longbow"))
	out.append(r if r in kensei_choices(1) else "longbow")
	var extra: Array = [[6, "kensei_3"], [11, "kensei_4"], [17, "kensei_5"]]
	for row in extra:
		var x := str(picks.get(row[1], ""))
		if lv >= int(row[0]) and x != "" and x in kensei_choices() and not x in out:
			out.append(x)
	return out

## The Bladesinger's chosen weapon (sheet choices.bladesong_weapon, a rapier unless another is picked).
static func bladesinger_weapon(ch: Dictionary) -> String:
	var w := str(ch.get("choices", {}).get("bladesong_weapon", "rapier")) if ch.get("choices", null) is Dictionary else "rapier"
	return w if w in bladesinger_weapons() else "rapier"

## Racial spells available at the character's level, from races.json `spells` (race and subrace):
## {ability, spells: [ids cast normally or innately], at_will: [ids], per: {id: "long"|"short"} for once-per-rest
## leveled spells, slots: {id: slot level}, target_name: {id: word a target's name must contain}}.
static func race_spells(ch: Dictionary) -> Dictionary:
	var out := {"ability": "cha", "spells": [], "at_will": [], "per": {}, "slots": {}, "target_name": {}}
	var lvl := total_level(ch)
	for src in [Data.race(str(ch.get("race", ""))), Data.subrace(str(ch.get("race", "")), str(ch.get("subrace", "")))]:
		var rs = src.get("spells", null)
		if not rs is Dictionary:
			continue
		out.ability = str(rs.get("ability", out.ability))
		for e in rs.get("list", []):
			var sid := str(e.get("id", ""))
			if not Data.spells.has(sid) or lvl < int(e.get("from", 1)):
				continue
			if bool(e.get("at_will", false)):
				out.at_will.append(sid)
			else:
				out.spells.append(sid)
				if int(Data.spell(sid).get("level", 0)) > 0:
					out.per[sid] = str(e.get("per", "long"))
					out.slots[sid] = int(e.get("slot", Data.spell(sid).get("level", 1)))
			if str(e.get("target_name", "")) != "":
				out.target_name[sid] = str(e.target_name)
	return out

## Martial Training (hobgoblin): the two martial weapons picked on the sheet (ch.choices).
static func race_martial_weapons(ch: Dictionary) -> Array:
	if not _race_tags(ch).has("martial_training"):
		return []
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var out: Array = []
	for k in [["hobgoblin_weapon_a", "longsword"], ["hobgoblin_weapon_b", "longbow"]]:
		var w := str(chs.get(k[0], k[1]))
		if str(Data.item(w).get("category", "")) != "martial":
			w = k[1]
		if not w in out:
			out.append(w)
	return out

## Hunter's Lore (lizardfolk): two of Animal Handling, Nature, Perception, Stealth and Survival, picked on the sheet.
const HUNTERS_LORE_SKILLS := ["animal_handling", "nature", "perception", "stealth", "survival"]
static func race_choice_skills(ch: Dictionary) -> Array:
	if not _race_tags(ch).has("hunters_lore"):
		return []
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var out: Array = []
	for k in [["lore_skill_a", "perception"], ["lore_skill_b", "survival"]]:
		var s := str(chs.get(k[0], k[1]))
		if not s in HUNTERS_LORE_SKILLS:
			s = k[1]
		if not s in out:
			out.append(s)
	return out

static func _race_tags(ch: Dictionary) -> Dictionary:
	var out := {}
	for t in Data.race(str(ch.get("race", ""))).get("traits", []) + Data.subrace(str(ch.get("race", "")), str(ch.get("subrace", ""))).get("traits", []):
		if t.has("tag"):
			out[t.tag] = true
	return out

## Genie patron expanded spells by kind (TCoE p.73): [warlock level, spell].
const GENIE_SPELLS := {
	"all": [[1, "detect_evil_and_good"], [3, "phantasmal_force"], [5, "create_food_and_water"], [7, "phantasmal_killer"], [9, "creation"]],
	"dao": [[1, "sanctuary"], [3, "spike_growth"], [5, "meld_into_stone"], [7, "stone_shape"], [9, "wall_of_stone"]],
	"djinni": [[1, "thunderwave"], [3, "gust_of_wind"], [5, "wind_wall"], [7, "greater_invisibility"], [9, "seeming"]],
	"efreeti": [[1, "burning_hands"], [3, "scorching_ray"], [5, "fireball"], [7, "fire_shield"], [9, "flame_strike"]],
	"marid": [[1, "fog_cloud"], [3, "blur"], [5, "sleet_storm"], [7, "control_water"], [9, "cone_of_cold"]],
}
## Divine Magic (Divine Soul 1st): the affinity spell, learned free.
const DIVINE_AFFINITY := {"good": "cure_wounds", "evil": "inflict_wounds", "law": "bless", "chaos": "bane", "neutrality": "protection_from_evil_and_good"}

## Subclass spells that depend on a choice on the sheet and are learned free: the Divine Soul's affinity.
static func extra_subclass_spells(ch: Dictionary, c: Dictionary) -> Array:
	var out: Array = []
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var sub := str(c.get("subclass", ""))
	# Magical Secrets / Additional Magical Secrets: spells from any class, known as bard spells.
	if str(c.get("id", "")) == "bard":
		out.append_array(magical_secrets(ch))
	if str(c.get("id", "")) == "sorcerer" and sub == "divine_soul":
		out.append(str(DIVINE_AFFINITY.get(str(chs.get("divine_affinity", "good")), "cure_wounds")))
	# Signature Spells (wizard 20th): two 3rd-level spells from the spellbook, always prepared.
	if str(c.get("id", "")) == "wizard" and int(c.get("level", 0)) >= 20:
		var book: Array = wizard_spellbook(ch)
		for gift in wizard_gift_spells(c):
			if not gift in book:
				book.append(gift)
		out.append_array(signature_spells(ch, book))
	if str(c.get("id", "")) == "druid":
		var lv := int(c.get("level", 0))
		# Star Map (Circle of Stars 2nd): Guidance and Guiding Bolt, always prepared.
		if sub == "stars" and lv >= 2:
			out.append_array(["guidance", "guiding_bolt"])
		# Circle Spells (Circle of the Land 3rd+): always prepared, by the land the druid chose.
		if sub == "land":
			for row in LAND_SPELLS.get(land_type(ch), []):
				if lv >= int(row[0]) and Data.spells.has(str(row[1])):
					out.append(str(row[1]))
	return out

## How many spells Magical Secrets has given a bard of that level: two at 10th, 14th and 18th.
static func secret_count(bard_level: int) -> int:
	return (2 if bard_level >= 10 else 0) + (2 if bard_level >= 14 else 0) + (2 if bard_level >= 18 else 0)

## The highest spell level a bard of that level can cast (the Bard table).
static func bard_max_spell(bard_level: int) -> int:
	return clampi((bard_level + 1) / 2, 0, 9)

## Magical Secrets (bard 10th, 14th, 18th): two spells from any class at each, picked on the sheet (choices
## bard_secret_1..6). They are bard spells and take places among the spells known (spell_counts). Additional
## Magical Secrets (College of Lore 6th): two more (lore_secret_1, lore_secret_2) that don't. A pick only counts
## when it is a cantrip or of a level the bard can cast. which: "base", "lore" or "" for both.
static func magical_secrets(ch: Dictionary, which := "") -> Array:
	var bl := class_level(ch, "bard")
	if bl <= 0:
		return []
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var keys: Array = []
	if which != "lore":
		for i in secret_count(bl):
			keys.append("bard_secret_%d" % (i + 1))
	if which != "base" and subclass_of(ch, "bard") == "lore" and bl >= 6:
		keys.append_array(["lore_secret_1", "lore_secret_2"])
	var out: Array = []
	for k in keys:
		var sid := str(chs.get(k, ""))
		if sid != "" and Data.spells.has(sid) and int(Data.spell(sid).get("level", 0)) <= bard_max_spell(bl) and not sid in out:
			out.append(sid)
	return out

## Bonus Proficiencies (College of Lore 3rd): the three skills picked when nothing else is.
const LORE_BONUS_DEFAULT := ["arcana", "history", "insight"]

## Spells an Arcane Tradition writes into the spellbook for free ("if it is not there already"): Animate Dead
## for a necromancer of 6th level (Undead Thralls), Polymorph for a transmuter of 10th (Shapechanger).
## `c` is the wizard's class row {id, level, subclass}.
static func wizard_gift_spells(c: Dictionary) -> Array:
	var out: Array = []
	if str(c.get("id", "")) != "wizard":
		return out
	var sub := str(c.get("subclass", ""))
	var lv := int(c.get("level", 0))
	if sub == "necromancy" and lv >= 6 and Data.spells.has("animate_dead"):
		out.append("animate_dead")
	if sub == "transmutation" and lv >= 10 and Data.spells.has("polymorph"):
		out.append("polymorph")
	return out

## The spells in `book` of exactly `level`, in book order.
static func _book_of_level(book: Array, level: int) -> Array:
	return book.filter(func(x): return int(Data.spell(str(x)).get("level", 0)) == level)

## Spell Mastery (wizard 18th): the 1st- and the 2nd-level spell picked on the sheet (choices.mastery_1 /
## mastery_2), each from the spellbook; without a valid pick, the first spell of that level in the book.
static func mastery_spells(ch: Dictionary, book: Array) -> Array:
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var out: Array = []
	for lv in [1, 2]:
		var pool: Array = _book_of_level(book, lv)
		var pick := str(chs.get("mastery_%d" % lv, ""))
		if not pick in pool:
			pick = str(pool[0]) if not pool.is_empty() else ""
		if pick != "":
			out.append(pick)
	return out

## Signature Spells (wizard 20th): the two 3rd-level spells picked on the sheet (choices.signature_1 /
## signature_2) from the spellbook; missing or doubled picks fall back to the first ones in the book.
static func signature_spells(ch: Dictionary, book: Array) -> Array:
	var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
	var pool: Array = _book_of_level(book, 3)
	var out: Array = []
	for k in ["signature_1", "signature_2"]:
		var pick := str(chs.get(k, ""))
		if pick in pool and not pick in out:
			out.append(pick)
	for x in pool:
		if out.size() >= 2:
			break
		if not x in out:
			out.append(str(x))
	return out

## Circle of the Land's circle spells (PHB p.68-69): [druid level, spell].
const LAND_SPELLS := {
	"arctic": [[3, "hold_person"], [3, "spike_growth"], [5, "sleet_storm"], [5, "slow"], [7, "freedom_of_movement"], [7, "ice_storm"], [9, "commune_with_nature"], [9, "cone_of_cold"]],
	"coast": [[3, "mirror_image"], [3, "misty_step"], [5, "water_breathing"], [5, "water_walk"], [7, "control_water"], [7, "freedom_of_movement"], [9, "conjure_elemental"], [9, "scrying"]],
	"desert": [[3, "blur"], [3, "silence"], [5, "create_food_and_water"], [5, "protection_from_energy"], [7, "blight"], [7, "hallucinatory_terrain"], [9, "insect_plague"], [9, "wall_of_stone"]],
	"forest": [[3, "barkskin"], [3, "spider_climb"], [5, "call_lightning"], [5, "plant_growth"], [7, "divination"], [7, "freedom_of_movement"], [9, "commune_with_nature"], [9, "tree_stride"]],
	"grassland": [[3, "invisibility"], [3, "pass_without_trace"], [5, "daylight"], [5, "haste"], [7, "divination"], [7, "freedom_of_movement"], [9, "dream"], [9, "insect_plague"]],
	"mountain": [[3, "spider_climb"], [3, "spike_growth"], [5, "lightning_bolt"], [5, "meld_into_stone"], [7, "stone_shape"], [7, "stoneskin"], [9, "passwall"], [9, "wall_of_stone"]],
	"swamp": [[3, "darkness"], [3, "melfs_acid_arrow"], [5, "water_walk"], [5, "stinking_cloud"], [7, "freedom_of_movement"], [7, "locate_creature"], [9, "insect_plague"], [9, "scrying"]],
	"underdark": [[3, "spider_climb"], [3, "web"], [5, "gaseous_form"], [5, "stinking_cloud"], [7, "greater_invisibility"], [7, "stone_shape"], [9, "cloudkill"], [9, "insect_plague"]],
}

## The land a Circle of the Land druid draws on (sheet choices.land_type, forest unless another is picked).
static func land_type(ch: Dictionary) -> String:
	var k := str(ch.get("choices", {}).get("land_type", "forest")) if ch.get("choices", null) is Dictionary else "forest"
	return k if LAND_SPELLS.has(k) else "forest"

## Expanded Spell List (2014 warlock patrons, PHB p.108): spells ADDED to the class list for this character, up to
## the class level reached. They are not known for free: the warlock learns them like any other warlock spell, and
## they count against spells known. The Genie's list depends on its kind (TCoE p.73).
static func expanded_spells(ch: Dictionary, c: Dictionary) -> Array:
	var out: Array = []
	var sub := str(c.get("subclass", ""))
	var lv := int(c.get("level", 0))
	var sd := Data.subclass(str(c.get("id", "")), sub)
	for k in sd.get("expanded_spells", {}):
		if int(k) <= lv:
			for sid in sd.expanded_spells[k]:
				if Data.spells.has(sid) and not sid in out:
					out.append(sid)
	if str(c.get("id", "")) == "warlock" and sub == "genie":
		var chs: Dictionary = ch.get("choices", {}) if ch.get("choices", null) is Dictionary else {}
		var kind := str(chs.get("genie_kind", "efreeti"))
		for row in GENIE_SPELLS.all + GENIE_SPELLS.get(kind, GENIE_SPELLS.efreeti):
			if lv >= int(row[0]) and Data.spells.has(str(row[1])) and not str(row[1]) in out:
				out.append(str(row[1]))
	return out

## Feats that grant spells (2014 PHB, XGtE, TCoE, FTD). The player's picks live on the sheet in
## ch.feat_spells {feat id: {"class": class list id, "ability": "int"|"wis"|"cha", "spells": [ids], "rituals": [ids]}}.
##   classes: the player picks the class list (and so the ability) from these; list: a fixed class list
##   cantrips / first: how many cantrips / 1st-level spells the player picks; fixed: spells the feat always grants
##   schools: the 1st-level pick must be of one of these schools (from any class list); attack: cantrip needs an attack roll
##   rituals: 1st-level ritual spells written in a ritual book (Ritual Caster), cast only as rituals
##   ability: "class" = the picked class's ability, "feat" = the score the feat's +1 went to, "pick" = INT, WIS or CHA
##   slots: the leveled spells can also be cast with spell slots (every one is free once per long rest)
const FEAT_SPELL_CLASSES := ["bard", "cleric", "druid", "sorcerer", "warlock", "wizard"]
const CLASS_SPELL_ABILITY := {"bard": "cha", "cleric": "wis", "druid": "wis", "sorcerer": "cha", "warlock": "cha", "wizard": "int", "artificer": "int"}
const SPELL_FEATS := {
	"magic_initiate": {"classes": FEAT_SPELL_CLASSES, "cantrips": 2, "first": 1, "ability": "class", "slots": false},
	"artificer_initiate": {"list": "artificer", "cantrips": 1, "first": 1, "ability": "class", "slots": true},
	"fey_touched": {"fixed": ["misty_step"], "first": 1, "schools": ["divination", "enchantment"], "ability": "feat", "slots": true},
	"shadow_touched": {"fixed": ["invisibility"], "first": 1, "schools": ["illusion", "necromancy"], "ability": "feat", "slots": true},
	"telekinetic": {"fixed": ["mage_hand"], "ability": "feat"},
	"gift_of_the_metallic_dragon": {"fixed": ["cure_wounds"], "ability": "pick", "slots": true},
	"spell_sniper": {"classes": FEAT_SPELL_CLASSES, "cantrips": 1, "attack": true, "ability": "class"},
	"ritual_caster": {"classes": FEAT_SPELL_CLASSES, "rituals": 2, "ability": "class"},
	# Fighting styles that grant cantrips (TCoE): picked like a feat's spells, in ch.feat_spells[style].
	"blessed_warrior": {"list": "cleric", "cantrips": 2, "ability": "cha", "name": "Blessed Warrior", "style": true},
	"druidic_warrior": {"list": "druid", "cantrips": 2, "ability": "wis", "name": "Druidic Warrior", "style": true},
}

## The class list feat `fid` draws from for this sheet ("" when the feat names spells or schools instead).
static func feat_spell_class(ch: Dictionary, fid: String) -> String:
	var fd: Dictionary = SPELL_FEATS.get(fid, {})
	if fd.has("list"):
		return str(fd.list)
	if not fd.has("classes"):
		return ""
	var pick := str(ch.get("feat_spells", {}).get(fid, {}).get("class", ""))
	return pick if pick in fd.classes else "wizard"

## The spellcasting ability for feat `fid`'s spells.
static func feat_spell_ability(ch: Dictionary, fid: String) -> String:
	var fd: Dictionary = SPELL_FEATS.get(fid, {})
	match str(fd.get("ability", "class")):
		"feat":
			var abil: Array = Data.feat(fid).get("ability", ["cha"])
			var p := str(ch.get("feat_choices", {}).get(fid, abil[0]))
			return p if p in abil else str(abil[0])
		"pick":
			var p2 := str(ch.get("feat_spells", {}).get(fid, {}).get("ability", "cha"))
			return p2 if p2 in ["int", "wis", "cha"] else "cha"
		"int", "wis", "cha":
			return str(fd.ability)
	return str(CLASS_SPELL_ABILITY.get(feat_spell_class(ch, fid), "int"))

## A spell feat's (or cantrip fighting style's) name.
static func feat_spell_name(fid: String) -> String:
	return str(SPELL_FEATS.get(fid, {}).get("name", Data.feat(fid).get("name", fid)))

## Feats and fighting styles that grant spells (SPELL_FEATS), for this sheet.
static func spell_feat_ids(ch: Dictionary) -> Array:
	var out: Array = all_feats(ch).filter(func(f): return SPELL_FEATS.has(f))
	for st in ch.get("fighting_styles", []):
		if SPELL_FEATS.has(str(st)) and SPELL_FEATS[str(st)].get("style", false) and not str(st) in out:
			out.append(str(st))
	return out

## The spells the player may pick for feat `fid`: kind "cantrip", "first" (1st-level) or "ritual" (a ritual of a
## level the Ritual Caster can copy: up to half the character level, rounded up). Data spell dictionaries, sorted.
static func feat_spell_pool(ch: Dictionary, fid: String, kind: String) -> Array:
	var fd: Dictionary = SPELL_FEATS.get(fid, {})
	var cls := feat_spell_class(ch, fid)
	var out: Array = []
	var max_lv := 0 if kind == "cantrip" else (maxi(1, ceili(total_level(ch) / 2.0)) if kind == "ritual" else 1)
	var src: Array = Data.spells_for_class(cls, max_lv) if cls != "" else Data.spells.values().filter(func(s): return int(s.get("level", 0)) <= max_lv)
	if not has_dunamancer(ch):
		src = src.filter(func(s): return not is_dunamancy(str(s.id)))
	for s in src:
		var lv := int(s.get("level", 0))
		if kind == "cantrip" and lv != 0:
			continue
		if kind == "first" and lv != 1:
			continue
		if kind == "ritual" and (lv < 1 or not bool(s.get("ritual", false))):
			continue
		if kind == "first" and fd.has("schools") and not str(s.get("school", "")) in fd.schools:
			continue
		if kind == "cantrip" and fd.get("attack", false):
			var cb = s.get("combat", null)
			if not cb is Dictionary or cb.get("attack", null) == null:
				continue
		if str(s.id) in fd.get("fixed", []):
			continue
		out.append(s)
	out.sort_custom(func(a, b): return [int(a.level), str(a.name)] < [int(b.level), str(b.name)])
	return out

## Each spell-granting feat the character has, with its legal picks: [{feat, name, class, ability, cantrips: [ids],
## spells: [leveled ids, free once per long rest], rituals: [ids], slots: bool, missing: "what is still to pick"}].
static func feat_spells(ch: Dictionary) -> Array:
	var out: Array = []
	var picks_all = ch.get("feat_spells", {})
	if not picks_all is Dictionary:
		picks_all = {}
	for fid in spell_feat_ids(ch):
		if not SPELL_FEATS.has(fid):
			continue
		var fd: Dictionary = SPELL_FEATS[fid]
		var p: Dictionary = picks_all.get(fid, {}) if picks_all.get(fid, {}) is Dictionary else {}
		var chosen: Array = p.get("spells", []) if p.get("spells", []) is Array else []
		var can_ids := {}
		for s in feat_spell_pool(ch, fid, "cantrip") if int(fd.get("cantrips", 0)) > 0 else []:
			can_ids[s.id] = true
		var first_ids := {}
		for s in feat_spell_pool(ch, fid, "first") if int(fd.get("first", 0)) > 0 else []:
			first_ids[s.id] = true
		var cantrips: Array = []
		var leveled: Array = []
		for sid in fd.get("fixed", []):
			if Data.spells.has(sid):
				(cantrips if int(Data.spell(sid).get("level", 0)) == 0 else leveled).append(sid)
		var nc := 0
		var nf := 0
		for sid in chosen:
			if can_ids.has(sid) and nc < int(fd.get("cantrips", 0)) and not sid in cantrips:
				cantrips.append(sid)
				nc += 1
			elif first_ids.has(sid) and nf < int(fd.get("first", 0)) and not sid in leveled:
				leveled.append(sid)
				nf += 1
		var rituals: Array = []
		if int(fd.get("rituals", 0)) > 0:
			var rit_ids := {}
			for s in feat_spell_pool(ch, fid, "ritual"):
				rit_ids[s.id] = true
			var rp: Array = p.get("rituals", []) if p.get("rituals", []) is Array else []
			for sid in rp:
				if rit_ids.has(sid) and not sid in rituals:
					rituals.append(sid)
		var missing: PackedStringArray = []
		if nc < int(fd.get("cantrips", 0)):
			missing.append("%d cantrip%s" % [int(fd.cantrips) - nc, "" if int(fd.cantrips) - nc == 1 else "s"])
		if nf < int(fd.get("first", 0)):
			missing.append("a 1st-level spell")
		if rituals.size() < int(fd.get("rituals", 0)):
			missing.append("%d ritual%s" % [int(fd.rituals) - rituals.size(), "" if int(fd.rituals) - rituals.size() == 1 else "s"])
		out.append({"feat": fid, "name": feat_spell_name(fid), "class": feat_spell_class(ch, fid), "ability": feat_spell_ability(ch, fid),
			"cantrips": cantrips, "spells": leveled, "rituals": rituals, "slots": bool(fd.get("slots", false)), "missing": ", ".join(missing)})
	return out

## Every spell (as Data spell dictionaries) class entry `c` may learn or prepare, up to spell level `max_lv`: the class
## (or subclass) list, a second list some subclasses add (Divine Soul: cleric), and a patron's expanded spells.
static func class_spell_pool(ch: Dictionary, c: Dictionary, max_lv: int) -> Array:
	var pool: Array = Data.spells_for_class(spell_list_id(c), max_lv)
	var ids := {}
	for s in pool:
		ids[s.id] = true
	var extra: String = str(Data.subclass(str(c.id), str(c.get("subclass", ""))).get("spell_list_extra", ""))
	if extra != "":
		for s in Data.spells_for_class(extra, max_lv):
			if not ids.has(s.id):
				ids[s.id] = true
				pool.append(s)
	var added := false
	for sid in expanded_spells(ch, c):
		var s: Dictionary = Data.spell(sid)
		if not ids.has(sid) and int(s.get("level", 0)) <= max_lv:
			ids[sid] = true
			pool.append(s)
			added = true
	if not is_dunamancer(c):
		# A non-dunamancer keeps (and can prepare) only the dunamancy spells already in the spellbook, copied from scrolls or books.
		var book: Array = wizard_spellbook(ch) if str(c.get("id", "")) == "wizard" else []
		pool = pool.filter(func(s): return not is_dunamancy(str(s.id)) or str(s.id) in book)
	if added or extra != "":
		pool.sort_custom(func(a, b): return [int(a.level), str(a.name)] < [int(b.level), str(b.name)])
	return pool

## Blessing of the Forge's target: "armor" (+1 AC on nonmagical armor) or "weapon" (+1 on the first nonmagical weapon).
static func forge_blessing(ch: Dictionary) -> String:
	var chs = ch.get("choices", {})
	return "weapon" if chs is Dictionary and str(chs.get("forge_blessing", "armor")) == "weapon" else "armor"

static func build_weapon_attacks(ch: Dictionary, st: Dictionary) -> Array:
	var out: Array = []
	var eq: Dictionary = Inventory.equipment_of(ch)
	var mods: Dictionary = st.mods
	var pb: int = st.prof
	var f: Dictionary = st.features
	var styles: Array = ch.get("fighting_styles", [])
	var wbonus = int(eq.get("weapon_bonus", 0))
	# Enhanced Weapon: with an inventory, only the infused weapon (Inventory: an entry's "infused"); older
	# sheets without one treat every weapon as infused.
	var infuse_b: int = 2 if st.class_levels.get("artificer", 0) >= 10 else 1
	var old_infuse: bool = "enhanced_weapon" in ch.get("infusions", []) and st.class_levels.get("artificer", 0) >= 2 and not Inventory.mundane
	var has_inv: bool = ch.get("inventory", null) is Array
	if not has_inv:
		if old_infuse:
			wbonus = maxi(wbonus, infuse_b)
	var weapons: Array = eq.get("weapons", [])
	var melee_count = 0
	var light_melee = 0
	for wid in weapons:
		if Data.item(wid).get("melee", false):
			melee_count += 1
			if "light" in Data.item(wid).get("props", []):
				light_melee += 1
	# Fighting with a weapon in each hand (PHB p.195): two light melee weapons (any two with Dual Wielder), and no
	# shield on the arm. Only that rules out Dueling and a two-handed versatile grip: a spare javelin carried
	# beside a longsword and shield is not a second weapon in hand.
	var dual = not eq.get("shield", false) and (light_melee >= 2 or (melee_count >= 2 and "dual_wielder" in st.get("feats", [])))
	var seen = {}
	var light_ids: Array = []
	# Martial Arts (PHB p.78) works only without armor and without a shield.
	var martial: bool = f.has("martial_arts") and str(eq.get("armor", "")) == "" and not eq.get("shield", false)
	# Blessing of the Forge on a weapon: the first nonmagical one carried becomes a +1 weapon.
	var forge_left: bool = f.has("blessing_of_the_forge") and forge_blessing(ch) == "weapon" and not Inventory.mundane
	# Dedicated Weapon (monk 2nd, TCoE optional): one weapon the monk is proficient with counts as a monk weapon.
	var ded_w: String = dedicated_weapon(ch, st) if f.has("dedicated_weapon") else ""
	# Path of the Kensei: the chosen kensei weapons are monk weapons (longbow included).
	var kensei_w: Array = kensei_weapons(ch) if f.has("path_of_the_kensei") else []
	for wid in weapons:
		var w = Data.item(wid)
		if w.is_empty():
			continue
		if "light" in w.props and w.melee:
			light_ids.append(wid)
		if seen.has(wid):
			continue
		seen[wid] = true
		var ability = "str" if w.melee else "dex"
		var finesse: bool = "finesse" in w.props or eq.get("weapon_finesse", {}).has(wid)
		var monk_w: bool = martial and (is_monk_weapon(w) or str(w.id) == ded_w or str(w.id) in kensei_w)
		if finesse or monk_w:
			ability = "dex" if mods.dex > mods.str else "str"
		# A magic weapon's own bonus, name and extra damage (Inventory.equipment_of: a +1 longsword, a Flame Tongue).
		var wb: int = maxi(wbonus, int(eq.get("weapon_bonuses", {}).get(wid, 0)))
		# An infused weapon (Enhanced Weapon +1/+2, Repeating Shot or Radiant Weapon +1): magical too.
		var inf: String = str(eq.get("weapon_infused", {}).get(wid, ""))
		if inf != "" and inf in ch.get("infusions", []) and st.class_levels.get("artificer", 0) >= 2:
			wb = maxi(wb, infuse_b if inf == "enhanced_weapon" else 1)
		var extra: Array = eq.get("weapon_extra", {}).get(wid, [])
		var wname: String = str(eq.get("weapon_names", {}).get(wid, w.name))
		var magic: bool = wb > 0 or eq.get("weapon_magic", {}).has(wid)
		if forge_left and not magic:
			forge_left = false
			wb = 1
			magic = true
			wname += " (Forge-blessed +1)"
		# A Sun Blade deals radiant damage instead of slashing.
		var wtype: String = str(eq.get("weapon_dtype", {}).get(wid, w.type))
		if f.has("hex_warrior") and mods.cha >= mods[ability]:
			ability = "cha"
		if f.has("battle_ready") and mods.int >= mods[ability]:
			ability = "int"
			magic = true
		var prof_ok = is_proficient_weapon(w, st.weapon_prof)
		# A Sun Blade counts as proficient for anyone proficient with shortswords or longswords.
		for alt in eq.get("weapon_prof_as", {}).get(wid, []):
			if is_proficient_weapon(Data.item(str(alt)), st.weapon_prof):
				prof_ok = true
		var to_hit: int = mods[ability] + (pb if prof_ok else 0) + wb
		if "archery" in styles and not w.melee: to_hit += 2
		var die: String = w.damage
		# Versatile weapons are swung two-handed when a hand is free, except by a Dueling
		# fighter, who does better one-handed (1d8+2 beats 1d10; Dueling needs one hand).
		if "versatile" in w.props and not eq.get("shield", false) and not dual and not "dueling" in styles:
			die = w.get("versatile", die)
		if monk_w:
			if Dice.average("1d%d" % st.vals.martial_die) > Dice.average(die):
				die = "1d%d" % st.vals.martial_die
		var dmg_bonus: int = mods[ability] + wb
		if "dueling" in styles and w.melee and not "two_handed" in w.props and not dual: dmg_bonus += 2
		if st.tags.has("bracers_archery") and not w.melee and str(wid) in ["longbow", "shortbow"]: dmg_bonus += 2   # Bracers of Archery
		var reach = 10 if "reach" in w.props else 5
		var atk = {
			"id": "w_" + wid, "name": wname, "weapon": wid, "melee": w.melee, "ability": ability,
			"to_hit": to_hit, "damage": [{"dice": Dice.add(die, str(dmg_bonus)), "type": wtype}] + extra.map(func(x): return x.merged({"item_extra": true}) if x is Dictionary else x),
			"die": die, "reach": reach, "range": int(w.get("range", 0)), "long_range": int(w.get("long_range", 0)),
			"props": w.props, "magic": magic, "finesse": finesse,
			"heavy": "heavy" in w.props, "two_handed": "two_handed" in w.props or (die != w.damage and "versatile" in w.props),
			"monk": monk_w, "kensei": str(w.id) in kensei_w,
			# The magic item behind it (on-hit powers, Inventory.hit_extra), its own bonus, and silvering.
			"item": eq.get("weapon_items", {}).get(wid, {}).get("id", ""), "item_uid": eq.get("weapon_items", {}).get(wid, {}).get("uid", ""),
			"wb": wb, "silver": eq.get("weapon_silver", {}).has(wid),
			"no_ammo": inf == "repeating_shot" and inf in ch.get("infusions", []),   # Repeating Shot makes its own ammunition
		}
		out.append(atk)
		# Thrown melee weapons get a ranged profile too.
		# A Scimitar of Speed: one more attack with it as a bonus action each turn, with no Attack action needed.
		if eq.get("weapon_speed", {}).has(wid):
			var sp = atk.duplicate(true)
			sp.id = "speed_" + wid
			sp.name = "%s (bonus action)" % wname
			sp.cost = "bonus"
			sp.free_bonus = true
			out.append(sp)
		var tw: Dictionary = eq.get("weapon_thrown", {}).get(wid, {})
		if w.melee and ("thrown" in w.props or not tw.is_empty()):
			var t = atk.duplicate(true)
			t.id = "wt_" + wid
			t.name = "Throw " + wname
			t.melee = false
			t.thrown = true
			# A Dwarven Thrower is a warhammer that can be thrown (20/60 ft).
			if not tw.is_empty() and not "thrown" in w.props:
				t.range = int(tw.get("range", 20))
				t.long_range = int(tw.get("long_range", 60))
				t.props = w.props + ["thrown"]
			if "thrown_weapon_fighting" in styles:
				t.damage = [{"dice": Dice.add(die, str(dmg_bonus + 2)), "type": wtype}] + extra.duplicate(true)
			out.append(t)
	# Pact of the Blade: the pact weapon, magical, proficient, in the form on the sheet (choices.pact_weapon). With
	# Improved Pact Weapon it is +1 and may be a bow or crossbow. Hex Warrior lets the hexblade use Charisma.
	if str(st.get("pact_boon", "")) == "blade":
		var improved: bool = "improved_pact_weapon" in st.get("invocations", [])
		var pid := str(ch.get("choices", {}).get("pact_weapon", "longsword")) if ch.get("choices", null) is Dictionary else "longsword"
		var pw: Dictionary = Data.item(pid)
		if pw.is_empty() or str(pw.get("kind", "")) != "weapon" or (not bool(pw.get("melee", false)) and not (improved and pid in Progression.PACT_RANGED)):
			pid = "longsword"
			pw = Data.item(pid)
		var pab := "str" if pw.melee else "dex"
		if "finesse" in pw.props:
			pab = "dex" if mods.dex > mods.str else "str"
		if f.has("hex_warrior") and mods.cha >= mods[pab]:
			pab = "cha"
		var pwb: int = 1 if improved else 0
		var pdie: String = pw.damage
		if "versatile" in pw.props and not eq.get("shield", false) and not "dueling" in styles:
			pdie = pw.get("versatile", pdie)
		var phit: int = mods[pab] + pb + pwb + (2 if "archery" in styles and not pw.melee else 0)
		var pdmg: int = mods[pab] + pwb + (2 if "dueling" in styles and pw.melee and not "two_handed" in pw.props and pdie == pw.damage else 0)
		out.append({
			"id": "pact_" + pid, "name": "Pact Weapon (%s%s)" % [pw.name, " +1" if pwb > 0 else ""], "weapon": pid, "melee": pw.melee, "ability": pab,
			"to_hit": phit, "damage": [{"dice": Dice.add(pdie, str(pdmg)), "type": pw.type}], "die": pdie, "reach": 10 if "reach" in pw.props else 5,
			"range": int(pw.get("range", 0)), "long_range": int(pw.get("long_range", 0)), "props": pw.props, "magic": true,
			"finesse": "finesse" in pw.props, "heavy": "heavy" in pw.props, "two_handed": "two_handed" in pw.props or (pdie != pw.damage),
			"monk": false, "item": "", "item_uid": "", "wb": pwb, "silver": false, "no_ammo": false, "pact": true,
		})
	# Off-hand attack (two-weapon fighting).
	if light_ids.size() >= 2 or (dual and "dual_wielder" in st.get("feats", [])):
		var oid: String = light_ids[1] if light_ids.size() >= 2 else weapons[1]
		var ow = Data.item(oid)
		var owb: int = maxi(wbonus, int(eq.get("weapon_bonuses", {}).get(oid, 0)))
		var ability = "dex" if ("finesse" in ow.props and mods.dex > mods.str) else "str"
		var dmg: int = mini(mods[ability], 0) if not "two_weapon_fighting" in styles else mods[ability]
		out.append({"id": "offhand", "name": "Off-hand " + str(eq.get("weapon_names", {}).get(oid, ow.name)), "weapon": oid, "melee": true, "ability": ability,
			"to_hit": mods[ability] + (pb if is_proficient_weapon(ow, st.weapon_prof) else 0) + owb, "damage": [{"dice": Dice.add(ow.damage, str(dmg + owb)), "type": ow.type}] + eq.get("weapon_extra", {}).get(oid, []).duplicate(true),
			"die": ow.damage, "reach": 5, "range": 0, "long_range": 0, "props": ow.props, "magic": owb > 0 or eq.get("weapon_magic", {}).has(oid),
			"finesse": "finesse" in ow.props, "offhand": true, "cost": "bonus"})
		# "If either weapon has the thrown property, you can throw the weapon" (PHB p.195).
		if "thrown" in ow.props:
			var oth: Dictionary = out.back().duplicate(true)
			oth.id = "offhand_throw"
			oth.name = "Throw " + str(oth.name)
			oth.melee = false
			oth.thrown = true
			oth.range = int(ow.get("range", 20))
			oth.long_range = int(ow.get("long_range", 60))
			out.append(oth)
	# Unarmed strike.
	var ua_die = "1"
	var ua_type = "bludgeoning"
	var ua_ab = "str"
	if martial:
		ua_die = "1d%d" % st.vals.martial_die
		ua_ab = "dex" if mods.dex > mods.str else "str"
	elif st.tags.has("claws"):
		ua_die = "1d4"
		ua_type = "slashing"
	elif st.tags.has("bite"):
		ua_die = "1d6"
		ua_type = "piercing"
	out.append({"id": "unarmed", "name": "Unarmed Strike", "weapon": "", "melee": true, "ability": ua_ab,
		"to_hit": mods[ua_ab] + pb, "damage": [{"dice": Dice.add(ua_die, str(mods[ua_ab])), "type": ua_type}],
		"die": ua_die, "reach": 5, "range": 0, "long_range": 0, "props": [], "magic": f.has("ki_empowered_strikes"),
		"unarmed": true, "monk": martial})
	# Armorer weapons.
	if f.has("armor_model"):
		var model: String = ch.get("choices", {}).get("armor_model", "guardian")
		# Armor Modifications (Armorer 9th): the armor's special weapon can carry its own infusion.
		var part: String = Inventory.armor_part(ch, "weapon") if f.has("armor_modifications") and has_inv else ""
		if part != "" and part in ch.get("infusions", []):
			wbonus = maxi(wbonus, infuse_b if part == "enhanced_weapon" else 1)
		if model == "guardian":
			out.append({"id": "thunder_gauntlets", "name": "Thunder Gauntlets", "weapon": "", "melee": true, "ability": "int",
				"to_hit": mods.int + pb + wbonus, "damage": [{"dice": Dice.add("1d8", str(mods.int + wbonus)), "type": "thunder"}],
				"die": "1d8", "reach": 5, "range": 0, "long_range": 0, "props": [], "magic": true, "guardian_mark": true})
		else:
			out.append({"id": "lightning_launcher", "name": "Lightning Launcher", "weapon": "", "melee": false, "ability": "int",
				"to_hit": mods.int + pb + wbonus, "damage": [{"dice": Dice.add("1d6", str(mods.int + wbonus)), "type": "lightning"}],
				"die": "1d6", "reach": 5, "range": 90, "long_range": 300, "props": [], "magic": true, "launcher": true})
	# Psychic Blades (Soulknife 3rd): a finesse, thrown (60/120) blade of psychic energy, 1d6 psychic; after
	# attacking with it, a second blade (1d4) as a bonus action. Weapon attacks, not magical.
	if f.has("psychic_blades_soulknife"):
		var pab: String = "dex" if mods.dex >= mods.str else "str"
		var pbl := {"id": "psychic_blade", "name": "Psychic Blade", "weapon": "", "melee": true, "ability": pab,
			"to_hit": mods[pab] + pb, "damage": [{"dice": Dice.add("1d6", str(mods[pab])), "type": "psychic"}],
			"die": "1d6", "reach": 5, "range": 0, "long_range": 0, "props": ["finesse", "thrown", "light"], "magic": false, "finesse": true, "psychic_blade": true, "no_ammo": true}
		out.append(pbl)
		var pbt: Dictionary = pbl.duplicate(true)
		pbt.id = "psychic_blade_thrown"
		pbt.name = "Throw Psychic Blade"
		pbt.melee = false
		pbt.thrown = true
		pbt.range = 60
		pbt.long_range = 120
		out.append(pbt)
		out.append({"id": "psychic_blade_2", "name": "Second Psychic Blade", "weapon": "", "melee": true, "ability": pab,
			"to_hit": mods[pab] + pb, "damage": [{"dice": Dice.add("1d4", str(mods[pab])), "type": "psychic"}],
			"die": "1d4", "reach": 5, "range": 0, "long_range": 0, "props": ["finesse", "light"], "magic": false, "finesse": true,
			"psychic_blade": true, "offhand": true, "cost": "bonus", "no_ammo": true})
	# Radiant Sun Bolt (Sun Soul 3rd): a 30-ft ranged spell attack with DEX, the martial arts die in radiant damage.
	if f.has("radiant_sun_bolt"):
		var md: String = "1d%d" % int(st.vals.get("martial_die", 4))
		out.append({"id": "sun_bolt", "name": "Radiant Sun Bolt", "weapon": "", "melee": false, "ability": "dex",
			"to_hit": mods.dex + pb, "damage": [{"dice": Dice.add(md, str(mods.dex)), "type": "radiant"}],
			"die": md, "reach": 5, "range": 30, "long_range": 30, "props": [], "magic": true, "spell_attack": true, "sun_bolt": true, "no_ammo": true})
	return out
