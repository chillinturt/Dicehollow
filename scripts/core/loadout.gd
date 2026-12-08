class_name Loadout
## Starting equipment (PHB chapter 3; the artificer's from Tasha's Cauldron): each class's (a)/(b)/(c) choices,
## the best pick for a character's scores, and what a new hero sells before setting out (half price, as at a
## shop: PHB chapter 5). The user's calls (armory chat 2, 2026-12-05): only the PHB choices (no free budget),
## leftovers sell for half their price, and a one-line note says why the pick was made.
##
## A sheet built here carries ch.loadout = {"cls", "auto", "picks": {"<choice>": option index}, "any": {"<slot>":
## item id}, "sold": [[id, qty]], "sold_cp", "why", "sig", "key"}. While "auto" is on and the pack is still exactly
## what was built (sig), the builder picks again whenever scores, race, class, background or style change. A
## hand-made change (a pick, the shop, the pack) freezes it; "Pick best loadout" starts over.

## Item tokens: "id" or "id:qty"; "?simple", "?simple_melee", "?martial", "?martial_melee" = any weapon of that
## kind, "?instrument" = any musical instrument, "?arcane_focus" = any arcane focus. "id!" = only for a character
## proficient with it (the cleric's warhammer and chain mail).
const OPTIONS := {
	"barbarian": {"fixed": ["explorers_pack", "javelin:4"], "choices": [
		[["greataxe"], ["?martial_melee"]],
		[["handaxe:2"], ["?simple"]]]},
	"bard": {"fixed": ["leather", "dagger"], "choices": [
		[["rapier"], ["longsword"], ["?simple"]],
		[["diplomats_pack"], ["entertainers_pack"]],
		[["lute"], ["?instrument"]]]},
	"cleric": {"fixed": ["shield", "holy_symbol_emblem"], "choices": [
		[["mace"], ["warhammer!"]],
		[["scale_mail"], ["leather"], ["chain_mail!"]],
		[["light_crossbow", "crossbow_bolts:20"], ["?simple"]],
		[["priests_pack"], ["explorers_pack"]]]},
	"druid": {"fixed": ["leather", "explorers_pack", "druidic_focus_mistletoe"], "choices": [
		[["shield"], ["?simple"]],
		[["scimitar"], ["?simple_melee"]]]},
	"fighter": {"fixed": [], "choices": [
		[["chain_mail"], ["leather", "longbow", "arrows:20"]],
		[["?martial", "shield"], ["?martial", "?martial"]],
		[["light_crossbow", "crossbow_bolts:20"], ["handaxe:2"]],
		[["dungeoneers_pack"], ["explorers_pack"]]]},
	"monk": {"fixed": ["dart:10"], "choices": [
		[["shortsword"], ["?simple"]],
		[["dungeoneers_pack"], ["explorers_pack"]]]},
	"paladin": {"fixed": ["chain_mail", "holy_symbol_emblem"], "choices": [
		[["?martial", "shield"], ["?martial", "?martial"]],
		[["javelin:5"], ["?simple_melee"]],
		[["priests_pack"], ["explorers_pack"]]]},
	"ranger": {"fixed": ["longbow", "arrows:20"], "choices": [
		[["scale_mail"], ["leather"]],
		[["shortsword:2"], ["?simple_melee", "?simple_melee"]],
		[["dungeoneers_pack"], ["explorers_pack"]]]},
	"rogue": {"fixed": ["leather", "dagger:2", "thieves_tools"], "choices": [
		[["rapier"], ["shortsword"]],
		[["shortbow", "arrows:20"], ["shortsword"]],
		[["burglars_pack"], ["dungeoneers_pack"], ["explorers_pack"]]]},
	"sorcerer": {"fixed": ["dagger:2"], "choices": [
		[["light_crossbow", "crossbow_bolts:20"], ["?simple"]],
		[["component_pouch"], ["?arcane_focus"]],
		[["dungeoneers_pack"], ["explorers_pack"]]]},
	"warlock": {"fixed": ["leather", "?simple", "dagger:2"], "choices": [
		[["light_crossbow", "crossbow_bolts:20"], ["?simple"]],
		[["component_pouch"], ["?arcane_focus"]],
		[["scholars_pack"], ["dungeoneers_pack"]]]},
	"wizard": {"fixed": ["spellbook"], "choices": [
		[["quarterstaff"], ["dagger"]],
		[["component_pouch"], ["?arcane_focus"]],
		[["scholars_pack"], ["explorers_pack"]]]},
	"artificer": {"fixed": ["?simple", "?simple", "light_crossbow", "crossbow_bolts:20", "thieves_tools", "dungeoneers_pack"], "choices": [
		[["studded_leather"], ["scale_mail"]]]},
}

## Gear the game has no use for (no rule reads it): sold before setting out. Light, food, water, rope, tools,
## focuses and climbing gear stay. Robes stay for an artificer (Mind Sharpener goes on armor or robes).
const JUNK := ["pouch", "backpack", "clothes_common", "clothes_fine", "clothes_travelers", "clothes_costume", "robes",
	"sealing_wax", "soap", "perfume", "bell", "string", "mess_kit", "pot_iron", "chest", "case_map", "book", "ink",
	"ink_pen", "parchment", "paper"]
## Classes that need a free hand for a focus or somatic components (a cleric's or paladin's holy symbol can be
## an emblem on the shield).
const HAND_CASTERS := ["wizard", "sorcerer", "warlock", "bard", "druid", "artificer"]
## Expected hit chance is worked out against this AC (a goblin, an orc, a bandit captain all sit near it).
const TARGET_AC := 13

# ================================================================ reading the options

static func options_for(class_id: String) -> Dictionary:
	return OPTIONS.get(class_id, {})

static func first_class(ch: Dictionary) -> String:
	var cl = ch.get("classes", [])
	return str(cl[0].get("id", "")) if cl is Array and not cl.is_empty() and cl[0] is Dictionary else ""

