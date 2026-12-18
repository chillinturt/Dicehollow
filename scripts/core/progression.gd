class_name Progression
extends RefCounted
## Character advancement (5e 2014): XP and milestone levelling, what each level unlocks,
## multiclass prerequisites, applying a level-up, the level plan and the sheet history used to roll back.
##
## Character fields used here (all optional, so older saves keep working):
##   xp: int                 experience points (XP advancement)
##   level_cap: int          highest level the DM has granted (milestone advancement)
##   level_log: [class_id]   the class taken at each character level, in order
##   level_plan: [{class, note}]  planned class and a note for each character level (index = level - 1)
##   hp_rolls: {class_id: [int]}  hit points gained at each level of that class beyond the first character level
##   history: [{t, label, level, summary, data}]  earlier versions of the sheet, newest last

const XP_TABLE := [0, 300, 900, 2700, 6500, 14000, 23000, 34000, 48000, 64000, 85000, 100000, 120000, 140000, 165000, 195000, 225000, 265000, 305000, 355000]
const HISTORY_MAX := 40
const MAX_LEVEL := 20

# Known / active counts by class level (highest key at or below the level applies).
const MANEUVERS_KNOWN := {3: 3, 7: 5, 10: 7, 15: 9}
const METAMAGIC_KNOWN := {3: 2, 10: 3, 17: 4}
const INVOCATIONS_KNOWN := {2: 2, 5: 3, 7: 4, 9: 5, 12: 6, 15: 7, 18: 8}
const INFUSIONS_ACTIVE := {2: 2, 6: 3, 10: 4, 14: 5, 18: 6}
## Infusions an artificer knows (TCoE p.12): 4 at 2nd level, 6 at 6th, 8 at 10th, 10 at 14th, 12 at 18th.
const INFUSIONS_KNOWN := {2: 4, 6: 6, 10: 8, 14: 10, 18: 12}
const EXPERTISE_BY_CLASS := {"rogue": {1: 2, 6: 4}, "bard": {3: 2, 10: 4}}
## Skills a class grants when you multiclass into it (PHB p.164).
const MC_SKILLS := {"bard": 1, "ranger": 1, "rogue": 1}

## Feat prerequisites (PHB / XGtE / TCoE). Checked against the character before the level is applied.
const FEAT_PREREQ := {
	"war_caster": {"spellcasting": true},
	"elemental_adept": {"spellcasting": true},
	"spell_sniper": {"spellcasting": true},
	"ritual_caster": {"any": {"int": 13, "wis": 13}},
	"heavy_armor_master": {"armor": "heavy"},
	"defensive_duelist": {"all": {"dex": 13}},
	"inspiring_leader": {"all": {"cha": 13}},
	"skulker": {"all": {"dex": 13}},
}

## Plain-language notes for players new to the game, shown beside each choice.
const HELP := {
	"class": "Each new level goes into one class. Staying in your class unlocks its higher features; taking a level in a new class (multiclassing) trades that for a mix of both. Multiclassing needs 13 or more in the main ability of your current classes and the new one.",
	"hp": "Your maximum hit points grow every level by one roll of the class's hit die plus your Constitution modifier (minimum 1). Taking the average is the safe, common choice.",
	"subclass": "Your subclass is your specialty within the class. It grants extra features now and at later levels, and the choice is permanent unless your DM allows a change.",
	"asi": "An Ability Score Improvement raises one score by 2 or two scores by 1 (no score above 20). Many tables let you take a feat instead: a special talent with its own benefits.",
	"options": "These are class choices you learn now, such as fighting styles or maneuvers. Hover any option to read what it does. Many of them can be swapped when you gain a level.",
	"skills": "Proficiency adds your proficiency bonus to checks with a skill. Expertise doubles that bonus.",
	"spells": "Pick the spells you learn at this level. Known casters (bards, sorcerers, warlocks, rangers) keep these until they swap one at a level-up. Prepared casters (clerics, druids, paladins, artificers, wizards) can change their list after every long rest.",
	"review": "Check the changes below. Confirming saves a backup of your current sheet first, so you can restore it from the History tab if you change your mind.",
}

# ================================================================ XP and level caps

static func level_for_xp(xp: int) -> int:
	var lv := 1
	for i in XP_TABLE.size():
		if xp >= int(XP_TABLE[i]):
			lv = i + 1
	return lv

## XP needed to reach `level`.
static func xp_for_level(level: int) -> int:
	return int(XP_TABLE[clampi(level, 1, MAX_LEVEL) - 1])

## The highest level this sheet may have in a game using `mode` ("xp" or "milestone").
static func allowed_level(sheet: Dictionary, mode: String) -> int:
	var total := Rules.total_level(sheet)
	var target: int = level_for_xp(int(sheet.get("xp", 0))) if mode == "xp" else int(sheet.get("level_cap", 0))
	return clampi(maxi(total, target), 1, MAX_LEVEL)

static func pending_levels(sheet: Dictionary, mode: String) -> int:
	return allowed_level(sheet, mode) - Rules.total_level(sheet)

## Value from a {level: count} table for class level `lv`.
static func table_count(table: Dictionary, lv: int) -> int:
	var best := 0
	for k in table:
		if int(k) <= lv:
			best = maxi(best, int(table[k]))
	return best

# ================================================================ level log and plan

## The class taken at each character level, oldest first. Characters saved before the log existed
## (or edited in the builder since) get one rebuilt: the first class's levels, then the others.
static func level_log(ch: Dictionary) -> Array:
	var want: Dictionary = {}
	for c in ch.get("classes", []):
		want[str(c.id)] = int(c.level)
	var out: Array = []
	var used: Dictionary = {}
	for cid in ch.get("level_log", []):
		cid = str(cid)
		if int(used.get(cid, 0)) < int(want.get(cid, 0)):
			out.append(cid)
			used[cid] = int(used.get(cid, 0)) + 1
	# The first character level must belong to the first class (it sets saves and full proficiencies).
	var first: String = str(ch.classes[0].id) if ch.get("classes", []).size() > 0 else ""
	if out.size() > 0 and out[0] != first and int(want.get(first, 0)) > 0:
		out = []
		used = {}
	for c in ch.get("classes", []):
		var cid := str(c.id)
		while int(used.get(cid, 0)) < int(want.get(cid, 0)):
			out.append(cid)
			used[cid] = int(used.get(cid, 0)) + 1
	return out

## The level plan padded to 20 entries: {class, note}. Levels already taken show the class taken.
static func level_plan(ch: Dictionary) -> Array:
	var plan: Array = []
	var saved: Array = ch.get("level_plan", [])
	var taken := level_log(ch)
	for i in MAX_LEVEL:
		var e: Dictionary = saved[i].duplicate() if i < saved.size() and saved[i] is Dictionary else {}
		var entry := {"class": str(e.get("class", "")), "note": str(e.get("note", ""))}
		if i < taken.size():
			entry["class"] = taken[i]
			entry["taken"] = true
		plan.append(entry)
	return plan

## The class the plan suggests for the next level, or "".
static func planned_class(ch: Dictionary) -> String:
	var total := Rules.total_level(ch)
	if total >= MAX_LEVEL:
		return ""
	var plan := level_plan(ch)
	return str(plan[total].get("class", ""))

