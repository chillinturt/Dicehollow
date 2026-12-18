class_name CombatantFactory
extends RefCounted
## Builds runtime combatant dictionaries. Combatants are plain Dictionaries so the whole
## battle state can be sent over the network as-is.

const SIZE_CELLS := {"tiny": 1, "small": 1, "medium": 1, "large": 2, "huge": 3, "gargantuan": 4}

static func _base(id: String, name: String) -> Dictionary:
	return {
		"id": id, "name": name, "kind": "pc", "team": "party", "owner": 1, "char_id": "", "monster_id": "",
		"portrait": "", "color": "#7a5cff", "sz": 1, "size": "medium", "senses": "", "pos": Vector2i.ZERO,
		"max_hp": 10, "hp": 10, "temp_hp": 0, "ac": 10, "speed": 30, "fly": 0,
		"scores": {}, "mods": {}, "prof": 2, "save_bonus": {}, "level": 1, "cr": 0.0, "cl": 1,
		"resist": [], "immune": [], "vulnerable": [], "cond_immune": [],
		"features": {}, "tags": {}, "vals": {}, "choices": {}, "styles": [], "maneuvers": [], "metamagic": [], "invocations": [],
		"attacks": [], "mactions": [], "bonus_actions": [], "casting": [],
		"slots_max": [], "slots_used": [], "pact_max": 0, "pact_level": 0, "pact_used": 0,
		"resources": {}, "effects": [], "conc": {}, "init": 0, "init_bonus": 0, "init_adv": false,
		"turn": {}, "toggles": {}, "death": {"s": 0, "f": 0, "stable": false, "dead": false},
		"recharge": {}, "acted": false, "form": {}, "ai": false, "summoner": "", "dead": false,
		"type": "humanoid", "skills": {}, "passive": 10, "summary": "", "hidden": false, "ward": 0, "class_levels": {},
	}

static func from_character(id: String, ch: Dictionary, owner: int) -> Dictionary:
	var st = Rules.derive(ch)
	var c = _base(id, ch.get("name", "Hero"))
	c.kind = "pc"
	c.owner = owner
	c.char_id = ch.get("id", "")
	c.portrait = ch.get("portrait", "")
	c.color = ch.get("color", "#7a5cff")
	c.sz = 1
	c.size = str(Data.race(ch.get("race", "")).get("size", "medium"))
	c.race = str(ch.get("race", ""))   # kinship in Adventure towns (Adventure.race_of)
	# Racial traits about air and water, read by EngineBase "underwater" (Amphibious, Hold Breath...).
	var air_traits: Array = (Data.race(c.race).get("traits", []) + Data.subrace(c.race, str(ch.get("subrace", ""))).get("traits", [])).filter(
		func(t): return str(t.get("name", "")).to_lower() in ["amphibious", "child of the sea", "hold breath", "unending breath"])
	if not air_traits.is_empty():
		c.race_traits = air_traits
	c.alignment = Rules.alignment_code(ch.get("alignment", ""))   # "" until an old sheet's alignment is picked
	if str(ch.get("deity", "")) != "":
		c.deity = str(ch.deity)   # a cleric's or paladin's god (armory chat 3: its shrines answer them more readily)
	if ch.get("training", null) is Dictionary and not ch.training.is_empty():
		c.training = ch.training.duplicate()   # days of tool training done with a gnome tinker (TownRules)
	c.max_hp = st.max_hp
	c.hp = st.max_hp
	c.ac = st.ac
	c.speed = st.speed
	c.scores = st.scores
	c.mods = st.mods
	c.prof = st.prof
	c.save_bonus = st.save_bonus
	c.level = st.level
	c.cl = st.level
	c.resist = st.resist
	c.immune = st.immune
	c.vulnerable = st.get("vulnerable", [])
	c.cond_immune = st.condition_immune
	c.features = st.features
	c.tags = st.tags
	c.vals = st.vals
	c.choices = st.choices
	c.styles = st.fighting_styles
	c.maneuvers = st.maneuvers
	c.metamagic = st.metamagic
	c.invocations = st.invocations
	c.pact_boon = str(st.get("pact_boon", ""))
	c.infusions = st.get("infusions", [])   # an artificer's infusions, put on items in the inventory
	c.attacks = st.weapons
	c.weapon_prof = st.weapon_prof  # improvised weapons that resemble a real one use its proficiency (MapObjects)
	c.casting = st.casting
	c.slots_max = st.slots
	c.slots_used = []
	for i in st.slots.size():
		c.slots_used.append(0)
	c.pact_max = st.pact.count
	c.pact_level = st.pact.level
	c.init_bonus = st.initiative
	c.check_item = int(st.get("check_item", 0))   # Stone of Good Luck: +1 to plain ability and tool checks too
	c.init_adv = st.init_advantage
	c.skills = st.skills
	c.skill_prof = st.skill_prof   # proficient skills (Reliable Talent needs proficiency, not Jack of All Trades)
	c.passive = st.passive_perception
	if int(st.get("darkvision", 0)) > 0:
		c.senses = "darkvision %d ft" % int(st.darkvision)  # how far they see in the dark (fog of war)
	c.summary = "%s %s" % [_race_name(ch), Rules.class_summary(ch)]
	c.heavy_armor = st.heavy_armor
	c.armored = st.armored
	c.armor_cat = str(st.get("armor_cat", ""))
	c.has_shield = st.shield
	c.armor_unproficient = st.armor_unproficient
	c.stealth_dis = st.stealth_dis   # armor with a Stealth penalty (not mithral): disadvantage when hiding
	c.tools = st.get("tools", [])    # tool proficiencies (class, background, race): thieves' tools for locks
	c.tool_exp = st.get("tool_exp", [])   # tools with expertise (double proficiency on checks)
	c.class_levels = st.class_levels
	c.background = str(ch.get("background", ""))   # Wanderer (outlander) finds food and water (GameCalendar.FOOD)
	c.fly = int(st.get("fly", 0))   # Wind Soul
	c.climb = int(st.get("climb", 0))   # Roving (Deft Explorer)
	c.swim = int(st.get("swim", 0))
	c.disease_immune = bool(st.get("disease_immune", false))   # Purity of Body, Nature's Ward
	c.subclasses = st.subclasses
	c.feats = st.feats
	# Belongings (Inventory): the game works on these copies, and the server saves them back to the sheet.
	var inv = ch.get("inventory", [])
	c.inventory = inv.duplicate(true) if inv is Array else []
	var co = ch.get("coins", {})
	c.coins = co.duplicate() if co is Dictionary else {}
	c.load_lb = float(st.get("load_lb", 0.0))
	c.magic_items = st.get("magic", {}).get("items", [])
	var mb = ch.get("manual_bonus", {})
	c.manual_bonus = mb.duplicate() if mb is Dictionary else {}
	# Which roll-fixing abilities (Lucky...) the player has switched to automatic; the rest ask first.
	var af = ch.get("auto_fix", {})
	c.toggles["auto_fix"] = af.duplicate() if af is Dictionary else {}
	# Hit dice by die size ("10": count), spent on short rests and half regained on a long rest.
	var hd: Dictionary = {}
	for die in st.hit_dice_pool:
		hd[str(die)] = int(st.hit_dice_pool[die])
	c.hd_max = hd
	c.hd_used = {}
	var res = {}
	for k in st.resources:
		var r: Dictionary = st.resources[k]
		res[k] = {"name": r.name, "max": r.max, "cur": r.max, "reset": r.reset}
	c.resources = res
	# Dragonborn breath weapon.
	var sr = Data.subrace(ch.get("race", ""), ch.get("subrace", ""))
	if sr.has("breath"):
		c.breath = sr.breath
	# Armory chat 3: a curse that changed the alignment (lycanthropy) rides on the sheet.
	if ch.get("align_shift", null) is Dictionary and not ch.align_shift.is_empty():
		c.align_shift = ch.align_shift.duplicate(true)
	# Armory chat 8: Potions of Longevity drunk, and the years they took off (or put on).
	for k in ["longevity_n", "age_shift"]:
		if int(ch.get(k, 0)) != 0:
			c[k] = int(ch[k])
	if ch.get("lycanthropy", null) is Dictionary and not ch.lycanthropy.is_empty():
		c.lycanthropy = ch.lycanthropy.duplicate(true)
		c.lycanthropy.added = []
		EngineBase.lycan_traits(c)
	# Armory chat 14: what the Deck of Many Things left on them (Euryale, the Fates, Donjon, the Void...).
	if ch.get("legend", null) is Dictionary and not ch.legend.is_empty():
		c.legend = ch.legend.duplicate(true)
		EngineBase.AF.reapply(null, c)
		# Combat test chat 14: Wish's resistance stays for good.
		for r in c.legend.get("wish_resist", []):
			if not r in c.resist:
				c.resist.append(r)
	# Combat test chat 14: the character with every magic item asleep (an Antimagic Field's sphere): the armor class,
	# saves and resistances it falls back on there (EngineBase.eff_ac, saving_throw, apply_damage). Empty: no magic.
	c.amf_base = {}
	if (ch.get("inventory", []) if ch.get("inventory", null) is Array else []).any(func(e): return e is Dictionary and Inventory.is_magic(Inventory.def(e))) \
			or not ch.get("infusions", []).is_empty() or st.features.has("blessing_of_the_forge"):
		Inventory.mundane = true
		var st0: Dictionary = Rules.derive(ch)
		Inventory.mundane = false
		var r0: Array = st0.resist.duplicate()
		for r in c.get("legend", {}).get("wish_resist", []):
			if not r in r0:
				r0.append(r)
		c.amf_base = {"ac": int(st0.ac), "save_bonus": st0.save_bonus.duplicate(), "resist": r0, "immune": st0.immune.duplicate()}
	return c