## [id, qty, gated] for "id", "id:qty" or "id!".
static func parse(tok: String) -> Array:
	var gated := tok.ends_with("!")
	var t := tok.trim_suffix("!")
	var qty := 1
	if ":" in t:
		qty = int(t.get_slice(":", 1))
		t = t.get_slice(":", 0)
	return [t, qty, gated]

static func is_any(tok: String) -> bool:
	return tok.begins_with("?")

## Every item an "any" token can be.
static func any_pool(tok: String) -> Array:
	var out: Array = []
	for d in Data.items.values():
		if d.has("base") or Inventory.is_magic(d):
			continue
		var id := str(d.get("id", ""))
		match tok:
			"?instrument":
				if str(d.get("tool", "")) == "instrument":
					out.append(id)
			"?arcane_focus":
				if id.begins_with("arcane_focus_"):
					out.append(id)
			_:
				if str(d.get("kind", "")) != "weapon" or Inventory.is_firearm(d):
					continue
				var cat := "martial" if tok.begins_with("?martial") else "simple"
				if str(d.get("category", "")) != cat:
					continue
				if tok.ends_with("_melee") and not bool(d.get("melee", false)):
					continue
				out.append(id)
	out.sort()
	return out

static func any_label(tok: String) -> String:
	return {"?simple": "any simple weapon", "?simple_melee": "any simple melee weapon", "?martial": "any martial weapon",
		"?martial_melee": "any martial melee weapon", "?instrument": "any musical instrument", "?arcane_focus": "an arcane focus"}.get(tok, tok)

## "Light crossbow and 20 bolts", "Two handaxes", "Any martial weapon and a shield".
static func option_label(opt: Array) -> String:
	var parts: PackedStringArray = []
	for tok in opt:
		if is_any(str(tok)):
			parts.append(any_label(str(tok)))
			continue
		var p := parse(str(tok))
		var d := Data.item(str(p[0]))
		var nm := str(d.get("name", p[0])).to_lower()
		if str(p[0]) == "shield":
			nm = "a shield"
		var q := int(p[1])
		if q > 1:
			var bundle := str(d.get("cat", "")) == "ammo"
			nm = "%s %s" % [str(q) if bundle or q > 5 else ["", "", "two", "three", "four", "five"][q], nm if nm.ends_with("s") else nm + "s"]
		if bool(p[2]):
			nm += " (if proficient)"
		parts.append(nm)
	var s := " and ".join(parts) if parts.size() <= 2 else ", ".join(parts.slice(0, parts.size() - 1)) + " and " + parts[-1]
	return s.substr(0, 1).to_upper() + s.substr(1)

## The slot key of an "any" token: "f.<i>" in the fixed list, "c<choice>.<option>.<i>" in a choice.
static func slot_key(ci: int, oi: int, ti: int) -> String:
	return "f.%d" % ti if ci < 0 else "c%d.%d.%d" % [ci, oi, ti]

## Can this character take option `opt`? (A gated item needs proficiency.)
static func option_ok(ctx: Dictionary, opt: Array) -> bool:
	for tok in opt:
		if is_any(str(tok)):
			continue
		var p := parse(str(tok))
		if bool(p[2]) and not _proficient(ctx, Data.item(str(p[0]))):
			return false
	return true

# ================================================================ the character, as the picker sees it

## What the picker needs to know about `ch`, from one derive of its sheet with nothing carried.
static func context(ch: Dictionary) -> Dictionary:
	var bare := ch.duplicate(true)
	bare.inventory = []
	bare.equipment = {"armor": "", "shield": false, "weapons": [], "weapon_bonus": 0, "armor_bonus": 0}
	var st := Rules.derive(bare)
	var race := Data.race(str(ch.get("race", "")))
	var cls := first_class(ch)
	var styles: Array = ch.get("fighting_styles", []) if ch.get("fighting_styles", null) is Array else []
	var feats: Array = st.get("feats", [])
	var classic: Array = Data.cls(cls).get("default_equipment", {}).get("weapons", [])
	return {
		"st": st, "mods": st.mods, "pb": int(st.prof), "scores": st.scores, "styles": styles, "cls": cls,
		"small": str(race.get("size", "medium")) in ["small", "tiny"], "tags": st.get("tags", {}), "features": st.get("features", {}),
		"armor_prof": st.get("armor_prof", []), "weapon_prof": st.get("weapon_prof", []),
		"stealth_prof": "stealth" in st.get("skill_prof", []),
		"hand_caster": cls in HAND_CASTERS and not "war_caster" in feats,
		"unarmored": int(st.ac), "unarmored_note": str(st.ac_note), "classic": classic,
		"capacity": 15.0 * float(st.scores.str) * float(st.get("carry_mult", 1.0)), "ev": {},
		# An off-hand swing costs the bonus action, which a rogue (Cunning Action) or monk (Martial Arts) uses well.
		"off_weight": 0.25 if cls in ["rogue", "monk"] else 0.5,
	}

static func _proficient(ctx: Dictionary, d: Dictionary) -> bool:
	match str(d.get("kind", "")):
		"weapon":
			return Rules.is_proficient_weapon(d, ctx.weapon_prof)
		"armor":
			return str(d.get("category", "")) in ctx.armor_prof
		"shield":
			return "shield" in ctx.armor_prof
	return true

# ================================================================ how good a weapon is

static func _monk_w(ctx: Dictionary, w: Dictionary) -> bool:
	return ctx.features.has("martial_arts") and Rules.is_monk_weapon(w)

static func _ability_mod(ctx: Dictionary, w: Dictionary, shot: bool) -> int:
	if shot:
		return int(ctx.mods.dex)
	var m := int(ctx.mods.str)
	if "finesse" in w.get("props", []) or _monk_w(ctx, w):
		m = maxi(m, int(ctx.mods.dex))
	return m