## Walks the plan from level 1 to 20 and describes what each level brings, for the planner table.
## Returns [{level, class, class_level, gains: [text], warn: text, taken: bool, note}].
static func plan_rows(ch: Dictionary) -> Array:
	var plan := level_plan(ch)
	var rows: Array = []
	var sim := {"classes": []}
	for k in ch.keys():
		if k != "history":
			sim[k] = ch[k]
	sim = sim.duplicate(true)
	sim.classes = []
	for i in MAX_LEVEL:
		var e: Dictionary = plan[i]
		var cid: String = e.get("class", "")
		var row := {"level": i + 1, "class": cid, "class_level": 0, "gains": [], "warn": "", "taken": e.get("taken", false), "note": e.get("note", "")}
		if cid == "" or Data.cls(cid).is_empty():
			rows.append(row)
			continue
		if Rules.class_level(sim, cid) == 0 and not sim.classes.is_empty():
			var unmet := multiclass_unmet(_with_scores_of(sim, ch), cid)
			if not unmet.is_empty():
				row.warn = "Multiclass needs " + "; ".join(unmet)
		var g := gains(sim, cid)
		row.class_level = g.class_level
		var real_sub := Rules.subclass_of(ch, cid)
		var parts: Array = []
		if g.new_class and not sim.classes.is_empty():
			parts.append("multiclass")
		if i + 1 > 1 and Rules.prof_bonus(i + 1) > Rules.prof_bonus(i):
			parts.append("PB +%d" % Rules.prof_bonus(i + 1))
		for fid in g.features:
			parts.append(Data.feature(fid).get("name", Data.pretty(fid)))
		if g.subclass_choice or (real_sub != "" and g.class_level == int(Data.cls(cid).get("subclass_level", 3))):
			parts.append(Data.cls(cid).get("subclass_label", "Subclass") + (": " + Data.subclass(cid, real_sub).get("name", "") if real_sub != "" else ""))
		for fid in g.subclass_features:
			parts.append(Data.feature(fid).get("name", Data.pretty(fid)))
		if g.asi:
			parts.append("ASI / feat")
		if g.new_spell_level > g.old_spell_level:
			parts.append("level %d spells" % g.new_spell_level)
		row.gains = parts
		rows.append(row)
		# Advance the simulation.
		var found := false
		for c in sim.classes:
			if c.id == cid:
				c.level = int(c.level) + 1
				found = true
		if not found:
			sim.classes.append({"id": cid, "level": 1, "subclass": real_sub})
		for c in sim.classes:
			if c.id == cid and str(c.get("subclass", "")) == "" and real_sub != "":
				c.subclass = real_sub
	return rows

static func _with_scores_of(sim: Dictionary, real: Dictionary) -> Dictionary:
	var d := sim.duplicate(true)
	d.base_scores = real.get("base_scores", {})
	d.asi = real.get("asi", [])
	d.feats = real.get("feats", [])
	return d

# ================================================================ multiclassing

## Unmet multiclass prerequisites for adding a level of `class_id` (empty when allowed).
## You need the new class's prerequisite and those of every class you already have.
static func multiclass_unmet(ch: Dictionary, class_id: String) -> Array:
	if Rules.class_level(ch, class_id) > 0 or ch.get("classes", []).is_empty():
		return []
	var scores := Rules.final_scores(ch)
	var out: Array = []
	var ids: Array = [class_id]
	for c in ch.classes:
		if not c.id in ids:
			ids.append(c.id)
	for cid in ids:
		var t := prereq_unmet(cid, scores)
		if t != "":
			out.append(t)
	return out

## Every multiclass prerequisite a character with more than one class fails (empty for a single class): each
## of its classes asks for 13 in its key abilities (PHB p.163).
static func multiclass_unmet_all(ch: Dictionary) -> Array:
	var out: Array = []
	if ch.get("classes", []).size() < 2:
		return out
	var scores := Rules.final_scores(ch)
	for c in ch.classes:
		var t := prereq_unmet(str(c.id), scores)
		if t != "" and not t in out:
			out.append(t)
	return out

## "" when the character may have its mix of classes (or the DM approved it: ch.mc_ok), else what stands in the way.
static func multiclass_problem(ch: Dictionary) -> String:
	if ch.get("mc_ok", false):
		return ""
	var unmet := multiclass_unmet_all(ch)
	return "" if unmet.is_empty() else "Multiclass prerequisites not met: %s. Raise those scores, or tick \"My DM approved this multiclass\"." % "; ".join(unmet)

## The class the builder's "Add a class" starts on: the first the character doesn't have whose prerequisite
## its scores meet (any new class if none).
static func multiclass_default(ch: Dictionary) -> String:
	var scores := Rules.final_scores(ch)
	var ids: Array = Data.classes.keys()
	ids.sort_custom(func(a, b): return str(Data.cls(a).name) < str(Data.cls(b).name))
	var have: Array = ch.get("classes", []).map(func(c): return str(c.id))
	var fallback := ""
	for id in ids:
		if id in have:
			continue
		if fallback == "":
			fallback = str(id)
		if prereq_unmet(str(id), scores) == "":
			return str(id)
	return fallback if fallback != "" else "fighter"

## "" if the scores meet the class's multiclass prerequisite, else e.g. "Paladin: STR 13 and CHA 13".
static func prereq_unmet(class_id: String, scores: Dictionary) -> String:
	var prim: Array = Data.cls(class_id).get("primary", [])
	if prim.is_empty():
		return ""
	var any_of: bool = class_id == "fighter"  # Strength 13 or Dexterity 13
	var ok: bool = not any_of
	for a in prim:
		var met: bool = int(scores.get(a, 10)) >= 13
		ok = (ok or met) if any_of else (ok and met)
	if ok:
		return ""
	var names: Array = prim.map(func(a): return "%s 13" % str(a).to_upper())
	return "%s: %s" % [Data.cls(class_id).get("name", class_id), (" or " if any_of else " and ").join(names)]

static func prereq_text(class_id: String) -> String:
	var prim: Array = Data.cls(class_id).get("primary", [])
	var names: Array = prim.map(func(a): return "%s 13" % str(a).to_upper())
	return (" or " if class_id == "fighter" else " and ").join(names)

# ================================================================ what a level brings

## A copy of ch with one more level in class_id (no other choices made).
static func with_level(ch: Dictionary, class_id: String, subclass := "") -> Dictionary:
	var d := strip_history(ch)
	var found := false
	for c in d.classes:
		if c.id == class_id:
			c.level = int(c.level) + 1
			if subclass != "":
				c.subclass = subclass
			found = true
	if not found:
		d.classes.append({"id": class_id, "level": 1, "subclass": subclass})
	return d