static func _race_name(ch: Dictionary) -> String:
	var sr = Data.subrace(ch.get("race", ""), ch.get("subrace", ""))
	if not sr.is_empty():
		return sr.name
	return Data.race(ch.get("race", "")).get("name", "")

static func from_monster(id: String, mid: String) -> Dictionary:
	var m = Data.monster(mid)
	var c = _base(id, m.get("name", mid))
	c.kind = "monster"
	c.team = "enemy"
	c.monster_id = mid
	c.color = m.get("token_color", "#a33")
	c.icon = str(m.get("icon", ""))
	c.sz = SIZE_CELLS.get(m.get("size", "medium"), 1)
	c.size = str(m.get("size", "medium"))
	c.senses = str(m.get("senses", ""))
	c.max_hp = int(m.get("hp", 10))
	c.hp = c.max_hp
	c.ac = int(m.get("ac", 10))
	c.speed = int(m.get("speed", 30))
	c.fly = int(m.get("fly", 0))
	# Hovering (beholder, will-o'-wisp, ghost): it stays up when knocked prone or stopped (PHB p.191).
	if m.get("hover", false):
		c.hover = true
	c.swim = int(m.get("swim", 0))
	# Quipper, sea horse: no land speed, so it never leaves the water.
	if c.speed <= 0 and c.swim > 0:
		c.water_only = true
	var scores: Dictionary = m.get("scores", {})
	c.scores = scores
	var mods = {}
	for a in Data.ABILITIES:
		mods[a] = Rules.mod(int(scores.get(a, 10)))
	c.mods = mods
	c.prof = int(m.get("prof", 2))
	var sb = {}
	for a in Data.ABILITIES:
		sb[a] = int(m.get("saves", {}).get(a, mods[a]))
	c.save_bonus = sb
	c.cr = float(m.get("cr", 0))
	c.level = maxi(1, int(c.cr))
	c.type = m.get("type", "beast")
	c.alignment = Rules.monster_alignment(m, id)   # "any evil" and the like: one fitting pick per creature
	c.resist = m.get("resist", [])
	c.immune = m.get("immune", [])
	c.vulnerable = m.get("vulnerable", [])
	c.cond_immune = m.get("condition_immune", [])
	c.init_bonus = mods.dex
	c.passive = 10 + int(m.get("skills", {}).get("perception", mods.wis))
	c.summary = "%s %s, CR %s" % [str(m.get("size", "")).capitalize(), m.get("type", ""), Data.cr_text(c.cr)]
	var tags = {}
	var mundane = false
	for t in m.get("traits", []):
		if t.has("tag"):
			tags[t.tag] = t.get("value", true)
		else:
			# A trait typed in by name (a custom monster) still works when it is one the game knows.
			var kt: Array = known_trait_tag(str(t.get("name", "")))
			if not kt.is_empty() and not tags.has(kt[0]):
				tags[kt[0]] = kt[1]
		if "Mundane" in str(t.get("name", "")) or "nonmagical" in str(t.get("desc", "")).to_lower():
			mundane = true
		# Regeneration's off switches (a troll: acid and fire; a vampire: radiant and sunlight); a golem's absorption.
		if t.get("stopped_by", null) is Array:
			c.regen_stop = t.stopped_by.duplicate()
		if t.get("not_in_sunlight", false):
			c.regen_not_in_sun = true
		if t.get("absorbs", null) is Array:
			c.absorbs = t.absorbs.duplicate()
	c.tags = tags
	c.mundane_resist = mundane
	# "... nonmagical attacks that aren't silvered": a silvered weapon gets through as well (lycanthropes).
	c.mundane_silver = m.get("traits", []).any(func(t): return "silvered" in str(t.get("desc", "")).to_lower())
	if tags.has("legendary_resistance"):
		c.legendary_res = int(tags.legendary_resistance) if (tags.legendary_resistance is int or tags.legendary_resistance is float) else 3
	# Monster actions -> attack profiles + special actions.
	var attacks: Array = []
	var mact: Array = []
	var idx = 0
	# A monster's attacks are magical only where its stat block says so (a golem's Magic Weapons), whatever its CR.
	var magic_weapons: bool = m.get("traits", []).any(func(t): return "Magic Weapons" in str(t.get("name", "")) or "weapon attacks are magic" in str(t.get("desc", "")).to_lower())
	for a in m.get("actions", []):
		var kind: String = a.get("kind", "special")
		var aid = "m%d" % idx
		idx += 1
		if int(a.get("per_day", 0)) > 0:
			c.resources["mact_" + str(a.name)] = {"name": "%s (%d/day)" % [a.name, int(a.per_day)], "max": int(a.per_day), "cur": int(a.per_day), "reset": "long"}
		if kind == "melee" or kind == "ranged":
			attacks.append({
				"id": aid, "name": a.name, "melee": kind == "melee", "to_hit": int(a.get("to_hit", 0)),
				"damage": a.get("damage", []), "reach": int(a.get("reach", 5)), "range": int(a.get("range", 0)),
				"long_range": int(a.get("long_range", 0)), "on_hit": a.get("on_hit", {}), "magic": bool(a.get("magic", magic_weapons)),
				"props": [], "monster": true, "recharge": int(a.get("recharge", 0)), "desc": a.get("desc", ""),
			})
			if a.has("requires"):
				attacks[-1].requires = str(a.requires)
		else:
			var d: Dictionary = a.duplicate(true)
			d.id = aid
			mact.append(d)
		if int(a.get("recharge", 0)) > 0:
			c.recharge[a.name] = true
	c.attacks = attacks
	c.mactions = mact
	var bonus: Array = []
	for a in m.get("bonus_actions", []):
		var d: Dictionary = a.duplicate(true)
		d.id = "mb%d" % idx
		idx += 1
		bonus.append(d)
	c.bonus_actions = bonus
	c.reactions_desc = m.get("reactions", [])
	# Legendary actions (CombatEngine "legendary actions"): legendary_count points (3 by default), spent at the end
	# of other creatures' turns, back at the start of its own.
	var leg: Array = m.get("legendary_actions", []) if m.get("legendary_actions", null) is Array else []
	if not leg.is_empty():
		c.legendary_acts = []
		for i in leg.size():
			var la: Dictionary = leg[i].duplicate(true) if leg[i] is Dictionary else {}
			la.id = "leg%d" % i
			la.cost = clampi(int(la.get("cost", 1)), 1, 3)
			c.legendary_acts.append(la)
		var n: int = clampi(int(m.get("legendary_count", 3)), 1, 5)
		c.legendary = {"max": n, "left": n}
	# Lair actions (CombatEngine "lair actions", MM p.11): taken on initiative count 20 while it is in its lair
	# (c.in_lair: the DM's switch, or an Adventure lair's boss).
	var lair: Array = m.get("lair_actions", []) if m.get("lair_actions", null) is Array else []
	if not lair.is_empty():
		c.lair_acts = []
		for i in lair.size():
			var la: Dictionary = lair[i].duplicate(true) if lair[i] is Dictionary else {}
			if str(la.get("id", "")) == "":
				la.id = "lair%d" % i
			c.lair_acts.append(la)
	c.traits = m.get("traits", [])
	var sc: Dictionary = m.get("spellcasting", {})
	if not sc.is_empty():
		var ab: String = sc.get("ability", "int")
		var slots: Array = sc.get("slots", [])
		c.slots_max = slots
		c.slots_used = []
		for i in slots.size():
			c.slots_used.append(0)
		c.cl = maxi(1, slots.size() * 2 - 1)
		var once: Array = sc.get("spells", []) if slots.is_empty() else []
		c.casting = [{
			"class": "monster", "name": "Spellcasting", "ability": ab, "mod": mods.get(ab, 0),
			"dc": int(sc.get("dc", 10)), "attack": int(sc.get("attack", 2)),
			"spells": sc.get("spells", []), "at_will": sc.get("at_will", []), "once": once,
			"bonus_spells": [], "pact": false, "max_level": slots.size(),
		}]
		if not once.is_empty():
			# Innate Spellcasting (MM p.10): "3/day each" is per_day {"entangle": 3, ...}; anything not listed is 1/day.
			var per_day: Dictionary = sc.get("per_day", {}) if sc.get("per_day", null) is Dictionary else {}
			for s in once:
				var n: int = maxi(1, int(per_day.get(s, 1)))
				c.resources["innate_" + s] = {"name": "%s (%d/day)" % [Data.spell(s).get("name", s), n], "max": n, "cur": n, "reset": "long"}
	return c

