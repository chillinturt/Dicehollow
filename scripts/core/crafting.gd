class_name Crafting
extends RefCounted
## Tool proficiencies, tool checks, custom backgrounds and downtime crafting, under the 2014 rules.
##
## Tool proficiencies (PHB chapters 2-5): a class, background or race grants some tools outright and lets the
## player pick others ("one type of artisan's tools", "three musical instruments"). Each pick is a slot with a
## key ("class:bard:0", "bg:guild_artisan:0", "race:dwarf:0"); the sheet keeps the player's choice in
## `tool_picks` {key: tool id}, and an unpicked slot uses its default. `tools` holds any more the player has
## (a feat, training, the DM's say-so). Vehicles (land / water) are proficiencies without an item.
##
## Tool checks (PHB p.154): an ability check with the tool adds the proficiency bonus when proficient (double
## with expertise: a rogue's on thieves' tools, an artificer's Tool Expertise). Jack of All Trades adds half
## to tools you aren't proficient with.
##
## Custom background (PHB p.125): two skills, two tool proficiencies or languages, the feature of one of the
## backgrounds, and the starting equipment of one of them. Kept on the sheet as `custom_bg` with
## background = "custom".
##
## Crafting (PHB p.187): you need proficiency with the tool the item is made with, and the tool. Raw materials
## cost half the item's price, paid when you start. Every day of downtime spent working adds 5 gp of the
## item's price; when the work reaches the price, the item is done. Several characters proficient with the tool
## can work on one project, each spending their own days. A character may maintain a modest lifestyle while
## crafting without paying for it, so downtime days cost nothing else. The DM grants downtime days (the sheet's
## `downtime`); projects are kept on the sheet as `crafting`.
##
## Spell scrolls (Xanathar's p.133): a caster proficient in Arcana scribes a spell they have prepared, for the
## table's gold and days; an Order of Scribes wizard of 10th level halves both and gets a free Master Scrivener
## scroll after each long rest (see the spell scrolls section).

const CP_PER_DAY := 500         # 5 gp of progress per day of work
const MAX_PROJECTS := 6

const VEHICLES := {"vehicles_land": "Vehicles (land)", "vehicles_water": "Vehicles (water)"}
const TOOL_TYPES := {"artisan": "Artisan's tools", "gaming": "Gaming sets", "instrument": "Musical instruments", "kit": "Kits and other tools"}

## The usual ability for a check with each tool (Xanathar's Guide to Everything; the DM can ask for another).
const TOOL_ABILITY := {"thieves_tools": "dex", "disguise_kit": "cha", "forgery_kit": "dex", "herbalism_kit": "int",
	"navigators_tools": "wis", "poisoners_kit": "int", "alchemists_supplies": "int", "brewers_supplies": "int",
	"calligraphers_supplies": "dex", "carpenters_tools": "str", "cartographers_tools": "int", "cobblers_tools": "dex",
	"cooks_utensils": "wis", "glassblowers_tools": "int", "jewelers_tools": "int", "leatherworkers_tools": "dex",
	"masons_tools": "str", "painters_supplies": "wis", "potters_tools": "int", "smiths_tools": "str",
	"tinkers_tools": "dex", "weavers_tools": "dex", "woodcarvers_tools": "dex", "dice_set": "wis",
	"playing_cards": "wis", "dragonchess_set": "int", "three_dragon_ante": "wis", "vehicles_land": "dex", "vehicles_water": "wis"}

## Tool grants. An entry is a tool id (always granted) or a pick {"of": [types or tool ids], "def": default id}.
const CLASS_TOOLS := {
	"rogue": ["thieves_tools"],
	"druid": ["herbalism_kit"],
	"bard": [{"of": ["instrument"], "def": "lute"}, {"of": ["instrument"], "def": "flute"}, {"of": ["instrument"], "def": "lyre"}],
	"monk": [{"of": ["artisan", "instrument"], "def": "brewers_supplies"}],
	"artificer": ["thieves_tools", "tinkers_tools", {"of": ["artisan"], "def": "smiths_tools"}],
}
## Multiclassing into the class (PHB p.164; artificer: Tasha's).
const MC_CLASS_TOOLS := {
	"rogue": ["thieves_tools"],
	"bard": [{"of": ["instrument"], "def": "lute"}],
	"artificer": ["thieves_tools", "tinkers_tools"],
}
const BACKGROUND_TOOLS := {
	"charlatan": ["disguise_kit", "forgery_kit"],
	"criminal": [{"of": ["gaming"], "def": "dice_set"}, "thieves_tools"],
	"entertainer": ["disguise_kit", {"of": ["instrument"], "def": "lute"}],
	"folk_hero": [{"of": ["artisan"], "def": "carpenters_tools"}, "vehicles_land"],
	"guild_artisan": [{"of": ["artisan"], "def": "smiths_tools"}],
	"hermit": ["herbalism_kit"],
	"noble": [{"of": ["gaming"], "def": "playing_cards"}],
	"outlander": [{"of": ["instrument"], "def": "flute"}],
	"sailor": ["navigators_tools", "vehicles_water"],
	"soldier": [{"of": ["gaming"], "def": "dice_set"}, "vehicles_land"],
	"urchin": ["disguise_kit", "thieves_tools"],
	"far_traveler": [{"of": ["instrument", "gaming"], "def": "lute"}],
	"clan_crafter": [{"of": ["artisan"], "def": "smiths_tools"}],
}
const RACE_TOOLS := {
	"dwarf": [{"of": ["smiths_tools", "brewers_supplies", "masons_tools"], "def": "smiths_tools"}],
	"gnome/rock": ["tinkers_tools"],
	# Specialized Design (Eberron): one tool of the warforged's choice.
	"warforged": [{"of": ["artisan", "gaming", "instrument", "kit"], "def": "smiths_tools"}],
}