## Average of a damage die with Great Weapon Fighting (rerolling 1s and 2s once).
static func _gwf_avg(die: String) -> float:
	var n := int(die.get_slice("d", 0)) if die.get_slice("d", 0).is_valid_int() else 1
	var size := int(die.get_slice("d", 1))
	if size <= 2:
		return Dice.average(die)
	var avg_one := (size + 1) / 2.0
	var high := 0.0
	for f in range(3, size + 1):
		high += f
	return n * (2.0 * avg_one + high) / size

## Expected damage of one attack against TARGET_AC. mode: "1h", "2h" (versatile in two hands or a two-handed
## weapon), "throw", "shoot"; off: an off-hand swing (no positive modifier without Two-Weapon Fighting).
static func weapon_ev(ctx: Dictionary, wid: String, mode: String, off := false) -> float:
	var key := "%s|%s|%s" % [wid, mode, off]
	if ctx.ev.has(key):
		return float(ctx.ev[key])
	var w := Data.item(wid)
	var shot := mode == "shoot"
	var ab := _ability_mod(ctx, w, shot)
	var hit := ab + (int(ctx.pb) if _proficient(ctx, w) else 0)
	var ranged := shot or mode == "throw"
	if ranged and "archery" in ctx.styles:
		hit += 2
	var p := clampf((21.0 - (TARGET_AC - hit)) / 20.0, 0.05, 0.95)
	if ctx.small and "heavy" in w.get("props", []):
		p *= p   # disadvantage
	var die := str(w.get("damage", "1"))
	if mode == "2h" and "versatile" in w.get("props", []):
		die = str(w.get("versatile", die))
	if _monk_w(ctx, w) and not shot and ctx.st.has("vals") and Dice.average("1d%d" % int(ctx.st.vals.martial_die)) > Dice.average(die):
		die = "1d%d" % int(ctx.st.vals.martial_die)
	var avg := Dice.average(die)
	if mode == "2h" and "great_weapon_fighting" in ctx.styles and bool(w.get("melee", false)):
		avg = _gwf_avg(die)
	var bonus: float = ab
	if off and not "two_weapon_fighting" in ctx.styles:
		bonus = mini(ab, 0)
	if mode == "1h" and not off and "dueling" in ctx.styles and bool(w.get("melee", false)):
		bonus += 2
	if mode == "throw" and "thrown_weapon_fighting" in ctx.styles:
		bonus += 2
	# Rage adds 2 to Strength melee damage (counted as raging three fights in four).
	if ctx.features.has("rage") and not ranged and _ability_mod(ctx, w, false) == int(ctx.mods.str) and bool(w.get("melee", false)):
		bonus += 1.5
	var ev := p * maxf(avg + bonus, 1.0)
	ctx.ev[key] = ev
	return ev

static func _needs_ammo(w: Dictionary) -> String:
	return str(w.get("ammo", ""))

# ================================================================ wearing and wielding a set of items

## The best way to wear and wield `items` ({id: qty}) for this character:
## {"score", "armor", "shield" (in hand), "main": [ids], "alt": [ids], "alt_shield", "used": {id: qty}}.
static func plan(ctx: Dictionary, items: Dictionary) -> Dictionary:
	var melee: Array = []
	var ranged: Array = []   # [id, mode, hands]
	var shield_ok: bool = items.has("shield") and _proficient(ctx, Data.item("shield"))
	var armors: Array = [""]
	for id in items:
		var d := Data.item(str(id))
		match str(d.get("kind", "")):
			"armor":
				if _proficient(ctx, d) and not ctx.tags.has("natural_armor_17"):
					armors.append(str(id))
			"weapon":
				# Small heroes leave heavy weapons alone (disadvantage on every attack).
				if ctx.small and "heavy" in d.get("props", []):
					continue
				if bool(d.get("melee", false)):
					melee.append(str(id))
					if "thrown" in d.get("props", []):
						ranged.append([str(id), "throw", 1])
				else:
					var ammo := _needs_ammo(d)
					if ammo == "" or int(items.get(ammo, 0)) > 0 or "thrown" in d.get("props", []):
						ranged.append([str(id), "throw" if "thrown" in d.get("props", []) else "shoot", 2 if "two_handed" in d.get("props", []) else 1])
	melee.sort()
	ranged.sort()
	# Armor: the best with and without a shield (AC less the costs of heavy armor and noisy armor).
	var best_armor := {}
	for with_shield in [false, true]:
		if with_shield and not shield_ok:
			continue
		var top := -999.0
		var pick := ""
		for a in armors:
			var v := _armor_value(ctx, str(a), with_shield)
			if v > top + 0.0001 or (absf(v - top) <= 0.0001 and _cheaper(str(a), pick)):
				top = v
				pick = str(a)
		best_armor[with_shield] = [pick, top]
	# Every way to hold weapons in the main hand(s).
	var arrs: Array = []   # {main, shield, ev, full}
	for m in melee:
		var w := Data.item(str(m))
		var props: Array = w.get("props", [])
		if "two_handed" in props:
			arrs.append({"main": [m], "shield": false, "ev": weapon_ev(ctx, m, "2h"), "full": false})
			continue
		var one := weapon_ev(ctx, m, "1h")
		if shield_ok:
			arrs.append({"main": [m], "shield": true, "ev": one, "full": true})
		if "versatile" in props and not "dueling" in ctx.styles:
			arrs.append({"main": [m], "shield": false, "ev": weapon_ev(ctx, m, "2h"), "full": false})
		else:
			arrs.append({"main": [m], "shield": false, "ev": one, "full": false})
		if "light" in props:
			for m2 in melee:
				var w2 := Data.item(str(m2))
				if not "light" in w2.get("props", []) or (m2 == m and int(items.get(m, 0)) < 2):
					continue
				var plain: float = _plain_ev(ctx, m) if "dueling" in ctx.styles else weapon_ev(ctx, m, "1h")
				arrs.append({"main": [m, m2], "shield": false, "ev": plain + float(ctx.off_weight) * weapon_ev(ctx, m2, "1h", true), "full": true})
	if arrs.is_empty():
		arrs.append({"main": [], "shield": false, "ev": clampf((21.0 - (TARGET_AC - int(ctx.mods.str) - int(ctx.pb))) / 20.0, 0.05, 0.95) * maxf(1.0 + int(ctx.mods.str), 1.0), "full": false})
	var best := {"score": -9999.0}
	# Melee in hand, a ranged weapon in the other set.
	for a in arrs:
		var backup := 0.0
		var alt: Array = []
		for r in ranged:
			var rid := str(r[0])
			var in_main := int(a.main.count(rid))
			var ev := weapon_ev(ctx, rid, str(r[1]))
			if in_main > 0 and int(items.get(rid, 0)) <= in_main:
				ev *= 0.6   # throwing the weapon you fight with
			elif ev > backup:
				alt = [rid]
			backup = maxf(backup, ev)
		var arm: Array = best_armor[bool(a.shield)]
		var score: float = float(arm[1]) + float(a.ev) + 0.5 * backup - (1.5 if a.full and ctx.hand_caster else 0.0)
		var cand := {"score": score, "armor": arm[0], "shield": a.shield, "main": a.main, "alt": alt, "alt_shield": false}
		if _better(cand, best, ctx):
			best = cand
	# A ranged weapon in hand, melee in the other set. (A thrown melee weapon is a melee weapon in hand: see above.)
	for r in ranged:
		var rid := str(r[0])
		var hands := int(r[2])
		if bool(Data.item(rid).get("melee", false)):
			continue
		var ev := weapon_ev(ctx, rid, str(r[1]))
		var mb := 0.0
		var malt: Dictionary = {}
		for a in arrs:
			if float(a.ev) > mb and not (rid in a.main and int(items.get(rid, 0)) <= 1):
				mb = float(a.ev)
				malt = a
		for with_shield in [false, true]:
			if with_shield and (hands > 1 or not shield_ok):
				continue
			var arm: Array = best_armor[with_shield]
			var full: bool = with_shield
			var score: float = float(arm[1]) + ev + 0.5 * mb - (1.5 if full and ctx.hand_caster else 0.0)
			# An archer (Archery style) fights from range, where armor matters less.
			if "archery" in ctx.styles:
				score += 2.5
			var alt: Array = malt.get("main", []).duplicate()
			var cand := {"score": score, "armor": arm[0], "shield": with_shield, "main": [rid], "alt": alt, "alt_shield": not with_shield and bool(malt.get("shield", false))}
			if _better(cand, best, ctx):
				best = cand
	# What the plan uses: thrown weapons keep their whole stack.
	var used := {}
	for wid in best.main + best.alt:
		var d := Data.item(str(wid))
		if "thrown" in d.get("props", []):
			used[wid] = int(items.get(wid, 1))
		else:
			used[wid] = mini(int(used.get(wid, 0)) + 1, int(items.get(wid, 1)))
		var ammo := _needs_ammo(d)
		if ammo != "" and items.has(ammo):
			used[ammo] = int(items[ammo])
	if str(best.armor) != "":
		used[best.armor] = 1
	if best.shield or best.alt_shield:
		used["shield"] = 1
	best.used = used
	return best