## The tag the game uses for a trait it knows by name ("Magic Resistance", "Turn Resistance", "Turn Immunity",
## "Legendary Resistance (3/Day)"...), as [tag, value]; [] for any other name.
static func known_trait_tag(trait_name: String) -> Array:
	var n := trait_name.strip_edges().to_lower()
	if n.begins_with("legendary resistance"):
		var mt := RegEx.create_from_string("([0-9]+) */ *day").search(n)
		return ["legendary_resistance", int(mt.get_string(1)) if mt else 3]
	match n:
		"magic resistance":
			return ["magic_resistance", true]
		"turn resistance", "turn defiance":
			return ["turn_resistance", true]
		"turn immunity":
			return ["turn_immunity", true]
		"marshal undead":
			return ["marshal_undead", true]
	return []

## Beast form for Wild Shape: overlays physical stats onto the druid.
static func wild_shape_form(mid: String) -> Dictionary:
	var m = Data.monster(mid)
	var probe = from_monster("tmp", mid)
	return {"monster_id": mid, "name": m.get("name", mid), "hp": probe.max_hp, "max_hp": probe.max_hp, "ac": probe.ac,
		"speed": probe.speed, "swim": probe.swim, "water_only": probe.get("water_only", false), "scores": probe.scores, "attacks": probe.attacks, "mactions": probe.mactions.filter(func(a): return a.get("kind", "") == "multiattack"),
		"tags": probe.tags, "sz": probe.sz, "size": probe.size, "senses": probe.senses}