## What taking the next level in class_id grants. Keys:
##   class_level, total, hit_die, new_class, multiclass, features, subclass_features, subclass_choice,
##   asi, pb_up, old_spell_level, new_spell_level, mc_armor, mc_weapons, mc_skills, slots_before, slots_after
static func gains(ch: Dictionary, class_id: String, subclass := "") -> Dictionary:
	var cd := Data.cls(class_id)
	var lv := Rules.class_level(ch, class_id) + 1
	var sub := subclass if subclass != "" else Rules.subclass_of(ch, class_id)
	var total := Rules.total_level(ch) if not ch.get("classes", []).is_empty() else 0
	var out := {"class": class_id, "class_level": lv, "total": total + 1, "hit_die": int(cd.get("hit_die", 8)),
		"new_class": lv == 1, "multiclass": lv == 1 and not ch.get("classes", []).is_empty(),
		"features": [], "subclass_features": [], "subclass": sub}
	for fid in cd.get("features", {}).get(str(lv), []):
		out.features.append(fid)
	var need_sub: bool = sub == "" and lv >= int(cd.get("subclass_level", 3)) and not cd.get("subclasses", []).is_empty()
	out.subclass_choice = need_sub
	if sub != "":
		var sd := Data.subclass(class_id, sub)
		# A subclass picked now grants every feature up to this level that wasn't there before.
		var from_lv: int = lv if Rules.subclass_of(ch, class_id) != "" else 1
		for k in sd.get("features", {}):
			if int(k) >= from_lv and int(k) <= lv:
				for fid in sd.features[k]:
					out.subclass_features.append(fid)
	out.asi = lv in cd.get("asi_levels", []).map(func(x): return int(x))
	out.pb_up = total >= 1 and Rules.prof_bonus(total + 1) > Rules.prof_bonus(total)
	var before := {"id": class_id, "level": lv - 1, "subclass": sub}
	var after := {"id": class_id, "level": lv, "subclass": sub}
	out.old_spell_level = Rules.max_spell_level_for(before) if lv > 1 else 0
	out.new_spell_level = Rules.max_spell_level_for(after)
	out.mc_armor = cd.get("mc_armor", []) if out.multiclass else []
	out.mc_weapons = cd.get("mc_weapons", []) if out.multiclass else []
	out.mc_skills = int(MC_SKILLS.get(class_id, 0)) if out.multiclass else 0
	var nxt := with_level(ch, class_id, sub) if not ch.get("classes", []).is_empty() else {"classes": [after]}
	out.slots_before = Rules.spell_slots(ch).slots if not ch.get("classes", []).is_empty() else []
	out.slots_after = Rules.spell_slots(nxt).slots
	out.pact_before = Rules.spell_slots(ch).pact if not ch.get("classes", []).is_empty() else {"count": 0, "level": 0}
	out.pact_after = Rules.spell_slots(nxt).pact
	return out

## Average hit points for one level of a hit die (fixed value, PHB).
static func hp_average(hit_die: int) -> int:
	return int(hit_die / 2) + 1

# ================================================================ class option limits

## Class choices with a limit: [{key, title, options, limit, chosen}] for this character.
## `key` is the character field holding the picks.
static func option_limits(ch: Dictionary) -> Array:
	var st := Rules.derive(ch)
	var f: Dictionary = st.features
	var feats: Array = st.feats
	var cl: Dictionary = st.class_levels
	var out: Array = []
	if f.has("fighting_style") or f.has("additional_fighting_style") or "fighting_initiate" in feats:
		var n := (1 if f.has("fighting_style") else 0) + (1 if f.has("additional_fighting_style") else 0) + (1 if "fighting_initiate" in feats else 0)
		out.append({"key": "fighting_styles", "title": "Fighting Styles", "options": style_options(ch, cl, feats), "limit": n})
	var man := 0
	if f.has("combat_superiority"):
		man += table_count(MANEUVERS_KNOWN, int(cl.get("fighter", 0)))
	if "martial_adept" in feats:
		man += 2
	if man > 0:
		out.append({"key": "maneuvers", "title": "Maneuvers", "options": Data.MANEUVERS, "limit": man})
	var mm := 0
	if f.has("metamagic"):
		mm += table_count(METAMAGIC_KNOWN, int(cl.get("sorcerer", 0)))
	if "metamagic_adept" in feats:
		mm += 2
	if mm > 0:
		out.append({"key": "metamagic", "title": "Metamagic", "options": Data.METAMAGIC, "limit": mm})
	var inv := 0
	if f.has("eldritch_invocations"):
		inv += table_count(INVOCATIONS_KNOWN, int(cl.get("warlock", 0)))
	if "eldritch_adept" in feats:
		inv += 1
	if inv > 0:
		# Only the invocations whose prerequisites (warlock level, pact boon) are met, plus any already picked.
		var opts := {}
		var boon := pact_boon_of(ch, f)
		for k in Data.INVOCATIONS:
			if invocation_unmet(k, int(cl.get("warlock", 0)), boon, knows_eldritch_blast(ch)) == "" or k in ch.get("invocations", []):
				opts[k] = Data.INVOCATIONS[k]
		out.append({"key": "invocations", "title": "Eldritch Invocations", "options": opts, "limit": inv})
	if f.has("infuse_item"):
		# Only infusions the artificer is high enough level for (Radiant Weapon: 6th), plus any already picked.
		var iopts := {}
		for k in Data.INFUSIONS:
			if int(cl.get("artificer", 0)) >= int(Inventory.INFUSION_LEVEL.get(k, 2)) or k in ch.get("infusions", []):
				iopts[k] = Data.INFUSIONS[k]
		out.append({"key": "infusions", "title": "Infusions known (%d items infused at a time)" % table_count(INFUSIONS_ACTIVE, int(cl.get("artificer", 0))), "options": iopts, "limit": table_count(INFUSIONS_KNOWN, int(cl.get("artificer", 0)))})
	for o in out:
		o["chosen"] = ch.get(o.key, []).size()
	return out

## Ranged forms a pact weapon may take with Improved Pact Weapon (XGtE p.57).
const PACT_RANGED := ["shortbow", "longbow", "light_crossbow", "heavy_crossbow"]

## Eldritch Invocation prerequisites: warlock level and pact boon (PHB p.110, XGtE p.56, TCoE p.70).
const INVOCATION_PREREQ := {
	"thirsting_blade": {"level": 5, "pact": "blade"}, "lifedrinker": {"level": 12, "pact": "blade"},
	"improved_pact_weapon": {"pact": "blade"}, "eldritch_smite": {"level": 5, "pact": "blade"},
	"voice_of_the_chain_master": {"pact": "chain"}, "investiture_of_the_chain_master": {"level": 5, "pact": "chain"},
	"gift_of_the_ever_living_ones": {"pact": "chain"}, "chains_of_carceri": {"level": 15, "pact": "chain"},
	"book_of_ancient_secrets": {"pact": "tome"}, "gift_of_the_protectors": {"level": 9, "pact": "tome"},
	"aspect_of_the_moon": {"pact": "tome"}, "far_scribe": {"level": 5, "pact": "tome"},
	"protection_of_the_talisman": {"level": 7, "pact": "talisman"}, "rebuke_of_the_talisman": {"pact": "talisman"},
	"bond_of_the_talisman": {"level": 12, "pact": "talisman"},
}

## Invocations that change Eldritch Blast, which the warlock must know (PHB p.110, XGtE p.56-57).
const EB_INVOCATIONS := ["agonizing_blast", "repelling_blast", "eldritch_spear", "grasp_of_hadar", "lance_of_lethargy"]

## Whether `ch` knows Eldritch Blast (as a warlock cantrip, from a Book of Shadows, or a feat).
static func knows_eldritch_blast(ch: Dictionary) -> bool:
	for k in ch.get("spells", {}):
		if "eldritch_blast" in ch.spells[k]:
			return true
	for fid in ch.get("feat_spells", {}):
		if ch.feat_spells[fid] is Dictionary and "eldritch_blast" in ch.feat_spells[fid].get("spells", []):
			return true
	return false

## What invocation `id` still needs ("" when a warlock of `level` with pact boon `boon` may take it).
static func invocation_unmet(id: String, level: int, boon: String, knows_eb := true) -> String:
	if id in EB_INVOCATIONS and not knows_eb:
		return "the Eldritch Blast cantrip"
	var p: Dictionary = INVOCATION_PREREQ.get(id, {})
	if level < int(p.get("level", 0)):
		return "warlock level %d" % int(p.level)
	if str(p.get("pact", "")) != "" and boon != str(p.pact):
		return "Pact of the %s" % str(p.pact).capitalize()
	return ""