## A weapon's expected damage swung one-handed without the Dueling bonus (two weapons rule Dueling out).
static func _plain_ev(ctx: Dictionary, wid: String) -> float:
	var styles: Array = ctx.styles
	ctx.styles = styles.filter(func(s): return s != "dueling")
	var saved: Dictionary = ctx.ev
	ctx.ev = {}
	var v := weapon_ev(ctx, wid, "1h")
	ctx.ev = saved
	ctx.styles = styles
	return v

## AC from armor `a` ("" = none) and maybe a shield, less what heavy or noisy armor costs this character.
static func armor_ac(ctx: Dictionary, a: String, with_shield: bool) -> int:
	var dex := int(ctx.mods.dex)
	var ac := int(ctx.unarmored)
	if a != "":
		var d := Data.item(a)
		var dex_max := int(d.get("dex_max", 99))
		ac = int(d.get("base", 10)) + (0 if dex_max == 0 else mini(dex, dex_max))
		if "defense" in ctx.styles:
			ac += 1
		if ctx.features.has("soul_of_the_forge") and str(d.get("category", "")) == "heavy":
			ac += 1
		if ctx.tags.has("integrated_protection"):
			ac += 1
	elif with_shield and ctx.features.has("unarmored_defense_monk") and ctx.unarmored_note == "Unarmored Defense" and not ctx.features.has("unarmored_defense_barbarian"):
		ac = 10 + dex   # a monk's Unarmored Defense needs no shield
	if with_shield:
		ac += 2
	return ac

static func _armor_value(ctx: Dictionary, a: String, with_shield: bool) -> float:
	var v := float(armor_ac(ctx, a, with_shield))
	if a != "":
		var d := Data.item(a)
		if int(d.get("str", 0)) > int(ctx.scores.str) and not ctx.tags.has("dwarf_armor_speed"):
			v -= 2.0   # speed -10 ft
		if bool(d.get("stealth_dis", false)):
			v -= 1.5 if ctx.stealth_prof else 0.3
	return v

static func _cheaper(a: String, b: String) -> bool:
	var pa := int(Data.item(a).get("price", 0)) if a != "" else 0
	var pb := int(Data.item(b).get("price", 0)) if b != "" else 0
	return pa < pb

## Ties go to the class's classic weapons (classes.json default_equipment), then cheaper, then lighter.
static func _better(a: Dictionary, b: Dictionary, ctx: Dictionary) -> bool:
	var d := float(a.score) - float(b.get("score", -9999.0))
	if absf(d) > 0.0001:
		return d > 0
	var ca := _classic_n(a, ctx)
	var cb := _classic_n(b, ctx)
	if ca != cb:
		return ca > cb
	var pa := _cost(a)
	var pb := _cost(b)
	if pa != pb:
		return pa < pb
	return false

static func _classic_n(p: Dictionary, ctx: Dictionary) -> int:
	var n := 0
	for wid in p.get("main", []) + p.get("alt", []):
		if wid in ctx.classic:
			n += 1
	return n