## Background features (PHB chapter 4, SCAG, Curse of Strahd): roleplaying benefits, shown on the sheet. A
## custom background takes one of them.
const BACKGROUND_FEATURES := {
	"acolyte": ["Shelter of the Faithful", "You and your companions can expect free healing and care at a temple of your faith, and the support of its priests."],
	"charlatan": ["False Identity", "You have a second identity, with documentation, acquaintances and disguises, and can forge documents you have seen."],
	"criminal": ["Criminal Contact", "You have a reliable contact who acts as your liaison to a network of criminals."],
	"entertainer": ["By Popular Demand", "You can always find a place to perform, and receive free lodging and food of a modest or comfortable standard while you perform each night."],
	"folk_hero": ["Rustic Hospitality", "Common folk will shelter you from the law or anyone searching for you, though they won't risk their lives for you."],
	"guild_artisan": ["Guild Membership", "Your guild offers lodging and food if necessary, pays for your funeral, and supports you in legal trouble."],
	"hermit": ["Discovery", "Your seclusion gave you access to a unique and powerful discovery: a truth about the cosmos, a hidden site, a lost secret."],
	"noble": ["Position of Privilege", "You are welcome in high society, and people assume you have the right to be wherever you are."],
	"outlander": ["Wanderer", "You recall the geography of lands you've seen, and can find food and fresh water for yourself and up to five others each day."],
	"sage": ["Researcher", "When you don't know a piece of lore, you often know where and from whom you can obtain it."],
	"sailor": ["Ship's Passage", "You can secure free passage on a sailing ship for yourself and your companions, in return for help with the crew's work."],
	"soldier": ["Military Rank", "Soldiers loyal to your former organization recognize your authority, and you can requisition simple equipment and horses."],
	"urchin": ["City Secrets", "You know the secret patterns of cities: outside combat, you and your companions travel between places in a city twice as fast."],
	"haunted_one": ["Heart of Darkness", "Common folk sense your burden and do all they can to help you, even taking up arms beside you."],
	"far_traveler": ["All Eyes on You", "Your foreign accent and manners draw curiosity and interest wherever you go, and doors open to you."],
	"city_watch": ["Watcher's Eye", "You easily find the local watch post, and spot the dens of criminal activity in a settlement."],
	"clan_crafter": ["Respect of the Stout Folk", "Dwarves give you free room and board in any settlement where they live, and treat you as one of their own."],
	"cloistered_scholar": ["Library Access", "You have free access to most libraries and can get to restricted texts with the right connections."],
}

## Languages (PHB chapter 4), for a custom background's picks.
const LANGUAGES := ["Common", "Dwarvish", "Elvish", "Giant", "Gnomish", "Goblin", "Halfling", "Orc",
	"Abyssal", "Celestial", "Draconic", "Deep Speech", "Infernal", "Primordial", "Sylvan", "Undercommon"]

## What each item is made with, by id. Weapons and armor not listed go by their material (see tool_for).
const CRAFT_TOOL := {
	# Weapons of wood, cord and leather.
	"club": "woodcarvers_tools", "greatclub": "woodcarvers_tools", "quarterstaff": "woodcarvers_tools",
	"shortbow": "woodcarvers_tools", "longbow": "woodcarvers_tools", "blowgun": "woodcarvers_tools",
	"light_crossbow": "woodcarvers_tools", "heavy_crossbow": "woodcarvers_tools", "hand_crossbow": "woodcarvers_tools",
	"arrows": "woodcarvers_tools", "crossbow_bolts": "woodcarvers_tools", "javelin": "woodcarvers_tools",
	"sling": "leatherworkers_tools", "whip": "leatherworkers_tools", "net": "weavers_tools",
	"padded": "weavers_tools", "leather": "leatherworkers_tools", "studded_leather": "leatherworkers_tools", "hide": "leatherworkers_tools",
	"blowgun_needles": "smiths_tools", "sling_bullets": "smiths_tools",
	# Alchemy, herbs and poison.
	"acid_vial": "alchemists_supplies", "alchemists_fire": "alchemists_supplies", "oil": "alchemists_supplies",
	"perfume": "alchemists_supplies", "soap": "alchemists_supplies",
	"antitoxin": "herbalism_kit", "potion_healing": "herbalism_kit", "healers_kit": "herbalism_kit",
	"poison_basic": "poisoners_kit",
	# Cloth.
	"clothes_common": "weavers_tools", "clothes_costume": "weavers_tools", "clothes_fine": "weavers_tools",
	"clothes_travelers": "weavers_tools", "robes": "weavers_tools", "blanket": "weavers_tools", "bedroll": "weavers_tools",
	"tent": "weavers_tools", "rope_hempen": "weavers_tools", "rope_silk": "weavers_tools", "sack": "weavers_tools",
	"string": "weavers_tools", "basket": "weavers_tools",
	# Leather.
	"backpack": "leatherworkers_tools", "pouch": "leatherworkers_tools", "waterskin": "leatherworkers_tools",
	"quiver": "leatherworkers_tools", "case_map": "leatherworkers_tools", "component_pouch": "leatherworkers_tools",
	# Wood.
	"chest": "carpenters_tools", "ladder": "carpenters_tools", "pole": "carpenters_tools", "ram_portable": "carpenters_tools",
	"bucket": "carpenters_tools", "torch": "carpenters_tools",
	"arcane_focus_rod": "woodcarvers_tools", "arcane_focus_staff": "woodcarvers_tools", "arcane_focus_wand": "woodcarvers_tools",
	"druidic_focus_staff": "woodcarvers_tools", "fishing_tackle": "woodcarvers_tools", "signal_whistle": "woodcarvers_tools",
	"ink_pen": "woodcarvers_tools",
	# Metal.
	"ball_bearings": "tinkers_tools", "bell": "smiths_tools", "caltrops": "smiths_tools", "chain": "smiths_tools",
	"crowbar": "smiths_tools", "grappling_hook": "smiths_tools", "hammer": "smiths_tools", "sledgehammer": "smiths_tools",
	"hunting_trap": "smiths_tools", "manacles": "smiths_tools", "mirror_steel": "smiths_tools", "pick_miners": "smiths_tools",
	"piton": "smiths_tools", "pot_iron": "smiths_tools", "shovel": "smiths_tools", "spikes_iron": "smiths_tools",
	"climbers_kit": "smiths_tools", "mess_kit": "tinkers_tools", "block_and_tackle": "tinkers_tools",
	"lock": "tinkers_tools", "lantern_bullseye": "tinkers_tools", "lantern_hooded": "tinkers_tools", "tinderbox": "tinkers_tools",
	# Glass and clay.
	"bottle_glass": "glassblowers_tools", "vial": "glassblowers_tools", "hourglass": "glassblowers_tools",
	"magnifying_glass": "glassblowers_tools", "spyglass": "glassblowers_tools", "arcane_focus_crystal": "glassblowers_tools",
	"arcane_focus_orb": "glassblowers_tools", "jug": "potters_tools", "flask": "potters_tools", "lamp": "potters_tools",
	# Jewels, ink and paper, food.
	"holy_symbol_amulet": "jewelers_tools", "holy_symbol_emblem": "jewelers_tools",
	"ink": "calligraphers_supplies", "book": "calligraphers_supplies", "paper": "calligraphers_supplies", "parchment": "calligraphers_supplies",
	"rations": "cooks_utensils",
}

# ================================================================ tools

static func is_tool_id(id: String) -> bool:
	return VEHICLES.has(id) or str(Data.item(id).get("cat", "")) == "tool"

static func tool_name(id: String) -> String:
	if VEHICLES.has(id):
		return str(VEHICLES[id])
	return str(Data.item(id).get("name", Data.pretty(id)))

## Every tool, optionally only those of the listed types / ids ("of" in a grant), sorted by name.
static func all_tools(of: Array = []) -> Array:
	var out: Array = []
	for d in Data.items.values():
		if str(d.get("cat", "")) != "tool":
			continue
		if not of.is_empty() and not (str(d.get("tool", "")) in of or str(d.id) in of):
			continue
		out.append(str(d.id))
	if of.is_empty():
		out.append_array(VEHICLES.keys())
	out.sort_custom(func(a, b): return tool_name(a) < tool_name(b))
	return out