## The pact boon a character has ("" before warlock 3rd). Pact of the Tome until another is picked.
static func pact_boon_of(ch: Dictionary, features: Dictionary = {}) -> String:
	var f: Dictionary = features if not features.is_empty() else Rules.derive(ch).features
	if not f.has("pact_boon"):
		return ""
	var b := str(ch.get("choices", {}).get("pact_boon", "tome"))
	return b if Data.PACT_BOONS.has(b) else "tome"

## Fighting styles each class may pick from (PHB, plus the Tasha's styles the game has). The fighter (and the
## Fighting Initiate feat) can take any; the College of Swords bard only Dueling or Two-Weapon Fighting.
const CLASS_STYLES := {
	"paladin": ["defense", "dueling", "great_weapon_fighting", "protection", "interception", "blind_fighting", "blessed_warrior"],
	"ranger": ["archery", "defense", "dueling", "two_weapon_fighting", "thrown_weapon_fighting", "blind_fighting", "druidic_warrior"],
	"swords": ["dueling", "two_weapon_fighting"],
}

const CLASS_ONLY_STYLES := ["blessed_warrior", "druidic_warrior"]

## The fighting styles this character's classes and feats let it choose from.
static func style_options(ch: Dictionary, cl: Dictionary, feats: Array) -> Dictionary:
	# Blessed Warrior (paladin) and Druidic Warrior (ranger) belong to their class (TCoE p.53, p.57).
	if int(cl.get("fighter", 0)) >= 1 or "fighting_initiate" in feats:
		var all: Dictionary = {}
		for k in Data.FIGHTING_STYLES:
			if not k in CLASS_ONLY_STYLES or (k == "blessed_warrior" and int(cl.get("paladin", 0)) >= 2) or (k == "druidic_warrior" and int(cl.get("ranger", 0)) >= 2) or k in ch.get("fighting_styles", []):
				all[k] = Data.FIGHTING_STYLES[k]
		return all
	var ok: Array = []
	if int(cl.get("paladin", 0)) >= 2: ok.append_array(CLASS_STYLES.paladin)
	if int(cl.get("ranger", 0)) >= 2: ok.append_array(CLASS_STYLES.ranger)
	for c in ch.get("classes", []):
		if str(c.get("id", "")) == "bard" and str(c.get("subclass", "")) == "swords" and int(c.get("level", 0)) >= 3:
			ok.append_array(CLASS_STYLES.swords)
	var out: Dictionary = {}
	for k in Data.FIGHTING_STYLES:
		if k in ok:
			out[k] = Data.FIGHTING_STYLES[k]
	return out

## Expertise slots from class levels and feats.
static func expertise_limit(ch: Dictionary) -> int:
	var n := 0
	for cid in EXPERTISE_BY_CLASS:
		n += table_count(EXPERTISE_BY_CLASS[cid], Rules.class_level(ch, cid))
	if "skill_expert" in Rules.all_feats(ch):
		n += 1
	return n

## Skills granted outright (background and race): these never use up a choice.
static func auto_skills(ch: Dictionary) -> Array:
	var out: Array = []
	for s in Crafting.bg_skills(ch) + Data.race(str(ch.get("race", ""))).get("skills", []) + Rules.domain_skills(ch).prof + Rules.race_choice_skills(ch):
		if not s in out:
			out.append(s)
	return out

## Where a character's skill choices come from: [{source, count, list}] (list ["*"] = any skill).
## First class: its skill count from its list; each later class: its multiclass skill (PHB p.164);
## race skill choices (half-elf, variant human, custom lineage); the Skill Expert feat.
static func skill_pools(ch: Dictionary) -> Array:
	var out: Array = []
	var cls: Array = ch.get("classes", [])
	for i in cls.size():
		var cid := str(cls[i].get("id", ""))
		var cd := Data.cls(cid)
		var n: int = int(cd.get("skill_count", 2)) if i == 0 else int(MC_SKILLS.get(cid, 0))
		if n > 0:
			out.append({"source": str(cd.get("name", cid)), "count": n, "list": cd.get("skill_list", [])})
	var race := Data.race(str(ch.get("race", "")))
	if int(race.get("skill_choices", 0)) > 0:
		out.append({"source": str(race.get("name", "Race")), "count": int(race.skill_choices), "list": ["*"]})
	if "skill_expert" in Rules.all_feats(ch):
		out.append({"source": "Skill Expert", "count": 1, "list": ["*"]})
	return out

## How many of `skills` can be placed in the pools' slots at once (bipartite matching: a skill on
## two lists goes wherever it leaves room for the others).
static func skills_placed(pools: Array, skills: Array) -> int:
	var slots: Array = []
	for p in pools:
		for k in int(p.count):
			slots.append(p.list)
	var owner: Array = []
	owner.resize(slots.size())
	owner.fill(-1)
	var placed := 0
	for i in skills.size():
		if _place_skill(i, skills, slots, owner, {}):
			placed += 1
	return placed

static func _place_skill(i: int, skills: Array, slots: Array, owner: Array, seen: Dictionary) -> bool:
	for j in slots.size():
		if seen.has(j):
			continue
		var lst: Array = slots[j]
		if not ("*" in lst or skills[i] in lst):
			continue
		seen[j] = true
		if int(owner[j]) == -1 or _place_skill(int(owner[j]), skills, slots, owner, seen):
			owner[j] = i
			return true
	return false

## The chosen skills (ch.skills minus the automatic ones).
static func chosen_skills(ch: Dictionary) -> Array:
	var auto := auto_skills(ch)
	var out: Array = []
	for s in ch.get("skills", []):
		if not s in auto and not s in out:
			out.append(s)
	return out

## Skill choices a character must make: how many skills can be chosen at most (all slots, unless the
## lists run out of skills not already granted).
static func skill_choice_count(ch: Dictionary) -> int:
	var auto := auto_skills(ch)
	var cand: Array = Data.SKILLS.keys().filter(func(s): return not s in auto)
	return skills_placed(skill_pools(ch), cand)

## Expertise options a character could take: proficient skills, and thieves' tools for a rogue.
static func expertise_options(ch: Dictionary) -> Array:
	var st := Rules.derive(ch)
	var out: Array = st.skill_prof.duplicate()
	if Rules.class_level(ch, "rogue") > 0 and "thieves_tools" in st.tools:
		out.append("thieves_tools")
	return out

## "" when skill proficiencies and expertise are exactly what the character's class, race, background
## and feats allow, else what to fix.
static func proficiency_problem(ch: Dictionary) -> String:
	if str(ch.get("background", "")) == "custom":
		var why := Crafting.custom_problem(ch)
		if why != "":
			return "Background: " + why
	var chs = ch.get("choices", {})
	if Rules.domain_skills(ch).exp.size() == 1 and chs is Dictionary:
		return "Blessings of Knowledge: pick two different skills."
	var chosen := chosen_skills(ch)
	var pools := skill_pools(ch)
	var need := skill_choice_count(ch)
	if skills_placed(pools, chosen) < chosen.size():
		return "Some chosen skills aren't on your lists, or there are too many: untick %s." % ("one" if chosen.size() - skills_placed(pools, chosen) == 1 else "some")
	if chosen.size() < need:
		return "Choose %d more skill%s." % [need - chosen.size(), "" if need - chosen.size() == 1 else "s"]
	var ex: Array = ch.get("expertise", [])
	var opts := expertise_options(ch)
	for e in ex:
		if not e in opts:
			return "Expertise in %s needs proficiency in it." % Data.pretty(str(e))
	var lim := mini(expertise_limit(ch), opts.size())
	if ex.size() > expertise_limit(ch):
		return "Too much Expertise: untick %d." % (ex.size() - expertise_limit(ch))
	if ex.size() < lim:
		return "Choose %d more Expertise." % (lim - ex.size())
	return ""