static func _cost(p: Dictionary) -> int:
	var t := 0
	for wid in p.get("main", []) + p.get("alt", []):
		t += int(Data.item(str(wid)).get("price", 0)) * 100 + int(float(Data.item(str(wid)).get("lb", 0)) * 10)
	return t

# ================================================================ picking

## The class's choices with "any" tokens, as [ci, option index, tokens]. Fixed tokens come as ci = -1.
static func _combat(opt: Array) -> bool:
	for tok in opt:
		var t := str(tok)
		if t in ["?simple", "?simple_melee", "?martial", "?martial_melee"]:
			return true
		if is_any(t):
			continue
		var k := str(Data.item(str(parse(t)[0])).get("kind", ""))
		if k in ["weapon", "armor", "shield"]:
			return true
	return false

## A short list of the weapons worth trying for an "any weapon" slot: the best of each kind (two-handed,
## versatile, one-handed, light, thrown, and each kind of ammunition the character will have).
static func shortlist(ctx: Dictionary, tok: String, ammo_have: Array) -> Array:
	var roles := {}
	for wid in any_pool(tok):
		# A lance needs two hands unless mounted and has disadvantage up close: never an automatic pick.
		if str(wid) == "lance":
			continue
		var w := Data.item(str(wid))
		var props: Array = w.get("props", [])
		var cands: Array = []
		if bool(w.get("melee", false)):
			if "two_handed" in props:
				cands.append(["2h", weapon_ev(ctx, wid, "2h")])
			elif "versatile" in props:
				cands.append(["vers", weapon_ev(ctx, wid, "2h") + weapon_ev(ctx, wid, "1h")])
			elif "light" in props:
				cands.append(["light", weapon_ev(ctx, wid, "1h")])
			else:
				cands.append(["1h", weapon_ev(ctx, wid, "1h")])
			if "thrown" in props:
				cands.append(["throw", weapon_ev(ctx, wid, "throw") + 0.5 * weapon_ev(ctx, wid, "1h")])
			if "finesse" in props:
				cands.append(["fin", weapon_ev(ctx, wid, "1h")])
		else:
			var ammo := _needs_ammo(w)
			if "thrown" in props:
				cands.append(["throw", weapon_ev(ctx, wid, "throw")])
			elif ammo == "" or ammo in ammo_have:
				cands.append(["shoot_" + ammo, weapon_ev(ctx, wid, "shoot")])
		for c in cands:
			var role := str(c[0])
			var cur = roles.get(role, null)
			if cur == null or float(c[1]) > float(cur[1]) + 0.0001 or (absf(float(c[1]) - float(cur[1])) <= 0.0001 and _shortlist_tie(ctx, str(wid), str(cur[0]))):
				roles[role] = [wid, float(c[1])]
	var out: Array = []
	for role in roles:
		if not roles[role][0] in out:
			out.append(roles[role][0])
	out.sort()
	return out

static func _shortlist_tie(ctx: Dictionary, a: String, b: String) -> bool:
	var va: bool = "versatile" in Data.item(a).get("props", [])
	var vb: bool = "versatile" in Data.item(b).get("props", [])
	if va != vb:
		return va
	var ca: bool = a in ctx.classic
	var cb: bool = b in ctx.classic
	if ca != cb:
		return ca
	var pa := int(Data.item(a).get("price", 0))
	var pb := int(Data.item(b).get("price", 0))
	if pa != pb:
		return pa < pb
	return float(Data.item(a).get("lb", 0)) < float(Data.item(b).get("lb", 0))

## Picks for every choice, and the best plan: {"picks", "any", "plan"}.
static func best_pick(ch: Dictionary, ctx := {}) -> Dictionary:
	if ctx.is_empty():
		ctx = context(ch)
	var cls := first_class(ch)
	var opts := options_for(cls)
	var picks := {}
	var any := {}
	if opts.is_empty():
		return {"picks": picks, "any": any, "plan": {}}
	var choices: Array = opts.get("choices", [])
	# Ammunition this character could have, so a "?simple" shortbow is only tried when arrows come too.
	var ammo_have: Array = []
	for tok in _all_tokens(opts) + Inventory.BACKGROUND_KIT.get(Crafting.bg_kit(ch), []):
		var id := str(parse(str(tok))[0])
		if str(Data.item(id).get("cat", "")) == "ammo" and not id in ammo_have:
			ammo_have.append(id)
	# Each combat choice: its options, each with every way to fill its "any" slots.
	var axes: Array = []   # [ [ci, [[oi, {slot: id}], ...]], ... ]
	var fixed_fills := _fills(ctx, -1, 0, opts.get("fixed", []), ammo_have)
	axes.append([-1, fixed_fills.map(func(f): return [0, f])])
	for ci in choices.size():
		var ch_opts: Array = choices[ci]
		var any_combat := false
		for o in ch_opts:
			if _combat(o):
				any_combat = true
		if not any_combat:
			continue
		var ways: Array = []
		for oi in ch_opts.size():
			if not option_ok(ctx, ch_opts[oi]):
				continue
			for f in _fills(ctx, ci, oi, ch_opts[oi], ammo_have):
				ways.append([oi, f])
		axes.append([ci, ways])
	var base := _base_items(ch, opts, {}, {}, false)
	var best := {"score": -9999.0}
	var best_picks := {}
	var best_any := {}
	var idx: Array = []
	idx.resize(axes.size())
	idx.fill(0)
	var guard := 0
	while guard < 20000:
		guard += 1
		var items := base.duplicate()
		var p := {}
		var an := {}
		for ai in axes.size():
			var ax: Array = axes[ai]
			if ax[1].is_empty():
				continue
			var way: Array = ax[1][idx[ai]]
			var ci := int(ax[0])
			var toks: Array = opts.get("fixed", []) if ci < 0 else choices[ci][int(way[0])]
			if ci >= 0:
				p[str(ci)] = int(way[0])
			for k in way[1]:
				an[k] = way[1][k]
			_add_tokens(items, toks, ci, int(way[0]), way[1])
		var pl := plan(ctx, items)
		if _better(pl, best, ctx):
			best = pl
			best_picks = p
			best_any = an
		# Next combination.
		var ai2 := 0
		while ai2 < axes.size():
			var n: int = maxi(1, axes[ai2][1].size())
			idx[ai2] += 1
			if idx[ai2] < n:
				break
			idx[ai2] = 0
			ai2 += 1
		if ai2 >= axes.size():
			break
	picks = best_picks
	any = best_any
	# The other choices: packs by what is useful in them (and what can be carried), the rest option (a).
	for ci in choices.size():
		if picks.has(str(ci)):
			continue
		var ch_opts: Array = choices[ci]
		var pick := 0
		var top := -9999.0
		for oi in ch_opts.size():
			if not option_ok(ctx, ch_opts[oi]):
				continue
			var v := _pack_value(ctx, ch_opts[oi])
			if v > top + 0.0001:
				top = v
				pick = oi
		picks[str(ci)] = pick
		for ti in ch_opts[pick].size():
			var tok := str(ch_opts[pick][ti])
			if is_any(tok):
				any[slot_key(ci, pick, ti)] = _default_any(tok)
	return {"picks": picks, "any": any, "plan": best}