static func steel_defender(id: String, owner_c: Dictionary) -> Dictionary:
	var c = _base(id, "Steel Defender")
	var lv: int = owner_c.get("class_levels", {}).get("artificer", 3)
	var intm: int = owner_c.mods.get("int", 0)
	var pb: int = owner_c.prof
	_summon_common(c, owner_c)
	c.max_hp = 2 + intm + 5 * lv
	c.hp = c.max_hp
	# Improved Defender (Battle Smith 15th): +2 AC. Deflect Attack is its reaction (EngineBase._roll_attack_at).
	c.ac = 17 if owner_c.get("features", {}).has("improved_defender") else 15
	c.steel_defender = true
	c.speed = 40
	c.scores = {"str": 14, "dex": 12, "con": 14, "int": 4, "wis": 10, "cha": 6}
	c.mods = {"str": 2, "dex": 1, "con": 2, "int": -3, "wis": 0, "cha": -2}
	c.save_bonus = {"str": 2, "dex": 1 + pb, "con": 2 + pb, "int": -3, "wis": 0, "cha": -2}
	c.immune = ["poison"]
	c.cond_immune = ["charmed", "poisoned"]
	c.color = "#8a8f99"
	c.type = "construct"
	var atk_bonus = intm + pb
	c.attacks = [{"id": "rend", "name": "Force-Empowered Rend", "melee": true, "to_hit": atk_bonus,
		"damage": [{"dice": "1d8+%d" % pb, "type": "force"}], "reach": 5, "range": 0, "long_range": 0, "magic": true, "props": [], "monster": true}]
	c.summary = "Construct companion of %s" % owner_c.name
	return c

## Dancing Item (College of Creation 6th, TCoE p.32): the object Animating Performance brings to life for an hour.
## Large construct, AC 16, 10 + 5 x bard level HP, speed 30 ft and fly 30 ft, immune to poison and psychic damage
## and to being charmed, exhausted, poisoned or frightened. Force-Empowered Slam: the bard's spell attack, 1d10 + PB
## force. It acts right after the bard, as the bard's player directs (the bonus-action command and Irrepressible
## Dance's speed change are left to the table).
static func dancing_item(id: String, owner_c: Dictionary, spell_attack: int) -> Dictionary:
	var c = _base(id, "Dancing Item")
	_summon_common(c, owner_c)
	var lv: int = int(owner_c.get("class_levels", {}).get("bard", 6))
	var pb: int = int(owner_c.get("prof", 2))
	c.size = "large"
	c.sz = SIZE_CELLS.get("large", 2)
	c.max_hp = 10 + 5 * lv
	c.hp = c.max_hp
	c.ac = 16
	c.speed = 30
	c.fly = 30
	c.scores = {"str": 18, "dex": 14, "con": 16, "int": 4, "wis": 10, "cha": 6}
	c.mods = {"str": 4, "dex": 2, "con": 3, "int": -3, "wis": 0, "cha": -2}
	c.save_bonus = {"str": 4, "dex": 2 + pb, "con": 3, "int": -3, "wis": pb, "cha": -2}
	c.init_bonus = 2
	c.immune = ["poison", "psychic"]
	c.cond_immune = ["charmed", "exhaustion", "poisoned", "frightened"]
	c.type = "construct"
	c.color = "#c8a0ff"
	c.attacks = [{"id": "slam", "name": "Force-Empowered Slam", "melee": true, "to_hit": spell_attack,
		"damage": [{"dice": "1d10+%d" % pb, "type": "force"}], "reach": 5, "range": 0, "long_range": 0, "magic": true, "props": [], "monster": true}]
	c.dancing = true
	c.vanishes = true
	c.dismissable = true
	c.summary = "Dancing Item animated by %s (Animating Performance)" % owner_c.name
	return c

## Manifest Echo (Echo Knight 3rd, EGtW p.183): a translucent gray image of the fighter. AC 14 + proficiency bonus,
## 1 hit point, immune to all conditions, the fighter's saving throw bonuses. It doesn't act or take turns: the
## fighter moves it (bonus action) and attacks from its space. Taken off the map when it drops to 0 HP.
static func echo(id: String, owner_c: Dictionary) -> Dictionary:
	var c = _base(id, "Echo")
	_summon_common(c, owner_c)
	c.max_hp = 1
	c.hp = 1
	c.ac = 14 + int(owner_c.prof)
	c.speed = 30
	c.size = "medium"
	c.scores = owner_c.get("scores", {}).duplicate()
	c.mods = owner_c.get("mods", {}).duplicate()
	c.save_bonus = owner_c.get("save_bonus", {}).duplicate()
	c.cond_immune = ["blinded", "charmed", "deafened", "exhaustion", "frightened", "grappled", "incapacitated", "invisible",
		"paralyzed", "petrified", "poisoned", "prone", "restrained", "stunned", "unconscious"]
	c.immune = []
	c.color = "#9aa7c7"
	c.portrait = owner_c.get("portrait", "")
	c.type = "construct"
	c.echo = true
	c.vanishes = true
	c.no_attack = true
	c.dismissable = false
	c.summary = "Echo of %s (AC %d, 1 HP; immune to conditions)" % [owner_c.name, c.ac]
	return c

## Beasts a Beast Master ranger can pick (PHB p.93): challenge rating 1/4 or lower, Medium or smaller, with an
## attack and legs or fins to get about on land (water-only creatures are left out), sorted by name.
static func ranger_beasts() -> Array:
	var out: Array = []
	for mid in Data.monsters:
		var m: Dictionary = Data.monsters[mid]
		if str(m.get("type", "")) != "beast" or not str(m.get("size", "")) in ["tiny", "small", "medium"]:
			continue
		var cr = m.get("cr", 1)
		var crf: float = float(cr) if not str(cr).contains("/") else float(str(cr).get_slice("/", 0)) / maxf(1.0, float(str(cr).get_slice("/", 1)))
		if crf > 0.25 or int(m.get("speed", 0)) <= 0:
			continue
		if not (m.get("actions", []) as Array).any(func(a): return a is Dictionary and str(a.get("kind", "")) in ["melee", "ranged", "multiattack"]):
			continue
		out.append(str(mid))
	out.sort_custom(func(a, b): return str(Data.monsters[a].get("name", a)) < str(Data.monsters[b].get("name", b)))
	return out

## "Wolf (HP 11, AC 13, 40 ft)" for the sheet's picker.
static func ranger_beast_label(mid: String) -> String:
	var m: Dictionary = Data.monster(mid)
	var bits: PackedStringArray = ["HP %d" % int(m.get("hp", 1)), "AC %d" % int(m.get("ac", 10)), "%d ft" % int(m.get("speed", 30))]
	for k in ["fly", "swim", "climb"]:
		if int(m.get(k, 0)) > 0:
			bits.append("%s %d ft" % [k, int(m[k])])
	return "%s (%s)" % [str(m.get("name", mid)), ", ".join(bits)]