## A plain description of what a pick may be ("artisan's tools or musical instrument").
static func pick_label(of: Array) -> String:
	var parts: Array = []
	for t in of:
		match str(t):
			"artisan": parts.append("artisan's tools")
			"gaming": parts.append("gaming set")
			"instrument": parts.append("musical instrument")
			"kit": parts.append("tool")
			_: parts.append(tool_name(str(t)))
	return " or ".join(parts)

## The tool grants a sheet has, in order: [{key, source, id (fixed) | of + def (pick)}].
static func grants(ch: Dictionary) -> Array:
	var out: Array = []
	var push := func(source: String, prefix: String, arr: Array) -> void:
		for i in arr.size():
			var g = arr[i]
			if g is String:
				out.append({"key": "%s:%d" % [prefix, i], "source": source, "id": g})
			else:
				out.append({"key": "%s:%d" % [prefix, i], "source": source, "of": g.of, "def": g.def})
	var i := 0
	for c in ch.get("classes", []):
		var cid := str(c.get("id", ""))
		var table: Dictionary = CLASS_TOOLS if i == 0 else MC_CLASS_TOOLS
		push.call(str(Data.cls(cid).get("name", Data.pretty(cid))), "class:" + cid, table.get(cid, []))
		i += 1
		# Forge Domain bonus proficiency (Xanathar's): smith's tools.
		if cid == "cleric" and str(c.get("subclass", "")) == "forge":
			push.call("Forge Domain", "sub:forge", ["smiths_tools"])
	var bg := str(ch.get("background", ""))
	if bg == "custom":
		# A custom background's two picks that are tools (the others are languages).
		var cb: Dictionary = custom_bg(ch)
		var n := 0
		for t in cb.get("tools", []):
			if is_tool_id(str(t)):
				out.append({"key": "bg:custom:%d" % n, "source": str(cb.get("name", "Custom background")), "id": str(t)})
				n += 1
	else:
		push.call(Data.pretty(bg), "bg:" + bg, BACKGROUND_TOOLS.get(bg, []))
	var race := str(ch.get("race", ""))
	push.call(str(Data.race(race).get("name", Data.pretty(race))), "race:" + race, RACE_TOOLS.get(race, []))
	var rs := "%s/%s" % [race, str(ch.get("subrace", ""))]
	push.call(str(Data.race(race).get("name", Data.pretty(race))), "race:" + rs, RACE_TOOLS.get(rs, []))
	# Master of Intrigue (Mastermind 3rd, XGtE p.46): the disguise kit, the forgery kit and one gaming set. A kit
	# the character already has from elsewhere (a charlatan's, say) becomes a free pick of another tool (PHB p.125).
	for c in ch.get("classes", []):
		if str(c.get("id", "")) == "rogue" and str(c.get("subclass", "")) == "mastermind" and int(c.get("level", 0)) >= 3:
			var have := {}
			for g in out:
				have[pick_of(ch, g)] = true
			var mm: Array = []
			for t in ["disguise_kit", "forgery_kit"]:
				if have.has(t):
					var spare := ""
					for x in all_tools(["artisan", "gaming", "instrument", "kit"]):
						if not have.has(x) and not x in ["disguise_kit", "forgery_kit"] and not mm.any(func(m): return m is Dictionary and str(m.def) == x):
							spare = x
							break
					mm.append({"of": ["artisan", "gaming", "instrument", "kit"], "def": spare if spare != "" else t})
				else:
					mm.append(t)
			var game := "dice_set"
			for x in all_tools(["gaming"]):
				if not have.has(x):
					game = x
					break
			mm.append({"of": ["gaming"], "def": game})
			push.call("Mastermind", "sub:mastermind", mm)
	return out

## The tool a pick slot holds: the player's choice if it's allowed, else the default.
static func pick_of(ch: Dictionary, g: Dictionary) -> String:
	if g.has("id"):
		return str(g.id)
	var picks = ch.get("tool_picks", {})
	var chosen := str(picks.get(g.key, "")) if picks is Dictionary else ""
	if chosen != "" and chosen in all_tools(g.of):
		return chosen
	return str(g.def)

## The tools a character is proficient with: its grants and picks, then any extras in `tools`.
static func tool_profs(ch: Dictionary) -> Array:
	var out: Array = []
	for g in grants(ch):
		var t := pick_of(ch, g)
		if is_tool_id(t) and not t in out:
			out.append(t)
	var own = ch.get("tools", [])
	if own is Array:
		for t in own:
			if is_tool_id(str(t)) and not str(t) in out:
				out.append(str(t))
	return out

## Tools with expertise: a rogue's Expertise on thieves' tools (in the sheet's `expertise`), and every proficient
## tool for an artificer with Tool Expertise (6th level).
static func tool_expertise(ch: Dictionary, profs: Array) -> Array:
	if Rules.class_level(ch, "artificer") >= 6:
		return profs.duplicate()
	return profs.filter(func(t): return t in ch.get("expertise", []))

## The bonus for a check with `tool` using `ab` for a combatant (or a derived sheet with "mods", "prof",
## "tools", "tool_exp", "feats").
static func check_bonus(c: Dictionary, tool: String, ab: String) -> int:
	var b := int(c.get("mods", {}).get(ab, 0)) + int(c.get("check_item", 0))   # Stone of Good Luck
	var pb := int(c.get("prof", 2))
	if tool in c.get("tool_exp", []):
		b += pb * 2
	elif tool in c.get("tools", []):
		b += pb
	elif "jack_of_all_trades" in c.get("features", {}) or "jack_of_all_trades" in c.get("feats", []):
		b += int(pb / 2)
	return b

# ================================================================ custom background

static func custom_bg(ch: Dictionary) -> Dictionary:
	var cb = ch.get("custom_bg", {})
	return cb if cb is Dictionary else {}

## A fresh custom background, starting from a standard one's skills, feature and equipment.
static func new_custom_bg(from: String) -> Dictionary:
	if not Data.BACKGROUNDS.has(from):
		from = "soldier"
	var tools: Array = []
	for g in BACKGROUND_TOOLS.get(from, []):
		tools.append(g if g is String else str(g.def))
	tools = tools.filter(func(t): return is_tool_id(str(t)))
	while tools.size() < 2:
		tools.append("lang:" + str(LANGUAGES[1 + tools.size()]))
	return {"name": "Custom (%s)" % Data.pretty(from), "skills": Data.BACKGROUNDS[from].duplicate(), "tools": tools.slice(0, 2),
		"feature": from, "kit": from}

## The two skills a background gives.
static func bg_skills(ch: Dictionary) -> Array:
	var bg := str(ch.get("background", ""))
	if bg == "custom":
		return custom_bg(ch).get("skills", []).filter(func(s): return Data.SKILLS.has(str(s))).slice(0, 2)
	return Data.BACKGROUNDS.get(bg, [])

## The background's display name.
static func bg_name(ch: Dictionary) -> String:
	var bg := str(ch.get("background", ""))
	if bg == "custom":
		return str(custom_bg(ch).get("name", "Custom background"))
	return Data.pretty(bg)