static func _all_tokens(opts: Dictionary) -> Array:
	var out: Array = opts.get("fixed", []).duplicate()
	for c in opts.get("choices", []):
		for o in c:
			out.append_array(o)
	return out

## Every way to fill the "any" tokens of option `toks`: [{slot: id}].
static func _fills(ctx: Dictionary, ci: int, oi: int, toks: Array, ammo_have: Array) -> Array:
	var fills: Array = [{}]
	for ti in toks.size():
		var tok := str(toks[ti])
		if not is_any(tok):
			continue
		var key := slot_key(ci, oi, ti)
		var pool: Array = shortlist(ctx, tok, ammo_have) if tok in ["?simple", "?simple_melee", "?martial", "?martial_melee"] else [_default_any(tok)]
		var nxt: Array = []
		for f in fills:
			for id in pool:
				var g: Dictionary = f.duplicate()
				g[key] = id
				nxt.append(g)
		fills = nxt
	# Two slots filled with the same weapons in the other order are the same pick.
	var seen := {}
	var out: Array = []
	for f in fills:
		var vals: Array = f.values()
		vals.sort()
		var k := str(vals)
		if not seen.has(k):
			seen[k] = true
			out.append(f)
	return out

static func _default_any(tok: String) -> String:
	match tok:
		"?instrument":
			return "lute"
		"?arcane_focus":
			return "arcane_focus_crystal"
	var pool := any_pool(tok)
	return str(pool[0]) if not pool.is_empty() else ""

## How useful a pack (or other non-combat option) is: the gear in it the game uses, less a lot if the character
## couldn't carry it. Earlier options win ties.
static func _pack_value(ctx: Dictionary, opt: Array) -> float:
	var v := 0.0
	var lb := 0.0
	for tok in opt:
		if is_any(str(tok)):
			continue
		var d := Data.item(str(parse(str(tok))[0]))
		if d.get("contents", null) is Array:
			for pair in d.contents:
				if not str(pair[0]) in JUNK:
					v += 1.0
					lb += float(Data.item(str(pair[0])).get("lb", 0)) * int(pair[1]) / Inventory.bundle_of(Data.item(str(pair[0])))
	# A pack that would put a weak character over its carrying capacity (with armor and weapons, ~60 lb).
	if lb + 60.0 > float(ctx.capacity):
		v -= lb / 10.0
	return v

# ================================================================ building the sheet

## Items for the picks: {id: qty}. with_choices false: only the fixed list and the background (for best_pick).
static func _base_items(ch: Dictionary, opts: Dictionary, picks: Dictionary, any: Dictionary, with_choices := true) -> Dictionary:
	var items := {}
	if with_choices:
		_add_tokens(items, opts.get("fixed", []), -1, 0, any)
		var choices: Array = opts.get("choices", [])
		for ci in choices.size():
			var oi := clampi(int(picks.get(str(ci), 0)), 0, choices[ci].size() - 1)
			_add_tokens(items, choices[ci][oi], ci, oi, any)
	# The background's kit (a tool "of your choice" is the one picked: Crafting.kit_swaps).
	var swaps := Crafting.kit_swaps(ch)
	for kit_id in Inventory.BACKGROUND_KIT.get(Crafting.bg_kit(ch), []):
		var bid := str(swaps.get(str(kit_id), kit_id))
		if not Data.item(bid).is_empty():
			items[bid] = int(items.get(bid, 0)) + 1
	return items

static func _add_tokens(items: Dictionary, toks: Array, ci: int, oi: int, any: Dictionary) -> void:
	for ti in toks.size():
		var tok := str(toks[ti])
		var id := ""
		var qty := 1
		if is_any(tok):
			id = str(any.get(slot_key(ci, oi, ti), _default_any(tok)))
		else:
			var p := parse(tok)
			id = str(p[0])
			qty = int(p[1])
		if id == "" or Data.item(id).is_empty():
			continue
		var d := Data.item(id)
		if d.get("contents", null) is Array:
			for pair in d.contents:
				items[str(pair[0])] = int(items.get(str(pair[0]), 0)) + int(pair[1])
			continue
		items[id] = int(items.get(id, 0)) + qty