## Ranger's Companion (Beast Master 3rd, PHB p.93): the chosen beast with the ranger's proficiency bonus added
## to its AC, attack rolls and damage rolls, and hit points of its normal maximum or four times the ranger's
## level, whichever is higher. Exceptional Training (7th) makes its attacks magical; Bestial Fury (11th) gives
## it two attacks when commanded to Attack. It acts right after the ranger (see CombatEngine "Beast Master").
static func ranger_companion(id: String, owner_c: Dictionary, mid: String) -> Dictionary:
	if Data.monster(mid).is_empty() or not mid in ranger_beasts():
		mid = "wolf"
	var c: Dictionary = summoned(id, owner_c, mid)
	var pb: int = int(owner_c.get("prof", 2))
	var rl: int = int(owner_c.get("class_levels", {}).get("ranger", 3))
	var feats: Dictionary = owner_c.get("features", {})
	c.max_hp = maxi(int(c.max_hp), 4 * rl)
	c.hp = c.max_hp
	c.ac = int(c.ac) + pb
	c.prof = pb
	var atks: Array = []
	for a in c.attacks:
		var b: Dictionary = a.duplicate(true)
		b.to_hit = int(b.get("to_hit", 0)) + pb
		var dmg: Array = b.get("damage", [])
		if not dmg.is_empty():
			dmg[0].dice = Dice.add(str(dmg[0].get("dice", "1")), str(pb))
		if feats.has("exceptional_training"):
			b.magic = true
		atks.append(b)
	c.attacks = atks
	if feats.has("bestial_fury"):
		var v: Dictionary = c.get("vals", {}).duplicate()
		v.attacks = 2
		c.vals = v
	c.vanishes = false
	c.beast_companion = true
	c.dismissable = false
	c.summary = "%s, %s's animal companion" % [str(Data.monster(mid).get("name", mid)), owner_c.name]
	return c

static func eldritch_cannon(id: String, owner_c: Dictionary, kind: String) -> Dictionary:
	var names = {"flamethrower": "Cannon: Flamethrower", "force_ballista": "Cannon: Force Ballista", "protector": "Cannon: Protector"}
	var c = _base(id, names.get(kind, "Eldritch Cannon"))
	_summon_common(c, owner_c)
	var lv: int = owner_c.get("class_levels", {}).get("artificer", 3)
	var intm: int = owner_c.mods.get("int", 0)
	var dc = 8 + int(owner_c.prof) + intm
	var atk = int(owner_c.prof) + intm
	c.max_hp = 5 * lv
	c.hp = c.max_hp
	c.ac = 18
	c.speed = 15
	c.size = "small"
	c.scores = {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}
	c.mods = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	c.save_bonus = c.mods.duplicate()
	c.immune = ["poison", "psychic"]
	c.color = "#c08a3e"
	c.type = "object"
	c.cannon = kind
	var dice = "3d8" if owner_c.get("features", {}).has("explosive_cannon") else "2d8"
	match kind:
		"flamethrower":
			c.mactions = [{"id": "flame", "name": "Flamethrower", "kind": "save", "save": "dex", "dc": dc,
				"area": {"shape": "cone", "size": 15}, "damage": [{"dice": dice, "type": "fire"}], "half_on_save": true}]
		"force_ballista":
			c.attacks = [{"id": "ballista", "name": "Force Ballista", "melee": false, "to_hit": atk,
				"damage": [{"dice": dice, "type": "force"}], "reach": 5, "range": 120, "long_range": 0, "magic": true, "props": [], "monster": true, "push": 5}]
		_:
			c.mactions = [{"id": "protect", "name": "Protector", "kind": "protector", "temp_hp": "1d8+%d" % maxi(1, intm), "radius": 10}]
	c.summary = "Eldritch cannon of %s" % owner_c.name
	return c

## Summon Wildfire Spirit (Circle of Wildfire 2nd, TCoE p.40): a Small elemental, HP 5 + 5 x druid level, AC 13,
## 30 ft walk and fly (hover). Flame Seed: a ranged spell attack, 1d6 + PB fire. Fiery Teleportation: it and
## willing allies beside it teleport up to 15 ft, and creatures beside the space it left make a DEX save or take
## 1d6 + PB fire. Its attack and save DC are the druid's.
static func wildfire_spirit(id: String, owner_c: Dictionary) -> Dictionary:
	var c = _base(id, "Wildfire Spirit")
	_summon_common(c, owner_c)
	var lv: int = owner_c.get("class_levels", {}).get("druid", 2)
	var pb: int = int(owner_c.prof)
	var wis: int = int(owner_c.mods.get("wis", 0))
	c.max_hp = 5 + 5 * lv
	c.hp = c.max_hp
	c.ac = 13
	c.speed = 30
	c.fly = 30
	c.hover = true
	c.size = "small"
	c.scores = {"str": 10, "dex": 14, "con": 14, "int": 13, "wis": 15, "cha": 11}
	c.mods = {"str": 0, "dex": 2, "con": 2, "int": 1, "wis": 2, "cha": 0}
	c.save_bonus = c.mods.duplicate()
	c.immune = ["fire"]
	c.cond_immune = ["charmed", "frightened", "grappled", "prone", "restrained"]
	c.senses = "darkvision 60 ft"
	c.color = "#ff7a2f"
	c.type = "elemental"
	c.wildfire = true
	c.attacks = [{"id": "flame_seed", "name": "Flame Seed", "melee": false, "to_hit": pb + wis, "spell_attack": true,
		"damage": [{"dice": "1d6+%d" % pb, "type": "fire"}], "reach": 5, "range": 60, "long_range": 0, "magic": true, "props": [], "monster": true}]
	c.mactions = [{"id": "fiery_teleport", "name": "Fiery Teleportation", "kind": "fiery_teleport", "dc": 8 + pb + wis, "dice": "1d6+%d" % pb, "range": 15,
		"desc": "The spirit and each ally within 5 ft of it teleport up to 15 ft; creatures within 5 ft of the space it left make a DEX save or take 1d6+%d fire." % pb}]
	c.summary = "Wildfire spirit of %s" % owner_c.name
	return c

## Animate Objects (PHB) statistics by size. "units" is how many of the spell's ten objects one counts as.
const ANIMATED_OBJECTS := {
	"tiny":   {"units": 1, "hp": 20, "ac": 18, "to_hit": 8, "dice": "1d4+4",  "str": 4,  "dex": 18, "fly": true},
	"small":  {"units": 1, "hp": 25, "ac": 16, "to_hit": 6, "dice": "1d8+2",  "str": 6,  "dex": 14, "fly": true},
	"medium": {"units": 2, "hp": 40, "ac": 13, "to_hit": 5, "dice": "2d6+1",  "str": 10, "dex": 12, "fly": false},
	"large":  {"units": 4, "hp": 50, "ac": 10, "to_hit": 6, "dice": "2d10+2", "str": 14, "dex": 10, "fly": false},
	"huge":   {"units": 8, "hp": 80, "ac": 10, "to_hit": 8, "dice": "2d12+4", "str": 18, "dex": 6,  "fly": false},
}