## Which standard background's starting equipment and gold the character has.
static func bg_kit(ch: Dictionary) -> String:
	var bg := str(ch.get("background", ""))
	if bg == "custom":
		var k := str(custom_bg(ch).get("kit", ""))
		return k if Data.BACKGROUNDS.has(k) else "soldier"
	return bg

## The background feature [name, description] ([] if none).
static func bg_feature(ch: Dictionary) -> Array:
	var bg := str(ch.get("background", ""))
	var key := str(custom_bg(ch).get("feature", "")) if bg == "custom" else bg
	return BACKGROUND_FEATURES.get(key, [])

## Languages from a custom background's picks.
static func bg_languages(ch: Dictionary) -> Array:
	if str(ch.get("background", "")) != "custom":
		return []
	var out: Array = []
	for t in custom_bg(ch).get("tools", []):
		if str(t).begins_with("lang:"):
			out.append(str(t).substr(5))
	return out

## Languages picked on the sheet beyond the race's own: a custom background's, and the two from Master of
## Intrigue (Mastermind 3rd; sheet choices mastermind_lang_a / _b, see Progression.feature_choices).
const MASTERMIND_LANGS := [["mastermind_lang_a", "Elvish"], ["mastermind_lang_b", "Infernal"]]
static func languages(ch: Dictionary) -> Array:
	var out: Array = bg_languages(ch)
	if Rules.class_level(ch, "rogue") >= 3 and ch.get("classes", []).any(func(c): return str(c.get("id", "")) == "rogue" and str(c.get("subclass", "")) == "mastermind"):
		var picks = ch.get("choices", {})
		for row in MASTERMIND_LANGS:
			var l := str(picks.get(row[0], row[1])) if picks is Dictionary else str(row[1])
			if not l in LANGUAGES:
				l = str(row[1])
			if not l in out:
				out.append(l)
	return out

## What's wrong with a custom background ("" if it's fine).
static func custom_problem(ch: Dictionary) -> String:
	var cb := custom_bg(ch)
	var sk: Array = cb.get("skills", [])
	if sk.size() != 2 or str(sk[0]) == str(sk[1]) or not sk.all(func(s): return Data.SKILLS.has(str(s))):
		return "Choose two different skills."
	var tl: Array = cb.get("tools", [])
	if tl.size() != 2 or str(tl[0]) == str(tl[1]):
		return "Choose two different tool proficiencies or languages."
	if not BACKGROUND_FEATURES.has(str(cb.get("feature", ""))):
		return "Choose a background feature."
	return ""

## Starting-kit substitutions: the background's default tool picks replaced by the player's (an entertainer who
## plays the viol gets a viol, not a lute).
static func kit_swaps(ch: Dictionary) -> Dictionary:
	var out := {}
	if str(ch.get("background", "")) == "custom":
		return out
	for g in grants(ch):
		if g.has("def") and str(g.key).begins_with("bg:"):
			var p := pick_of(ch, g)
			if p != str(g.def) and not VEHICLES.has(p):
				out[str(g.def)] = p
	return out

# ================================================================ crafting

## The tool item `id` is made with ("" if it can't be crafted: magic items, packs, treasure, holy water...).
static func tool_for(id: String) -> String:
	var d := Data.item(id)
	if d.is_empty() or int(d.get("price", 0)) <= 0:
		return ""
	# Firearms and gunpowder (DMG optional) are made only where the DM has switched them on: a smith's work, or
	# an alchemist's for the powder and bombs.
	if Inventory.is_firearm(d):
		if not Inventory.firearms_on:
			return ""
		return "alchemists_supplies" if str(d.get("kind", "")) == "gear" and str(d.get("cat", "")) == "consumable" else "smiths_tools"
	if CRAFT_TOOL.has(id):
		return str(CRAFT_TOOL[id])
	var kind := str(d.get("kind", ""))
	if kind == "weapon" or kind == "armor" or id == "shield":
		return "smiths_tools"   # metal weapons, metal armor, shields
	return ""

## Every craftable item, sorted by name: [{id, name, tool, price (one lot), bundle}].
static func recipes() -> Array:
	var out: Array = []
	for d in Data.items.values():
		var t := tool_for(str(d.id))
		if t == "":
			continue
		out.append({"id": str(d.id), "name": str(d.name), "tool": t, "price": int(d.price), "bundle": maxi(1, Inventory.bundle_of(d))})
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	return out

## Recipes a character can work on (proficient with the tool).
static func recipes_for(profs: Array) -> Array:
	return recipes().filter(func(r): return str(r.tool) in profs)

static func projects(sh: Dictionary) -> Array:
	var p = sh.get("crafting", [])
	return p if p is Array else []

static func project(sh: Dictionary, pid: String) -> Dictionary:
	for p in projects(sh):
		if str(p.get("pid", "")) == pid:
			return p
	return {}

static func downtime(sh: Dictionary) -> int:
	return int(sh.get("downtime", 0))

## Downtime in half days: whole days plus the half day an Order of Scribes wizard can have left after a quick
## scroll (`dt_half`). Only scroll scribing spends half days.
static func half_days(sh: Dictionary) -> int:
	return downtime(sh) * 2 + clampi(int(sh.get("dt_half", 0)), 0, 1)

static func set_half_days(sh: Dictionary, n: int) -> void:
	n = maxi(0, n)
	sh.downtime = n / 2
	if n % 2 == 1:
		sh.dt_half = 1
	else:
		sh.erase("dt_half")

## "3 days", "½ day", "1½ days".
static func fmt_halves(n: int) -> String:
	var whole := n / 2
	var half := n % 2 == 1
	if whole == 0 and half:
		return "½ day"
	return "%d%s day%s" % [whole, "½" if half else "", "" if whole == 1 and not half else "s"]

## Why `h` (the one holding the coins and gear) with tool proficiencies `profs` can't start making `qty` lots of
## `id` ("" if it can).
static func start_problem(sh: Dictionary, h: Dictionary, profs: Array, id: String, qty: int) -> String:
	var rdb := Inventory.WW.reading_block(sh)   # armory chat 11: half-read manual
	if rdb != "":
		return rdb
	var t := tool_for(id)
	if t == "":
		return "That can't be crafted."
	if qty < 1 or qty > 100:
		return "Make between 1 and 100 at a time."
	if not t in profs:
		return "Making that takes proficiency with %s." % tool_name(t)
	if not Inventory.has_item(h, t):
		return "You need %s with you." % tool_name(t)
	if projects(sh).size() >= MAX_PROJECTS:
		return "Finish or abandon a project first (at most %d at a time)." % MAX_PROJECTS
	if not can_afford(h, id, materials_cp(id, qty)):
		return afford_text(h, id, materials_cp(id, qty))
	return ""

## Half the price: the raw materials.
static func materials_cp(id: String, qty: int) -> int:
	return int(ceil(int(Data.item(id).get("price", 0)) * qty / 2.0))

# ================================================================ raw materials