## Keyed choices a newly gained feature asks for (draconic ancestry, armor model...).
static func feature_choices(features: Array, ch: Dictionary = {}) -> Array:
	var out: Array = []
	# Spell Mastery (wizard 18th) and Signature Spells (20th): picked from the spellbook (`ch` is the sheet).
	if "spell_mastery" in features or "signature_spells" in features:
		var book: Array = Rules.wizard_spellbook(ch) if not ch.is_empty() else []
		for row in ch.get("classes", []):
			for gift in Rules.wizard_gift_spells(row):
				if not gift in book:
					book.append(gift)
		var by_level = func(lv: int) -> Array:
			var items: Array = book.filter(func(x): return int(Data.spell(str(x)).get("level", 0)) == lv).map(func(x): return [str(x), str(Data.spell(str(x)).get("name", x))])
			items.sort_custom(func(a, b): return a[1] < b[1])
			return items
		if "spell_mastery" in features:
			for lv in [1, 2]:
				var items: Array = by_level.call(lv)
				if not items.is_empty():
					var cur: Array = Rules.mastery_spells(ch, book).filter(func(x): return int(Data.spell(str(x)).get("level", 0)) == lv)
					out.append({"key": "mastery_%d" % lv, "title": "Spell Mastery: %s-level spell (free at its lowest level while prepared)" % ("1st" if lv == 1 else "2nd"),
						"items": items, "default": str(cur[0]) if not cur.is_empty() else str(items[0][0])})
		if "signature_spells" in features:
			var items3: Array = by_level.call(3)
			var sig: Array = Rules.signature_spells(ch, book)
			for i in 2:
				if items3.size() > i:
					out.append({"key": "signature_%d" % (i + 1), "title": "Signature Spell %d (3rd level: always prepared, free once per short rest)" % (i + 1),
						"items": items3, "default": str(sig[i]) if sig.size() > i else str(items3[i][0])})
	# Magical Secrets (bard 10th, 14th, 18th) and Additional Magical Secrets (Lore 6th): spells from other classes'
	# lists, a cantrip or of a level the bard can cast. Nothing is picked until the player picks.
	if "magical_secrets" in features or "additional_magical_secrets" in features:
		var bl: int = Rules.class_level(ch, "bard") if not ch.is_empty() else (10 if "magical_secrets" in features else 6)
		var max_lv: int = Rules.bard_max_spell(bl)
		var items: Array = []
		for sp in Data.spells.values():
			var slv := int(sp.get("level", 0))
			if slv <= max_lv and not "bard" in sp.get("classes", []):
				items.append([str(sp.id), "%s (%s)" % [str(sp.name), "cantrip" if slv == 0 else "level %d" % slv]])
		items.sort_custom(func(a, b): return a[1] < b[1])
		items.push_front(["", "(not chosen yet)"])
		if "magical_secrets" in features:
			for i in Rules.secret_count(bl):
				out.append({"key": "bard_secret_%d" % (i + 1), "title": "Magical Secrets: spell %d (any class; takes a place among spells known)" % (i + 1), "items": items, "default": ""})
		if "additional_magical_secrets" in features:
			for i in 2:
				out.append({"key": "lore_secret_%d" % (i + 1), "title": "Additional Magical Secrets: spell %d (any class; extra to spells known)" % (i + 1), "items": items, "default": ""})
	if "bonus_proficiencies" in features:
		var lsk: Array = Data.SKILLS.keys().map(func(k): return [k, Data.pretty(k)])
		lsk.sort_custom(func(a, b): return a[1] < b[1])
		for i in 3:
			out.append({"key": "lore_bonus_%d" % (i + 1), "title": "Bonus Proficiencies (College of Lore): skill %d" % (i + 1), "items": lsk, "default": Rules.LORE_BONUS_DEFAULT[i]})
	if "dragon_ancestor" in features or "draconic_resilience" in features:
		out.append({"key": "dragon_ancestor", "title": "Draconic ancestry", "items": [["acid", "Acid (black/copper)"], ["cold", "Cold (silver/white)"], ["fire", "Fire (brass/gold/red)"], ["lightning", "Lightning (blue/bronze)"], ["poison", "Poison (green)"]], "default": "fire"})
	# Divine Magic (Divine Soul 1st): the affinity sets the free spell.
	if "divine_magic" in features:
		out.append({"key": "divine_affinity", "title": "Divine Soul affinity (free spell)", "items": [["good", "Good (Cure Wounds)"], ["evil", "Evil (Inflict Wounds)"], ["law", "Law (Bless)"], ["chaos", "Chaos (Bane)"], ["neutrality", "Neutrality (Protection from Evil and Good)"]], "default": "good"})
	# Racial choices (race trait tags are passed in with the features).
	if "martial_training" in features:
		var mw: Array = []
		for w in Data.items.values():
			if str(w.get("kind", "")) == "weapon" and str(w.get("category", "")) == "martial":
				mw.append([str(w.id), str(w.name)])
		mw.sort_custom(func(a, b): return a[1] < b[1])
		out.append({"key": "hobgoblin_weapon_a", "title": "Martial Training: first martial weapon", "items": mw, "default": "longsword"})
		out.append({"key": "hobgoblin_weapon_b", "title": "Martial Training: second martial weapon", "items": mw, "default": "longbow"})
	if "hunters_lore" in features:
		var hl: Array = Rules.HUNTERS_LORE_SKILLS.map(func(k): return [k, Data.pretty(k)])
		out.append({"key": "lore_skill_a", "title": "Hunter's Lore: first skill", "items": hl, "default": "perception"})
		out.append({"key": "lore_skill_b", "title": "Hunter's Lore: second skill", "items": hl, "default": "survival"})
	if "dedicated_weapon" in features:
		var dw: Array = [["", "None"]] + Rules.dedicatable_weapons().map(func(k): return [k, str(Data.item(k).get("name", Data.pretty(k)))])
		out.append({"key": "dedicated_weapon", "title": "Dedicated Weapon: a weapon you are proficient with becomes a monk weapon", "items": dw, "default": ""})
	# Path of the Kensei (XGtE): one melee and one ranged kensei weapon at 3rd level, one more at 6th, 11th and 17th.
	if "path_of_the_kensei" in features:
		var kname = func(k): return [k, str(Data.item(k).get("name", Data.pretty(k)))]
		out.append({"key": "kensei_melee", "title": "Kensei weapon: melee (a monk weapon you are proficient with)", "items": Rules.kensei_choices(0).map(kname), "default": "longsword"})
		out.append({"key": "kensei_ranged", "title": "Kensei weapon: ranged", "items": Rules.kensei_choices(1).map(kname), "default": "longbow"})
		var kany: Array = [["", "None"]] + Rules.kensei_choices().map(kname)
		for row in [["one_with_the_blade", "kensei_3", "6th"], ["sharpen_the_blade", "kensei_4", "11th"], ["unerring_accuracy", "kensei_5", "17th"]]:
			if row[0] in features:
				out.append({"key": row[1], "title": "Kensei weapon: one more (%s level)" % row[2], "items": kany, "default": ""})
	# Faithful Summons (Circle of the Shepherd 14th): the four beasts that come when the druid falls.
	if "faithful_summons" in features:
		var fb: Array = Rules.faithful_beasts().map(func(k): return [k, "%s (CR %s)" % [str(Data.monster(k).get("name", k)), Data.cr_text(Data.monster(k).get("cr", 0))]])
		if not fb.is_empty():
			out.append({"key": "faithful_beast", "title": "Faithful Summons: the beasts that protect you (CR 2 or lower)", "items": fb, "default": str(fb[0][0])})
	# Mystic Arcanum (warlock 11th, 13th, 15th, 17th): one warlock spell of each level from 6th to 9th.
	if "mystic_arcanum" in features:
		var wl: int = Rules.class_level(ch, "warlock") if not ch.is_empty() else 11
		var cur: Array = Rules.mystic_arcana(ch) if not ch.is_empty() else []
		for lv in [6, 7, 8, 9]:
			if wl < 11 + 2 * (lv - 6):
				break
			var ids: Array = Rules.arcanum_choices(lv)
			if ids.is_empty():
				continue
			var pick: String = str(cur[lv - 6]) if cur.size() > lv - 6 else str(Rules.ARCANUM_DEFAULT[lv]) if str(Rules.ARCANUM_DEFAULT[lv]) in ids else str(ids[0])
			out.append({"key": "arcanum_%d" % lv, "title": "Mystic Arcanum: %dth-level spell (once per long rest, no slot)" % lv,
				"items": ids.map(func(x): return [str(x), str(Data.spell(x).name)]), "default": pick})
	if "natural_recovery" in features:
		var lands: Array = Rules.LAND_SPELLS.keys().map(func(k): return [k, str(k).capitalize()])
		out.append({"key": "land_type", "title": "Circle of the Land: your land (circle spells from 3rd level)", "items": lands, "default": "forest"})
	if "training_in_war_and_song" in features:
		var bw: Array = Rules.bladesinger_weapons().map(func(k): return [k, str(Data.item(k).get("name", Data.pretty(k)))])
		out.append({"key": "bladesong_weapon", "title": "Training in War and Song: one-handed melee weapon", "items": bw, "default": "rapier"})
	if "armor_model" in features:
		out.append({"key": "armor_model", "title": "Armor model", "items": [["guardian", "Guardian (Thunder Gauntlets, Defensive Field)"], ["infiltrator", "Infiltrator (Lightning Launcher, +5 ft speed)"]], "default": "guardian"})
	# Divine Domains.
	if "blessings_of_knowledge" in features:
		var ks: Array = [["arcana", "Arcana"], ["history", "History"], ["nature", "Nature"], ["religion", "Religion"]]
		out.append({"key": "knowledge_skill_a", "title": "Blessings of Knowledge: first skill (expertise)", "items": ks, "default": "arcana"})
		out.append({"key": "knowledge_skill_b", "title": "Blessings of Knowledge: second skill (expertise)", "items": ks, "default": "history"})
	if "implement_of_peace" in features:
		out.append({"key": "peace_skill", "title": "Implement of Peace skill", "items": [["insight", "Insight"], ["performance", "Performance"], ["persuasion", "Persuasion"]], "default": "persuasion"})
	if "order_proficiencies" in features:
		out.append({"key": "order_skill", "title": "Order Domain skill", "items": [["intimidation", "Intimidation"], ["persuasion", "Persuasion"]], "default": "persuasion"})
	if "blessing_of_the_forge" in features:
		out.append({"key": "forge_blessing", "title": "Blessing of the Forge", "items": [["armor", "Armor (+1 AC, nonmagical armor)"], ["weapon", "Weapon (+1 attack and damage, first nonmagical weapon)"]], "default": "armor"})
	if "otherworldly_glamour" in features:
		out.append({"key": "glamour_skill", "title": "Otherworldly Glamour skill", "items": [["deception", "Deception"], ["performance", "Performance"], ["persuasion", "Persuasion"]], "default": "persuasion"})
	# Master of Intrigue (Mastermind 3rd): two languages of your choice.
	if "master_of_intrigue" in features:
		var ll: Array = Crafting.LANGUAGES.filter(func(l): return l != "Common").map(func(l): return [l, l])
		out.append({"key": "mastermind_lang_a", "title": "Master of Intrigue: first language", "items": ll, "default": str(Crafting.MASTERMIND_LANGS[0][1])})
		out.append({"key": "mastermind_lang_b", "title": "Master of Intrigue: second language", "items": ll, "default": str(Crafting.MASTERMIND_LANGS[1][1])})
	# Whispers of the Dead (Phantom 3rd): change it after any rest, as the ghosts whisper something new.
	if "whispers_of_the_dead" in features:
		var wsk: Array = Data.SKILLS.keys().map(func(k): return [k, Data.pretty(k)])
		out.append({"key": "whispers_skill", "title": "Whispers of the Dead: borrowed skill (change it after a rest)", "items": wsk, "default": "perception"})
	# Subclass choices read by Rules / CombatEngine (c.choices).
	# Rune Carver (Rune Knight 3rd): two runes, a third at 7th (Runic Shield), a fourth at 10th (Great Stature), a fifth
	# at 15th (Master of Runes). Hill and Storm need 7th level (Rules.runes_known).
	if "rune_carver" in features:
		var low: Array = [["fire", "Fire Rune (hit: +2d6 fire, STR save or restrained)"], ["cloud", "Cloud Rune (reaction: an attack that hits turns to another creature)"], ["frost", "Frost Rune (bonus: +2 to STR and CON checks and saves for 10 minutes)"], ["stone", "Stone Rune (reaction: WIS save or charmed and incapacitated)"]]
		var high: Array = low + [["hill", "Hill Rune (poison resistance; bonus: resist B/P/S for 1 minute)"], ["storm", "Storm Rune (bonus: 1 minute of reactions giving advantage or disadvantage)"]]
		var keys: Array = [["rune_1", "first", "fire", low, ""], ["rune_2", "second", "stone", low, ""], ["rune_3", "third (7th level)", "frost", high, "runic_shield"],
			["rune_4", "fourth (10th level)", "cloud", high, "great_stature"], ["rune_5", "fifth (15th level)", "hill", high, "master_of_runes"]]
		for k in keys:
			if k[4] == "" or k[4] in features:
				out.append({"key": k[0], "title": "Rune Carver: %s rune" % k[1], "items": k[3], "default": k[2]})
	if "storm_aura" in features:
		out.append({"key": "storm_aura", "title": "Storm Herald environment", "items": [["desert", "Desert (fire damage around you; fire resistance at 6th)"], ["sea", "Sea (lightning bolt at one creature; lightning resistance)"], ["tundra", "Tundra (temporary HP for allies; cold resistance)"]], "default": "desert"})
	if "genies_wrath" in features:
		out.append({"key": "genie_kind", "title": "Genie patron", "items": [["dao", "Dao (bludgeoning)"], ["djinni", "Djinni (thunder)"], ["efreeti", "Efreeti (fire)"], ["marid", "Marid (cold)"]], "default": "efreeti"})
	if "defensive_tactics" in features:
		out.append({"key": "defensive_tactics", "title": "Hunter: Defensive Tactics", "items": [["escape_the_horde", "Escape the Horde (opportunity attacks against you have disadvantage)"], ["multiattack_defense", "Multiattack Defense (+4 AC against a creature's later attacks after it hits you)"], ["steel_will", "Steel Will (advantage on saves against being frightened)"]], "default": "multiattack_defense"})
	if "multiattack_volley" in features:
		out.append({"key": "multiattack_volley", "title": "Hunter: Multiattack", "items": [["volley", "Volley (ranged attack against every creature within 10 ft of a point)"], ["whirlwind", "Whirlwind Attack (melee attack against every creature within 5 ft)"]], "default": "whirlwind"})
	if "superior_hunters_defense" in features:
		out.append({"key": "superior_hunters_defense", "title": "Hunter: Superior Hunter's Defense", "items": [["evasion", "Evasion"], ["stand_against_the_tide", "Stand Against the Tide (a missed melee attack hits another creature)"], ["uncanny_dodge", "Uncanny Dodge (halve an attack's damage)"]], "default": "uncanny_dodge"})
	# Ranger: Tasha's optional class features or the PHB ones they replace.
	if "favored_enemy" in features:
		out.append({"key": "ranger_favored", "title": "Ranger 1st: Favored Foe or Favored Enemy", "items": [["foe", "Favored Foe (Tasha's): mark a creature you hit, extra damage once a turn"], ["enemy", "Favored Enemy (PHB): tracking and lore about one creature type"]], "default": "foe"})
	if "natural_explorer" in features:
		out.append({"key": "ranger_explorer", "title": "Ranger 1st: Deft Explorer or Natural Explorer", "items": [["deft", "Deft Explorer (Tasha's): expertise, then speed and climb/swim, then temporary HP"], ["natural", "Natural Explorer (PHB): a favored terrain for travel"]], "default": "deft"})
		var sk: Array = []
		for k in Data.SKILLS:
			sk.append([k, str(k).capitalize().replace("_", " ")])
		sk.sort_custom(func(a, b): return a[1] < b[1])
		out.append({"key": "canny_skill", "title": "Deft Explorer: expertise skill (one you are proficient in)", "items": sk, "default": "survival"})
	if "rangers_companion" in features:
		out.append({"key": "ranger_beast", "title": "Ranger's Companion beast", "items": CombatantFactory.ranger_beasts().map(func(mid): return [mid, CombatantFactory.ranger_beast_label(mid)]), "default": "wolf"})
	if "transmuters_stone" in features:
		out.append({"key": "transmuters_stone", "title": "Transmuter's Stone benefit", "items": [["darkvision", "Darkvision 60 ft"], ["speed", "+10 ft speed"], ["con_save", "Constitution save proficiency"], ["resist_fire", "Fire resistance"], ["resist_cold", "Cold resistance"], ["resist_acid", "Acid resistance"], ["resist_lightning", "Lightning resistance"], ["resist_thunder", "Thunder resistance"]], "default": "speed"})
	if "pact_boon" in features:
		out.append({"key": "pact_boon", "title": "Pact Boon", "items": Data.PACT_BOONS.keys().map(func(k): return [k, str(Data.PACT_BOONS[k])]), "default": "tome"})
		var wpn: Array = []
		for w in Data.items.values():
			if str(w.get("kind", "")) == "weapon" and (bool(w.get("melee", false)) or str(w.id) in PACT_RANGED):
				wpn.append([str(w.id), str(w.name) + ("" if bool(w.get("melee", false)) else " (needs Improved Pact Weapon)")])
		wpn.sort_custom(func(a, b): return a[1] < b[1])
		out.append({"key": "pact_weapon", "title": "Pact weapon form (Pact of the Blade)", "items": wpn, "default": "longsword"})
	if "fiendish_resilience" in features:
		var ft: Array = []
		for typ in Data.DAMAGE_TYPES:
			if typ != "force":
				ft.append([typ, typ.capitalize()])
		out.append({"key": "fiendish_resilience", "title": "Fiendish Resilience: resistance", "items": ft, "default": "fire"})
	return out