## One object brought to life by Animate Objects. Tiny and Small objects are taken to be legless
## (coins, daggers, books) and hover with a 30 ft flying speed; bigger ones walk.
static func animated_object(id: String, owner_c: Dictionary, size: String, n: int) -> Dictionary:
	if not ANIMATED_OBJECTS.has(size):
		size = "tiny"
	var st: Dictionary = ANIMATED_OBJECTS[size]
	var c = _base(id, "Animated %s Object %d" % [size.capitalize(), n])
	_summon_common(c, owner_c)
	c.size = size
	c.sz = SIZE_CELLS.get(size, 1)
	c.max_hp = int(st.hp)
	c.hp = c.max_hp
	c.ac = int(st.ac)
	c.speed = 30
	c.fly = 30 if st.fly else 0
	c.scores = {"str": int(st.str), "dex": int(st.dex), "con": 10, "int": 3, "wis": 3, "cha": 1}
	var mods = {}
	for a in c.scores:
		mods[a] = Rules.mod(int(c.scores[a]))
	c.mods = mods
	c.save_bonus = mods.duplicate()
	c.init_bonus = mods.dex
	c.passive = 10 + int(mods.wis)
	c.senses = "blindsight 30 ft (blind beyond)"
	c.color = "#b08850"
	c.type = "construct"
	c.animated = size
	c.attacks = [{"id": "slam", "name": "Slam", "melee": true, "to_hit": int(st.to_hit),
		"damage": [{"dice": st.dice, "type": "bludgeoning"}], "reach": 5, "range": 0, "long_range": 0, "magic": false, "props": [], "monster": true}]
	c.summary = "%s object animated by %s" % [size.capitalize(), owner_c.name]
	return c

## One object brought to life by Tiny Servant (XGtE): a Tiny construct with AC 15, 10 HP, 30 ft walking
## and climbing speed, blindsight 60 ft and a +5 Slam for 1d4+3. It has hands enough to fetch and carry,
## so it can pick up, drop and throw magic stones like anyone else.
static func tiny_servant(id: String, owner_c: Dictionary, n: int) -> Dictionary:
	var c = _base(id, "Tiny Servant %d" % n)
	_summon_common(c, owner_c)
	c.size = "tiny"
	c.sz = 1
	c.max_hp = 10
	c.hp = 10
	c.ac = 15
	c.speed = 30
	c.climb = 30
	c.scores = {"str": 4, "dex": 16, "con": 10, "int": 2, "wis": 10, "cha": 1}
	var mods = {}
	for a in c.scores:
		mods[a] = Rules.mod(int(c.scores[a]))
	c.mods = mods
	c.save_bonus = mods.duplicate()
	c.init_bonus = mods.dex
	c.passive = 10
	c.senses = "blindsight 60 ft (blind beyond)"
	c.immune = ["poison", "psychic"]
	c.cond_immune = ["blinded", "charmed", "deafened", "exhaustion", "frightened", "paralyzed", "petrified", "poisoned"]
	c.color = "#c8a46a"
	c.type = "construct"
	c.servant = true
	c.attacks = [{"id": "slam", "name": "Slam", "melee": true, "to_hit": 5,
		"damage": [{"dice": "1d4+3", "type": "bludgeoning"}], "reach": 5, "range": 0, "long_range": 0, "magic": false, "props": [], "monster": true}]
	c.summary = "Tiny object animated by %s (Tiny Servant)" % owner_c.name
	return c

## Summon Beast (TCoE): a Small bestial spirit whose numbers come from the slot level. Air spirits
## fly 60 ft (Flyby); land and water spirits have Pack Tactics. Maul attacks equal to half the slot
## level, each using the caster's spell attack bonus for 1d8 + 4 + slot level piercing.
static func bestial_spirit(id: String, owner_c: Dictionary, kind: String, slot: int, spell_attack: int) -> Dictionary:
	if not kind in ["air", "land", "water"]:
		kind = "land"
	var c = _base(id, "Bestial Spirit (%s)" % kind.capitalize())
	_summon_common(c, owner_c)
	c.size = "small"
	c.sz = 1
	c.max_hp = (20 if kind == "air" else 30) + 5 * maxi(0, slot - 2)
	c.hp = c.max_hp
	c.ac = 11 + slot
	c.speed = 30
	c.fly = 60 if kind == "air" else 0
	if kind == "land":
		c.climb = 30
	c.scores = {"str": 18, "dex": 11, "con": 16, "int": 4, "wis": 14, "cha": 5}
	var mods = {}
	for a in c.scores:
		mods[a] = Rules.mod(int(c.scores[a]))
	c.mods = mods
	c.save_bonus = mods.duplicate()
	c.init_bonus = mods.dex
	c.passive = 10 + int(mods.wis)
	c.senses = "darkvision 60 ft"
	c.color = "#6a9a5a"
	c.type = "beast"
	if kind == "air":
		c.tags = {"flyby": true}
	else:
		c.tags = {"pack_tactics": true}
	c.vals = {"attacks": maxi(1, slot / 2)}
	c.attacks = [{"id": "maul", "name": "Maul", "melee": true, "to_hit": spell_attack,
		"damage": [{"dice": "1d8+%d" % (4 + slot), "type": "piercing"}], "reach": 5, "range": 0, "long_range": 0, "magic": true, "props": [], "monster": true}]
	c.summary = "Bestial spirit (%s) summoned by %s" % [kind, owner_c.name]
	return c

## A bestiary creature brought in by a spell or feature and run by its summoner's player: a familiar, a
## paladin's steed, a Phantom Steed, a conjured beast. Unlike the spirits above it keeps the monster's own
## numbers. `summoner` ties it to its caster (the campaign roster saves it with that character, and it
## travels between scenes with it); `vanishes` means it leaves no body behind at 0 hit points.
static func summoned(id: String, owner_c: Dictionary, mid: String) -> Dictionary:
	var c = from_monster(id, mid)
	c.kind = "summon"
	c.team = owner_c.team
	c.owner = owner_c.owner
	c.summoner = owner_c.id
	c.ai = owner_c.get("ai", false)
	c.pos = owner_c.pos
	c.vanishes = true
	c.summary = "%s, serving %s" % [str(c.summary).get_slice(",", 0), owner_c.name]
	return c

static func _summon_common(c: Dictionary, owner_c: Dictionary) -> void:
	c.kind = "summon"
	c.team = owner_c.team
	c.owner = owner_c.owner
	c.summoner = owner_c.id
	c.prof = owner_c.prof
	c.level = owner_c.level
	c.ai = owner_c.get("ai", false)
	c.pos = owner_c.pos