## Give `ch` its starting equipment. auto: pick the best (and keep picking when its scores change); otherwise
## use the picks already on ch.loadout. Classes without PHB options fall back to Inventory.starting_inventory.
static func apply(ch: Dictionary, auto := true) -> void:
	var cls := first_class(ch)
	var opts := options_for(cls)
	if opts.is_empty():
		Inventory.starting_inventory(ch)
		return
	var lo: Dictionary = ch.get("loadout", {}) if ch.get("loadout", null) is Dictionary else {}
	if str(lo.get("cls", "")) != cls:
		lo = {"cls": cls, "picks": {}, "any": {}}
		auto = true
	var ctx := context(ch)
	if auto:
		var bp := best_pick(ch, ctx)
		lo.picks = bp.picks
		lo.any = bp.any
	lo.auto = auto
	lo.cls = cls
	# Picks the character can't take (a warhammer without the proficiency) fall back to option (a).
	var choices: Array = opts.get("choices", [])
	for ci in choices.size():
		var oi := int(lo.picks.get(str(ci), 0))
		if oi < 0 or oi >= choices[ci].size() or not option_ok(ctx, choices[ci][oi]):
			lo.picks[str(ci)] = 0
	_fill_missing(ch, ctx, opts, lo)
	var items := _base_items(ch, opts, lo.picks, lo.any)
	var pl := plan(ctx, items)
	_fill_sheet(ch, items, pl, ctx)
	lo.sold = ch.get("_sold", [])
	lo.sold_cp = int(ch.get("_sold_cp", 0))
	ch.erase("_sold")
	ch.erase("_sold_cp")
	ch.loadout = lo
	lo.why = why_line(ch)
	lo.key = input_key(ch)
	lo.sig = signature(ch)

## "Any weapon" slots of the picked options that hold nothing (an option just picked by hand) get the best
## weapon for them, the other picks staying as they are.
static func _fill_missing(ch: Dictionary, ctx: Dictionary, opts: Dictionary, lo: Dictionary) -> void:
	var groups: Array = [[-1, 0, opts.get("fixed", [])]]
	var choices: Array = opts.get("choices", [])
	for ci in choices.size():
		var oi := int(lo.picks.get(str(ci), 0))
		groups.append([ci, oi, choices[ci][oi]])
	var ammo_have: Array = []
	for tok in _all_tokens(opts):
		var id := str(parse(str(tok))[0])
		if str(Data.item(id).get("cat", "")) == "ammo" and not id in ammo_have:
			ammo_have.append(id)
	for g in groups:
		var toks: Array = g[2]
		var missing := false
		for ti in toks.size():
			var tok := str(toks[ti])
			if is_any(tok) and not str(lo.any.get(slot_key(int(g[0]), int(g[1]), ti), "")) in any_pool(tok):
				missing = true
		if not missing:
			continue
		var best_f := {}
		var best_s := -9999.0
		for f in _fills(ctx, int(g[0]), int(g[1]), toks, ammo_have):
			var trial: Dictionary = lo.any.duplicate()
			for k in f:
				if not str(trial.get(k, "")) in any_pool(_tok_of(opts, k)):
					trial[k] = f[k]
			var s := float(plan(ctx, _base_items(ch, opts, lo.picks, trial)).score)
			if s > best_s + 0.0001:
				best_s = s
				best_f = trial
		for k in best_f:
			lo.any[k] = best_f[k]

## The token a slot key points at.
static func _tok_of(opts: Dictionary, key: String) -> String:
	if key.begins_with("f."):
		var fx: Array = opts.get("fixed", [])
		var i := int(key.substr(2))
		return str(fx[i]) if i < fx.size() else ""
	var bits := key.substr(1).split(".")
	var choices: Array = opts.get("choices", [])
	if bits.size() < 3 or int(bits[0]) >= choices.size() or int(bits[1]) >= choices[int(bits[0])].size():
		return ""
	var o: Array = choices[int(bits[0])][int(bits[1])]
	return str(o[int(bits[2])]) if int(bits[2]) < o.size() else ""

## The inventory for `items` worn and wielded as `pl`: what the plan doesn't use and the junk are sold at half price.
static func _fill_sheet(ch: Dictionary, items: Dictionary, pl: Dictionary, ctx: Dictionary) -> void:
	ch.inventory = []
	ch.coins = {"pp": 0, "gp": int(Inventory.BACKGROUND_GOLD.get(Crafting.bg_kit(ch), 10)), "ep": 0, "sp": 0, "cp": 0}
	var used: Dictionary = pl.get("used", {})
	var sold: Array = []
	var sold_cp := 0
	var focus_seen := {}
	var ids: Array = items.keys()
	ids.sort()
	# Main set first, then the other set, so the inventory reads in the order the hero fights.
	var main: Array = pl.get("main", [])
	var alt: Array = pl.get("alt", [])
	var placed := {}   # id: how many went into a weapon set, onto the body or into the pack as spares
	var seen_w := {}
	for wid in main + alt:
		if seen_w.has(wid):
			continue
		seen_w[wid] = true
		var keep := mini(int(used.get(wid, 1)), int(items.get(wid, 1)))
		# In hand only as many as the set holds; a thrown weapon's spares go in the other set if it is
		# there too, else in the pack.
		var n_main := mini(int(main.count(wid)), keep)
		var n_alt := mini(int(alt.count(wid)), keep - n_main)
		if n_alt > 0 and n_main == 0:
			n_alt = keep
		if n_main > 0:
			Inventory.add(ch, str(wid), n_main, {"eq": true})
		if n_alt > 0:
			Inventory.add(ch, str(wid), n_alt, {"alt": true})
		if keep - n_main - n_alt > 0:
			Inventory.add(ch, str(wid), keep - n_main - n_alt)
		placed[wid] = keep
	if str(pl.get("armor", "")) != "":
		Inventory.add(ch, str(pl.armor), 1, {"eq": true})
		placed[str(pl.armor)] = 1
	if pl.get("shield", false) or pl.get("alt_shield", false):
		Inventory.add(ch, "shield", 1, {"eq": true} if pl.get("shield", false) else {"alt": true})
		placed["shield"] = 1
	for id in ids:
		var qty := int(items[id])
		var d := Data.item(str(id))
		var kind := str(d.get("kind", ""))
		var keep := 0
		if kind in ["weapon", "armor", "shield"]:
			# Placed above (what the plan uses); the rest is sold.
			qty -= int(placed.get(id, 0))
			keep = 0
		elif str(d.get("cat", "")) == "ammo":
			keep = int(used.get(id, 0))
		elif str(id) in JUNK and not (str(id) == "robes" and ctx.cls == "artificer"):
			keep = 0
		elif str(d.get("cat", "")) == "focus" and str(id).begins_with("holy_symbol"):
			# One holy symbol: the class's emblem (worn on the shield) beats an acolyte's amulet.
			var mine := "holy_symbol_emblem" if items.has("holy_symbol_emblem") else str(id)
			keep = 1 if str(id) == mine and not focus_seen.has("holy") else 0
			if keep == 1:
				focus_seen["holy"] = true
		elif str(d.get("cat", "")) in ["tool", "focus"]:
			keep = 1   # one of each tool or focus is enough
		else:
			keep = qty
		keep = mini(keep, qty)
		if keep > 0:
			Inventory.add(ch, str(id), keep)
		var extra := qty - keep
		if extra > 0:
			sold.append([str(id), extra])
			sold_cp += Inventory.lot_price({"id": str(id)}, extra) / 2
	if sold_cp > 0:
		Inventory.give_cp(ch, sold_cp)
	Inventory.fix_hands(ch)
	Inventory.sync_equipment(ch)
	ch["_sold"] = sold
	ch["_sold_cp"] = sold_cp