## "" if the character meets the feat's prerequisite, else what's missing.
static func feat_unmet(ch: Dictionary, feat_id: String) -> String:
	var p: Dictionary = FEAT_PREREQ.get(feat_id, {})
	if p.is_empty():
		return ""
	var st := Rules.derive(ch)
	if p.get("spellcasting", false) and st.casting.is_empty() and st.pact.count == 0:
		return "the ability to cast at least one spell"
	if p.has("armor") and not str(p.armor) in st.armor_prof:
		return "proficiency with %s armor" % p.armor
	if p.has("all"):
		for a in p.all:
			if int(st.scores.get(a, 10)) < int(p.all[a]):
				return "%s %d" % [str(a).to_upper(), int(p.all[a])]
	if p.has("any"):
		var ok := false
		for a in p.any:
			if int(st.scores.get(a, 10)) >= int(p.any[a]):
				ok = true
		if not ok:
			return " or ".join(p.any.keys().map(func(a): return "%s %d" % [str(a).to_upper(), int(p.any[a])]))
	return ""

# ================================================================ applying a level

## Apply one level-up. `pick` keys (all optional except class):
##   class, subclass, hp (int gained before CON), asi {type: "asi"|"feat", a, b, feat, feat_choice},
##   picks {field: [ids]} (fighting_styles, maneuvers...), skills [ids], expertise [ids],
##   spells {class_id: [ids]}, spellbook [ids], choices {key: value}, note
static func apply_level(ch: Dictionary, pick: Dictionary) -> Dictionary:
	var cid: String = pick["class"]
	var old_log := level_log(ch)
	var d := with_level(ch, cid, str(pick.get("subclass", "")))
	d.history = ch.get("history", []).duplicate(true)
	var cd := Data.cls(cid)
	var lv := Rules.class_level(d, cid)
	# Hit points: the first character level is always the die's maximum.
	var first_level: bool = Rules.total_level(d) == 1 and lv == 1 and d.classes.size() == 1
	if not first_level:
		var rolls: Dictionary = d.get("hp_rolls", {}).duplicate(true)
		var arr: Array = rolls.get(cid, []).duplicate()
		var idx: int = lv - (2 if d.classes[0].id == cid else 1)
		while arr.size() < idx:
			arr.append(hp_average(int(cd.get("hit_die", 8))))
		var gained: int = clampi(int(pick.get("hp", hp_average(int(cd.get("hit_die", 8))))), 1, int(cd.get("hit_die", 8)))
		if arr.size() > idx:
			arr[idx] = gained
		else:
			arr.append(gained)
		rolls[cid] = arr
		d.hp_rolls = rolls
	# Ability score improvement or feat.
	var asi: Dictionary = pick.get("asi", {})
	if not asi.is_empty():
		var entry := {"class": cid, "level": lv, "type": str(asi.get("type", "asi"))}
		if entry.type == "feat":
			entry.feat = str(asi.get("feat", ""))
			if asi.has("feat_choice") and str(asi.feat_choice) != "":
				var fc: Dictionary = d.get("feat_choices", {}).duplicate()
				fc[entry.feat] = str(asi.feat_choice)
				d.feat_choices = fc
			# Spells a feat grants (Rules.SPELL_FEATS): {class, ability, spells, rituals}.
			if asi.get("feat_spells", null) is Dictionary and not (asi.feat_spells as Dictionary).is_empty():
				var fsp: Dictionary = (d.get("feat_spells", {}) as Dictionary).duplicate(true) if d.get("feat_spells", {}) is Dictionary else {}
				fsp[entry.feat] = (asi.feat_spells as Dictionary).duplicate(true)
				d.feat_spells = fsp
		else:
			entry.a = str(asi.get("a", "str"))
			entry.b = str(asi.get("b", entry.a))
		var arr2: Array = d.get("asi", []).duplicate(true)
		arr2.append(entry)
		d.asi = arr2
		sort_asi(d)
	for key in pick.get("picks", {}):
		d[key] = (pick.picks[key] as Array).duplicate()
	for s in pick.get("skills", []):
		if not s in d.skills:
			d.skills.append(s)
	for s in pick.get("expertise", []):
		if not s in d.expertise:
			d.expertise.append(s)
	var spells: Dictionary = d.get("spells", {}).duplicate(true)
	for k in pick.get("spells", {}):
		spells[k] = (pick.spells[k] as Array).duplicate()
	d.spells = spells
	if pick.has("spellbook"):
		d.spellbook = (pick.spellbook as Array).duplicate()
	var choices: Dictionary = d.get("choices", {}).duplicate()
	for k in pick.get("choices", {}):
		choices[k] = pick.choices[k]
	d.choices = choices
	old_log.append(cid)
	d.level_log = old_log
	if str(pick.get("note", "")).strip_edges() != "":
		var plan := level_plan(d)
		var n: int = Rules.total_level(d)
		var saved: Array = d.get("level_plan", []).duplicate(true)
		while saved.size() < n:
			saved.append({"class": "", "note": ""})
		saved[n - 1] = {"class": cid, "note": str(pick.note).strip_edges()}
		d.level_plan = saved
	return d