## Raw materials found adventuring (iron stock at an enemy's forge, timber, hides...): items worth 1 gp a piece
## (MAT_CP) that pay for the materials of crafting, Fabricate and the Artisan's Blessing at full value, before
## any coin. A shop buys them at the usual half price, so they're worth twice as much to a crafter. Each tool
## works one material (Fabricate turns raw materials into products of the same material); the ones it can't use
## (food) have none. Stock counts wherever it's packed, containers included.
const MAT_CP := 100
const MATERIAL_OF := {
	"smiths_tools": "mat_iron", "tinkers_tools": "mat_iron", "woodcarvers_tools": "mat_timber", "carpenters_tools": "mat_timber",
	"leatherworkers_tools": "mat_hide", "weavers_tools": "mat_cloth", "glassblowers_tools": "mat_glass", "potters_tools": "mat_clay",
	"jewelers_tools": "mat_silver", "calligraphers_supplies": "mat_paper", "herbalism_kit": "mat_herbs", "masons_tools": "mat_stone",
	"alchemists_supplies": "mat_reagents", "poisoners_kit": "mat_reagents",
}

static func is_material(id: String) -> bool:
	return str(Data.item(id).get("cat", "")) == "material"

## The raw material item that pays for making `id` ("" for none).
static func material_for(id: String) -> String:
	return str(MATERIAL_OF.get(tool_for(id), ""))

## How many pieces of material `mid` `h` has, containers included.
static func stock(h: Dictionary, mid: String) -> int:
	if mid == "":
		return 0
	var n := 0
	for e in Inventory.list(h):
		if str(e.get("id", "")) == mid:
			n += int(e.get("qty", 1))
	return n

## How `h` pays `cp` of raw materials for `id`: {"stock": pieces of its material, "coins": copper}. Stock goes
## first; a last piece covers a few coppers' remainder when the purse can't.
static func split_cost(h: Dictionary, id: String, cp: int) -> Dictionary:
	var have := stock(h, material_for(id))
	var n := mini(have, cp / MAT_CP)
	var rest := cp - n * MAT_CP
	if rest > 0 and have > n and Inventory.wealth_cp(h.get("coins", {})) < rest:
		n += 1
		rest = 0
	return {"stock": n, "coins": rest, "mat": material_for(id)}

static func can_afford(h: Dictionary, id: String, cp: int) -> bool:
	return Inventory.wealth_cp(h.get("coins", {})) >= int(split_cost(h, id, cp).coins)

## "The raw materials cost 750 gp (you have 120 gp of iron stock)."
static func afford_text(h: Dictionary, id: String, cp: int) -> String:
	var mid := material_for(id)
	var have := stock(h, mid)
	return "The raw materials cost %s%s." % [Inventory.fmt_cp(cp), (" (you have %d gp of %s)" % [have, str(Data.item(mid).name).to_lower()]) if have > 0 else ""]

## Pay `cp` of raw materials for `id` out of `h` (stock first). Returns the split paid, or {} (nothing paid).
static func pay_materials(h: Dictionary, id: String, cp: int) -> Dictionary:
	var sp := split_cost(h, id, cp)
	if Inventory.wealth_cp(h.get("coins", {})) < int(sp.coins):
		return {}
	_use_stock(h, str(sp.mat), int(sp.stock))
	Inventory.pay(h, int(sp.coins))
	return sp

## Take `n` pieces of material `mid` from `h`, loose ones before packed ones.
static func _use_stock(h: Dictionary, mid: String, n: int) -> void:
	var es: Array = Inventory.list(h).filter(func(e): return str(e.get("id", "")) == mid)
	es.sort_custom(func(a, b): return str(a.get("in", "")) == "" and str(b.get("in", "")) != "")
	for e in es:
		if n <= 0:
			break
		var k := mini(n, int(e.get("qty", 1)))
		Inventory.take(h, str(e.uid), k)
		n -= k

## "60 gp of iron stock and 15 gp" / "7 gp 5 sp": what a split paid (or would pay).
static func split_text(sp: Dictionary) -> String:
	var bits: PackedStringArray = []
	if int(sp.get("stock", 0)) > 0:
		bits.append("%d gp of %s" % [int(sp.stock), str(Data.item(str(sp.mat)).get("name", "stock")).to_lower()])
	if int(sp.get("coins", 0)) > 0 or bits.is_empty():
		bits.append(Inventory.fmt_cp(int(sp.get("coins", 0))))
	return " and ".join(bits)

## Start a project: pays for the materials from `h` and puts it on the sheet `sh`. Returns the project.
static func start(sh: Dictionary, h: Dictionary, id: String, qty: int) -> Dictionary:
	var cost := materials_cp(id, qty)
	var sp := pay_materials(h, id, cost)
	if sp.is_empty():
		return {}
	var n := int(sh.get("craft_seq", 0)) + 1
	sh.craft_seq = n
	var p := {"pid": "cr%d" % n, "id": id, "qty": qty, "tool": tool_for(id), "need": int(Data.item(id).get("price", 0)) * qty,
		"done": 0, "paid": cost}
	# Raw materials laid in from stock: abandoning gives back stock, not coins.
	if int(sp.stock) > 0:
		p.stock = int(sp.stock)
		p.mat = str(sp.mat)
	if not sh.get("crafting", null) is Array:
		sh.crafting = []
	sh.crafting.append(p)
	return p

## Days of work the project still needs (a scroll's half day counts as a day here; see halves_left).
static func days_left(p: Dictionary) -> int:
	if is_scroll(p):
		return int(ceil(halves_left(p) / 2.0))
	return maxi(0, int(ceil((int(p.need) - int(p.done)) / float(CP_PER_DAY))))

## Why a worker (their sheet `wsh`, proficiencies `profs`, gear `wh`) can't spend `days` on project `p`. A spell
## scroll has no tool; the caller checks that the worker is its scribe and still has the spell prepared.
static func work_problem(wsh: Dictionary, wh: Dictionary, profs: Array, p: Dictionary, days: int) -> String:
	var rdb := Inventory.WW.reading_block(wsh)   # armory chat 11: half-read manual
	if rdb != "":
		return rdb
	if p.is_empty():
		return "That project is gone."
	if days < 1:
		return "Spend at least one day."
	if is_scroll(p):
		var want := mini(days * 2, halves_left(p))
		if half_days(wsh) < want:
			return "Only %s of downtime left (the DM grants downtime)." % fmt_halves(half_days(wsh))
		return ""
	if downtime(wsh) < days:
		return "Only %d day%s of downtime left (the DM grants downtime)." % [downtime(wsh), "" if downtime(wsh) == 1 else "s"]
	if not str(p.tool) in profs:
		return "Working on it takes proficiency with %s." % tool_name(str(p.tool))
	if not Inventory.has_item(wh, str(p.tool)):
		return "You need %s with you." % tool_name(str(p.tool))
	return ""