# ================================================================ explaining it, and when to pick again

## One line on the pick: "Chain mail: STR 16, AC 18 with shield · Longsword +5, 1d8+3 · backup: light crossbow".
static func why_line(ch: Dictionary) -> String:
	var st := Rules.derive(ch)
	var eq := Inventory.equipment_of(ch)
	var parts: PackedStringArray = []
	var arm := Data.item(str(eq.get("armor", "")))
	var head := ""
	if arm.is_empty():
		head = "%s: AC %d" % [str(st.ac_note).replace(" + shield", "").capitalize() if str(st.ac_note) != "unarmored" else "No armor", int(st.ac)]
	else:
		var need := int(arm.get("str", 0))
		head = "%s: %sAC %d" % [str(arm.name), "STR %d%s, " % [int(st.scores.str), " (needs %d)" % need if need > int(st.scores.str) else ""] if need > 0 else "", int(st.ac)]
	if eq.get("shield", false):
		head += " with shield"
	parts.append(head)
	var shown := 0
	for a in st.get("weapons", []):
		if shown >= 1 or str(a.get("id", "")).begins_with("wt_") or a.get("offhand", false):
			continue
		var dmg: Array = a.get("damage", [])
		parts.append("%s %s, %s" % [str(a.name), Rules.fmt_mod(int(a.to_hit)), str(dmg[0].dice) if not dmg.is_empty() else ""])
		shown += 1
	var alt: PackedStringArray = []
	for e in Inventory.list(ch):
		if e.get("alt", false):
			alt.append(Inventory.display_name(e).to_lower())
	if not alt.is_empty():
		parts.append("backup: " + ", ".join(alt))
	return " · ".join(parts)

## What the auto pick depends on: when this changes, the builder picks again.
static func input_key(ch: Dictionary) -> String:
	return str([first_class(ch), Rules.final_scores(ch), ch.get("race", ""), ch.get("subrace", ""), ch.get("background", ""),
		ch.get("fighting_styles", []), ch.get("feats", []), ch.get("skills", []), ch.get("expertise", []), Rules.total_level(ch),
		ch.get("background_kit", ""), ch.get("tool_choices", {})]).md5_text()

## The pack and purse as built, in a form that survives a save (JSON turns ints into floats).
static func signature(ch: Dictionary) -> String:
	var rows: PackedStringArray = []
	for e in Inventory.list(ch):
		rows.append("%s:%d:%d:%d:%s" % [str(e.get("id", "")), int(e.get("qty", 1)), int(bool(e.get("eq", false))), int(bool(e.get("alt", false))), str(e.get("base", ""))])
	rows.sort()
	return ("|".join(rows) + "#%d" % Inventory.wealth_cp(Inventory.coins(ch))).md5_text()

## Still exactly what was built (nothing bought, sold, dropped or moved since)?
static func untouched(ch: Dictionary) -> bool:
	var lo = ch.get("loadout", null)
	return lo is Dictionary and str(lo.get("sig", "")) != "" and str(lo.sig) == signature(ch)

## The builder should pick again: automatic, untouched, and something it depends on changed.
static func repick_due(ch: Dictionary) -> bool:
	var lo = ch.get("loadout", null)
	if not lo is Dictionary or not bool(lo.get("auto", false)) or not untouched(ch):
		return false
	return str(lo.get("key", "")) != input_key(ch) or str(lo.get("cls", "")) != first_class(ch)

## "Sold before setting out (half price): 2 daggers, pouch, common clothes: 3 gp 5 sp."
static func sold_line(ch: Dictionary) -> String:
	var lo = ch.get("loadout", null)
	if not lo is Dictionary or lo.get("sold", []).is_empty():
		return ""
	var names: PackedStringArray = []
	for pair in lo.sold:
		var nm := str(Data.item(str(pair[0])).get("name", pair[0]))
		# "Clothes, common" reads as "common clothes".
		if ", " in nm and not "(" in nm:
			nm = "%s %s" % [nm.get_slice(", ", 1), nm.get_slice(", ", 0)]
		nm = nm.to_lower()
		var q := int(pair[1])
		names.append("%d × %s" % [q, nm] if q > 1 else nm)
	var cp := int(lo.get("sold_cp", 0))
	var bits: PackedStringArray = []
	for pair in [[cp / 100, "gp"], [(cp % 100) / 10, "sp"], [cp % 10, "cp"]]:
		if int(pair[0]) > 0:
			bits.append("%d %s" % [int(pair[0]), pair[1]])
	var money := " ".join(bits) if not bits.is_empty() else "nothing"
	return "Sold before setting out (half price, as at a shop): %s, for %s." % [", ".join(names), money]