## Keep ASI entries in the same order as Rules.asi_slots (the builder pairs them up by position),
## matching each slot to the entry made for that class and level.
static func sort_asi(ch: Dictionary) -> void:
	var slots := Rules.asi_slots(ch)
	var pool: Array = ch.get("asi", []).duplicate(true)
	var out: Array = []
	for sl in slots:
		var hit := -1
		for i in pool.size():
			if str(pool[i].get("class", "")) == sl.class and int(pool[i].get("level", 0)) == int(sl.level):
				hit = i
				break
		if hit < 0:
			# Older saves have entries without class/level: take them in order.
			for i in pool.size():
				if not pool[i].has("class"):
					hit = i
					break
		if hit >= 0:
			var e: Dictionary = pool[hit]
			pool.remove_at(hit)
			e["class"] = sl.class
			e["level"] = int(sl.level)
			out.append(e)
		else:
			out.append({"class": sl.class, "level": int(sl.level), "type": "asi", "a": "str", "b": "str"})
	ch.asi = out

# ================================================================ history

static func strip_history(ch: Dictionary) -> Dictionary:
	var d := ch.duplicate(true)
	d.erase("history")
	return d

## Save a copy of the sheet as it is now into its history (newest last, oldest dropped past HISTORY_MAX).
static func push_history(ch: Dictionary, label: String) -> void:
	var hist: Array = ch.get("history", [])
	hist.append({"t": int(Time.get_unix_time_from_system()), "label": label, "level": Rules.total_level(ch),
		"summary": Rules.class_summary(ch), "data": strip_history(ch)})
	while hist.size() > HISTORY_MAX:
		hist.pop_front()
	ch.history = hist