## Spend `days` of the worker's downtime on project `p` (no more than it needs). Returns the days used (half
## days for a spell scroll).
static func work(wsh: Dictionary, p: Dictionary, days: int) -> int:
	if is_scroll(p):
		var h := mini(days * 2, halves_left(p))
		set_half_days(wsh, half_days(wsh) - h)
		p.done = int(p.done) + h
		return h
	var used := mini(days, days_left(p))
	wsh.downtime = downtime(wsh) - used
	p.done = mini(int(p.need), int(p.done) + used * CP_PER_DAY)
	return used

## Work done in a rest's restcasting pause (less than an hour, out of the character's 59:59): clock time, not
## the DM's downtime days. Eight hours make a day's work (5 gp of a project's price; a scroll's half day is 4
## hours). The seconds add up on the project across rests (`rs`), and what they have earned so far is kept in
## `rs_got` (cp, or half days for a scroll), so short stints aren't lost to rounding.
const WORK_DAY_S := 28800

## Why a worker (tool proficiencies `profs`, gear `wh`) can't work on project `p` in a rest ("" if they can).
## A scroll's scribe and prepared spell are the caller's checks.
static func rest_work_problem(wh: Dictionary, profs: Array, p: Dictionary) -> String:
	if p.is_empty():
		return "That project is gone."
	if is_scroll(p):
		return ""
	if not str(p.tool) in profs:
		return "Working on it takes proficiency with %s." % tool_name(str(p.tool))
	if not Inventory.has_item(wh, str(p.tool)):
		return "You need %s with you." % tool_name(str(p.tool))
	return ""

## Book `secs` of work on `p`. Returns what it gained ("+31 cp of work", "3:20:00 more to the next half day").
static func rest_work(p: Dictionary, secs: int) -> String:
	p.rs = int(p.get("rs", 0)) + maxi(0, secs)
	if is_scroll(p):
		var halves := int(p.rs) / (WORK_DAY_S / 2)
		var add := maxi(0, halves - int(p.get("rs_got", 0)))
		p.rs_got = halves
		p.done = mini(int(p.need), int(p.done) + add)
		if add > 0:
			return "%s more done" % fmt_halves(add)
		return "%s more work makes another half day" % CombatEngine.fmt_mmss(WORK_DAY_S / 2 - int(p.rs) % (WORK_DAY_S / 2))
	var cp := int(p.rs) * CP_PER_DAY / WORK_DAY_S
	var gain := maxi(0, cp - int(p.get("rs_got", 0)))
	p.rs_got = cp
	p.done = mini(int(p.need), int(p.done) + gain)
	return "+%s of work (%s of %s done)" % [Inventory.fmt_cp(gain), Inventory.fmt_cp(int(p.done)), Inventory.fmt_cp(int(p.need))]

static func finished(p: Dictionary) -> bool:
	return int(p.done) >= int(p.need)

## Hand a finished project's items to `h` and take it off the sheet. Returns the items' name.
static func complete(sh: Dictionary, h: Dictionary, pid: String) -> String:
	var p := project(sh, pid)
	if p.is_empty() or not finished(p):
		return ""
	if is_scroll(p):
		var se := Inventory.add(h, str(p.id), 1, {"spell": str(p.spell)})
		sh.crafting.erase(p)
		return Inventory.display_name(se)
	var d := Data.item(str(p.id))
	var pieces := int(p.qty) * maxi(1, Inventory.bundle_of(d))
	Inventory.add(h, str(p.id), pieces)
	sh.crafting.erase(p)
	return ("%d× %s" % [pieces, d.name]) if pieces > 1 else str(d.name)

## Abandon a project: the unused share of the materials can be sold back (refunded at the same rate).
static func abandon(sh: Dictionary, h: Dictionary, pid: String) -> int:
	var p := project(sh, pid)
	if p.is_empty():
		return 0
	var back := abandon_back(p)
	if int(back.coins) > 0:
		Inventory.give_cp(h, int(back.coins))
	if int(back.stock) > 0:
		Inventory.add(h, str(p.mat), int(back.stock))
	sh.crafting.erase(p)
	return int(back.coins)

## What abandoning project `p` gives back: the unworked share of the materials, {"coins" (copper), "stock"
## (pieces of p.mat, for materials that came from stock)}.
static func abandon_back(p: Dictionary) -> Dictionary:
	var left := 1.0 - float(p.done) / maxf(1.0, float(p.need))
	var stk := int(p.get("stock", 0))
	return {"coins": int(floor((int(p.paid) - stk * MAT_CP) * left)), "stock": int(floor(stk * left))}

## "Longsword: 6 of 15 gp done (2 days left)".
static func describe(p: Dictionary) -> String:
	if is_scroll(p):
		return "%s: %s of %s done (%s left)" % [scroll_name(p), fmt_halves(int(p.done)), fmt_halves(int(p.need)), fmt_halves(halves_left(p))]
	var d := Data.item(str(p.id))
	var pieces := int(p.qty) * maxi(1, Inventory.bundle_of(d))
	return "%s%s: %s of %s done (%d day%s left)" % [("%d× " % pieces) if pieces > 1 else "", str(d.get("name", p.id)),
		Inventory.fmt_cp(int(p.done)), Inventory.fmt_cp(int(p.need)), days_left(p), "" if days_left(p) == 1 else "s"]

# ================================================================ fabricate

## Fabricate (PHB p.239, 4th level, 10 minutes, outside a fight) turns raw materials into products of the same
## material: one Large or smaller object (Medium for metal or stone). Every item the game crafts fits that, so
## the limit is one item, or one lot of ammunition (20 arrows...), per casting. It reshapes, it doesn't brew:
## alchemy, herbs, poison and food (and ink) stay downtime crafting. Items that "require a high degree of
## craftsmanship, such as jewelry, weapons, glass, or armor" need proficiency with the artisan's tools they're
## made with (here: weapons, armor and shields, glass, jewelry, and the tinker's fine mechanisms); you don't
## need to carry the tools. The raw materials cost half the price, as for crafting, unless the DM says the
## party has them on hand (state `fabricate_free`). Raw materials the caster carries pay first (see "raw
## materials").
const FAB_SPELL := "fabricate"
const FAB_LEVEL := 4
const FAB_NO_TOOLS := ["alchemists_supplies", "herbalism_kit", "poisoners_kit", "cooks_utensils"]
const FAB_NO_ITEMS := ["ink"]
const FAB_FINE_TOOLS := ["glassblowers_tools", "jewelers_tools", "tinkers_tools"]

## Whether Fabricate can make item `id` at all (whatever the caster's proficiencies).
static func fabricable(id: String) -> bool:
	var t := tool_for(id)
	return t != "" and not t in FAB_NO_TOOLS and not id in FAB_NO_ITEMS

## The artisan's tools Fabricate needs proficiency with to make `id` ("" when it needs none: rope, a chest...).
static func fab_tool(id: String) -> String:
	if not fabricable(id):
		return ""
	var t := tool_for(id)
	var kind := str(Data.item(id).get("kind", ""))
	if kind == "weapon" or kind == "armor" or id == "shield" or t in FAB_FINE_TOOLS:
		return t
	return ""