## Tasha's (and Fizban's) summoning spirits: Summon Aberration, Celestial, Construct, Elemental, Fey, Fiend,
## Shadowspawn, Undead and Draconic Spirit. Their numbers grow with the slot level L (base: the spell's level).
## Per spell: name, size, type, ac (+ L; "ac_kind" adds per kind), hp (at the base level) + hp_per above it,
## speeds, scores, and per kind ("kinds"): the attack it makes (to hit = the caster's spell attack; damage dice
## + flat + L), extra speed, resistances, tags, and a short note of what else it does (run by the DM).
const SPIRITS := {
	"summon_aberration": {"name": "Aberrant Spirit", "size": "medium", "type": "aberration", "base": 4, "ac": 11, "hp": 40, "hp_per": 10, "speed": 30,
		"scores": {"str": 16, "dex": 10, "con": 15, "int": 16, "wis": 10, "cha": 6},
		"kinds": {
			"beholderkin": {"fly": 30, "atk": {"name": "Eye Ray", "melee": false, "range": 150, "dice": "1d8", "flat": 3, "type": "psychic"}},
			"slaad": {"atk": {"name": "Claws", "melee": true, "dice": "1d10", "flat": 3, "type": "slashing"}, "regen": 5,
				"note": "Regeneration: regains 5 HP at the start of its turn while it has at least 1."},
			"star_spawn": {"atk": {"name": "Psychic Slam", "melee": true, "dice": "1d8", "flat": 3, "type": "psychic"},
				"note": "Whispering Aura: creatures starting their turn within 5 ft make a WIS save or take 2d6 psychic (the DM rolls)."}}},
	"summon_celestial": {"name": "Celestial Spirit", "size": "large", "type": "celestial", "base": 5, "ac": 11, "hp": 40, "hp_per": 10, "speed": 30, "fly": 40,
		"scores": {"str": 16, "dex": 14, "con": 16, "int": 10, "wis": 14, "cha": 16}, "resist": ["radiant"], "cond_immune": ["charmed", "frightened"],
		"kinds": {
			"avenger": {"atk": {"name": "Radiant Bow", "melee": false, "range": 150, "long_range": 600, "dice": "2d6", "flat": 2, "type": "radiant"}},
			"defender": {"ac_plus": 2, "atk": {"name": "Radiant Mace", "melee": true, "dice": "1d10", "flat": 3, "type": "radiant"},
				"note": "A creature it can see within 10 ft gains 1d10 temporary HP when the mace hits (the DM grants it)."}}},
	"summon_construct": {"name": "Construct Spirit", "size": "medium", "type": "construct", "base": 4, "ac": 13, "hp": 40, "hp_per": 15, "speed": 30,
		"scores": {"str": 18, "dex": 10, "con": 18, "int": 14, "wis": 11, "cha": 5}, "resist": ["poison"], "cond_immune": ["charmed", "exhaustion", "frightened", "incapacitated", "paralyzed", "petrified", "poisoned"],
		"kinds": {
			"clay": {"atk": {"name": "Slam", "melee": true, "dice": "1d8", "flat": 4, "type": "bludgeoning"},
				"note": "Berserk Lashing: when damaged, its reaction can make a Slam attack."},
			"metal": {"atk": {"name": "Slam", "melee": true, "dice": "1d8", "flat": 4, "type": "bludgeoning"},
				"note": "Heated Body: a creature that touches it or hits it in melee within 5 ft takes 1d10 fire."},
			"stone": {"atk": {"name": "Slam", "melee": true, "dice": "1d8", "flat": 4, "type": "bludgeoning"},
				"note": "Stony Lethargy: a creature starting its turn within 10 ft makes a WIS save or loses speed and reactions."}}},
	"summon_elemental": {"name": "Elemental Spirit", "size": "large", "type": "elemental", "base": 4, "ac": 11, "hp": 50, "hp_per": 10, "speed": 40,
		"scores": {"str": 18, "dex": 15, "con": 17, "int": 4, "wis": 10, "cha": 16}, "immune": ["poison"], "cond_immune": ["exhaustion", "paralyzed", "petrified", "poisoned", "unconscious"],
		"kinds": {
			"air": {"fly": 40, "resist": ["lightning", "thunder"], "atk": {"name": "Slam", "melee": true, "dice": "1d10", "flat": 4, "type": "bludgeoning"}},
			"earth": {"resist": ["piercing", "slashing"], "atk": {"name": "Slam", "melee": true, "dice": "1d10", "flat": 4, "type": "bludgeoning"}},
			"fire": {"immune_add": ["fire"], "atk": {"name": "Slam", "melee": true, "dice": "1d10", "flat": 4, "type": "fire"}},
			"water": {"swim": 40, "resist": ["acid"], "atk": {"name": "Slam", "melee": true, "dice": "1d10", "flat": 4, "type": "bludgeoning"}}}},
	"summon_fey": {"name": "Fey Spirit", "size": "small", "type": "fey", "base": 3, "ac": 12, "hp": 30, "hp_per": 10, "speed": 40,
		"scores": {"str": 13, "dex": 16, "con": 14, "int": 14, "wis": 11, "cha": 16}, "cond_immune": ["charmed"],
		"kinds": {
			"fuming": {"atk": {"name": "Shortsword", "melee": true, "dice": "1d6", "flat": 3, "type": "piercing", "extra": {"dice": "1d6", "type": "force"}},
				"note": "Fey Step (bonus action): teleports 30 ft; its next attack this turn has advantage."},
			"mirthful": {"atk": {"name": "Shortsword", "melee": true, "dice": "1d6", "flat": 3, "type": "piercing", "extra": {"dice": "1d6", "type": "force"}},
				"note": "Fey Step (bonus action): teleports 30 ft; a creature within 10 ft makes a WIS save or is charmed for a round."},
			"tricksy": {"atk": {"name": "Shortsword", "melee": true, "dice": "1d6", "flat": 3, "type": "piercing", "extra": {"dice": "1d6", "type": "force"}},
				"note": "Fey Step (bonus action): teleports 30 ft and fills a 5-ft cube it left with magical darkness for a round."}}},
	"summon_fiend": {"name": "Fiendish Spirit", "size": "large", "type": "fiend", "base": 6, "ac": 12, "hp": 50, "hp_per": 15, "speed": 40,
		"scores": {"str": 13, "dex": 16, "con": 15, "int": 10, "wis": 10, "cha": 16}, "resist": ["fire"], "immune": ["poison"], "cond_immune": ["poisoned"], "tags": {"magic_resistance": true},
		"kinds": {
			"demon": {"atk": {"name": "Bite", "melee": true, "dice": "1d12", "flat": 3, "type": "necrotic"}, "climb": 40,
				"note": "Death Throes: when it drops to 0 HP, creatures within 10 ft make a DEX save against 2d10 + L fire."},
			"devil": {"hp": 40, "fly": 60, "atk": {"name": "Hurl Flame", "melee": false, "range": 150, "dice": "2d6", "flat": 3, "type": "fire"},
				"note": "Devil's Sight: sees normally in magical darkness out to 120 ft."},
			"yugoloth": {"hp": 60, "atk": {"name": "Claws", "melee": true, "dice": "1d8", "flat": 3, "type": "slashing"},
				"note": "After a Claws hit it can teleport up to 30 ft to an unoccupied space it can see."}}},
	"summon_shadowspawn": {"name": "Shadow Spirit", "size": "medium", "type": "monstrosity", "base": 3, "ac": 11, "hp": 35, "hp_per": 15, "speed": 40,
		"scores": {"str": 13, "dex": 16, "con": 15, "int": 4, "wis": 10, "cha": 16}, "resist": ["necrotic"], "cond_immune": ["frightened"],
		"kinds": {
			"fury": {"atk": {"name": "Chilling Rend", "melee": true, "dice": "1d12", "flat": 3, "type": "cold"},
				"note": "Terror Frenzy: advantage on attacks against frightened creatures."},
			"despair": {"atk": {"name": "Chilling Rend", "melee": true, "dice": "1d12", "flat": 3, "type": "cold"},
				"note": "Weight of Sorrow: a creature other than you starting its turn within 5 ft has its speed reduced by 20 ft."},
			"fear": {"atk": {"name": "Chilling Rend", "melee": true, "dice": "1d12", "flat": 3, "type": "cold"},
				"note": "Shadow Stealth: it can hide as a bonus action in dim light or darkness."}}},
	"summon_undead": {"name": "Undead Spirit", "size": "medium", "type": "undead", "base": 3, "ac": 11, "hp": 30, "hp_per": 10, "speed": 30,
		"scores": {"str": 12, "dex": 16, "con": 15, "int": 4, "wis": 10, "cha": 9}, "immune": ["necrotic", "poison"], "cond_immune": ["exhaustion", "frightened", "paralyzed", "poisoned"],
		"kinds": {
			"ghostly": {"fly": 40, "atk": {"name": "Deathly Touch", "melee": true, "dice": "1d8", "flat": 3, "type": "necrotic"},
				"note": "Incorporeal Passage: moves through creatures and objects. A creature it hits makes a WIS save or is frightened (the DM rules)."},
			"putrid": {"atk": {"name": "Rotting Claw", "melee": true, "dice": "1d6", "flat": 3, "type": "slashing"},
				"note": "Festering Aura: creatures starting their turn within 5 ft make a CON save or are poisoned."},
			"skeletal": {"atk": {"name": "Grave Bolt", "melee": false, "range": 150, "dice": "2d4", "flat": 3, "type": "necrotic"}}}},
	"summon_draconic_spirit": {"name": "Draconic Spirit", "size": "large", "type": "dragon", "base": 5, "ac": 14, "hp": 50, "hp_per": 10, "speed": 30, "fly": 60, "swim": 30,
		"scores": {"str": 19, "dex": 14, "con": 17, "int": 10, "wis": 14, "cha": 14}, "cond_immune": ["charmed", "frightened", "poisoned"], "breath": true,
		"kinds": {
			"chromatic": {"resist": ["acid", "cold", "fire", "lightning", "poison"], "atk": {"name": "Rend", "melee": true, "dice": "1d6", "flat": 4, "type": "piercing"}},
			"gem": {"resist": ["force", "necrotic", "psychic", "radiant", "thunder"], "atk": {"name": "Rend", "melee": true, "dice": "1d6", "flat": 4, "type": "piercing"}},
			"metallic": {"resist": ["acid", "cold", "fire", "lightning", "poison"], "atk": {"name": "Rend", "melee": true, "dice": "1d6", "flat": 4, "type": "piercing"}}}},
}