## The sheet as it was at history entry `index`. The current version goes into the history first,
## so a restore can itself be undone. XP and the DM's level grant are kept (they aren't the player's to roll back).
static func restore(ch: Dictionary, index: int) -> Dictionary:
	var hist: Array = ch.get("history", [])
	if index < 0 or index >= hist.size():
		return ch
	var entry: Dictionary = hist[index]
	var cur := ch.duplicate(true)
	push_history(cur, "Before restoring \"%s\"" % entry.get("label", "backup"))
	var d: Dictionary = (entry.data as Dictionary).duplicate(true)
	d.history = cur.history
	d.id = ch.get("id", d.get("id", ""))
	d.xp = int(ch.get("xp", d.get("xp", 0)))
	d.level_cap = int(ch.get("level_cap", d.get("level_cap", 0)))
	d.portrait = ch.get("portrait", d.get("portrait", ""))
	return d

## Short "what changed" lines between two sheets, for the review step and the history list.
static func diff_lines(a: Dictionary, b: Dictionary) -> Array:
	var sa := Rules.derive(a)
	var sb := Rules.derive(b)
	var out: Array = []
	var num = func(label: String, x, y) -> void:
		if str(x) != str(y):
			out.append("%s: %s → %s" % [label, str(x), str(y)])
	num.call("Level", sa.level, sb.level)
	num.call("Classes", Rules.class_summary(a), Rules.class_summary(b))
	num.call("Max HP", sa.max_hp, sb.max_hp)
	num.call("Proficiency bonus", "+%d" % sa.prof, "+%d" % sb.prof)
	num.call("AC", sa.ac, sb.ac)
	num.call("Speed", "%d ft" % sa.speed, "%d ft" % sb.speed)
	num.call("Initiative", Rules.fmt_mod(sa.initiative), Rules.fmt_mod(sb.initiative))
	num.call("Hit dice", sa.hit_dice, sb.hit_dice)
	for ab in Data.ABILITIES:
		num.call(ab.to_upper(), sa.scores[ab], sb.scores[ab])
	num.call("Attacks per Attack action", sa.vals.attacks, sb.vals.attacks)
	var slot_txt = func(st: Dictionary) -> String:
		var parts: PackedStringArray = []
		for i in st.slots.size():
			parts.append("%d×L%d" % [int(st.slots[i]), i + 1])
		if st.pact.count > 0:
			parts.append("pact %d×L%d" % [int(st.pact.count), int(st.pact.level)])
		return ", ".join(parts) if not parts.is_empty() else "none"
	num.call("Spell slots", slot_txt.call(sa), slot_txt.call(sb))
	var fa: Array = sa.feature_info.map(func(x): return x.name)
	var new_f: Array = []
	for fi in sb.feature_info:
		if not fi.name in fa and not fi.name in new_f:
			new_f.append(fi.name)
	if not new_f.is_empty():
		out.append("New features: " + ", ".join(new_f))
	var lost: Array = []
	var fb: Array = sb.feature_info.map(func(x): return x.name)
	for n in fa:
		if not n in fb and not n in lost:
			lost.append(n)
	if not lost.is_empty():
		out.append("Features removed: " + ", ".join(lost))
	for e in sb.casting:
		var before: Array = []
		for e2 in sa.casting:
			if e2["class"] == e["class"]:
				before = e2.spells
		var added: Array = e.spells.filter(func(x): return not x in before).map(func(x): return Data.spell(x).get("name", x))
		var removed: Array = before.filter(func(x): return not x in e.spells).map(func(x): return Data.spell(x).get("name", x))
		if not added.is_empty():
			out.append("%s spells added: %s" % [e.name, ", ".join(added)])
		if not removed.is_empty():
			out.append("%s spells removed: %s" % [e.name, ", ".join(removed)])
	var sk_new: Array = sb.skill_prof.filter(func(x): return not x in sa.skill_prof).map(func(x): return Data.pretty(x))
	if not sk_new.is_empty():
		out.append("New skill proficiencies: " + ", ".join(sk_new))
	var ex_new: Array = b.get("expertise", []).filter(func(x): return not x in a.get("expertise", [])).map(func(x): return Data.pretty(x))
	if not ex_new.is_empty():
		out.append("New expertise: " + ", ".join(ex_new))
	var fe_new: Array = sb.feats.filter(func(x): return not x in sa.feats).map(func(x): return Data.feat(x).get("name", x))
	if not fe_new.is_empty():
		out.append("New feats: " + ", ".join(fe_new))
	for key in ["fighting_styles", "maneuvers", "metamagic", "invocations", "infusions"]:
		var na: Array = b.get(key, []).filter(func(x): return not x in a.get(key, []))
		if not na.is_empty():
			out.append("%s: + %s" % [Data.pretty(key), ", ".join(na.map(func(x): return Data.pretty(x)))])
	var ap_new: Array = sb.armor_prof.filter(func(x): return not x in sa.armor_prof)
	var wp_new: Array = sb.weapon_prof.filter(func(x): return not x in sa.weapon_prof)
	if not ap_new.is_empty() or not wp_new.is_empty():
		out.append("New proficiencies: " + ", ".join((ap_new + wp_new).map(func(x): return Data.pretty(x))))
	return out