## Every item a caster with tool proficiencies `profs` can fabricate (recipes() entries).
static func fab_recipes(profs: Array) -> Array:
	return recipes().filter(func(r): return fabricable(str(r.id)) and (fab_tool(str(r.id)) == "" or fab_tool(str(r.id)) in profs))

## What the raw materials for one casting cost (0 when the DM says they're on hand).
static func fab_cost(id: String, free: bool) -> int:
	return 0 if free else materials_cp(id, 1)

## Why combatant `c` (it holds the coins; tool proficiencies `profs`, prepared Fabricate: `knows`, lowest free
## slot of 4th level or higher: `slot`) can't fabricate `id` ("" if it can). `in_combat`: a fight is on.
static func fab_problem(c: Dictionary, profs: Array, id: String, knows: bool, slot: int, free: bool, in_combat: bool) -> String:
	if not knows:
		return "You don't have Fabricate prepared."
	if in_combat:
		return "Fabricate takes 10 minutes: not in the middle of a fight."
	if not fabricable(id):
		return "Fabricate reshapes materials: it can't make that (alchemy, herbs, poison and food need downtime crafting)." if tool_for(id) != "" else "That can't be made."
	var t := fab_tool(id)
	if t != "" and not t in profs:
		return "Fine work like that takes proficiency with %s." % tool_name(t)
	if slot <= 0:
		return "No spell slot of 4th level or higher left."
	if not can_afford(c, id, fab_cost(id, free)):
		return afford_text(c, id, fab_cost(id, free))
	return ""

## Fabricate `id` for `c` (problems already checked; the caller spends the slot): pays for the materials and
## hands over the item. Returns the items' name.
static func fabricate(c: Dictionary, id: String, free: bool) -> String:
	if pay_materials(c, id, fab_cost(id, free)).is_empty():
		return ""
	var d := Data.item(id)
	var pieces := maxi(1, Inventory.bundle_of(d))
	Inventory.add(c, id, pieces)
	return ("%d× %s" % [pieces, d.name]) if pieces > 1 else str(d.name)

# ================================================================ artisan's blessing

## Artisan's Blessing (Forge Domain 2nd, Xanathar's): a 1-hour ritual using Channel Divinity makes a simple item
## that includes metal (a weapon, armor, iron goods: what smith's tools make) worth no more than 100 gp. The
## cleric lays out metal worth as much (iron stock first, then coins), which becomes the item.
const ARTISAN_MAX_CP := 10000

static func artisan_item(id: String) -> bool:
	return tool_for(id) == "smiths_tools" and int(Data.item(id).get("price", 0)) <= ARTISAN_MAX_CP

## The metal (coins) the ritual consumes: the item's full price.
static func artisan_cost(id: String) -> int:
	return int(Data.item(id).get("price", 0))

## Why combatant `c` can't use Artisan's Blessing on `id` ("" if it can).
static func artisan_problem(c: Dictionary, id: String, in_combat: bool) -> String:
	if not c.get("features", {}).has("artisans_blessing"):
		return "Only a Forge cleric has Artisan's Blessing."
	if in_combat:
		return "The ritual takes an hour: not in the middle of a fight."
	if not artisan_item(id):
		return "Artisan's Blessing makes simple metal items worth 100 gp or less."
	if int(c.get("resources", {}).get("channel_divinity", {}).get("cur", 0)) <= 0:
		return "No Channel Divinity left (it returns after a short rest)."
	if not can_afford(c, id, artisan_cost(id)):
		return "You need %s of metal to lay out (iron stock or coins)." % Inventory.fmt_cp(artisan_cost(id))
	return ""

## Make `id` for `c` (problems already checked; the caller spends Channel Divinity). Returns the items' name.
static func artisan_make(c: Dictionary, id: String) -> String:
	if pay_materials(c, id, artisan_cost(id)).is_empty():
		return ""
	var d := Data.item(id)
	var pieces := maxi(1, Inventory.bundle_of(d))
	Inventory.add(c, id, pieces)
	return ("%d× %s" % [pieces, d.name]) if pieces > 1 else str(d.name)

# ================================================================ spell scrolls

## Scribing a spell scroll (Xanathar's Guide to Everything p.133, the 2014-era rule the DMG's spell scroll
## points to): proficiency in Arcana, the spell prepared (or known) on every day of the work, and the time and
## gold below, by spell level. Cantrips and 1st-level spells take a day; a workweek is 5 days. The gold pays
## for the inks and parchment up front, like crafting's materials. Only the scribe works on it.
## Order of Scribes (Tasha's, Master Scrivener, 10th level): the gold and time are halved with the Wizardly
## Quill, which the wizard can conjure at will, so always. Time is kept in half days for that reason.
const SCRIBE_DAYS := [1, 1, 3, 5, 10, 20, 40, 80, 160, 240]
const SCRIBE_GP := [15, 25, 250, 500, 2500, 5000, 15000, 25000, 50000, 250000]

static func is_scroll(p: Dictionary) -> bool:
	return str(p.get("kind", "")) == "scroll"

## Half days of work a scroll project still needs.
static func halves_left(p: Dictionary) -> int:
	return maxi(0, int(p.need) - int(p.done))

static func scroll_name(p: Dictionary) -> String:
	return "Scroll of %s" % str(Data.spell(str(p.get("spell", ""))).get("name", Data.pretty(str(p.get("spell", "")))))

## The scribes' discount: an Order of Scribes wizard of 10th level or more (Master Scrivener).
static func is_master_scrivener(sh: Dictionary) -> bool:
	for c in sh.get("classes", []):
		if str(c.get("id", "")) == "wizard" and str(c.get("subclass", "")) == "scribes" and int(c.get("level", 0)) >= 10:
			return true
	return false

## The Wizardly Quill (Order of Scribes, 2nd level): copying a spell into the spellbook takes 2 minutes per level.
static func has_wizardly_quill(sh: Dictionary) -> bool:
	# A combatant carries class_levels + subclasses; a sheet carries a classes list.
	if int(sh.get("class_levels", {}).get("wizard", 0)) >= 2 and str(sh.get("subclasses", {}).get("wizard", "")) == "scribes":
		return true
	for c in sh.get("classes", []):
		if str(c.get("id", "")) == "wizard" and str(c.get("subclass", "")) == "scribes" and int(c.get("level", 0)) >= 2:
			return true
	return false

## Magic Item Adept (artificer 10th, TCoE p.13): crafting a common or uncommon magic item takes a quarter of the
## time and half the gold. Spell scrolls of cantrips and 1st-3rd level are common or uncommon (DMG p.200).
static func is_item_adept(sh: Dictionary) -> bool:
	if int(sh.get("class_levels", {}).get("artificer", 0)) >= 10:
		return true
	for c in sh.get("classes", []):
		if str(c.get("id", "")) == "artificer" and int(c.get("level", 0)) >= 10:
			return true
	return false

## What scribing a scroll of a level `lv` spell costs, in cp, and how long it takes, in half days. `adept`: Magic
## Item Adept (only for a common or uncommon scroll, levels 0-3; it beats the Master Scrivener's halving).
static func scribe_cost(lv: int, scrivener: bool, adept := false) -> int:
	var cp := int(SCRIBE_GP[clampi(lv, 0, 9)]) * 100
	return cp / 2 if scrivener or (adept and lv <= 3) else cp