## A Tasha's spirit for spell `sid`, of kind `kind`, cast with a level `slot` slot by `owner_c` (spell attack
## `spell_attack`, save DC `dc`).
static func tasha_spirit(id: String, owner_c: Dictionary, sid: String, kind: String, slot: int, spell_attack: int, dc: int) -> Dictionary:
	var t: Dictionary = SPIRITS.get(sid, {})
	if t.is_empty():
		return {}
	var kinds: Dictionary = t.kinds
	if not kinds.has(kind):
		kind = str(kinds.keys()[0])
	var k: Dictionary = kinds[kind]
	var c = _base(id, "%s (%s)" % [t.name, kind.replace("_", " ").capitalize()])
	_summon_common(c, owner_c)
	c.size = str(t.size)
	c.sz = SIZE_CELLS.get(c.size, 1)
	var lv := maxi(int(t.base), slot)
	c.max_hp = int(k.get("hp", t.hp)) + int(t.hp_per) * (lv - int(t.base))
	c.hp = c.max_hp
	c.ac = int(t.ac) + lv + int(k.get("ac_plus", 0))
	c.speed = int(t.get("speed", 30))
	for sp in ["fly", "swim", "climb"]:
		var v: int = int(k.get(sp, t.get(sp, 0)))
		if v > 0:
			c[sp] = v
	c.scores = t.scores.duplicate()
	var mods = {}
	for a in c.scores:
		mods[a] = Rules.mod(int(c.scores[a]))
	c.mods = mods
	c.save_bonus = mods.duplicate()
	c.init_bonus = mods.dex
	c.passive = 10 + int(mods.wis)
	c.senses = "darkvision 60 ft"
	c.type = str(t.type)
	c.resist = (t.get("resist", []) + k.get("resist", [])).duplicate()
	c.immune = (t.get("immune", []) + k.get("immune_add", [])).duplicate()
	c.cond_immune = t.get("cond_immune", []).duplicate()
	c.tags = t.get("tags", {}).duplicate()
	if int(k.get("regen", 0)) > 0:
		c.tags.regeneration = int(k.regen)
	c.color = {"aberration": "#7a5a9a", "celestial": "#e8d890", "construct": "#8a8f99", "elemental": "#5a9ac8", "fey": "#7ac87a",
		"fiend": "#b84a3a", "monstrosity": "#3a3a4a", "undead": "#9aa0a8", "dragon": "#c8803a"}.get(c.type, "#888888")
	c.vals = {"attacks": maxi(1, lv / 2)}
	var a: Dictionary = k.atk
	var dmg: Array = [{"dice": "%s+%d" % [str(a.dice), int(a.flat) + lv], "type": str(a.type)}]
	if a.get("extra", null) is Dictionary:
		dmg.append({"dice": str(a.extra.dice), "type": str(a.extra.type)})
	c.attacks = [{"id": "spirit_" + str(a.name).to_snake_case(), "name": str(a.name), "melee": bool(a.melee), "to_hit": spell_attack,
		"damage": dmg, "reach": 5, "range": int(a.get("range", 0)), "long_range": int(a.get("long_range", a.get("range", 0))),
		"magic": true, "props": [], "monster": true}]
	# The draconic spirit's Breath Weapon: a 30-ft cone, DEX save, 2d6 of the damage type its kind resists (fire).
	if t.get("breath", false):
		c.mactions = [{"id": "breath", "name": "Breath Weapon", "kind": "save", "save": "dex", "dc": dc, "area": {"shape": "cone", "size": 30},
			"damage": [{"dice": "2d6", "type": "fire"}], "half_on_save": true, "recharge": 0}]
	c.summary = "%s summoned by %s. %s" % [c.name, owner_c.name, str(k.get("note", ""))]
	c.spirit_note = str(k.get("note", ""))
	c.vanishes = true   # gone when the spell ends or it drops to 0 HP, no body left
	return c