static func scribe_halves(lv: int, scrivener: bool, adept := false) -> int:
	var h := int(SCRIBE_DAYS[clampi(lv, 0, 9)]) * 2
	if adept and lv <= 3:
		return maxi(1, h / 4)
	return maxi(1, h / 2) if scrivener else h

## Making a magic item (Xanathar's Guide p.128): gold and workweeks (5 days each) by rarity. Consumables (potions,
## scrolls, beads) cost half. Magic Item Adept (artificer 10th) halves the gold and quarters the time for a common
## or uncommon item. A formula is needed and the DM sets the rest.
const MAGIC_CRAFT_GP := {"common": 100, "uncommon": 500, "rare": 5000, "very_rare": 50000, "legendary": 500000}
const MAGIC_CRAFT_WEEKS := {"common": 1, "uncommon": 2, "rare": 10, "very_rare": 25, "legendary": 50}

## {"cp", "days"} to make a magic item of `rarity`; "" or "artifact" can't be made.
static func magic_craft(rarity: String, consumable := false, adept := false) -> Dictionary:
	if not MAGIC_CRAFT_GP.has(rarity):
		return {}
	var cp := int(MAGIC_CRAFT_GP[rarity]) * 100
	var days := int(MAGIC_CRAFT_WEEKS[rarity]) * 5
	if consumable:
		cp /= 2
	if adept and rarity in ["common", "uncommon"]:
		cp /= 2
		days = maxi(1, days / 4)
	return {"cp": cp, "days": days}

## Spells `c` could scribe: those it has prepared or knows, from its classes (not items), sorted by level, name.
static func scribable(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.get("casting", []):
		if str(e.get("class", "")) == "item":
			continue
		for sid in e.get("spells", []) + e.get("at_will", []):
			if Data.spells.has(str(sid)) and not str(sid) in out:
				out.append(str(sid))
	out.sort_custom(func(a, b):
		var la := int(Data.spell(a).get("level", 0))
		var lb := int(Data.spell(b).get("level", 0))
		return la < lb if la != lb else str(Data.spell(a).name) < str(Data.spell(b).name))
	return out

## Why `c` (sheet `sh`; `arcana`: proficient in Arcana; `knows`: has the spell prepared) can't start scribing a
## scroll of `sid` ("" if it can).
static func scribe_problem(sh: Dictionary, c: Dictionary, sid: String, knows: bool, arcana: bool) -> String:
	var rdb := Inventory.WW.reading_block(sh)   # armory chat 11: half-read manual
	if rdb != "":
		return rdb
	var sp := Data.spell(sid)
	if sp.is_empty():
		return "Unknown spell."
	var lv := int(sp.get("level", 0))
	if Data.item("spell_scroll_%d" % lv).is_empty():
		return "There's no scroll for a spell of that level."
	if not arcana:
		return "Scribing a spell scroll takes proficiency in Arcana."
	if not knows:
		return "You must have %s prepared (or know it) to scribe it." % str(sp.name)
	if projects(sh).size() >= MAX_PROJECTS:
		return "Finish or abandon a project first (at most %d at a time)." % MAX_PROJECTS
	var cost := scribe_cost(lv, is_master_scrivener(sh), is_item_adept(sh))
	if Inventory.wealth_cp(c.get("coins", {})) < cost:
		return "The inks and parchment cost %s." % Inventory.fmt_cp(cost)
	return ""

## Start scribing a scroll of `sid`: pays from `c` and puts the project on the sheet. Returns the project.
static func start_scroll(sh: Dictionary, c: Dictionary, sid: String) -> Dictionary:
	var lv := int(Data.spell(sid).get("level", 0))
	var scriv := is_master_scrivener(sh)
	var adept := is_item_adept(sh)
	var cost := scribe_cost(lv, scriv, adept)
	if not Inventory.pay(c, cost):
		return {}
	var n := int(sh.get("craft_seq", 0)) + 1
	sh.craft_seq = n
	var p := {"pid": "cr%d" % n, "kind": "scroll", "id": "spell_scroll_%d" % lv, "spell": sid, "qty": 1, "tool": "",
		"need": scribe_halves(lv, scriv, adept), "done": 0, "paid": cost}
	if not sh.get("crafting", null) is Array:
		sh.crafting = []
	sh.crafting.append(p)
	return p

# ---------------------------------------------------------------- Master Scrivener

## Master Scrivener (Tasha's, Order of Scribes 10th level): whenever the wizard finishes a long rest, they can
## copy one 1st- or 2nd-level spell with a casting time of 1 action from the spellbook onto blank parchment
## with the Wizardly Quill. The spell counts as one level higher; only the wizard can read the scroll, and the
## spell vanishes when it's cast or when the wizard finishes their next long rest. The combatant's
## `scriv_ready` says the one scroll for this rest hasn't been made yet; the scroll entry's `scriv` is its
## scribe's id.
static func scrivener_spells(sh: Dictionary) -> Array:
	return Rules.wizard_spellbook(sh).filter(func(sid):
		var sp := Data.spell(str(sid))
		return int(sp.get("level", 0)) in [1, 2] and str(sp.get("casting_time", "")) == "action")

static func scrivener_problem(sh: Dictionary, c: Dictionary, sid: String) -> String:
	if not is_master_scrivener(sh):
		return "Only an Order of Scribes wizard of 10th level can do that."
	if not c.get("scriv_ready", false):
		return "You've made your scroll for this rest: make another after your next long rest."
	if not sid in scrivener_spells(sh):
		return "Choose a 1st- or 2nd-level spell from your spellbook with a casting time of 1 action."
	return ""

## Make the scroll: a scroll entry one level above the spell. Returns its name.
static func scrivener_make(c: Dictionary, sid: String) -> String:
	var lv := int(Data.spell(sid).get("level", 1)) + 1
	var e := Inventory.add(c, "spell_scroll_%d" % lv, 1, {"spell": sid, "scriv": str(c.id)})
	c.scriv_ready = false
	return Inventory.display_name(e)

## At the end of a long rest: the scrolls made by the rested wizards `ids` lose their spells, from every pack
## in the scene; the wizards may make a new one.
static func scrivener_rest(eng: CombatEngine, ids: Array) -> void:
	for o in eng.all_combatants():
		for e in Inventory.list(o).duplicate():
			if str(e.get("scriv", "")) in ids:
				Inventory.take(o, str(e.uid))
				eng.log_line("The spell fades from %s's scrivener's scroll of %s." % [eng.nm(o), str(Data.spell(str(e.get("spell", ""))).get("name", ""))])
	for o in eng.all_combatants():
		if str(o.id) in ids and o.get("features", {}).has("master_scrivener"):
			o.scriv_ready = true
			eng.log_line("[color=#c8a0ff]%s can write a scrivener's scroll (🔨 Crafting).[/color]" % eng.nm(o))
