class_name Inventory
extends RefCounted

const RR := preload("res://scripts/core/rings_rods.gd")   # armory chat 9: rings and rods
const WS := preload("res://scripts/core/wands_staffs.gd")   # armory chat 10: wands and staffs
const WW := preload("res://scripts/core/wondrous_worn.gd")   # armory chat 11: worn wondrous items, manuals, ioun stones
const WT := preload("res://scripts/core/wondrous_tools.gd")   # armory chat 12: wondrous travel and tools
const TC := preload("res://scripts/core/tasha_items.gd")   # armory chat 16: Tasha items (focuses, shards, tattoos, artifacts)
const XG := preload("res://scripts/core/xgte_items.gd")   # armory chat 15: Xanathar common magic items
const WM := preload("res://scripts/core/wondrous_summons.gd")   # armory chat 13: wondrous summons and spellwork
const CS := preload("res://scripts/core/cursed_sentient.gd")   # armory chat 14: curses, sentient items, the Bag of Devouring
const AF := preload("res://scripts/core/artifacts.gd")   # armory chat 14: talismans, the sphere, the Deck of Many Things, artifacts
const FN := preload("res://scripts/core/final_items.gd")   # armory chat 17: the last DMG and TCoE items the audit found
const SV := preload("res://scripts/core/survival.gd")   # food and water: waterskins and jugs (also GameCalendar.FOOD)
## Characters' belongings under the 2014 rules: coins, gear, equipped weapons and armor, magic items and
## attunement, carrying capacity and encumbrance, shops, and the items a character can use in a fight.
##
## A character sheet (and the combatant built from it) holds:
##   "coins":     {"pp", "gp", "ep", "sp", "cp"} (PHB p.143; 50 coins weigh a pound)
##   "inventory": [entry, ...], each entry {"uid", "id", "qty"} plus, when they apply:
##       "eq"      equipped: armor worn, shield or weapon at hand, ring / cloak / boots... worn, light lit
##       "att"     attuned (DMG p.136-138: at most three items, and only outside combat)
##       "base"    the weapon or armor a magic variant is made from ("+1 Weapon" + "longsword")
##       "charges" charges left (wands, a healer's kit), "spell" a scroll's spell, "dtype" a damage type
##       "in"      the uid of the container it's in (a Bag of Holding: its contents weigh nothing)
##       "alt"     a weapon or shield in the other weapon set (swapped in with one object interaction)
##       "pend"    an attunement change waiting for the next rest ("on" / "off", in "pend_n" order)
##       "pcs"     ammunition counted in pieces (older sheets counted bundles; ensure() converts them)
##       "lit"     a Flame Tongue or Sun Blade switched on; "stored" a Ring of Spell Storing's spells;
##       "infused" an artificer infusion on it (a "replicate_magic_item" entry only exists while infused)
##       "drawn"   pints missing from a stack of waterskins or jugs (food and water: GameCalendar.FOOD)
## The sheet's old "equipment" block ({armor, shield, weapons, weapon_bonus, armor_bonus}) is now worked out
## from the inventory (see equipment_of / sync_equipment); sheets made before inventories are converted by
## ensure(). Items are defined in data/items*.json (prices in copper pieces, weights in pounds).

const COINS := ["pp", "gp", "ep", "sp", "cp"]
const COIN_CP := {"cp": 1, "sp": 10, "ep": 50, "gp": 100, "pp": 1000}
const COIN_NAMES := {"pp": "platinum", "gp": "gold", "ep": "electrum", "sp": "silver", "cp": "copper"}
const COINS_PER_LB := 50
const ATTUNE_MAX := 3   # artificers attune to more: attune_max (Magic Item Adept 4, Savant 5, Master 6)
## Experimental Elixir (Alchemist 3rd, TCoE p.15): the d6 table, in order.
const ELIXIRS := ["healing", "swiftness", "resilience", "boldness", "flight", "transformation"]
const ELIXIR_TEXT := {"healing": "regain 2d4 + INT hit points", "swiftness": "+10 ft walking speed for 1 hour",
	"resilience": "+1 AC for 10 minutes", "boldness": "+1d4 to attack rolls and saves for 1 minute",
	"flight": "fly 10 ft for 10 minutes", "transformation": "Alter Self for 10 minutes (the look is up to the drinker)"}
## Magical Tinkering (artificer 1st): the properties a Tiny object can be given.
const TINKER := {"light": "sheds bright light 5 ft and dim light 5 ft more", "message": "plays a recorded message when tapped", "sound": "makes a sound when touched", "image": "shows a still image"}
## Armor Modifications (Armorer 9th): infusions the arcane armor's special weapon (gauntlets or launcher) can carry.
const PART_INFUSIONS := ["enhanced_weapon", "radiant_weapon", "repeating_shot"]
## DMG p.141: one cloak, pair of boots, gloves or bracers, headwear, amulet, belt and pair of eyewear; two rings.
const SLOT_MAX := {"ring": 2, "cloak": 1, "arms": 1, "robe": 1, "hands": 1, "head": 1, "neck": 1, "belt": 1, "boots": 1, "eyes": 1}
const SLOT_NAMES := {"rod": "a rod", "ring": "rings", "cloak": "a cloak", "hands": "gloves or bracers", "head": "headwear", "neck": "an amulet",
	"belt": "a belt", "boots": "boots", "eyes": "eyewear", "arms": "bracers", "robe": "a robe"}
const RARITIES := ["common", "uncommon", "rare", "very_rare", "legendary"]
const RARITY_COLORS := {"common": "#d8d0bd", "uncommon": "#5cc892", "rare": "#4aa3ff", "very_rare": "#b07cff", "legendary": "#ff9c40"}
## PHB p.143: starting wealth by class, [d4s, multiplier]. Artificer: Tasha's Cauldron.
const STARTING_GOLD := {"barbarian": [2, 10], "bard": [5, 10], "cleric": [5, 10], "druid": [2, 10], "fighter": [5, 10],
	"monk": [5, 1], "paladin": [5, 10], "ranger": [5, 10], "rogue": [4, 10], "sorcerer": [3, 10], "warlock": [4, 10],
	"wizard": [4, 10], "artificer": [5, 10]}
## The equipment pack each class's starting equipment offers (PHB chapter 3), and the class's other kit.
const CLASS_PACK := {"barbarian": "explorers_pack", "bard": "entertainers_pack", "cleric": "priests_pack", "druid": "explorers_pack",
	"fighter": "dungeoneers_pack", "monk": "dungeoneers_pack", "paladin": "priests_pack", "ranger": "explorers_pack",
	"rogue": "burglars_pack", "sorcerer": "dungeoneers_pack", "warlock": "scholars_pack", "wizard": "scholars_pack", "artificer": "dungeoneers_pack"}
const CLASS_KIT := {"cleric": ["holy_symbol_amulet"], "paladin": ["holy_symbol_emblem"], "wizard": ["spellbook", "component_pouch"],
	"sorcerer": ["component_pouch"], "warlock": ["component_pouch"], "druid": ["druidic_focus_mistletoe"], "rogue": ["thieves_tools"],
	"artificer": ["thieves_tools", "tinkers_tools"], "bard": ["lute"], "monk": [], "fighter": [], "barbarian": [], "ranger": []}
## Gold in each background's starting equipment (PHB and the other books' backgrounds).
const BACKGROUND_GOLD := {"acolyte": 15, "charlatan": 15, "criminal": 15, "entertainer": 15, "folk_hero": 10, "guild_artisan": 15,
	"hermit": 5, "noble": 25, "outlander": 10, "sage": 10, "sailor": 10, "soldier": 10, "urchin": 10, "haunted_one": 1,
	"far_traveler": 5, "city_watch": 10, "clan_crafter": 5, "cloistered_scholar": 10}
## What each background's starting equipment adds to the pack (PHB chapter 4 and the other backgrounds;
## trinkets, letters and keepsakes with no game use are left out). Gold: see BACKGROUND_GOLD.
const BACKGROUND_KIT := {"acolyte": ["holy_symbol_amulet", "book", "robes", "clothes_common", "pouch"],
	"charlatan": ["clothes_fine", "disguise_kit", "pouch"], "criminal": ["crowbar", "clothes_common", "pouch"],
	"entertainer": ["lute", "clothes_costume", "pouch"], "folk_hero": ["carpenters_tools", "shovel", "pot_iron", "clothes_common", "pouch"],
	"guild_artisan": ["smiths_tools", "clothes_travelers", "pouch"], "hermit": ["case_map", "blanket", "clothes_common", "herbalism_kit"],
	"noble": ["clothes_fine", "pouch"], "outlander": ["quarterstaff", "hunting_trap", "clothes_travelers", "pouch"],
	"sage": ["ink", "ink_pen", "clothes_common", "pouch"], "sailor": ["club", "rope_silk", "clothes_common", "pouch"],
	"soldier": ["dice_set", "clothes_common", "pouch"], "urchin": ["dagger", "clothes_common", "pouch"],
	"haunted_one": ["chest", "clothes_common", "pouch"], "far_traveler": ["clothes_travelers", "lute", "pouch"],
	"city_watch": ["manacles", "signal_whistle", "clothes_common", "pouch"], "clan_crafter": ["smiths_tools", "clothes_travelers", "pouch"],
	"cloistered_scholar": ["robes", "ink", "ink_pen", "parchment", "pouch"]}
## Tool proficiencies (which class, background and race grant what, and the player's picks): see Crafting.
## Artificer infusions (Tasha's Cauldron) put on one chosen item each. WEAPON_INFUSIONS go on a weapon.
const WEAPON_INFUSIONS := ["enhanced_weapon", "repeating_shot", "radiant_weapon", "returning_weapon"]
## Infusions that need a higher artificer level than 2nd (TCoE p.20-23).
const INFUSION_LEVEL := {"radiant_weapon": 6}
## Mind Sharpener: charges (entry "charges"), regaining 1d4 at dawn.
const SHARPENER_CHARGES := 4
## Replicate Magic Item: what an artificer of at least this level can make (the ones the game has).
const REPLICABLE := {"bag_of_holding": 2, "goggles_of_night": 2, "boots_of_elvenkind": 6, "cloak_of_elvenkind": 6,
	"boots_of_striding_and_springing": 10, "brooch_of_shielding": 10, "cloak_of_protection": 10, "gauntlets_of_ogre_power": 10,
	"gloves_of_missile_snaring": 10, "headband_of_intellect": 10, "periapt_of_wound_closure": 10, "winged_boots": 10,
	"amulet_of_health": 14, "belt_of_hill_giant_strength": 14, "boots_of_speed": 14, "bracers_of_defense": 14, "ring_of_protection": 14}
## Shops the DM can open, and what they sell.
const SHOPS := {
	"general": {"name": "General Store", "blurb": "Adventuring gear, food, light, rope, tools and packs."},
	"smith": {"name": "Blacksmith & Armorer", "blurb": "Weapons, armor, shields and ammunition."},
	"alchemist": {"name": "Alchemist & Apothecary", "blurb": "Potions of healing, acid, alchemist's fire, antitoxin, holy water, healer's kits."},
	"magic": {"name": "Magic Shop", "blurb": "Magic items up to the rarity you allow."},
	"everything": {"name": "Grand Bazaar", "blurb": "Every mundane item in the Player's Handbook."},
	# Armory chat 5: animals, tack, barding and drawn vehicles (a town stable), and boats and ships (a coastal town's docks).
	"stable": {"name": "Stable", "blurb": "Mounts and draft animals, tack, barding, carts and wagons (PHB p.157)."},
	"docks": {"name": "Shipwright", "blurb": "Rowboats, keelboats and ships, crewed and ready at the pier (PHB p.157)."},
	# Armory chat 29: siege engines (DMG p.255-256), rolled out beside the buyer (cannons only with firearms on).
	"siege": {"name": "Siege Works", "blurb": "Ballistas, mangonels, trebuchets, rams, cauldrons and siege towers (DMG p.255)."},
}
const DAMAGE_CHOICES := ["acid", "cold", "fire", "force", "lightning", "necrotic", "poison", "psychic", "radiant", "thunder"]

# ================================================================ items and entries

static func def(entry: Dictionary) -> Dictionary:
	return Data.item(str(entry.get("id", "")))

static func base_def(entry: Dictionary) -> Dictionary:
	return Data.item(str(entry.get("base", "")))

## DMG optional firearms and explosives (armory chat 6). Off unless the DM ticks "Firearms and gunpowder"
## (state.firearms; Session keeps this flag in step): off, none are sold, found as loot or crafted.
static var firearms_on := false

## Armory chat 19 (poll): maps of the land round a town, sold in Adventure towns' general stores (and lizardfolk
## traders) unless the DM turns "Maps for sale" off (state.shop_maps, on unless off; Session keeps this in step).
## Reading one marks its land on the 🌍 Map (PlanetView.read_map).
static var maps_on := true
const MAP_IDS := ["map_local", "map_region", "map_land"]

## Pistols, muskets, their bullets, bombs and gunpowder (data/items_firearms.json).
static func is_firearm(d: Dictionary) -> bool:
	return bool(d.get("firearm", false))

static func is_magic(d: Dictionary) -> bool:
	return str(d.get("kind", "")) == "magic" and not mundane

## Combat test chat 14: true while CombatantFactory works out a character's numbers with every magic item asleep
## (an Antimagic Field's sphere): magic items count as their plain selves, and infusions give nothing.
static var mundane := false

# ================================================================ identifying magic items (DMG p.136)
# Armory chat 8. A magic item found as loot is unknown ("unid": true on its entry) until a character learns what
# it is: a sip tells what a potion or oil does, a short rest spent handling the item (one item per character per
# rest, the same focus attunement takes), or the identify spell. Bought, crafted, given and starting items are
# known. Spell scrolls and spellbooks are read, so they are never unknown. The DM's "Found magic items are
# unknown" switch (state.unknown_items, on unless the DM turns it off) is mirrored here like firearms_on.
# Disguised items carry "looks_like" ids in their data: the Potion of Poison passes for a healing (or other
# helpful) potion until an identify spell shows it ("revealed" on the entry); Dust of Sneezing and Choking
# ("fools_identify") passes for Dust of Disappearance even then.
static var identify_on := true

## The colour a not-yet-identified magic item shows in (its rarity is part of what isn't known yet).
const UNKNOWN_COLOR := "#c9b8e8"
## What an unknown worn item looks like, by its slot.
const SLOT_LOOK := {"cloak": "cloak", "boots": "pair of boots", "hands": "pair of gloves", "head": "circlet", "neck": "amulet", "belt": "belt", "eyes": "pair of lenses", "ring": "ring", "arms": "pair of bracers", "robe": "robe"}

## Whether the party doesn't know yet what magic item `entry` is.
static func unknown(entry: Dictionary) -> bool:
	return identify_on and bool(entry.get("unid", false))

## A magic item that can be found unknown: not a spell scroll, a spellbook or a fey charm.
static func identifiable(d: Dictionary) -> bool:
	return is_magic(d) and not d.has("scroll") and str(d.get("rarity", "")) != "charm"

## Mark a loot entry (a loose dictionary) as found: unknown until identified, and a disguised item picks the
## look it wears (`rng` given: the disguise is rolled; else the first look). Returns the entry.
static func found(entry: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	var d := def(entry)
	if not identifiable(d) or entry.has("book"):
		return entry
	entry.unid = true
	var looks = d.get("looks_like", [])
	if looks is Array and not looks.is_empty() and not entry.has("disguise"):
		entry.disguise = str(looks[rng.randi() % looks.size()]) if rng != null else str(looks[0])
	return entry

## The item id `entry` passes for: a disguised item's look until it is seen through, else its own id.
static func seen_id(entry: Dictionary) -> String:
	var d := def(entry)
	var looks = d.get("looks_like", [])
	if looks is Array and not looks.is_empty() and not entry.get("revealed", false):
		var dg := str(entry.get("disguise", looks[0]))
		if not Data.item(dg).is_empty():
			return dg
	return str(entry.get("id", ""))

## The entry as it appears (a disguised item shown as what it passes for).
static func _seen_copy(entry: Dictionary) -> Dictionary:
	var cp := entry.duplicate()
	cp.id = seen_id(entry)
	cp.erase("disguise")
	return cp

## "Unknown potion", "Longsword (unknown magic)", "Unknown packet of dust"...
static func unknown_name(entry: Dictionary) -> String:
	var d := def(_seen_copy(entry))
	var t := str(d.get("type", "wondrous"))
	match t:
		"potion": return "Unknown potion"
		"oil": return "Unknown oil"
		"ring": return "Unknown ring"
		"wand": return "Unknown wand"
		"rod": return "Unknown rod"
		"staff": return "Unknown staff"
		"shield": return "Shield (unknown magic)"
		"weapon", "armor", "ammunition":
			var b := base_def(entry)
			if b.is_empty():
				var ids = d.get("base_ids", [])
				b = Data.item(str(ids[0])) if ids is Array and not ids.is_empty() else {}
			if not b.is_empty():
				return "%s (unknown magic)" % str(b.get("name", "Item"))
			return "Unknown magic %s" % ("armor" if t == "armor" else "weapon")
	var look := str(d.get("look", SLOT_LOOK.get(str(d.get("slot", "")), "trinket")))
	return "Unknown " + look

## How an unknown item can be learned.
static func identify_hint(entry: Dictionary) -> String:
	var t := str(def(_seen_copy(entry)).get("type", ""))
	if t in ["potion", "oil"]:
		return "A little taste tells you what it does (Taste: an object interaction), or study it over a short rest, or cast identify."
	return "Spend a short rest handling it (Study: one item per rest, as attuning takes) or cast identify to learn what it is and how to use it. Until then you can carry, wear or wield it, but not use its powers."

## Learn what `e` (an entry `h` carries) is. how: "taste", "study" or "identify" (only identify sees through a
## Potion of Poison's disguise; nothing but using it shows Dust of Sneezing for what it is). A stack joins
## the like stack it now matches. Returns the entry it ends up in.
static func identify_entry(h: Dictionary, e: Dictionary, how := "study") -> Dictionary:
	e.erase("unid")
	e.erase("study")
	var d := def(e)
	if how == "identify" and d.has("looks_like") and not d.get("fools_identify", false):
		e.revealed = true
	if stackable(e):
		for o in list(h):
			if o != e and _same_stack(o, e):
				o.qty = int(o.get("qty", 1)) + int(e.get("qty", 1))
				list(h).erase(e)
				return o
	return e

## The unknown items `h` carries, in pack order.
static func unknown_items(h: Dictionary) -> Array:
	return list(h).filter(func(e): return unknown(e))

## A rest's focus, when no attunement change took it (DMG p.136): the item queued with Study, else the first
## unknown item that isn't a potion or oil (those are learned by a taste), else any unknown item. Returns a line
## for the log ("" if nothing was studied).
static func rest_study(h: Dictionary) -> String:
	var pick: Dictionary = {}
	var unk := unknown_items(h)
	for e in unk:
		if e.get("study", false):
			pick = e
			break
	if pick.is_empty():
		for e in unk:
			if not str(def(e).get("type", "")) in ["potion", "oil"]:
				pick = e
				break
	if pick.is_empty() and not unk.is_empty():
		pick = unk[0]
	if pick.is_empty():
		return ""
	var was := display_name(pick)
	var got := identify_entry(h, pick, "study")
	return "studies the %s: it is %s" % [was.to_lower().trim_prefix("unknown "), _a(display_name(got))]

## Whether a magic item is one the random loot, rewards and treasure tables can hand out.
static func lootable(d: Dictionary) -> bool:
	return is_magic(d) and not d.get("no_loot", false) and str(d.get("rarity", "")) != "charm" and str(d.get("rarity", "")) != "artifact" and not d.get("artifact", false)

## "weapon", "armor", "shield", "gear", or a magic item's type ("potion", "wondrous", "ring", "wand"...).
static func type_of(entry: Dictionary) -> String:
	var d := def(entry)
	if is_magic(d):
		return str(d.get("type", "wondrous"))
	return str(d.get("kind", "gear"))

## The weapon this entry fights as ({} if none): a weapon, or a magic weapon's base.
static func weapon_def(entry: Dictionary) -> Dictionary:
	var d := def(entry)
	if str(d.get("kind", "")) == "weapon":
		return d
	# A magic weapon, or a mundane variant (a silvered weapon), fights as its base weapon.
	if str(d.get("base_kind", "")) == "weapon":
		return base_def(entry)
	return {}

static func armor_def(entry: Dictionary) -> Dictionary:
	var d := def(entry)
	if str(d.get("kind", "")) == "armor":
		return d
	if str(d.get("base_kind", "")) == "armor":
		return base_def(entry)
	return {}

## A weapon whose power is switched on with a bonus action (Flame Tongue's fire, a Sun Blade's blade):
## {"ft": light it sheds, "hilt": no blade (and no attack) until lit}, or {}.
static func ignite_of(entry: Dictionary) -> Dictionary:
	var ig = effects(entry).get("ignite", {})
	return ig if ig is Dictionary else {}

static func is_shield(entry: Dictionary) -> bool:
	var d := def(entry)
	return str(d.get("kind", "")) == "shield" or (is_magic(d) and str(d.get("type", "")) == "shield")

static func effects(entry: Dictionary) -> Dictionary:
	var e = def(entry).get("effects", {})
	if entry.get("drained", false) and e is Dictionary:
		return {"bonus": int(e.get("bonus", 0))}   # a Staff of Power whose last charge rolled a 1: only its +2 is left
	return e if e is Dictionary else {}

static func rarity(entry: Dictionary) -> String:
	return str(def(entry).get("rarity", ""))

static func rarity_color(entry: Dictionary) -> String:
	if unknown(entry):
		return UNKNOWN_COLOR
	return str(RARITY_COLORS.get(str(Data.item(seen_id(entry)).get("rarity", rarity(entry))), "#ece6d8"))

static func needs_attunement(entry: Dictionary) -> bool:
	var a = def(entry).get("attune", false)
	return (a is bool and a) or (a is String and a != "")

## Things you wear or wield to use: weapons, armor, shields, worn wondrous items and rings, light sources.
static func equippable(entry: Dictionary) -> bool:
	var d := def(entry)
	if not weapon_def(entry).is_empty() or not armor_def(entry).is_empty() or is_shield(entry):
		return true
	if d.has("light"):
		return false   # lit with the Light action, not equipped
	return str(d.get("slot", "")) != ""

## truth: the item's real name even when the party doesn't know it (the DM's view, the log of what it was).
static func display_name(entry: Dictionary, truth := false) -> String:
	var d := def(entry)
	if d.is_empty():
		return Data.pretty(str(entry.get("id", "?")))
	if not truth:
		if unknown(entry):
			return unknown_name(entry)
		if seen_id(entry) != str(entry.get("id", "")):
			return display_name(_seen_copy(entry), true)
	var nm := str(d.get("name", entry.id))
	# A quest item (Quests): its own name.
	if str(entry.get("label", "")) != "":
		return str(entry.label)
	if str(entry.get("base", "")) != "" and d.has("name_fmt"):
		nm = (str(d.name_fmt) % str(base_def(entry).get("name", entry.base))) if "%s" in str(d.name_fmt) else str(d.name_fmt)
	if str(entry.get("spell", "")) != "":
		nm = ("Scrivener's Scroll of %s" if str(entry.get("scriv", "")) != "" else "Scroll of %s") % str(Data.spell(str(entry.spell)).get("name", entry.spell))
	if str(entry.get("dtype", "")) != "":
		nm += " (%s)" % str(entry.dtype)
	nm += FN.name_suffix(entry)   # a Scroll of Protection's kind of creature
	nm += SV.name_suffix(entry)   # how much water a waterskin holds
	if entry.get("book", null) is Array:
		nm = ("%s's spellbook" % str(entry.owner) if str(entry.get("owner", "")) != "" else "Spellbook") + " (%d spell%s)" % [entry.book.size(), "" if entry.book.size() == 1 else "s"]
	# Minor Conjuration (Conjuration wizard): visibly magical, gone within the hour.
	if str(entry.get("elixir", "")) != "":
		return "Experimental Elixir (%s)" % str(entry.elixir).capitalize()
	if str(entry.get("conj", "")) != "":
		nm += " (conjured)"
	if str(entry.get("tinker", "")) != "":
		nm += " (tinkered: %s)" % str(entry.tinker)
	if entry.get("ssi", null) is Dictionary:
		nm += " (stores %s, %d)" % [str(Data.spell(str(entry.ssi.get("spell", ""))).get("name", "a spell")), int(entry.ssi.get("uses", 0))]
	return nm

## Ammunition is sold in bundles (20 arrows for 1 gp) but carried and shot one piece at a time: the item's
## price and weight are for the bundle, an entry's qty counts pieces.
static func bundle_of(d: Dictionary) -> int:
	return maxi(1, int(d.get("bundle", 1)))

## Weight of one of these, in pounds.
static func unit_lb(entry: Dictionary) -> float:
	var d := def(entry)
	# An equipment pack weighs what's in it.
	if d.get("contents", null) is Array:
		var t := 0.0
		for pair in d.contents:
			t += float(Data.item(str(pair[0])).get("lb", 0)) * int(pair[1]) / bundle_of(Data.item(str(pair[0])))
		return t
	if d.has("lb"):
		return float(d.lb) / bundle_of(d)
	var b := base_def(entry)
	return float(b.get("lb", 0)) / bundle_of(b)

## List price of what a shop sells as one, in copper pieces: one item, or one bundle of ammunition. A magic
## or silvered weapon, armor or piece of ammunition also costs its base item (one piece of a bundle).
static func unit_price(entry: Dictionary) -> int:
	var d := def(entry)
	var p := int(d.get("price", 0))
	# Harvested venom: its worth depends on the creature it came from (see venom_of).
	if entry.has("price"):
		return int(entry.price)
	if str(entry.get("base", "")) != "":
		var b := base_def(entry)
		p += int(b.get("price", 0)) / bundle_of(b)
	return p

## List price of `qty` of these (pieces of ammunition, rounded down to the copper).
static func lot_price(entry: Dictionary, qty: int) -> int:
	return unit_price(entry) * qty / bundle_of(def(entry))

## Whether a new entry like this joins an existing stack: plain gear, potions, ammunition and weapons do;
## armor, shields, worn items and anything with charges stays one per entry.
static func stackable(entry: Dictionary) -> bool:
	var d := def(entry)
	if d.has("charges") or entry.has("charges") or entry.has("book") or not armor_def(entry).is_empty() or is_shield(entry):
		return false
	if is_magic(d):
		return str(d.get("type", "")) in ["potion", "scroll", "ammunition"] or d.get("stack", false)
	if d.has("effects") and d.effects.has("container"):
		return false
	return true

static func _same_stack(a: Dictionary, b: Dictionary) -> bool:
	for k in ["id", "base", "spell", "dtype", "ctype", "in", "coat", "infused", "scriv", "label", "quest", "conj", "elixir", "elixir_by", "tinker", "ssi", "parts", "venom", "court", "unid", "disguise", "revealed", "drained", "map_at"]:
		if str(a.get(k, "")) != str(b.get(k, "")):
			return false
	return bool(a.get("eq", false)) == bool(b.get("eq", false)) and bool(a.get("alt", false)) == bool(b.get("alt", false)) \
		and not a.get("att", false) and not b.get("att", false)

static func list(h: Dictionary) -> Array:
	if not h.get("inventory", null) is Array:
		h.inventory = []
	return h.inventory

static func coins(h: Dictionary) -> Dictionary:
	if not h.get("coins", null) is Dictionary:
		h.coins = {}
	for k in COINS:
		if not h.coins.has(k):
			h.coins[k] = 0
	return h.coins

static func find(h: Dictionary, uid: String) -> Dictionary:
	for e in list(h):
		if str(e.get("uid", "")) == uid:
			return e
	return {}

static func _new_uid(h: Dictionary) -> String:
	var n := 0
	for e in list(h):
		var u := str(e.get("uid", ""))
		if u.begins_with("i") and u.substr(1).is_valid_int():
			n = maxi(n, int(u.substr(1)))
	return "i%d" % (n + 1)

## Add `qty` of item `id` (extra: base / spell / dtype / charges / eq...). Returns the entry it went into.
static func add(h: Dictionary, id: String, qty := 1, extra := {}) -> Dictionary:
	var d := Data.item(id)
	if d.is_empty() or qty <= 0:
		return {}
	var e := {"id": id, "qty": qty}
	for k in extra:
		if k in ["base", "spell", "dtype", "charges", "eq", "att", "in", "stored", "alt", "infused", "lit", "scriv", "book", "owner", "label", "quest", "conj", "until", "creation",
				"elixir", "elixir_by", "eint", "reag", "ssi", "tinker", "tinker_by", "tinker_n", "parts", "right_tool", "venom", "price", "court", "unid", "disguise", "revealed", "study", "drained", "strike", "map_at", "map_read",
				"cursed", "curse", "curse_seen", "sentient", "art", "art_known", "book_ab", "siege_hp", "drawn"] and extra[k] != null and str(extra[k]) != "" and not (extra[k] is Array and extra[k].is_empty()):
			e[k] = extra[k]
	# A magic weapon with only one possible base (the Staff of Power is a quarterstaff) fights as that weapon.
	if not e.has("base") and d.get("base_ids", null) is Array and d.base_ids.size() == 1:
		e.base = str(d.base_ids[0])
	if d.has("charges") and not e.has("charges"):
		e.charges = int(d.charges)
		# A Necklace of Fireballs comes with 1d6 + 3 beads.
		if str(d.get("charges_roll", "")) != "":
			e.charges = int(Dice.roll(str(d.charges_roll)).total)
	TC.init_entry(e, d)   # armory chat 16: a chronicle's spells, an absorbing tattoo's colour, a shard's element
	WW.init_entry(e, d)
	WM.init_entry(e, d)
	AF.init_entry(e, d)   # armory chat 14: an artifact's random properties, a Deck of Many Things' cards
	if bundle_of(d) > 1:
		e.pcs = true   # counted in pieces (see ensure: older sheets counted bundles)
	if bool(d.get("choose_dtype", false)) and not e.has("dtype"):
		e.dtype = "fire"
	# A jug is bought empty (a waterskin full): the pints it lacks (GameCalendar.FOOD).
	if id in SV.STARTS_EMPTY and not extra.has("drawn"):
		e.drawn = int(SV.PINTS.get(id, 0)) * qty
	if stackable(e):
		for o in list(h):
			if _same_stack(o, e):
				o.qty = int(o.get("qty", 1)) + qty
				if int(e.get("drawn", 0)) > 0:
					o.drawn = int(o.get("drawn", 0)) + int(e.drawn)
				return o
		e.uid = _new_uid(h)
		list(h).append(e)
		return e
	# One entry each.
	var first := {}
	for i in qty:
		var one := e.duplicate(true)
		one.qty = 1
		one.uid = _new_uid(h)
		list(h).append(one)
		if first.is_empty():
			first = one
	return first

## Add an entry taken from someone (or somewhere) else, keeping its magic details. Returns the new entry.
static func add_entry(h: Dictionary, src: Dictionary) -> Dictionary:
	var extra := {}
	for k in ["drawn", "siege_hp", "base", "spell", "dtype", "charges", "stored", "scriv", "label", "quest", "conj", "until", "creation", "elixir", "elixir_by", "eint", "reag", "ssi", "tinker", "tinker_by", "tinker_n", "right_tool", "venom", "price", "court", "unid", "disguise", "revealed", "study", "drained", "strike", "map_at", "map_read"]:
		if src.has(k):
			extra[k] = src[k]
	if str(src.get("id", "")) in SV.STARTS_EMPTY and not extra.has("drawn"):
		extra.drawn = 0   # a full jug stays full when it changes hands
	var got := add(h, str(src.get("id", "")), int(src.get("qty", 1)), extra)
	# One of a kind (not a stack): everything the entry carries comes along (cards left in a deck, beads, a curse,
	# an artifact's properties...), but not where it was or who was attuned.
	if not got.is_empty() and not stackable(got):
		for k in src:
			if not str(k) in ["uid", "qty", "eq", "att", "in", "alt", "pend", "pend_n", "att_by", "touched", "lit", "reading", "sulk", "conflict_fight_done"]:
				got[k] = src[k].duplicate(true) if (src[k] is Dictionary or src[k] is Array) else src[k]
	return got

## Take `qty` from the entry `uid` (the whole stack when qty <= 0). Returns what was taken, as a loose entry.
static func take(h: Dictionary, uid: String, qty := 0) -> Dictionary:
	var e := find(h, uid)
	if e.is_empty():
		return {}
	var have := int(e.get("qty", 1))
	if qty <= 0 or qty >= have:
		list(h).erase(e)
		# Whatever was in a container comes out of it.
		for o in list(h):
			if str(o.get("in", "")) == uid:
				o.erase("in")
		var out: Dictionary = e.duplicate(true)
		for k in ["uid", "eq", "att", "in", "alt"]:
			out.erase(k)
		return out
	e.qty = have - qty
	var part: Dictionary = e.duplicate(true)
	part.qty = qty
	# Water containers: the empty ones go first, and each side keeps only the water it holds.
	if int(e.get("drawn", 0)) > 0:
		var per := int(SV.PINTS.get(str(e.get("id", "")), 0))
		var dr := int(e.drawn)
		part.drawn = mini(dr, qty * per)
		e.drawn = dr - int(part.drawn)
		if int(e.drawn) <= 0:
			e.erase("drawn")
		if int(part.drawn) <= 0:
			part.erase("drawn")
	for k in ["uid", "eq", "att", "in", "alt"]:
		part.erase(k)
	return part

## Why entry `e` can't go into a storage chest right now ("" = it can). An attuned (or attuning) item and an
## artificer's infused item stay with their owner; in a fight, worn and wielded things have to come off first.
static func stash_problem(e: Dictionary, in_combat: bool) -> String:
	if e.is_empty():
		return "That item isn't there any more."
	if e.get("att", false) or str(e.get("pend", "")) != "":
		return "End the attunement to %s first (it stays with you while you're attuned)." % display_name(e)
	if str(e.get("infused", "")) != "":
		return "End the infusion on %s first." % display_name(e)
	if in_combat and (e.get("eq", false) or e.get("alt", false)):
		return "Put %s away first: in a fight you can't store what you're wearing or holding." % display_name(e)
	return ""

## Move `qty` (0 = all) of entry `uid` from `from` to `to` (a character and a chest's store, either way).
## Returns the moved entry as it now sits in `to`, or {} if nothing moved.
static func transfer(from: Dictionary, to: Dictionary, uid: String, qty := 0) -> Dictionary:
	var part := take(from, uid, qty)
	if part.is_empty():
		return {}
	for k in ["pend", "lit", "coat", "infused"]:
		part.erase(k)
	return add_entry(to, part)

## Move coins (amounts per kind, capped at what `from` holds) from one purse to another. Returns what moved.
static func transfer_coins(from: Dictionary, to: Dictionary, amt: Dictionary) -> Dictionary:
	var src := coins(from)
	var moved := {}
	for k in COINS:
		var n := clampi(int(amt.get(k, 0)), 0, int(src[k]))
		if n > 0:
			moved[k] = n
			src[k] = int(src[k]) - n
	give_coins(to, moved)
	return moved

static func count(h: Dictionary, id: String) -> int:
	var n := 0
	for e in list(h):
		if str(e.get("id", "")) == id and (str(e.get("in", "")) == "" or WT.in_quiver(h, e)):
			n += int(e.get("qty", 1))
	return n

## Use up `qty` of item `id` carried (not in a container). Returns false (and takes nothing) if there isn't enough.
static func consume(h: Dictionary, id: String, qty := 1) -> bool:
	if count(h, id) < qty:
		return false
	for e in list(h).duplicate():
		if qty <= 0:
			break
		if str(e.get("id", "")) != id or (str(e.get("in", "")) != "" and not WT.in_quiver(h, e)):
			continue
		var n := mini(qty, int(e.get("qty", 1)))
		take(h, str(e.uid), n)
		qty -= n
	return true

# ================================================================ coins

static func wealth_cp(c: Dictionary) -> int:
	var t := 0
	for k in COINS:
		t += int(c.get(k, 0)) * int(COIN_CP[k])
	return t

static func coin_count(c: Dictionary) -> int:
	var t := 0
	for k in COINS:
		t += int(c.get(k, 0))
	return t

## A price or amount in copper as coins ("12 gp 5 sp").
static func fmt_cp(cp: int) -> String:
	if cp <= 0:
		return "0 gp"
	var bits: PackedStringArray = []
	var gp := cp / 100
	var sp := (cp % 100) / 10
	var c := cp % 10
	if gp > 0: bits.append("%s gp" % _thousands(gp))
	if sp > 0: bits.append("%d sp" % sp)
	if c > 0: bits.append("%d cp" % c)
	return " ".join(bits)

static func fmt_coins(c: Dictionary) -> String:
	var bits: PackedStringArray = []
	for k in COINS:
		if int(c.get(k, 0)) > 0:
			bits.append("%s %s" % [_thousands(int(c[k])), k])
	return ", ".join(bits) if not bits.is_empty() else "no coins"

static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out

## Pay `cp` copper's worth out of `h`'s purse, smallest coins first, taking change in gold, silver and copper.
## Returns false (and pays nothing) if the purse holds too little.
static func pay(h: Dictionary, cp: int) -> bool:
	var c := coins(h)
	if cp <= 0:
		return true
	if wealth_cp(c) < cp:
		return false
	var left := cp
	for k in ["cp", "sp", "ep", "gp", "pp"]:
		if left <= 0:
			break
		var val: int = COIN_CP[k]
		var n := mini(int(c[k]), ceili(float(left) / val))
		c[k] = int(c[k]) - n
		left -= n * val
	if left < 0:
		give_cp(h, -left)
	return true

## Add `cp` copper's worth as gold, silver and copper.
static func give_cp(h: Dictionary, cp: int) -> void:
	var c := coins(h)
	c.gp = int(c.gp) + cp / 100
	c.sp = int(c.sp) + (cp % 100) / 10
	c.cp = int(c.cp) + cp % 10

static func give_coins(h: Dictionary, add_c: Dictionary) -> void:
	var c := coins(h)
	for k in COINS:
		c[k] = maxi(0, int(c[k]) + int(add_c.get(k, 0)))

# ================================================================ weight and encumbrance

## Pounds carried: every entry not inside a magic container, plus coins (50 to the pound).
static func carried_lb(h: Dictionary) -> float:
	var t := 0.0
	for e in list(h):
		if str(e.get("in", "")) != "" and not find(h, str(e.in)).is_empty():
			continue
		t += unit_lb(e) * int(e.get("qty", 1))
	return t + float(coin_count(coins(h))) / COINS_PER_LB

## Pounds inside container `uid`.
static func contents_lb(h: Dictionary, uid: String) -> float:
	var t := 0.0
	for e in list(h):
		if str(e.get("in", "")) == uid:
			t += unit_lb(e) * int(e.get("qty", 1))
	return t

static func container_cap(entry: Dictionary) -> int:
	return int(effects(entry).get("container", 0))

## PHB p.176: Strength × 15, doubled for each size above Medium (halved for Tiny); Powerful Build counts as a size larger.
static func size_mult(size: String, tags: Dictionary) -> float:
	var m: float = {"tiny": 0.5, "small": 1.0, "medium": 1.0, "large": 2.0, "huge": 4.0, "gargantuan": 8.0}.get(size, 1.0)
	return m * (2.0 if tags.has("powerful_build") else 1.0)

## Load status for `lb` carried with Strength `st` (PHB p.176). variant: the optional encumbrance rule.
##   level 0: fine. 1: encumbered (variant, over 5 × STR): speed -10. 2: heavily encumbered (variant, over
##   10 × STR): speed -20 and disadvantage on ability checks, attack rolls and saves that use STR, DEX or CON.
##   3: over the carrying capacity (15 × STR): you can only push or drag it, speed 5 ft. 4: over twice the
##   capacity: you can't move it at all.
static func encumbrance(lb: float, st: int, mult: float, variant: bool) -> Dictionary:
	var cap := st * 15.0 * mult
	var out := {"level": 0, "speed": 0, "cap": int(cap), "lb": lb, "text": "Unencumbered", "dis": false}
	if lb > cap * 2.0:
		out.merge({"level": 4, "max_speed": 0, "text": "Can't move (over %d lb)" % int(cap * 2)}, true)
	elif lb > cap:
		out.merge({"level": 3, "max_speed": 5, "text": "Over capacity: pushing or dragging, speed 5 ft"}, true)
	elif variant and lb > st * 10.0 * mult:
		out.merge({"level": 2, "speed": -20, "dis": true, "text": "Heavily encumbered: speed -20 ft, disadvantage on STR/DEX/CON rolls"}, true)
	elif variant and lb > st * 5.0 * mult:
		out.merge({"level": 1, "speed": -10, "text": "Encumbered: speed -10 ft"}, true)
	return out

## Encumbrance of a combatant in the engine's current game (state.encumbrance "variant" turns on the variant rule).
static func encumbrance_of(s: Dictionary, c: Dictionary) -> Dictionary:
	if c.get("kind", "") != "pc" or not c.has("load_lb"):
		return {"level": 0, "speed": 0, "dis": false}
	var st: int = int(c.get("scores", {}).get("str", 10))
	var mult: float = size_mult(str(c.get("size", "medium")), c.get("tags", {}))
	# Peerless Athlete (Oath of Glory): carrying capacity and the weight it can push, drag or lift are doubled.
	if c.get("effects", []).any(func(e): return str(e.get("tag", "")) == "peerless_athlete"):
		mult *= 2.0
	# Aspect of the Beast (Totem Warrior 6th, bear): carrying capacity doubles.
	if c.get("features", {}).has("aspect_of_the_beast") and c.get("features", {}).has("totem_spirit_bear"):
		mult *= 2.0
	var enc := encumbrance(float(c.load_lb), st, mult, str(s.get("encumbrance", "")) == "variant")
	# Boots of Striding and Springing: speed isn't reduced by encumbrance.
	if c.get("tags", {}).has("striding"):
		enc.speed = 0
	return enc

# ================================================================ equipment and magic

## The equipment block the rules use, worked out from what is equipped. Sheets without an inventory keep
## their old equipment block.
static func equipment_of(ch: Dictionary) -> Dictionary:
	if not ch.get("inventory", null) is Array:
		var old: Dictionary = ch.get("equipment", {}).duplicate(true)
		for k in ["armor", "shield", "weapons", "weapon_bonus", "armor_bonus"]:
			if not old.has(k):
				old[k] = {"armor": "", "shield": false, "weapons": [], "weapon_bonus": 0, "armor_bonus": 0}[k]
		return old
	var eq := {"armor": "", "armor_bonus": 0, "armor_name": "", "shield": false, "shield_bonus": 0, "weapons": [],
		"weapon_bonus": 0, "weapon_bonuses": {}, "weapon_extra": {}, "weapon_magic": {}, "weapon_names": {}, "no_str_req": false, "no_stealth_dis": false,
		"weapon_items": {}, "weapon_silver": {}, "weapon_dtype": {}, "weapon_finesse": {}, "weapon_prof_as": {}, "weapon_infused": {},
		"weapon_thrown": {}, "weapon_speed": {}}
	for e in ch.inventory:
		if not e.get("eq", false) or str(e.get("in", "")) != "":
			continue
		var fx := effects(e)
		var active: bool = not needs_attunement(e) or bool(e.get("att", false))
		var w := weapon_def(e)
		if not w.is_empty():
			var wid := str(w.id)
			var ig := ignite_of(e)
			var lit: bool = active and bool(e.get("lit", false))
			# A Sun Blade is only a hilt until its blade is called up.
			if ig.get("hilt", false) and not lit:
				continue
			var n := 2 if int(e.get("qty", 1)) >= 2 and "light" in w.get("props", []) else 1
			for i in n:
				eq.weapons.append(wid)
			if fx.get("silver", false):
				eq.weapon_silver[wid] = true
				eq.weapon_names[wid] = display_name(e)
			# Artificer infusion on this weapon (Enhanced Weapon: +1, +2 from 10th level; see infusion_bonus).
			if str(e.get("infused", "")) in WEAPON_INFUSIONS and not mundane:
				eq.weapon_infused[wid] = str(e.infused)
			if is_magic(def(e)):
				var b := int(fx.get("bonus", 0)) if active else 0
				if b >= int(eq.weapon_bonuses.get(wid, 0)):
					eq.weapon_bonuses[wid] = b
					eq.weapon_names[wid] = display_name(e)
				var ex = fx.get("extra", [])
				# Flame Tongue's fire only burns while it is lit.
				if active and ex is Array and not ex.is_empty() and (ig.is_empty() or lit):
					eq.weapon_extra[wid] = ex.duplicate(true)
				if active and (b > 0 or fx.get("magic", false) or fx.has("extra")):
					eq.weapon_magic[wid] = true
				if active:
					# On-hit powers (Vicious, slayers, Mace of Disruption, Dagger of Venom) are looked up by item id.
					eq.weapon_items[wid] = {"id": str(def(e).id), "uid": str(e.get("uid", ""))}
					if str(fx.get("dtype", "")) != "":
						eq.weapon_dtype[wid] = str(fx.dtype)
					if fx.get("finesse", false):
						eq.weapon_finesse[wid] = true
					# A Dwarven Thrower can be thrown; a Scimitar of Speed attacks again as a bonus action.
					if fx.get("thrown", null) is Dictionary:
						eq.weapon_thrown[wid] = fx.thrown.duplicate()
					if fx.get("bonus_attack", false):
						eq.weapon_speed[wid] = true
					if fx.get("prof_as", []) is Array and not fx.get("prof_as", []).is_empty():
						eq.weapon_prof_as[wid] = fx.prof_as.duplicate()
			continue
		var a := armor_def(e)
		if str(e.get("infused", "")) == "enhanced_defense" and (not a.is_empty() or is_shield(e)) and not mundane:
			eq.defense_infused = true
		if not a.is_empty():
			eq.armor = str(a.id)
			eq.armor_name = display_name(e)
			if is_magic(def(e)) and active:
				eq.armor_bonus = int(fx.get("bonus", 0))
				eq.no_str_req = bool(fx.get("no_str_req", false))
				eq.no_stealth_dis = bool(fx.get("no_stealth_dis", false))
				eq.armor_prof_grant = bool(fx.get("prof_armor", false))
			continue
		if is_shield(e):
			eq.shield = true
			if is_magic(def(e)) and active:
				eq.shield_bonus = maxi(int(eq.shield_bonus), int(fx.get("bonus", 0)))
	return eq

## Keep the sheet's equipment block in step with its inventory (other code still reads it).
static func sync_equipment(ch: Dictionary) -> void:
	if ch.get("inventory", null) is Array:
		var eq := equipment_of(ch)
		ch.equipment = {"armor": eq.armor, "shield": eq.shield, "weapons": eq.weapons.duplicate(), "weapon_bonus": 0, "armor_bonus": int(eq.armor_bonus)}

## Is this magic item working for its owner right now? Worn items must be worn, attunement items attuned,
## and nothing in a container counts.
static func active(entry: Dictionary) -> bool:
	if str(entry.get("in", "")) != "":
		return false
	if needs_attunement(entry) and not entry.get("att", false):
		return false
	if equippable(entry) and not entry.get("eq", false):
		return false
	# Armory chat 11: an ioun stone only works orbiting its owner's head; a Helm of Brilliance with no gems is plain metal.
	var d0 := def(entry)
	if (d0.get("ioun", false) or d0.get("gems", false)) and not WW.works(entry, d0):
		return false
	return true

## Everything the active magic items add to a character, merged:
##   ac, ac_unarmored, saves, checks, passive, darkvision, speed_min, spell_attack, spell_dc_warlock,
##   set_score {ability: score}, resist [types], tags [names], init_adv.
static func magic_mods(ch: Dictionary) -> Dictionary:
	var out := {"ac": 0, "ac_unarmored": 0, "saves": 0, "checks": 0, "passive": 0, "darkvision": 0, "speed_min": 0,
		"spell_attack": 0, "spell_dc": 0, "spell_dc_warlock": 0, "set_score": {}, "resist": [], "immune": [], "vulnerable": [], "tags": [], "init_adv": false, "items": [], "hp_level": 0}
	if not ch.get("inventory", null) is Array:
		return out
	for e in ch.inventory:
		var d := def(e)
		if not is_magic(d) or not active(e):
			continue
		var fx := effects(e)
		CS.collect(e, out)   # armory chat 14: a curse woken on attunement, an artifact's properties
		if fx.is_empty():
			continue
		out.items.append(display_name(e))
		# A Talisman of Pure Good or Ultimate Evil: a holy symbol giving +2 to spell attacks for a cleric or paladin.
		var sac = fx.get("spell_attack_cls", null)
		if sac is Dictionary:
			for cid in str(sac.get("cls", "")).split("|"):
				if Rules.class_level(ch, cid) > 0 or int(ch.get("class_levels", {}).get(cid, 0)) > 0:
					out.spell_attack = int(out.spell_attack) + int(sac.get("n", 2))
					break
		WW.collect(e, fx, out)   # armory chat 11: add20 scores, proficiency, climbing, gems, absorbing stones
		WT.collect(e, fx, out)   # armory chat 12: gloves that swim
		TC.collect(e, fx, out)   # armory chat 16: ki save DC bonus, implanted teeth
		for k in ["ac", "ac_unarmored", "saves", "checks", "passive", "spell_attack", "spell_dc", "spell_dc_warlock"]:
			out[k] = int(out[k]) + int(fx.get(k, 0))
		out.hp_level = int(out.hp_level) + int(fx.get("hp_level", 0))   # a Berserker Axe: +1 hit point per level
		# Rings: a swimming or flying speed, and what a ring of elemental command gives once its bearer helped slay an elemental.
		out.swim = maxi(int(out.get("swim", 0)), int(fx.get("swim", 0)))
		out.fly = maxi(int(out.get("fly", 0)), int(fx.get("fly", 0)))
		var sl = fx.get("slain", null)
		if sl is Dictionary and e.get("slain", false):
			out.swim = maxi(int(out.swim), int(sl.get("swim", 0)))
			out.fly = maxi(int(out.fly), int(sl.get("fly", 0)))
			for r in sl.get("resist", []):
				if not r in out.resist:
					out.resist.append(r)
			for r in sl.get("immune", []):
				if not r in out.immune:
					out.immune.append(r)
			for t in sl.get("tags", []):
				if not t in out.tags:
					out.tags.append(t)
		out.darkvision = maxi(int(out.darkvision), int(fx.get("darkvision", 0)))
		out.speed_min = maxi(int(out.speed_min), int(fx.get("speed_min", 0)))
		if fx.get("init_adv", false):
			out.init_adv = true
		var ss = fx.get("set_score", {})
		if ss is Dictionary:
			for ab in ss:
				out.set_score[ab] = maxi(int(out.set_score.get(ab, 0)), int(ss[ab]))
		for r in fx.get("resist", []):
			if not r in out.resist:
				out.resist.append(r)
		for r in fx.get("immune", []):
			if not r in out.immune:
				out.immune.append(r)
		for r in fx.get("vulnerable", []):
			if not r in out.vulnerable:
				out.vulnerable.append(r)
		if fx.get("resist_choice", false) and str(e.get("dtype", "")) != "" and not str(e.dtype) in out.resist:
			out.resist.append(str(e.dtype))
		for t in fx.get("tags", []):
			if not t in out.tags:
				out.tags.append(t)
		if int(fx.get("speed_min", 0)) > 0 and not "striding" in out.tags:
			out.tags.append("striding")
	# A Hammer of Thunderbolts is only at full power while its wielder also wears a Belt of Giant Strength and
	# Gauntlets of Ogre Power (both attuned): Strength +4 (30 at most) and the "giants_bane" tag.
	var hammer: Dictionary = {}
	var belt := false
	var gauntlets := false
	for e in ch.inventory:
		if not active(e) or not e.get("att", false):
			continue
		var did := str(def(e).get("id", ""))
		if effects(e).has("giants_bane") and e.get("eq", false):
			hammer = effects(e).giants_bane
		elif did.begins_with("belt_of_") and did.ends_with("giant_strength"):
			belt = true
		elif did == "gauntlets_of_ogre_power":
			gauntlets = true
	if not hammer.is_empty() and belt and gauntlets:
		if not out.has("add_score"):
			out.add_score = {}
		out.add_score["str"] = int(out.add_score.get("str", 0)) + int(hammer.get("str", 4))
		out.tags.append("giants_bane")
	return out

## Armory chat 14: why `op` can't be done to a cursed item its owner is attuned to, or to a grafted artifact ("" when
## it can). A weapon can still be sheathed; armor, a shield or a worn thing can't come off; nothing can be dropped,
## sold, given, packed or let go of. Remove Curse (break_curses) ends the attunement and the lock with it.
static func lock_problem(h: Dictionary, op: Dictionary) -> String:
	var kind := str(op.get("op", ""))
	var e := find(h, str(op.get("uid", "")))
	if kind == "equip" and op.get("on", true) and not e.is_empty():
		# Putting on other armor or another shield would take the locked one off.
		for o in list(h):
			if o != e and o.get("eq", false) and CS.lock_reason(o) != "" and ((not armor_def(e).is_empty() and not armor_def(o).is_empty()) or (is_shield(e) and is_shield(o))):
				return CS.lock_reason(o)
		return ""
	if e.is_empty():
		return ""
	var why := CS.lock_reason(e)
	if why == "":
		return ""
	match kind:
		"equip":
			if not op.get("on", true) and weapon_def(e).is_empty() and type_of(e) != "weapon":
				return why
		"attune":
			if not op.get("on", true):
				return why
		"drop", "move", "sell", "wset", "give", "stash":
			return why
	return ""

static func attuned_count(h: Dictionary) -> int:
	return list(h).filter(func(e): return e.get("att", false)).size()

## How many magic items `h` (a sheet or a combatant) can be attuned to: 3, or for an artificer 4 at 10th level
## (Magic Item Adept), 5 at 14th (Magic Item Savant) and 6 at 18th (Magic Item Master).
static func attune_max(h: Dictionary) -> int:
	var lv := _artificer_level(h, h)
	return 6 if lv >= 18 else (5 if lv >= 14 else (4 if lv >= 10 else ATTUNE_MAX))

## Remove Curse: `h`'s attunement to every cursed item it carries ends at once (an item is cursed when its
## data, or the entry itself, says "cursed": true), so it can be taken off or given away. Returns their names.
## `limit` > 0: break only that many (Greater Restoration ends one curse).
static func break_curses(h: Dictionary, limit := 0) -> Array:
	var out: Array = []
	for e in list(h):
		if not (def(e).get("cursed", false) or e.get("cursed", false)):
			continue
		if limit > 0 and out.size() >= limit:
			break
		if e.get("att", false) or str(e.get("pend", "")) != "":
			e.erase("att")
			_unqueue(e)
			out.append(display_name(e))
	if not out.is_empty():
		h.gear_dirty = true
	return out

## Attunement changes waiting for a rest, in the order they were asked for: [entry, ...] with "pend" "on" / "off".
static func queued(h: Dictionary) -> Array:
	var arr := list(h).filter(func(e): return str(e.get("pend", "")) in ["on", "off"])
	arr.sort_custom(func(a, b): return int(a.get("pend_n", 0)) < int(b.get("pend_n", 0)))
	return arr

static func _queue(h: Dictionary, e: Dictionary, what: String) -> void:
	var n := 0
	for o in queued(h):
		n = maxi(n, int(o.get("pend_n", 0)))
	e.pend = what
	e.pend_n = n + 1

static func _unqueue(e: Dictionary) -> void:
	e.erase("pend")
	e.erase("pend_n")

## A rest (short or long): the first queued attunement change happens (one item per rest: the rest is spent
## focused on that item, DMG p.136). Returns a line for the log, or "".
static func rest_attune(h: Dictionary, info := {}) -> String:
	for e in queued(h):
		var what := str(e.pend)
		_unqueue(e)
		if what == "off":
			e.erase("att")
			return "ends attunement to %s" % display_name(e)
		# The item must still be one they can attune to (they may have hit three in the meantime).
		if attune_problem(h, e, info) != "" or str(e.get("in", "")) != "":
			continue
		e.att = true
		return "attunes to %s" % display_name(e)
	return ""

## Why `who` (a sheet or a combatant) can't attune to `entry` ("" if it can). info: {"casting": bool, "class_levels": {}}.
static func attune_problem(h: Dictionary, entry: Dictionary, info: Dictionary) -> String:
	if unknown(entry):
		return "You don't know what it is yet: study it over a short rest, or cast identify."
	if not needs_attunement(entry):
		return "It doesn't need attunement."
	if entry.get("att", false):
		return ""
	# Armory chat 14: a Book of Exalted Deeds or Vile Darkness is attuned by 80 hours of study, not a rest.
	if def(entry).get("art", {}) is Dictionary and def(entry).get("art", {}).has("book") and not info.get("book", false):
		return "Attuning to it takes 80 hours of study over no more than 10 days: use Study the Book."
	# Changes already queued for the next rests count as made.
	var pending := 0
	for o in queued(h):
		if o != entry:
			pending += 1 if str(o.pend) == "on" else -1
	if attuned_count(h) + pending >= attune_max(h):
		return "You can be attuned to no more than %s magic items. End an attunement first." % ["three", "four", "five", "six"][clampi(attune_max(h) - 3, 0, 3)]
	var req = def(entry).get("attune", true)
	# Use Magic Device (Thief 13th): no class, race or level requirement stops the thief.
	if req is String and info.get("umd", false):
		return ""
	# Armory chat 13: "a|b;align:x,y" — a class from the list and one of the alignments (Robe of the Archmagi).
	if req is String and ";" in req:
		for part in str(req).split(";"):
			var why := _attune_req(str(part), info)
			if why != "":
				return why
		return ""
	if req is String and req.begins_with("align:") and "," in req:
		return _attune_req(str(req), info)
	# A Sword of Answering ("align:lg"): only a creature of the sword's alignment (Rules alignment codes).
	if req is String and req.begins_with("align:"):
		var want: String = str(req).substr(6)
		if str(info.get("alignment", "")) != want:
			return "Only a %s creature can attune to it." % Rules.alignment_name(want).to_lower()
		return ""
	if req is String and "|" in req:
		# "cleric|druid|paladin": any one of these classes.
		for cid in req.split("|"):
			if int(info.get("class_levels", {}).get(cid, 0)) > 0:
				return ""
		return "Only a %s can attune to it." % req.replace("|", ", ")
	if req is String:
		if req == "spellcaster" and not info.get("casting", false):
			return "Only a spellcaster can attune to it."
		if req != "spellcaster" and int(info.get("class_levels", {}).get(req, 0)) <= 0:
			return "Only a %s can attune to it." % req
	return ""

## One part of a compound attunement requirement: "align:lg,ng,cg" (any of these alignments) or "a|b|c" (any of
## these classes). "" when `info` meets it.
static func _attune_req(req: String, info: Dictionary) -> String:
	if req.begins_with("align:"):
		var want: Array = Array(req.substr(6).split(","))
		if not Rules.alignment_code(info.get("alignment", "")) in want:
			var names: Array = []
			for w in want:
				names.append(Rules.alignment_name(w).to_lower())
			return "Only a %s creature can attune to it." % " or ".join(names)
		return ""
	for cid in req.split("|"):
		if int(info.get("class_levels", {}).get(cid, 0)) > 0:
			return ""
	return "Only a %s can attune to it." % req.replace("|", ", ")

## The tools a character is proficient with (item ids, and vehicles): class, background and race grants with the
## player's picks, plus any extras the sheet lists in "tools". See Crafting.tool_profs.
static func tool_profs(ch: Dictionary) -> Array:
	return Crafting.tool_profs(ch)

## Whether `c` (a combatant or sheet) carries item `id` where it can use it (not packed in a bag of holding).
static func has_item(c: Dictionary, id: String) -> bool:
	return count(c, id) > 0

## The information attune_problem needs, for a combatant in play.
static func combatant_info(c: Dictionary) -> Dictionary:
	# Magic Item Savant (artificer 14th) ignores every class, race, spell and level requirement, like Use Magic Device.
	return {"casting": not c.get("casting", []).is_empty() and c.get("casting", []).any(func(e): return str(e.get("class", "")) != "race"),
		"class_levels": c.get("class_levels", {}), "alignment": str(c.get("alignment", "")),
		"umd": c.get("features", {}).has("use_magic_device") or c.get("features", {}).has("magic_item_savant")}

## Called by the engine after a short or long rest: each PC's next queued attunement change happens.
static func rest_attunements(eng: CombatEngine) -> void:
	for c in eng.all_combatants():
		if c.get("kind", "") != "pc" or not c.get("inventory", null) is Array or not eng.alive(c):
			continue
		var line := rest_attune(c, combatant_info(c))
		if line != "":
			eng.log_line("[color=#c8a0ff]✦ During the rest %s %s.[/color]" % [eng.nm(c), line])
			c.gear_dirty = true
			CS.sync_attune(eng, c)   # armory chat 14: curses wake, artifacts graft, sentient items speak
			if not queued(c).is_empty():
				eng.log_line("[color=#a59cb5]  (%d more attunement change%s wait for the next rest.)[/color]" % [queued(c).size(), "" if queued(c).size() == 1 else "s"])
		else:
			# Armory chat 8: a rest not spent on attunement is spent handling an unknown magic item (DMG p.136).
			var learn := rest_study(c)
			if learn != "":
				eng.log_line("[color=#c8a0ff]✦ During the rest %s %s.[/color]" % [eng.nm(c), learn])
				c.gear_dirty = true

## The information attune_problem needs, for a character sheet.
static func sheet_info(ch: Dictionary) -> Dictionary:
	var cl := {}
	var casting := false
	for c in ch.get("classes", []):
		cl[str(c.id)] = int(c.level)
		if Rules.caster_type(c) != "":
			casting = true
	var umd := false
	for c in ch.get("classes", []):
		if str(c.id) == "rogue" and str(c.get("subclass", "")) == "thief" and int(c.level) >= 13:
			umd = true
		if str(c.id) == "artificer" and int(c.level) >= 14:
			umd = true   # Magic Item Savant
	return {"casting": casting, "class_levels": cl, "umd": umd, "alignment": Rules.alignment_code(ch.get("alignment", ""))}

## Why `entry` can't be equipped right now ("" if it can). Equipping armor or a shield swaps out the old one.
static func equip_problem(h: Dictionary, entry: Dictionary, in_combat: bool) -> String:
	if not equippable(entry):
		return "That isn't something you wear or wield."
	if str(entry.get("in", "")) != "":
		return "Take it out of the container first."
	if in_combat and not armor_def(entry).is_empty():
		return "Donning armor takes minutes: not during a fight."
	var slot := str(def(entry).get("slot", ""))
	if slot != "" and not entry.get("eq", false):
		var worn := list(h).filter(func(o): return o.get("eq", false) and str(def(o).get("slot", "")) == slot).size()
		if worn >= int(SLOT_MAX.get(slot, 1)):
			return "You're already wearing %s (DMG: no more than %s)." % [SLOT_NAMES.get(slot, slot), "two rings" if slot == "ring" else "one"]
	return ""

# ================================================================ hands and weapon sets

## Hands a weapon or shield takes when held (PHB p.146-147): a shield or a one-handed weapon 1, a two-handed
## weapon 2, and a stack of two or more light weapons 2 (one in each hand). Anything else 0.
static func hands_of(e: Dictionary) -> int:
	if is_shield(e):
		if e.get("anim", false):
			return 0   # an Animated Shield hovers beside you
		return 1
	var w := weapon_def(e)
	if w.is_empty():
		return 0
	if "two_handed" in w.get("props", []):
		return 2
	if int(e.get("qty", 1)) >= 2 and "light" in w.get("props", []):
		return 2
	return 1

## The weapons and shield in hand (alt false) or in the other weapon set, ready to swap to (alt true).
static func held(h: Dictionary, alt := false) -> Array:
	return list(h).filter(func(o): return hands_of(o) > 0 and str(o.get("in", "")) == "" and bool(o.get("alt" if alt else "eq", false)))

static func hands_used(h: Dictionary, alt := false) -> int:
	var n := 0
	for o in held(h, alt):
		n += hands_of(o)
	return n

## Free hands for `e` in a set by putting away what's in the way: other weapons first (a two-handed one
## first), then the shield. Returns what was put away.
static func make_room(h: Dictionary, e: Dictionary, alt: bool) -> Array:
	var key := "alt" if alt else "eq"
	var others := held(h, alt).filter(func(o): return o != e)
	var used := 0
	for o in others:
		used += hands_of(o)
	var stowed: Array = []
	others.sort_custom(func(a, b): return [is_shield(a), -hands_of(a)] < [is_shield(b), -hands_of(b)])
	for o in others:
		if used + hands_of(e) <= 2:
			break
		o.erase(key)
		used -= hands_of(o)
		stowed.append(o)
	return stowed

## Does equipping `e` take off the shield, or put one on? (Donning or doffing a shield takes an action.)
static func equip_moves_shield(h: Dictionary, e: Dictionary) -> bool:
	if is_shield(e):
		return true
	if hands_of(e) <= 0 or e.get("eq", false):
		return false
	var copy := {"inventory": list(h).duplicate(true)}
	return make_room(copy, find(copy, str(e.get("uid", ""))), false).any(func(o): return is_shield(o))

## Does swapping weapon sets put a shield on or take one off?
static func swap_moves_shield(h: Dictionary) -> bool:
	return held(h, false).any(func(o): return is_shield(o)) != held(h, true).any(func(o): return is_shield(o))

static func has_other_set(h: Dictionary) -> bool:
	return not held(h, true).is_empty()

## Swap the weapons and shield in hand with the other weapon set.
static func swap_sets(h: Dictionary) -> void:
	var now := held(h, false)
	var other := held(h, true)
	for o in now:
		o.erase("eq")
		o.alt = true
	for o in other:
		o.erase("alt")
		o.eq = true

## What is in hand, by uid: {"n": weapons held (a stack of light weapons is two), "shield", "two" (two-handed),
## "name"}.
static func _held_units(h: Dictionary) -> Dictionary:
	var out := {}
	for o in held(h, false):
		var w := weapon_def(o)
		out[str(o.uid)] = {"n": 2 if int(o.get("qty", 1)) >= 2 and "light" in w.get("props", []) else 1,
			"shield": is_shield(o), "two": "two_handed" in w.get("props", []), "name": display_name(o)}
	return out

## The object interactions and actions it takes to go from holding `before` to holding `after` (both from
## _held_units), by the 2014 rules (PHB p.146, 190): drawing or stowing one weapon is one object interaction
## (the first in a turn is free, each more is the Use an Object action); donning or doffing a shield is an
## action; with Dual Wielder (PHB p.165) one interaction draws two one-handed weapons, or stows two.
## Returns {"interactions", "shields", "drawn": [names], "stowed": [names], "doffed"/"donned": [names]}.
static func hand_change(before: Dictionary, after: Dictionary, dual_wielder := false) -> Dictionary:
	var draw1 := 0
	var draw2 := 0
	var stow1 := 0
	var stow2 := 0
	var shields := 0
	var drawn: Array = []
	var stowed: Array = []
	var donned: Array = []
	var doffed: Array = []
	var uids: Array = before.keys()
	for u in after:
		if not u in uids:
			uids.append(u)
	for u in uids:
		var b: Dictionary = before.get(u, {})
		var a: Dictionary = after.get(u, {})
		var info: Dictionary = a if not a.is_empty() else b
		if info.get("shield", false):
			if b.is_empty() != a.is_empty():
				shields += 1
				(donned if b.is_empty() else doffed).append(str(info.name))
			continue
		var d := int(a.get("n", 0)) - int(b.get("n", 0))
		if d > 0:
			drawn.append(str(info.name))
			if info.get("two", false):
				draw2 += d
			else:
				draw1 += d
		elif d < 0:
			stowed.append(str(info.name))
			if info.get("two", false):
				stow2 -= d
			else:
				stow1 -= d
	var n := draw2 + stow2
	if dual_wielder:
		n += ceili(draw1 / 2.0) + ceili(stow1 / 2.0)
	else:
		n += draw1 + stow1
	return {"interactions": n, "shields": shields, "drawn": drawn, "stowed": stowed, "donned": donned, "doffed": doffed}

## What doing inventory operation `op` (equip, swap or wset) costs `c` in a fight, worked out on a copy of
## the inventory. Returns {"err"} if it can't be done at all, else {"obj": uses the free object interaction,
## "actions": actions it takes, "ok": false if that is more than one action this turn, "why": the explanation,
## "free": costs nothing}. Putting on a ring, cloak or the like (no hands) is one object interaction.
static func hand_plan(c: Dictionary, op: Dictionary, obj_used: bool) -> Dictionary:
	var copy := {"inventory": list(c).duplicate(true)}
	var before := _held_units(copy)
	var e0 := find(copy, str(op.get("uid", "")))
	var worn_before: bool = e0.get("eq", false)
	var err := apply_op(copy, op, {"in_combat": true})
	if err != "":
		return {"err": err}
	var ch := hand_change(before, _held_units(copy), "dual_wielder" in c.get("feats", []))
	var n := int(ch.interactions)
	# Wearable things that take no hands (a ring, a cloak, an amulet): one object interaction.
	if str(op.get("op", "")) == "equip" and not e0.is_empty() and hands_of(e0) == 0 and bool(find(copy, str(e0.uid)).get("eq", false)) != worn_before:
		n += 1
	var obj := n > 0 and not obj_used
	var actions := int(ch.shields) + n - (1 if obj else 0)
	var bits: Array = []
	if n > int(ch.interactions):
		bits.append(("take off " if worn_before else "put on ") + display_name(e0))
	if not ch.stowed.is_empty():
		bits.append("put away " + " and ".join(ch.stowed))
	if not ch.doffed.is_empty():
		bits.append("take off " + " and ".join(ch.doffed))
	if not ch.drawn.is_empty():
		bits.append("draw " + " and ".join(ch.drawn))
	if not ch.donned.is_empty():
		bits.append("put on " + " and ".join(ch.donned))
	var cost_bits: Array = []
	if n > 0:
		cost_bits.append("%d object interaction%s" % [n, "" if n == 1 else "s"])
	if int(ch.shields) > 0:
		cost_bits.append("%d action%s for the shield" % [int(ch.shields), "" if int(ch.shields) == 1 else "s"])
	var why := ""
	if not bits.is_empty():
		var s := ", ".join(bits)
		why = "%s%s: %s" % [s.left(1).to_upper(), s.substr(1), " + ".join(cost_bits)]
		if actions <= 0:
			why += " (your free one)."
		elif obj:
			why += " (your free one, then %d action%s)." % [actions, "" if actions == 1 else "s"]
		else:
			why += " (%d action%s%s)." % [actions, "" if actions == 1 else "s", "; you've had your free object interaction" if n > 0 else ""]
	var ok := actions <= 1
	if not ok:
		why += " That's more than one turn's worth: do it in steps over your turns, or drop what's in hand (free) instead of putting it away."
	return {"obj": obj, "actions": actions, "ok": ok, "why": why, "free": n == 0 and int(ch.shields) == 0}

static func set_text(arr: Array) -> String:
	if arr.is_empty():
		return "empty hands"
	return " and ".join(arr.map(func(o): return display_name(o)))

## Sheets from before hands were counted may hold more than two hands' worth: what doesn't fit goes to the
## other weapon set (or, if that is full too, into the pack).
static func fix_hands(h: Dictionary) -> bool:
	var changed := false
	for alt in [false, true]:
		var used := 0
		for o in held(h, alt):
			if used + hands_of(o) <= 2:
				used += hands_of(o)
				continue
			o.erase("alt" if alt else "eq")
			changed = true
			if not alt and hands_used(h, true) + hands_of(o) <= 2:
				o.alt = true
	return changed

# ================================================================ operations (sheet editor and game server)

## Apply one inventory operation to `h` (a sheet or a combatant). Returns "" on success, or why not.
## ctx: "in_combat", "shop" (the open shop, for buy / sell), "free" (the character editor or the DM: add and
## set coins freely), "info" (see sheet_info: attunement requirements).
##   {"op": "equip", "uid", "on"}  {"op": "attune", "uid", "on"}  {"op": "drop", "uid", "qty"}
##   {"op": "move", "uid", "into"}  {"op": "buy", "id", "qty", "base"}  {"op": "sell", "uid", "qty"}
##   {"op": "add", "id", "qty", "base", "spell", "dtype"}  {"op": "coins", "coins": {...}}
##   {"op": "wset", "uid", "alt"}: put a weapon or shield in the other weapon set (alt false: take it out)
##   {"op": "swap"}: swap the weapons in hand with the other weapon set
static func apply_op(h: Dictionary, op: Dictionary, ctx := {}) -> String:
	var in_combat: bool = ctx.get("in_combat", false)
	var free: bool = ctx.get("free", false)
	if not free:
		var locked := lock_problem(h, op)
		if locked != "":
			return locked
	match str(op.get("op", "")):
		"equip":
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			var on: bool = op.get("on", true)
			if not on:
				if in_combat and not armor_def(e).is_empty():
					return "Doffing armor takes minutes: not during a fight."
				e.erase("eq")
				return ""
			var why := equip_problem(h, e, in_combat)
			if why != "":
				return why
			# One suit of armor and one shield at a time: the old one comes off.
			for o in list(h):
				if o == e or not o.get("eq", false):
					continue
				if (not armor_def(e).is_empty() and not armor_def(o).is_empty()) or (is_shield(e) and is_shield(o)):
					o.erase("eq")
			# Two hands: a two-handed weapon leaves no room for a shield; two one-handed weapons, or one and
			# a shield. What's in the way goes back in the pack.
			if hands_of(e) > 0:
				e.erase("alt")
				make_room(h, e, false)
			e.eq = true
			return ""
		"taste":
			# Armory chat 8 (DMG p.136): a little taste tells what a potion (or oil) does.
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			if not str(def(_seen_copy(e)).get("type", "")) in ["potion", "oil"]:
				return "Only a potion or an oil can be tasted."
			if not unknown(e):
				return "You already know what it is."
			identify_entry(h, e, "taste")
			return ""
		"study":
			# Queue (or call off) the unknown item the next rest is spent handling.
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			if not unknown(e):
				return "You already know what it is."
			var on: bool = op.get("on", true)
			for o in list(h):
				o.erase("study")
			if on:
				e.study = true
			return ""
		"wset":
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty() or hands_of(e) <= 0:
				return "Only weapons and shields go in a weapon set."
			if not op.get("alt", true):
				e.erase("alt")
				return ""
			if str(e.get("in", "")) != "":
				return "Take it out of the container first."
			e.erase("eq")
			make_room(h, e, true)
			e.alt = true
			return ""
		"swap":
			if not has_other_set(h) and held(h, false).is_empty():
				return "Put a weapon in your other weapon set first."
			swap_sets(h)
			return ""
		"store":
			return store_spell(h, str(op.get("uid", "")), str(op.get("spell", "")), int(op.get("level", 0)), in_combat)
		"ssi":
			return store_ssi(h, str(op.get("uid", "")), str(op.get("spell", "")), in_combat)
		"tinker":
			return tinker(h, ctx.get("sheet", h), str(op.get("uid", "")), str(op.get("prop", "")))
		"infuse":
			return infuse(h, ctx.get("sheet", h), op, in_combat)
		"copy":
			# A wizard copies a scroll's spell into the spellbook. ctx.sheet: the character sheet that holds the
			# spellbook (h itself in the character builder); ctx.result gets how it went.
			var sheet: Dictionary = ctx.get("sheet", h)
			var e := find(h, str(op.get("uid", "")))
			var why := copy_problem(sheet, h, e, in_combat, str(op.get("spell", "")))
			if why != "":
				return why
			var res := copy_spell(sheet, h, e, int(ctx.get("arcana", _arcana_bonus(h, sheet))), str(op.get("spell", "")))
			ctx.result = res.text
			return ""
		"attune":
			if in_combat:
				return "Attuning takes a short rest: not during a fight."
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			# Attuning, or ending an attunement, takes a short rest focused on the item (DMG p.136-138): the
			# change waits for the next short or long rest, unless the DM (or the character builder) says now.
			var now: bool = ctx.get("attune_now", free)
			if not op.get("on", true):
				if str(e.get("pend", "")) == "on":
					_unqueue(e)
					return ""
				if not e.get("att", false):
					return ""
				if now:
					e.erase("att")
					_unqueue(e)
				else:
					_queue(h, e, "off")
				return ""
			if e.get("att", false):
				if str(e.get("pend", "")) == "off":
					_unqueue(e)   # changed their mind: stay attuned
				return ""
			if str(e.get("pend", "")) == "on":
				return ""
			var why := attune_problem(h, e, ctx.get("info", {}))
			if why != "":
				return why
			if now:
				e.att = true
			else:
				_queue(h, e, "on")
			return ""
		"drop":
			if take(h, str(op.get("uid", "")), int(op.get("qty", 0))).is_empty():
				return "That item is gone."
			return ""
		"move":
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			var into := str(op.get("into", ""))
			if into == "":
				e.erase("in")
				return ""
			var bag := find(h, into)
			if bag.is_empty() or container_cap(bag) <= 0 or bag == e:
				return "That isn't a container."
			if bool(effects(bag).get("quiver", false)) and not WT.quiver_takes(e):
				return "The quiver holds only arrows and the like, javelins and long weapons."
			if container_cap(e) > 0:
				# Armory chat 12 (DMG): one extradimensional space inside another tears both open.
				h.rift = {"a": display_name(e), "b": display_name(bag)}
				for gone in [e, bag]:
					for inner in list(h).duplicate():
						if str(inner.get("in", "")) == str(gone.uid):
							take(h, str(inner.uid), int(inner.get("qty", 1)))
				take(h, str(e.uid), int(e.get("qty", 1)))
				take(h, str(bag.uid), 1)
				return ""
			if contents_lb(h, into) + unit_lb(e) * int(e.get("qty", 1)) > container_cap(bag):
				return "It won't fit: the %s holds %d lb." % [display_name(bag), container_cap(bag)]
			e.erase("eq")
			e.erase("alt")
			e["in"] = into
			# Armory chat 14: a Bag of Devouring eats animal and vegetable matter put inside it.
			if CS.is_devouring(bag) and CS.organic(e):
				h.bag_ate = display_name(e)
				take(h, str(e.uid), int(e.get("qty", 1)))
			return ""
		"buy":
			var shop: Dictionary = ctx.get("shop", {})
			var id := str(op.get("id", ""))
			var qty := clampi(int(op.get("qty", 1)), 1, 100)
			var d := Data.item(id)
			if d.is_empty():
				return "Unknown item."
			# A scroll comes off the shop's own list of named scrolls (shop.scrolls); old shops that still sell
			# blank "Spell Scroll (1st level)" rows hand over a random spell.
			var sp_id := str(op.get("spell", ""))
			var listed: bool = d.has("scroll") and shop.get("scrolls", null) is Dictionary and sp_id != ""
			if listed:
				if scroll_id_for(sp_id) != id or Data.spell(sp_id).is_empty():
					return "That isn't a scroll of that level."
				if int(shop.scrolls.get(sp_id, 0)) < qty and not free:
					return "The shop has no scroll of %s." % str(Data.spell(sp_id).get("name", sp_id)) if int(shop.scrolls.get(sp_id, 0)) <= 0 \
						else "The shop only has %d scrolls of %s." % [int(shop.scrolls[sp_id]), str(Data.spell(sp_id).name)]
			elif not free and not id in shop.get("stock", []):
				return "The shop doesn't sell that."
			elif d.has("scroll") and not free:
				sp_id = ""
			var probe := {"id": id, "base": str(op.get("base", ""))}
			var why := _base_problem(probe)
			if why != "":
				return why
			var each := shop_price(probe, shop)
			if not listed and not _in_stock(shop, id, qty):
				return "The shop only has %d of those left." % int(shop.get("qty", {}).get(id, 0))
			if not pay(h, each * qty):
				return "Not enough money: %s costs %s." % [display_name(probe), fmt_cp(each * qty)]
			# Ammunition is sold by the bundle (qty bundles of 20 arrows) and carried by the piece.
			var got := {"base": probe.base, "spell": sp_id, "dtype": str(op.get("dtype", ""))}
			if d.has("reveal") and shop.get("map_at", null) is Array:
				got.map_at = shop.map_at.duplicate()   # (a map shows the land round the town that sold it)
			_receive(h, id, qty * bundle_of(d), got)
			# Limited stock counts down for whoever buys (the DM in a solo game too).
			if listed:
				var left := int(shop.scrolls.get(sp_id, 0)) - qty
				if left > 0:
					shop.scrolls[sp_id] = left
				else:
					shop.scrolls.erase(sp_id)
			else:
				_take_stock(shop, id, qty)
			return ""
		"sell":
			var shop: Dictionary = ctx.get("shop", {})
			var e := find(h, str(op.get("uid", "")))
			if e.is_empty():
				return "That item is gone."
			if def(e).get("cat", "") == "pack":
				return "Unpack it first."
			if str(e.get("infused", "")) == "replicate_magic_item":
				return "A replicated item only exists while your infusion lasts: it can't be sold."
			if str(e.get("scriv", "")) != "":
				return "Nobody but its scribe can read a scrivener's scroll, and it fades at the next long rest: no shop will buy it."
			if str(e.get("quest", "")) != "":
				return "%s isn't yours to sell: it belongs to a quest." % display_name(e)
			if str(e.get("elixir", "")) != "":
				return "An experimental elixir loses its magic at its maker's next long rest: no shop will buy it."
			if str(e.get("conj", "")) != "":
				return "%s glows with conjuring magic and will be gone within the hour: no shop will buy it." % display_name(e)
			var qty := clampi(int(op.get("qty", 1)), 1, int(e.get("qty", 1)))
			var got := sell_total(e, shop, qty)
			take(h, str(e.uid), qty)
			give_cp(h, got)
			return ""
		"add":
			if not free:
				return "Only the DM can conjure items."
			var id := str(op.get("id", ""))
			if Data.item(id).is_empty():
				return "Unknown item."
			var probe := {"id": id, "base": str(op.get("base", ""))}
			var why := _base_problem(probe)
			if why != "":
				return why
			var extra := {"base": probe.base, "spell": str(op.get("spell", "")), "dtype": str(op.get("dtype", ""))}
			# A spellbook with spells in it (the DM names them, or asks for a random one).
			if id == "spellbook" and (op.get("book", null) is Array or int(op.get("book_n", 0)) > 0):
				var book := clean_book(op.get("book", []))
				if book.is_empty():
					var rng := RandomNumberGenerator.new()
					rng.randomize()
					book = random_book(rng, int(op.get("book_level", 1)), int(op.get("book_n", 6)))
				extra.book = book
				extra.owner = str(op.get("owner", "")).strip_edges().left(30)
			_receive(h, id, clampi(int(op.get("qty", 1)), 1, 1000), extra)
			return ""
		"coins":
			if not free:
				return "Only the DM can set coins."
			var c := coins(h)
			var set_c: Dictionary = op.get("coins", {})
			for k in COINS:
				if set_c.has(k):
					c[k] = clampi(int(set_c[k]), 0, 10000000)
			return ""
	return "Unknown operation."

## Add bought or conjured items; a pack is unpacked into its contents, a scroll gets a spell, a choice of
## damage type defaults sensibly.
static func _receive(h: Dictionary, id: String, qty: int, extra: Dictionary) -> void:
	var d := Data.item(id)
	if d.get("contents", null) is Array:
		for i in qty:
			for pair in d.contents:
				add(h, str(pair[0]), int(pair[1]))
		return
	if d.has("scroll") and str(extra.get("spell", "")) == "":
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([id, list(h).size(), wealth_cp(coins(h))])
		extra.spell = random_scroll_spell(rng, int(d.scroll.level))
	add(h, id, qty, extra)

## A magic weapon or armor needs a base item it can be made from.
static func _base_problem(probe: Dictionary) -> String:
	var d := def(probe)
	var bk := str(d.get("base_kind", ""))
	if bk == "":
		probe.base = ""
		return ""
	var b := Data.item(str(probe.get("base", "")))
	if b.is_empty() or not base_ok(d, b):
		return "Pick which %s it is." % bk
	return ""

## Can magic item `d` be made from base item `b`? (Moon-touched and Flame Tongue are swords; mithral and
## adamantine are medium or heavy armor, not hide.)
static func base_ok(d: Dictionary, b: Dictionary) -> bool:
	if base_kind_of(b) != str(d.get("base_kind", "")):
		return false
	if d.get("base_ids", []) is Array and not d.get("base_ids", []).is_empty() and not str(b.id) in d.base_ids:
		return false
	if d.get("base_cats", []) is Array and not d.get("base_cats", []).is_empty() and not str(b.get("category", "")) in d.base_cats:
		return false
	if str(b.id) in d.get("base_not", []):
		return false
	return true

## What a base item counts as for magic variants: "weapon", "armor", or "ammo" for arrows, bolts and the like.
static func base_kind_of(b: Dictionary) -> String:
	if str(b.get("cat", "")) == "ammo":
		return "ammo"
	return str(b.get("kind", ""))

static func bases_for(d: Dictionary) -> Array:
	var out: Array = []
	for b in Data.items.values():
		if base_ok(d, b):
			out.append(b)
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	return out

# ================================================================ shops

## Item ids a shop of kind `kind` sells. magic_max: the rarest magic item a magic shop carries.
static func shop_stock(kind: String, magic_max := "uncommon") -> Array:
	var out: Array = []
	var top := RARITIES.find(magic_max)
	for d in Data.items.values():
		var id := str(d.id)
		var k := str(d.get("kind", ""))
		var cat := str(d.get("cat", ""))
		var ok := false
		# Firearms and gunpowder (DMG optional): only a gunsmith and a gnome tinker's workshop sell them, and only
		# with the DM's switch on; no other shop (not even the grand bazaar) stocks them.
		if is_firearm(d) and not (firearms_on and kind in ["gunsmith", "tinker"]):
			continue
		# Armory chat 8: no shop sells a cursed item, a disguised one (the Potion of Poison) or a made one (a pellet
		# of dried water).
		if is_magic(d) and (d.get("no_shop", false) or d.get("cursed", false) or d.get("no_loot", false)):
			continue
		match kind:
			"gunsmith":
				ok = is_firearm(d)
			"general":
				ok = k == "gear" and cat in ["adventuring", "food", "light", "clothing", "ammo", "pack", "tool", "focus", "component"] or id in ["oil", "healers_kit"]
			"smith":
				ok = k in ["weapon", "armor", "shield", "special"] or cat in ["ammo", "barding"] or id == "net"
			"alchemist":
				ok = id in ["acid_vial", "alchemists_fire", "antitoxin", "holy_water", "healers_kit", "oil", "vial", "bottle_glass",
					"herbalism_kit", "alchemists_supplies", "poisoners_kit", "potion_healing", "potion_greater_healing", "poison_basic"]
			"magic":
				# Scrolls aren't sold blank: each shop has its own named scrolls (shop.scrolls, roll_scrolls).
				ok = k == "magic" and not d.has("scroll") and RARITIES.find(str(d.get("rarity", "common"))) <= top and RARITIES.find(str(d.get("rarity", ""))) >= 0
			"runesmith":
				# A dwarven runesmith (Adventure towns): magic weapons, armour, shields and rings only.
				ok = k == "magic" and str(d.get("type", "")) in ["weapon", "armor", "shield", "ring", "ammunition"] \
					and RARITIES.find(str(d.get("rarity", "common"))) <= top and RARITIES.find(str(d.get("rarity", ""))) >= 0
			"bowyer":
				# An elven bowyer: bows, arrows, quivers and magic ammunition.
				ok = id in ["shortbow", "longbow", "arrows", "quiver"] or (k == "magic" and str(d.get("type", "")) == "ammunition" \
					and RARITIES.find(str(d.get("rarity", "common"))) <= top and RARITIES.find(str(d.get("rarity", ""))) >= 0)
			"tinker":
				# A gnome tinker (Adventure towns, world generation 6): every artisan's tool and kit, and gadgets.
				ok = (cat == "tool" and str(d.get("tool", "")) in ["artisan", "kit"]) or id in TINKER_GOODS or is_firearm(d)
			"trophy":
				# An orc trophy trader: hunting gear and hides (it buys venom dear: see buy_rate).
				ok = id in TROPHY_GOODS
			"trader":
				# A lizardfolk trader, in place of a general store: swamp gear, antitoxin, nets and javelins.
				ok = id in TRADER_GOODS
			"night":
				# A tiefling night market: magic (no blank scrolls) and the DMG's poisons, sold nowhere else.
				ok = (k == "magic" and not d.has("scroll") and RARITIES.find(str(d.get("rarity", "common"))) <= top and RARITIES.find(str(d.get("rarity", ""))) >= 0) 					or id in NIGHT_POISONS
			"stable":
				ok = cat in ["mount", "vehicle", "tack", "barding"]
			"docks":
				ok = cat == "ship"
			"siege":
				ok = cat == "siege" and (str(d.get("siege", "")) != "cannon" or firearms_on)
			"everything":
				ok = (k in ["weapon", "armor", "shield", "gear", "special"] and not cat in ["treasure", "quest", "elixir", "mount", "vehicle", "ship", "tack", "siege"]) or id == "potion_healing"
		if ok:
			out.append(id)
	out.sort_custom(func(a, b): return [_cat_rank(Data.item(a)), str(Data.item(a).name)] < [_cat_rank(Data.item(b)), str(Data.item(b).name)])
	return out

## What the peoples' own shops carry (world generation 6), besides their rules above.
const TINKER_GOODS := ["alchemists_fire", "acid_vial", "ball_bearings", "caltrops", "hunting_trap", "oil", "lantern_hooded", "lantern_bullseye", "tinderbox", "magnifying_glass", "spyglass", "lock", "manacles", "chain"]
const TROPHY_GOODS := ["hunting_trap", "net", "mat_hide", "poisoners_kit", "leatherworkers_tools", "javelin", "spear", "handaxe", "whip", "rope_hempen", "sack"]
const TRADER_GOODS := ["antitoxin", "net", "javelin", "spear", "dart", "blowgun", "blowgun_needles", "rations", "waterskin", "rope_hempen", "herbalism_kit", "healers_kit", "oil", "torch", "fishing_tackle", "pole", "mat_hide", "mat_herbs", "potion_healing"]
const NIGHT_POISONS := ["serpent_venom", "wyvern_poison", "crawler_mucus"]

static func _cat_rank(d: Dictionary) -> int:
	match str(d.get("kind", "")):
		"weapon": return 0
		"armor": return 1
		"shield": return 2
		"magic": return 4 + RARITIES.find(str(d.get("rarity", "common")))
	return 3

## What the shop asks for one: list price × the DM's markup percent, × the town's price for this party (shop.adj:
## kin -10, outsiders +10, Adventure towns) and × the shop's own price for the item (shop.price_mod {id: percent},
## a dwarven smith's plate and splint).
static func shop_price(entry: Dictionary, shop: Dictionary) -> int:
	var pct := float(shop.get("markup", 100)) * (100.0 + float(shop.get("adj", 0))) / 100.0
	var pm = shop.get("price_mod", {})
	if pm is Dictionary and pm.has(str(entry.get("id", ""))):
		pct *= float(pm[str(entry.id)]) / 100.0
	elif pm is Dictionary and pm.has("cat:" + str(def(entry).get("cat", "-"))) and not is_magic(def(entry)):
		pct *= float(pm["cat:" + str(def(entry).cat)]) / 100.0   # a halfling store's gear and food at 80%
	return maxi(1, int(round(unit_price(entry) * pct / 100.0)))

## The share of the list price (percent) a shop pays for `entry`: half for gear in good condition (PHB p.144)
## unless the DM sets another rate; magic items at the shop's lower magic rate (25% unless the DM sets it);
## gems, art objects and other trade goods keep their full value (PHB p.144).
static func buy_rate(entry: Dictionary, shop: Dictionary) -> int:
	var d := def(entry)
	# A people's own rate for a kind of goods (shop.buy_mod {cat: percent}: dwarves pay 75% for raw materials).
	var bm = shop.get("buy_mod", {})
	if str(d.get("cat", "")) in ["treasure", "component"]:   # gems and costly components are trade goods
		# (a people that prizes them pays over the odds: deep gnomes 110% for gems and art; never under full value)
		return maxi(100, int(bm.get(str(d.cat), 100))) if bm is Dictionary else 100
	if bm is Dictionary and bm.has(str(entry.get("id", ""))) and not is_magic(d):
		return int(bm[str(entry.id)])   # an orc trophy trader's 125% for harvested venom
	if bm is Dictionary and bm.has(str(d.get("cat", ""))) and not is_magic(d):
		return int(bm[str(d.cat)])
	if is_magic(d):
		return int(shop.get("magic_buyback", 25))
	return int(shop.get("buyback", 50))

## What a shop pays for one (one piece of ammunition: see sell_total for a handful).
static func sell_price(entry: Dictionary, shop: Dictionary) -> int:
	return sell_total(entry, shop, 1)

## What a shop pays for `qty` of `entry`. A wand or kit is worth its share of charges left.
static func sell_total(entry: Dictionary, shop: Dictionary, qty: int) -> int:
	var p := lot_price(entry, qty)
	var d := def(entry)
	if d.has("charges") and int(d.charges) > 0:
		p = p * clampi(int(entry.get("charges", d.charges)), 0, int(d.charges)) / int(d.charges)
	return int(p * float(buy_rate(entry, shop)) / 100.0)

## A shop's limited stock: shop.qty {id: how many are left}; items not listed there are unlimited.
static func stock_left(shop: Dictionary, id: String) -> int:
	var q = shop.get("qty", {})
	if q is Dictionary and q.has(id):
		return int(q[id])
	return -1

static func _in_stock(shop: Dictionary, id: String, qty: int) -> bool:
	var left := stock_left(shop, id)
	return left < 0 or left >= qty

static func _take_stock(shop: Dictionary, id: String, qty: int) -> void:
	var left := stock_left(shop, id)
	if left < 0:
		return
	shop.qty[id] = left - qty
	if left - qty <= 0:
		shop.qty.erase(id)
		shop.get("stock", []).erase(id)

# ================================================================ starting equipment

## Class and background starting gear for a sheet without an inventory: what it already has equipped, its
## class's equipment pack and kit, and its background's gold. (Rolling starting wealth instead: see
## roll_starting_gold.)
static func starting_inventory(ch: Dictionary) -> void:
	ch.inventory = []
	ch.coins = {"pp": 0, "gp": int(BACKGROUND_GOLD.get(Crafting.bg_kit(ch), 10)), "ep": 0, "sp": 0, "cp": 0}
	var eq: Dictionary = ch.get("equipment", {})
	var ab := int(eq.get("armor_bonus", 0))
	var wb := int(eq.get("weapon_bonus", 0))
	if str(eq.get("armor", "")) != "" and not Data.item(str(eq.armor)).is_empty():
		if ab > 0:
			add(ch, "armor_plus_%d" % clampi(ab, 1, 2), 1, {"base": str(eq.armor), "eq": true})
		else:
			add(ch, str(eq.armor), 1, {"eq": true})
	if eq.get("shield", false):
		add(ch, "shield", 1, {"eq": true})
	for wid in eq.get("weapons", []):
		if Data.item(str(wid)).is_empty():
			continue
		if wb > 0:
			add(ch, "weapon_plus_%d" % clampi(wb, 1, 3), 1, {"base": str(wid), "eq": true})
		else:
			add(ch, str(wid), 1, {"eq": true})
	var first := str(ch.get("classes", [{}])[0].get("id", "")) if not ch.get("classes", []).is_empty() else ""
	if CLASS_PACK.has(first):
		_receive(ch, str(CLASS_PACK[first]), 1, {})
	for kid in CLASS_KIT.get(first, []):
		add(ch, str(kid), 1)
	# The background's own kit (clothes, tools, a pouch for the gold...), skipping what the class already gave.
	# A tool "of your choice" in the kit is the one the player picked (Crafting.kit_swaps).
	var swaps := Crafting.kit_swaps(ch)
	for kit_id in BACKGROUND_KIT.get(Crafting.bg_kit(ch), []):
		var bid := str(swaps.get(str(kit_id), kit_id))
		var bd := Data.item(bid)
		var owned := count(ch, str(bid)) > 0
		var unique: bool = str(bd.get("kind", "")) == "weapon" or str(bd.get("cat", "")) in ["tool", "focus"]
		if not bd.is_empty() and not (owned and unique):
			add(ch, str(bid), 1)
	# Ammunition for the bows and crossbows.
	for wid in eq.get("weapons", []):
		var ammo := str(Data.item(str(wid)).get("ammo", ""))
		if ammo != "" and count(ch, ammo) == 0:
			add(ch, ammo, bundle_of(Data.item(ammo)))
	fix_hands(ch)   # at most two hands of weapons and shield ready; the rest in the other weapon set
	sync_equipment(ch)

## Give a sheet made before inventories existed its starting inventory. Returns true if it changed.
static func ensure(ch: Dictionary) -> bool:
	if ch.is_empty():
		return false
	var changed := false
	if not ch.get("inventory", null) is Array:
		starting_inventory(ch)
		changed = true
	# Ammunition used to be counted in bundles ("Arrows (20)" × 1); it is counted in pieces now.
	for e in list(ch):
		var bn := bundle_of(def(e))
		if bn > 1 and not e.has("pcs"):
			e.qty = int(e.get("qty", 1)) * bn
			e.pcs = true
			changed = true
	if fix_hands(ch):
		changed = true
	coins(ch)
	sync_equipment(ch)
	return changed

## PHB p.143 starting wealth for the first class, in gold pieces.
static func roll_starting_gold(class_id: String, rng: RandomNumberGenerator) -> int:
	var row: Array = STARTING_GOLD.get(class_id, [4, 10])
	var t := 0
	for i in int(row[0]):
		t += rng.randi_range(1, 4)
	return t * int(row[1])

# ================================================================ loot

## A magic item, now and then, for an ordinary chest or crate at tier `tier` (0: levels 1-4, 1: 5-10, 2: 11-16,
## 3: 17+). Armory chat 17: it is rolled on the DMG's Magic Item Tables A to I, the table picked with the odds
## that tier's treasure hoard table gives each one (hoard_letter), so a chest's magic follows the DMG.
static func roll_magic(rng: RandomNumberGenerator, tier: int, rich := true) -> Array:
	var out: Array = []
	var t := clampi(tier, 0, 3)
	var chance: float = [0.35, 0.55, 0.75, 0.85][t] if rich else [0.08, 0.15, 0.25, 0.3][t]
	if rng.randf() >= chance:
		return out
	# Three draws from the map's stream, as before; the table roll itself runs on its own stream.
	var mr := RandomNumberGenerator.new()
	mr.seed = hash([rng.randf(), rng.randf(), rng.randi()])
	out.append(roll_table(mr, hoard_letter(mr, t)))
	return out

# ================================================================ DMG magic item tables (armory chat 17)

static var _tables := {}

## data/magic_tables.json: {"tables": {letter: rows}, "hoards": [...]}, read once.
static func magic_tables() -> Dictionary:
	if _tables.is_empty():
		var f := FileAccess.open("res://data/magic_tables.json", FileAccess.READ)
		if f != null:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary:
				_tables = j
	return _tables

## The pick on table `letter`'s row for d100 roll `roll` (1-100).
static func table_pick(letter: String, roll: int):
	for row in magic_tables().get("tables", {}).get(letter, []):
		if roll <= int(row[0]):
			return row[1]
	return null

## A pick from a table row made concrete: {"id"} or {"id", "base"}.
static func _resolve_pick(rng: RandomNumberGenerator, pick) -> Dictionary:
	if pick is String:
		return {"id": pick}
	if not pick is Dictionary:
		return {}
	if pick.has("id"):
		return {"id": str(pick.id), "base": str(pick.base)} if pick.has("base") else {"id": str(pick.id)}
	if pick.has("any"):
		var fam: Array = []
		for id in Data.items:
			if str(id).begins_with(str(pick.any)) and lootable(Data.items[id]):
				fam.append(str(id))
		fam.sort()
		return {"id": fam[rng.randi() % fam.size()]} if not fam.is_empty() else {}
	if pick.has("w"):
		var tot := 0
		for w in pick.w:
			tot += int(w[1])
		var r := rng.randi_range(1, maxi(1, tot))
		for w in pick.w:
			r -= int(w[1])
			if r <= 0:
				return _resolve_pick(rng, w[0])
	return {}

## Tables A to E hold minor items (consumables and commons), F to I major ones; each table's own rarity.
const TABLE_RARITY := {"A": "common", "B": "uncommon", "C": "rare", "D": "very_rare", "E": "legendary",
	"F": "uncommon", "G": "rare", "H": "very_rare", "I": "legendary"}

## A minor item in XGtE's sense: any common item, and consumables (potions, scrolls, oils, ammunition, dusts,
## a spellwrought tattoo).
static func minor_item(d: Dictionary) -> bool:
	return str(d.get("rarity", "")) == "common" or str(d.get("type", "")) in ["potion", "scroll", "oil", "ammunition"] or d.has("use") or str(d.get("id", "")).begins_with("spellwrought_tattoo")

static var _book_pools := {}

## Xanathar's and Tasha's items that can stand in for a roll on table `letter`: lootable, of the table's rarity
## and kind (minor for A to E, major for F to I). Sorted ids.
static func book_pool(letter: String) -> Array:
	if _book_pools.has(letter) and int(_book_pools.get("_n", -1)) == Data.items.size():
		return _book_pools[letter]
	if int(_book_pools.get("_n", -1)) != Data.items.size():
		_book_pools = {"_n": Data.items.size()}
	var minor: bool = letter in ["A", "B", "C", "D", "E"]
	var out: Array = []
	for d in Data.items.values():
		if str(d.get("src", "")) in ["xgte", "tcoe"] and lootable(d) and str(d.get("rarity", "")) == str(TABLE_RARITY.get(letter, "")) and minor_item(d) == minor:
			out.append(str(d.id))
	out.sort()
	_book_pools[letter] = out
	return out

## The chance a roll on table `letter` becomes a Xanathar's or Tasha's item instead: each such item counts as one
## more d100 row on the table (the poll: swapped in by their share, the DMG's totals per rarity kept).
static func book_share(letter: String) -> float:
	var n := book_pool(letter).size()
	return float(n) / (100.0 + float(n))

## One magic item from DMG Magic Item Table `letter` (A to I), as a loose entry (make_magic). A row the game
## keeps out of loot (the Sphere of Annihilation) is rolled again. is_found: unknown until identified.
static func roll_table(rng: RandomNumberGenerator, letter: String, is_found := true) -> Dictionary:
	for tries in 40:
		var res := _resolve_pick(rng, table_pick(letter, rng.randi_range(1, 100)))
		var d := Data.item(str(res.get("id", "")))
		if d.is_empty() or not lootable(d):
			continue
		var pool := book_pool(letter)
		if not pool.is_empty() and rng.randf() < book_share(letter):
			res = {"id": pool[rng.randi() % pool.size()]}
		var e := make_magic(rng, str(res.id), is_found)
		if res.has("base") and not Data.item(str(res.base)).is_empty():
			e.base = str(res.base)
		e.table = letter
		return e
	return make_magic(rng, "potion_healing", is_found)

static var _letter_w := {}

## A table letter drawn with the odds the DMG's treasure hoard for `band` (0: CR 0-4, 1: 5-10, 2: 11-16, 3: 17+)
## gives its rolls: each row's width times the average number of rolls it makes on each table.
static func hoard_letter(rng: RandomNumberGenerator, band: int) -> String:
	var b := clampi(band, 0, 3)
	if not _letter_w.has(b):
		var w := {}
		var prev := 0
		for row in magic_tables().get("hoards", [])[b].rows:
			var width := int(row[0]) - prev
			prev = int(row[0])
			for m in row[2]:
				w[str(m[1])] = float(w.get(str(m[1]), 0.0)) + width * _avg_dice(str(m[0]))
		_letter_w[b] = w
	var lw: Dictionary = _letter_w[b]
	var tot := 0.0
	var keys: Array = lw.keys()
	keys.sort()
	for k in keys:
		tot += float(lw[k])
	var r := rng.randf() * tot
	for k in keys:
		r -= float(lw[k])
		if r <= 0.0:
			return str(k)
	return str(keys[-1]) if not keys.is_empty() else "A"

static func _avg_dice(expr: String) -> float:
	if not "d" in expr:
		return float(int(expr))
	return float(maxi(1, int(expr.get_slice("d", 0)))) * (float(int(expr.get_slice("d", 1))) + 1.0) / 2.0

## The DMG treasure hoard band for challenge rating (or danger level) `cr`.
static func hoard_band(cr: float) -> int:
	return 0 if cr <= 4 else (1 if cr <= 10 else (2 if cr <= 16 else 3))

## A DMG treasure hoard (DMG p.137-139) for challenge rating `cr`: its coins, gems or art objects, and magic
## items rolled on Tables A to I. Returns loot in chest form: {"cp", "sp", "gp", "pp", "gear": [entries]}.
static func roll_hoard(rng: RandomNumberGenerator, cr: float, is_found := true) -> Dictionary:
	var h: Dictionary = magic_tables().get("hoards", [])[hoard_band(cr)]
	var out := {}
	for k in h.coins:
		out[k] = _rng_dice(rng, str(h.coins[k][0])) * int(h.coins[k][1])
	var r := rng.randi_range(1, 100)
	var gear: Array = []
	for row in h.rows:
		if r > int(row[0]):
			continue
		if row[1] is Array:
			var n := _rng_dice(rng, str(row[1][0]))
			var gid := str(row[1][1])
			if gid == "gem_100":
				# The DMG's 100 gp gems are one of ten kinds, pearls among them (Identify's component).
				var pearls := 0
				for i in n:
					if rng.randi() % 10 == 0:
						pearls += 1
				if pearls > 0:
					gear.append({"id": "pearl_100", "qty": pearls})
				if n > pearls:
					gear.append({"id": gid, "qty": n - pearls})
			else:
				gear.append({"id": gid, "qty": n})
		for m in row[2]:
			for i in _rng_dice(rng, str(m[0])) if "d" in str(m[0]) else int(m[0]):
				gear.append(roll_table(rng, str(m[1]), is_found))
		break
	if not gear.is_empty():
		out.gear = gear
	return out

static func _pick_rarity(rng: RandomNumberGenerator, tier: int) -> String:
	var r := rng.randf()
	match tier:
		0: return "common" if r < 0.55 else ("uncommon" if r < 0.97 else "rare")
		1: return "common" if r < 0.15 else ("uncommon" if r < 0.7 else ("rare" if r < 0.97 else "very_rare"))
	# From 11th level a hoard now and then holds a legendary treasure (a 9th-level spell scroll among them).
	return "uncommon" if r < 0.25 else ("rare" if r < 0.72 else ("very_rare" if r < 0.96 else "legendary"))

## A loose entry for magic item `id`, with a base weapon or armor, damage type or scroll spell chosen at random.
## is_found: treasure found in the world, unknown until identified (armory chat 8); false for a reward handed over.
static func make_magic(rng: RandomNumberGenerator, id: String, is_found := true) -> Dictionary:
	var d := Data.item(id)
	var e := {"id": id, "qty": 1}
	if str(d.get("base_kind", "")) != "":
		var bases := bases_for(d).filter(func(b): return (str(b.id) != "lance" and not "ammunition" in b.get("props", []) or str(d.base_kind) != "weapon") and not is_firearm(b))
		if not bases.is_empty():
			e.base = str(bases[rng.randi() % bases.size()].id)
	if str(d.get("type", "")) == "ammunition":
		e.qty = rng.randi_range(4, 10)
	if d.get("choose_dtype", false):
		e.dtype = DAMAGE_CHOICES[rng.randi() % DAMAGE_CHOICES.size()]
	if d.has("scroll"):
		e.spell = random_scroll_spell(rng, int(d.scroll.level))
	if d.has("charges"):
		e.charges = int(d.charges)
		# Dust of Dryness, Keoghtom's Ointment, Sovereign Glue: how much is left in it is rolled when found.
		if str(d.get("charges_roll", "")) != "":
			e.charges = _rng_dice(rng, str(d.charges_roll))
	WW.init_entry(e, d, rng)   # a Helm of Brilliance's gems
	WM.init_entry(e, d, rng)   # a deck missing cards, a flask with something in it
	AF.init_entry(e, d, rng)   # armory chat 14: an artifact's random properties
	FN.init_entry(e, d, rng)   # armory chat 17: a Scroll of Protection's kind of creature
	if is_found:
		CS.maybe_curse(e, d, rng)   # the DM's switch: now and then a found item is secretly cursed
	# Beads of force turn up several together (1d4 + 4).
	var lq = d.get("loot_qty", null)
	if lq is Array and lq.size() == 2:
		e.qty = rng.randi_range(int(lq[0]), int(lq[1]))
	if is_found:
		found(e, rng)
	return e

## "1d6+4" rolled with `rng` (so loot stays the same for a seed).
static func _rng_dice(rng: RandomNumberGenerator, expr: String) -> int:
	var m := expr.replace(" ", "")
	var add := 0
	if "+" in m:
		add = int(m.get_slice("+", 1))
		m = m.get_slice("+", 0)
	var n := maxi(1, int(m.get_slice("d", 0)))
	var faces := maxi(1, int(m.get_slice("d", 1)))
	var t := add
	for i in n:
		t += rng.randi_range(1, faces)
	return t

## A spell of `level` for a scroll (any spell of that level: see is_scroll_spell).
static func random_scroll_spell(rng: RandomNumberGenerator, level: int) -> String:
	var pool := scroll_spell_pool(level)
	return pool[rng.randi() % pool.size()] if not pool.is_empty() else ""

static var _scroll_pools := {}
static var _scroll_pools_n := -1

## Spells of `level` that can be written on a scroll (sorted ids).
static func scroll_spell_pool(level: int) -> Array:
	if _scroll_pools_n != Data.spells.size():
		_scroll_pools = {}
		_scroll_pools_n = Data.spells.size()
	if _scroll_pools.has(level):
		return _scroll_pools[level]
	var pool: Array = []
	for sp in Data.spells.values():
		if int(sp.get("level", -1)) == level and is_scroll_spell(sp):
			pool.append(str(sp.id))
	pool.sort()
	_scroll_pools[level] = pool
	return pool

## Every spell, cantrip to 9th level, can be found on a scroll (DMG p.200). A scroll is read like casting the
## spell: one the game doesn't run in a fight is narrated, as when a caster casts it; a reaction spell (Shield,
## Counterspell...) is read when its moment comes (EngineBase.reaction_scroll); a spell with a casting time of a
## minute or more is read outside fights.
static func is_scroll_spell(sp: Dictionary) -> bool:
	return int(sp.get("level", -1)) in range(0, 10) and str(sp.get("id", "")) != ""

# ================================================================ scroll shelves

## The highest scroll level a shop selling magic up to `magic_max` carries (9th-level scrolls are never sold).
const SCROLL_TOP := {"common": 1, "uncommon": 3, "rare": 5, "very_rare": 6, "legendary": 8}
## How often each scroll level turns up on a shelf, cantrip to 9th.
const SCROLL_WEIGHTS := [2.0, 4.0, 3.0, 2.0, 1.2, 0.8, 0.6, 0.45, 0.3, 0.2]

## A shop's own list of scrolls, {spell id: how many}: `n` named spells (low levels more often), one or two of
## each, up to the level its rarity allows (`top` >= 0 overrides it). Every town has its own list, so a player
## hunts for the scroll they want instead of buying a random one. `rich` (a grand bazaar): the top three levels
## turn up three times as often.
static func roll_scrolls(rng: RandomNumberGenerator, magic_max := "uncommon", n := 8, top := -1, rich := false, bias := {}) -> Dictionary:
	if top < 0:
		top = int(SCROLL_TOP.get(magic_max, 3))
	top = clampi(top, 0, 9)
	# Level weights: cantrips and 1st level most often, then fewer at each level.
	var w: Array = []
	var tot := 0.0
	for L in top + 1:
		var x: float = float(SCROLL_WEIGHTS[L]) * (3.0 if rich and L > top - 3 and L > 0 else 1.0)
		w.append(x)
		tot += x
	var out := {}
	var tries := 0
	while out.size() < n and tries < n * 6:
		tries += 1
		var roll := rng.randf() * tot
		var lv := 0
		for L in top + 1:
			roll -= float(w[L])
			if roll <= 0.0:
				lv = L
				break
		var sid := random_scroll_spell(rng, lv) if bias.is_empty() else _biased_scroll_spell(rng, lv, bias)
		if sid != "" and not out.has(sid):
			out[sid] = rng.randi_range(1, 3 if rich and lv <= 3 else 2)
	return out

## A scroll spell of `level`, leaning to a people's magic: three spells drawn, one kept, each weighted by
## bias.classes (the best of its classes) times bias.schools.
static func _biased_scroll_spell(rng: RandomNumberGenerator, level: int, bias: Dictionary) -> String:
	var picks: Array = []
	var ws: Array = []
	var tot := 0.0
	for i in 3:
		var sid := random_scroll_spell(rng, level)
		if sid == "":
			continue
		var sp := Data.spell(sid)
		var w := 1.0
		for c in sp.get("classes", []):
			w = maxf(w, float(bias.get("classes", {}).get(str(c), 1.0)))
		w *= float(bias.get("schools", {}).get(str(sp.get("school", "")), 1.0))
		picks.append(sid)
		ws.append(w)
		tot += w
	if picks.is_empty():
		return ""
	var roll := rng.randf() * tot
	for i in picks.size():
		roll -= float(ws[i])
		if roll <= 0.0:
			return picks[i]
	return picks[-1]

## The item id of a scroll of spell `sid` ("spell_scroll_3").
static func scroll_id_for(sid: String) -> String:
	return "spell_scroll_%d" % clampi(int(Data.spell(sid).get("level", 1)), 0, 9)

## A shop's scrolls in shelf order: by level, then name. [[spell id, how many], ...]
static func shop_scrolls(shop: Dictionary) -> Array:
	var out: Array = []
	var sc = shop.get("scrolls", {})
	if not sc is Dictionary:
		return out
	for sid in sc:
		if not Data.spell(str(sid)).is_empty() and int(sc[sid]) > 0:
			out.append([str(sid), int(sc[sid])])
	out.sort_custom(func(a, b):
		var sa := Data.spell(a[0])
		var sb := Data.spell(b[0])
		return [int(sa.get("level", 0)), str(sa.get("name", ""))] < [int(sb.get("level", 0)), str(sb.get("name", ""))])
	return out

## Whether `h` (a combatant or a sheet with class levels) could read a scroll of `sid`: "" if so, else why not.
## Wizards also learn whether they could copy it into their spellbook.
static func scroll_fit(h: Dictionary, sid: String) -> Dictionary:
	var sp := Data.spell(sid)
	var cls: Dictionary = h.get("class_levels", {}) if h.get("class_levels", null) is Dictionary else {}
	if sp.is_empty() or cls.is_empty():
		return {"ok": true, "text": ""}
	var names: PackedStringArray = []
	for c in sp.get("classes", []):
		names.append(str(c).capitalize())
	var lists := ", ".join(names)
	var copy: bool = int(cls.get("wizard", 0)) > 0 and "wizard" in sp.get("classes", []) and int(sp.get("level", 0)) > 0
	if _on_class_list(h, sp):
		return {"ok": true, "copy": copy, "text": "On your spell list (%s)%s." % [lists, ": a wizard can also copy it into the spellbook" if copy else ""]}
	return {"ok": false, "text": "Not on your class's spell list (it's a %s spell): you couldn't read it. You could still sell it." % lists}

## How often a stable or the docks has each of these in (armory chat 5); anything not listed is always there
## (barding: half the time).
const STABLE_ODDS := {"mount_camel": 0.5, "mount_mastiff": 0.7, "mount_warhorse": 0.5, "mount_elephant": 0.25, "vehicle_carriage": 0.6,
	"vehicle_chariot": 0.4, "ship_keelboat": 0.8, "ship_longship": 0.5, "ship_sailing_ship": 0.5, "ship_galley": 0.3, "ship_warship": 0.3,
	"siege_trebuchet": 0.5, "siege_tower": 0.5, "siege_cannon": 0.6}

## A town shop's goods: the shop's kind, with some of it missing and a few of the rest in short supply, so
## each town is worth a look. Cheap basics (up to 5 gp) are always there; the rest is there about 3 times in 5.
## Magic items come in ones and twos; given the town's `magic_max`, its rarest kinds turn up most often, and a
## grand bazaar (`bazaar`) has far more of everything, in ones to threes. Returns {"stock", "qty"}.
## World generation 5 towns pass their people's `mods` (TownPeoples.shop_mods): "always" ids are always there,
## "others" is the chance for any other non-basic goods (0.6), "favour_types" magic item types turn up 1.6 times
## as often, "rarity_up" is the chance for magic one rarity above the town's best (the stock list then includes
## them), and "extra" [[id, chance]] adds goods the shop kind doesn't usually carry.
static func vary_stock(stock: Array, rng: RandomNumberGenerator, kind: String, magic_max := "", bazaar := false, mods := {}) -> Dictionary:
	var out: Array = []
	var qty := {}
	var top := RARITIES.find(magic_max)
	var always: Array = mods.get("always", [])
	var others := float(mods.get("others", 0.6))
	var favour: Array = mods.get("favour_types", [])
	var fav_ids: Array = mods.get("favour", [])
	var fav_rar: Array = mods.get("favour_rarities", [])
	var magic_shop := kind in ["magic", "runesmith", "night"]
	# Armory chat 5: a stable keeps its tack and plain animals and vehicles in; rarer beasts, carriages and barding
	# only sometimes, a few head each. The docks always have rowboats; bigger hulls now and then, one each.
	if kind in ["stable", "docks", "siege"]:
		for id in stock:
			var d := Data.item(str(id))
			var ch: float = float(STABLE_ODDS.get(str(id), 0.5 if str(d.get("cat", "")) == "barding" else 1.0))
			if rng.randf() < ch:
				out.append(id)
				match str(d.get("cat", "")):
					"mount": qty[id] = rng.randi_range(1, 2) if str(id) in ["mount_warhorse", "mount_elephant", "mount_camel"] else rng.randi_range(2, 4)
					"vehicle", "barding": qty[id] = rng.randi_range(1, 2)
					"ship": qty[id] = rng.randi_range(2, 3) if str(id) == "ship_rowboat" else 1
					"siege": qty[id] = 1
		return {"stock": out, "qty": qty}
	for id in stock:
		var d := Data.item(str(id))
		var basic := (int(d.get("price", 0)) <= 500 and not is_magic(d)) or str(id) in ["potion_healing", "healers_kit", "spellbook", "component_pouch"]
		if str(id) in always:
			out.append(id)
			continue
		# World generation 6: goods a people favours are there 9 times in 10 (an orc smith's martial weapons, a
		# dragonborn curio shop's elemental items): an id, or "category:<weapon category>".
		if not fav_ids.is_empty() and (str(id) in fav_ids or ("category:" + str(d.get("category", "-"))) in fav_ids):
			if rng.randf() < 0.9:
				out.append(id)
				if is_magic(d):
					qty[id] = 1
			continue
		if magic_shop or (kind == "bowyer" and is_magic(d)):
			# A town's magic leans to the best it can get: the rarest items are there most often, trinkets less.
			var ch := 0.35
			if top >= 0:
				var r := RARITIES.find(str(d.get("rarity", "common")))
				var gap := maxi(0, top - r)
				ch = ([0.65, 0.6, 0.45, 0.3] if bazaar else [0.4, 0.35, 0.25, 0.15])[mini(gap, 3)]
				if r > top:
					ch = float(mods.get("rarity_up", 0.0))
			if not favour.is_empty() and str(d.get("type", "")) in favour:
				ch = minf(0.95, ch * 1.6)
			if not fav_rar.is_empty() and str(d.get("rarity", "")) in fav_rar:
				ch = minf(0.95, ch * 1.6)   # a gnome curio shop's trinkets
			if bazaar and str(id) == "potion_healing":
				ch = 1.0
			if rng.randf() < ch:
				out.append(id)
				qty[id] = rng.randi_range(1, 3 if bazaar else 2)
		elif basic or rng.randf() < others:
			out.append(id)
			if not basic and rng.randf() < 0.2:
				qty[id] = rng.randi_range(1, 3)
	# A people's "always" goods are there even where the shop's usual list leaves them out (a dragonborn village
	# curio shop's potion of resistance, above its common cap).
	for id in always:
		if not str(id) in out and not Data.item(str(id)).is_empty():
			out.append(str(id))
			if is_magic(Data.item(str(id))):
				qty[str(id)] = 1
	for pair in mods.get("extra", []):
		if pair is Array and pair.size() >= 2 and not Data.item(str(pair[0])).is_empty() and not pair[0] in out and rng.randf() < float(pair[1]):
			out.append(str(pair[0]))
			qty[str(pair[0])] = 1
	# A grand bazaar always has a few of the rarest things it deals in.
	if kind == "magic" and bazaar and top >= 0:
		var best: Array = stock.filter(func(i): return RARITIES.find(str(Data.item(str(i)).get("rarity", ""))) == top and not i in out)
		while not best.is_empty() and out.filter(func(i): return RARITIES.find(str(Data.item(str(i)).get("rarity", ""))) == top).size() < 3:
			var id = best.pop_at(rng.randi() % best.size())
			out.append(id)
			qty[id] = 1
	# A magic shop always has something on its shelves.
	if magic_shop and out.is_empty() and not stock.is_empty():
		var id = stock[rng.randi() % stock.size()]
		out.append(id)
		qty[id] = 1
	return {"stock": out, "qty": qty}

## What a smithy or an apothecary in a dangerous town keeps under the counter for adventurers who can pay:
## [[item id, how many], ...]. A smithy (from rare towns on) has a few magic weapons and armour a rarity below
## the town's best; an apothecary has stronger healing potions and a few magic potions.
static func town_extras(kind: String, magic_max: String, rng: RandomNumberGenerator, mods := {}) -> Array:
	var top := RARITIES.find(magic_max)
	var out: Array = []
	if top < RARITIES.find("rare"):
		return out
	var pool: Array = []
	var up_pool: Array = []
	for d in Data.items.values():
		if not is_magic(d) or d.has("scroll"):
			continue
		var r := RARITIES.find(str(d.get("rarity", "")))
		if r < 0:
			continue
		match kind:
			"smith":
				if str(d.get("base_kind", "")) in ["weapon", "armor", "shield"] or str(d.get("type", "")) in ["weapon", "armor", "shield", "ammunition"]:
					if r <= top - 1:
						pool.append(str(d.id))
					elif r == top and float(mods.get("rarity_up", 0.0)) > 0.0:
						up_pool.append(str(d.id))
			"alchemist":
				if str(d.get("type", "")) == "potion" and not str(d.id).ends_with("_healing") and r <= top - 1:
					pool.append(str(d.id))
	pool.sort()
	if kind == "alchemist":
		out.append(["potion_superior_healing", rng.randi_range(1, 3)])
		if top >= RARITIES.find("very_rare"):
			out.append(["potion_supreme_healing", rng.randi_range(1, 2)])
	up_pool.sort()
	for i in rng.randi_range(2, 4):
		# A dwarven smith's magic rolls one rarity higher a quarter of the time ("rarity_up").
		if not up_pool.is_empty() and rng.randf() < float(mods.get("rarity_up", 0.0)):
			out.append([up_pool.pop_at(rng.randi() % up_pool.size()), 1])
			continue
		if pool.is_empty():
			break
		out.append([pool.pop_at(rng.randi() % pool.size()), 1])
	return out

# ================================================================ treasure (DMG chapter 7)

## DMG p.136 individual treasure: [highest CR, rows]; each row [highest d100 roll, {coin: [dice, multiplier]}].
const INDIVIDUAL_TREASURE := [
	[4, [[30, {"cp": ["5d6", 1]}], [60, {"sp": ["4d6", 1]}], [70, {"ep": ["3d6", 1]}], [95, {"gp": ["3d6", 1]}], [100, {"pp": ["1d6", 1]}]]],
	[10, [[30, {"cp": ["4d6", 100], "ep": ["1d6", 10]}], [60, {"sp": ["6d6", 10], "gp": ["2d6", 10]}], [70, {"ep": ["3d6", 10], "gp": ["2d6", 10]}],
		[95, {"gp": ["4d6", 10]}], [100, {"gp": ["2d6", 10], "pp": ["3d6", 1]}]]],
	[16, [[20, {"sp": ["4d6", 100], "gp": ["1d6", 100]}], [35, {"ep": ["1d6", 100], "gp": ["1d6", 100]}], [75, {"gp": ["2d6", 100], "pp": ["1d6", 10]}],
		[100, {"gp": ["2d6", 100], "pp": ["2d6", 10]}]]],
	[999, [[15, {"ep": ["2d6", 1000], "gp": ["8d6", 100]}], [55, {"gp": ["1d6", 1000], "pp": ["1d6", 100]}], [100, {"gp": ["1d6", 1000], "pp": ["2d6", 100]}]]],
]
## Who carries a purse, as the DM sets it (state.treasure): "mindless" (the default) skips beasts, plants,
## oozes and swarms; "humanoids" only humanoids; "all" every monster; "off" no individual treasure at all.
const TREASURE_MODES := [["mindless", "Monsters carry coins (not beasts, plants, oozes or swarms)"], ["humanoids", "Only humanoids carry coins"],
	["all", "Every monster carries coins"], ["off", "No coins on bodies"]]
## Gems and art objects in a hoard by tier (DMG p.137-139, simplified): [gem ids, art ids].
const HOARD_GOODS := [[["gem_10", "gem_50"], ["art_25"]], [["gem_50", "gem_100"], ["art_250"]], [["gem_500", "gem_1000"], ["art_750", "art_2500"]]]

static func carries_treasure(c: Dictionary, mode: String) -> bool:
	if c.get("kind", "") != "monster":
		return false
	var typ := str(c.get("type", "")).to_lower()
	match mode:
		"off": return false
		"all": return true
		"humanoids": return typ.begins_with("humanoid")
	return not (typ.begins_with("beast") or typ.begins_with("plant") or typ.begins_with("ooze") or "swarm" in str(c.get("monster_id", "")).to_lower() or "swarm" in str(c.get("name", "")).to_lower())

## Coins a monster of challenge rating `cr` carries (DMG individual treasure), using the game's dice.
static func roll_individual(cr: float) -> Dictionary:
	var rows: Array = INDIVIDUAL_TREASURE[-1][1]
	for band in INDIVIDUAL_TREASURE:
		if cr <= float(band[0]):
			rows = band[1]
			break
	var r := Dice.d(100)
	var out := {}
	for row in rows:
		if r <= int(row[0]):
			for k in row[1]:
				out[k] = int(Dice.roll(str(row[1][k][0])).total) * int(row[1][k][1])
			break
	return out

## A few gems or art objects for a treasure hoard at `tier` (0: levels 1-4, 1: 5-10, 2: 11+), as gear entries.
static func roll_hoard_goods(rng: RandomNumberGenerator, tier: int) -> Array:
	var pick: Array = HOARD_GOODS[clampi(tier, 0, 2)]
	var gems := rng.randf() < 0.6
	var ids: Array = pick[0] if gems else pick[1]
	var id: String = ids[rng.randi() % ids.size()]
	var n := rng.randi_range(2, 6) if gems else rng.randi_range(1, 4)
	# The DMG's 100 gp gems are one of ten kinds, pearls among them (Identify's component).
	if id == "gem_100":
		var pearls := 0
		for i in n:
			if rng.randi() % 10 == 0:
				pearls += 1
		if pearls > 0:
			return [{"id": "pearl_100", "qty": pearls}] + ([{"id": id, "qty": n - pearls}] if n > pearls else [])
	return [{"id": id, "qty": n}]

## Split the coins of everyone in `holders` evenly, coin by coin (no changing platinum into copper): each
## gets the same share of every kind, and the odd coins left over go one each around the party.
static func split_coins(holders: Array) -> Dictionary:
	var k := holders.size()
	if k == 0:
		return {}
	var totals := {}
	for h in holders:
		var c := coins(h)
		for coin in COINS:
			totals[coin] = int(totals.get(coin, 0)) + int(c[coin])
			c[coin] = 0
	var turn := 0
	for coin in COINS:
		var n: int = totals[coin]
		for i in k:
			coins(holders[i])[coin] = n / k
		for j in n % k:
			var who: Dictionary = holders[(turn + j) % k]
			coins(who)[coin] = int(coins(who)[coin]) + 1
		turn += n % k
	return totals

# ================================================================ describing

## dm: also say what an unknown or disguised item really is (the DM's view).
static func describe(entry: Dictionary, dm := false) -> String:
	# Armory chat 8: an unknown item tells only that it is magic; a disguised one describes what it passes for.
	var real := "\n[color=#888](DM: it is really %s.)[/color]" % display_name(entry, true) if dm else ""
	if unknown(entry):
		return "[b][color=%s]%s[/color][/b]\n[color=#a59cb5]Magic item, not identified[/color]\n%s lb\nHandling it, you sense that it is something extraordinary. %s%s" % [UNKNOWN_COLOR,
			display_name(entry).replace("[", "[lb]"), _lb_txt(unit_lb(entry)), identify_hint(entry), real]
	if seen_id(entry) != str(entry.get("id", "")):
		return describe(_seen_copy(entry)) + real
	var d := def(entry)
	var col := rarity_color(entry)
	var txt := "[b][color=%s]%s[/color][/b]" % [col, display_name(entry).replace("[", "[lb]")]
	var bits: PackedStringArray = []
	if is_magic(d):
		bits.append("%s %s" % [str(d.get("rarity", "")).replace("_", " ").capitalize(), str(d.get("type", "")).replace("_", " ")])
		if needs_attunement(entry):
			var req = d.get("attune", true)
			if req is String and req.begins_with("align:"):
				bits.append("requires attunement by a %s creature" % Rules.alignment_name(req.substr(6)).to_lower())
			else:
				bits.append("requires attunement%s" % ((" by a " + str(req)) if req is String else ""))
	else:
		var w := weapon_def(entry)
		var a := armor_def(entry)
		if not w.is_empty():
			bits.append("%s %s weapon, %s %s" % [str(w.category).capitalize(), "melee" if w.melee else "ranged", str(w.damage), str(w.type)])
			if not w.get("props", []).is_empty():
				bits.append(", ".join(w.props.map(func(p): return str(p).replace("_", "-"))))
		elif not a.is_empty():
			bits.append("%s armor, AC %d%s" % [str(a.category).capitalize(), int(a.base), "" if int(a.dex_max) == 0 else (" + Dex" if int(a.dex_max) > 5 else " + Dex (max 2)")])
			if int(a.get("str", 0)) > 0: bits.append("Str %d" % int(a.str))
			if a.get("stealth_dis", false): bits.append("Stealth disadvantage")
		elif is_shield(entry):
			bits.append("+2 AC")
	txt += "\n[color=#a59cb5]%s[/color]" % " · ".join(bits) if not bits.is_empty() else ""
	var w2 := weapon_def(entry)
	if is_magic(d) and not w2.is_empty():
		txt += "\n[color=#a59cb5]%s, %s %s[/color]" % [str(w2.name), str(w2.damage), str(w2.type)]
	var a2 := armor_def(entry)
	if is_magic(d) and not a2.is_empty():
		txt += "\n[color=#a59cb5]%s armor, AC %d[/color]" % [str(a2.name), int(a2.base)]
	var bn := bundle_of(d)
	if bn > 1:
		txt += "\n%s lb and %s for %d" % [_lb_txt(float(d.get("lb", 0))), fmt_cp(unit_price(entry)), bn]
	else:
		txt += "\n%s lb · %s" % [_lb_txt(unit_lb(entry)), fmt_cp(unit_price(entry))]
	if entry.has("charges") and d.has("charges"):
		txt += " · %d / %d charges" % [int(entry.charges), int(d.charges)]
	if str(entry.get("spell", "")) != "":
		var sp := Data.spell(str(entry.spell))
		txt += "\n[color=#c8a0ff]%s (%s): %s[/color]" % [str(sp.get("name", "")), "cantrip" if int(sp.get("level", 0)) == 0 else "level %d" % int(sp.get("level", 0)), str(sp.get("summary", ""))]
	if entry.get("book", null) is Array and not entry.book.is_empty():
		var by_lv := {}
		for sid in entry.book:
			var lv := int(Data.spell(str(sid)).get("level", 1))
			if not by_lv.has(lv):
				by_lv[lv] = []
			by_lv[lv].append(str(Data.spell(str(sid)).get("name", sid)))
		var lvs: Array = by_lv.keys()
		lvs.sort()
		for lv in lvs:
			txt += "\n[color=#c8a0ff]Level %d: %s[/color]" % [int(lv), ", ".join(by_lv[lv])]
		txt += "\nA wizard can copy these into their own spellbook: 2 hours and 50 gp per spell level (PHB p.114; 2 minutes per level with an Order of Scribes wizard's Wizardly Quill). The book is kept."
	if str(d.get("desc", "")) != "":
		txt += "\n" + str(d.desc).replace("[", "[lb]")
	# Armory chat 14: a sentient item's mind, a curse once it has shown itself (or to the DM), an artifact's powers.
	var sent := CS.describe(entry)
	if sent != "":
		txt += "\n[color=#c8b0ff]%s[/color]" % sent.replace("[", "[lb]")
	if CS.cursed(entry) and (dm or entry.get("curse_seen", false)):
		var ct := CS.curse_text(entry.get("curse", null))
		txt += "\n[color=#ff9c8f]Cursed%s.[/color]" % ((": " + ct) if ct != "" else "")
	var arts := AF.describe(entry, dm)
	if arts != "":
		txt += "\n[color=#ffd166]%s[/color]" % arts.replace("[", "[lb]")
	return txt

## BBCode from describe() as plain text, for a tooltip.
static func plain(bb: String) -> String:
	var re := RegEx.new()
	re.compile("\\[/?(b|i|color[^\\]]*|font_size[^\\]]*)\\]")
	return re.sub(bb, "", true).replace("[lb]", "[")

static func _lb_txt(lb: float) -> String:
	if is_equal_approx(lb, roundf(lb)):
		return str(int(lb))
	return ("%.2f" % lb).rstrip("0").rstrip(".")

# ================================================================ weapon powers on a hit (the engine calls these)

## Extra damage a magic weapon adds to a hit, before it lands (so resistances apply): a slayer's or a Mace of
## Disruption's damage against its foes, a Sun Blade's radiance against undead, a Vicious Weapon's crit.
static func hit_extra(c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary) -> Array:
	var out: Array = []
	if atk.get("spell_attack", false):
		return out
	for d in _hit_sources(atk):
		out.append_array(_hit_extra_of(d, t, atk, res, c))
	out.append_array(CS.hit_dice(c, t, atk, res))   # armory chat 14: the Hand of Vecna's cold, an artifact's strike
	return out

## The magic items behind a weapon hit: the weapon, and the special ammunition shot from it.
static func _hit_sources(atk: Dictionary) -> Array:
	var out: Array = []
	for key in ["item", "ammo_item"]:
		var d := Data.item(str(atk.get(key, "")))
		if not d.is_empty():
			out.append(d)
	return out

static func _hit_extra_of(d: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, c := {}) -> Array:
	var out: Array = []
	var fx: Dictionary = d.get("effects", {})
	var wtype := str(atk.get("damage", [{}])[0].get("type", "slashing")) if not atk.get("damage", []).is_empty() else "slashing"
	var ttype := str(t.get("type", "")).to_lower()
	for v in fx.get("vs", []):
		if v.get("types", []).any(func(x): return ttype.begins_with(str(x))):
			var dice := str(v.dice)
			if res.get("crit", false):
				dice = Dice.add(dice, dice)
			out.append({"amount": int(Dice.roll(dice).total), "type": wtype if str(v.type) == "weapon" else str(v.type)})
	# A Mace of Smiting's +3 against constructs (its +1 is already in the attack).
	for v in fx.get("bonus_vs", []):
		if v.get("types", []).any(func(x): return ttype.begins_with(str(x))):
			out.append({"amount": int(v.get("bonus", 0)), "type": wtype})
	# Natural 20s: a Vicious Weapon's 2d6, Life Stealing's 10 necrotic, Sharpness's 4d6, the Mace of Smiting's 7 (14 on a construct).
	var nat20: bool = res.get("crit", false) and int(res.get("nat", 0)) == 20
	if str(fx.get("crit_extra", "")) != "" and nat20 and not fx.get("crit_not", []).any(func(x): return ttype.begins_with(str(x))):
		var amt := int(Dice.roll(str(fx.crit_extra)).total)
		for v in fx.get("crit_extra_vs", []):
			if v.get("types", []).any(func(x): return ttype.begins_with(str(x))):
				amt = int(v.get("amount", amt))
		out.append({"amount": amt, "type": str(fx.get("crit_type", wtype))})
	# An Oathbow: 3d6 more piercing damage against the wielder's sworn enemy.
	var ob = fx.get("oathbow", null)
	if ob is Dictionary and str(c.get("sworn", "")) == str(t.get("id", "")) and not str(t.get("id", "")) == "":
		var odice := str(ob.get("dice", "3d6"))
		if res.get("crit", false):
			odice = Dice.add(odice, odice)
		out.append({"amount": int(Dice.roll(odice).total), "type": "piercing"})
	# A Dwarven Thrower thrown: 1d8 more (2d8 against a giant).
	if atk.get("thrown", false) and str(fx.get("thrown_extra", "")) != "":
		var tdice := str(fx.thrown_extra)
		for v in fx.get("thrown_vs", []):
			if v.get("types", []).any(func(x): return ttype.begins_with(str(x))):
				tdice = str(v.dice)
		if res.get("crit", false):
			tdice = Dice.add(tdice, tdice)
		out.append({"amount": int(Dice.roll(tdice).total), "type": wtype})
	return out

## Riders after a weapon hit lands: a coat of poison (basic poison, Dagger of Venom), a Giant Slayer knocking a
## giant down, a Mace of Disruption destroying a weakened fiend or undead.
static func on_weapon_hit(eng: CombatEngine, c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary) -> void:
	if atk.get("spell_attack", false) or c.is_empty():
		return
	var wtype := str(atk.get("damage", [{}])[0].get("type", "")) if not atk.get("damage", []).is_empty() else ""
	var shot := ammo_for(c, atk) != ""
	WW.on_weapon_hit(eng, c, t, atk)   # a Helm of Brilliance's blazing weapon
	# Poison on the blade (or on three pieces of ammunition): the next hit with it (or each of three shots).
	for e in c.get("effects", []).duplicate():
		var coat = e.get("coat", null)
		if not coat is Dictionary or not eng.alive(t):
			continue
		if str(coat.get("for", "weapon")) == "ammo" and not shot:
			continue
		if str(coat.get("for", "weapon")) == "weapon" and (shot or not wtype in ["piercing", "slashing"]):
			continue
		if str(coat.get("item", "")) != "" and str(coat.item) != str(atk.get("item", "")):
			continue
		var dc := int(coat.get("dc", 10))
		if coat.get("oh", null) is Dictionary:
			eng.log_line("  %s carries %s." % [str(atk.get("name", "The weapon")), str(coat.get("what", "venom")).to_lower()])
			eng.apply_on_hit(c, t, coat.oh)
		elif not eng.saving_throw(t, "con", dc, c, {"dmg_type": "poison"}):
			eng.apply_damage(t, [{"amount": int(Dice.roll(str(coat.get("dice", "1d4"))).total), "type": "poison"}], c, {})
			if int(coat.get("poisoned", 0)) > 0 and eng.alive(t):
				eng.add_effect(t, {"name": "Poisoned (%s)" % str(e.get("name", "venom")), "cond": "poisoned", "src": c.id, "rounds": int(coat.poisoned), "tick_cid": t.id, "tick_on": "end"})
		else:
			eng.log_line("  %s shrugs off the poison." % eng.nm(t))
		# A coated blade's poison is spent by the wound. Coated ammunition is counted per shot, hit or
		# miss, in note_spent: each of the three coated pieces carries its own dose (PHB basic poison).
		if str(coat.get("for", "weapon")) != "ammo":
			coat.hits = int(coat.get("hits", 1)) - 1
			if int(coat.hits) <= 0:
				c.effects.erase(e)
		break
	for d in _hit_sources(atk):
		if not eng.alive(t):
			return
		_item_riders(eng, c, t, atk, res, d)

## Is the sword behind `atk` in the air (a Dancing Sword that has been tossed and has not come back)?
static func sword_airborne(c: Dictionary, atk: Dictionary) -> bool:
	var uid := str(atk.get("item_uid", ""))
	if uid == "" or str(atk.get("item", "")) != "dancing_sword":
		return false
	return int(find(c, uid).get("dance", 0)) > 0

## A Luck Blade's wish is cast: its charge is spent and the wish is used up (the spell was copied, nothing else).
static func spend_wish(eng: CombatEngine, c: Dictionary) -> void:
	var e := find(c, str(c.get("wish_src", "")))
	if not e.is_empty() and str(e.get("id", "")) == "moon_wishes":
		AF.wish_spent(eng, c, e)   # the Moon card's wishes (armory chat 14)
	elif not e.is_empty() and effects(e).has("wm"):
		WM.wish_spent(eng, c, e)   # an Efreeti Bottle's wishes (armory chat 13)
	elif not e.is_empty():
		e.charges = maxi(0, int(e.get("charges", 0)) - 1)
		eng.log_line("  The wish is granted (%d charge%s left in the %s)." % [int(e.charges), "" if int(e.charges) == 1 else "s", display_name(e)])
		if int(e.charges) <= 0 and bool(effects(e).get("power", {}).get("crumble", false)):
			eng.log_line("  [color=#ff9c8f]The last wish is spent: the ring loses its magic and is only a band of metal.[/color]")
			take(c, str(e.uid), 1)
		elif int(e.charges) <= 0:
			eng.log_line("  The Luck Blade has no wishes left, but it is still lucky.")
	c.erase("wish_spell")
	c.erase("wish_src")

## The damage type of an attack's first damage entry ("" when it has none).
static func wtype_of(atk: Dictionary) -> String:
	return str(atk.get("damage", [{}])[0].get("type", "")) if not atk.get("damage", []).is_empty() else ""

## What a weapon's magic lets its hits ignore: a Vorpal Sword cuts through resistance to slashing damage.
static func ignores_resist(atk: Dictionary) -> String:
	for d in _hit_sources(atk):
		if str(d.get("effects", {}).get("ignore_resist", "")) != "":
			return str(d.effects.ignore_resist)
	return ""

## Vorpal Sword on a natural 20: a creature with a head loses it. A creature that is immune to slashing, has no head
## (oozes, elementals), has legendary actions or is gargantuan takes 6d8 slashing damage instead (that is dealt here and
## the normal riders go on: returns false). Returns true when the head came off.
static func _vorpal(eng: CombatEngine, c: Dictionary, t: Dictionary, d: Dictionary) -> bool:
	var ttype := str(t.get("type", "")).to_lower()
	var immune: Array = t.get("immune", []) + eng.mod_list(t, "immune")
	var spared: bool = "slashing" in immune or ttype.begins_with("ooze") or ttype.begins_with("elemental") \
		or t.get("legendary", null) is Dictionary or not t.get("legendary_acts", []).is_empty() or str(t.get("size", "medium")) == "gargantuan"
	if spared:
		eng.log_line("  [color=#ffd166]The %s bites deep (6d8 extra slashing damage).[/color]" % str(d.name))
		eng.apply_damage(t, [{"amount": int(Dice.roll("6d8").total), "type": "slashing"}], c, {"magic": true, "ignore_resist": "slashing"})
		return false
	eng.log_line("  [color=#ffd166]Snicker-snack! The vorpal blade takes off the head of %s![/color]" % eng.nm(t))
	eng.apply_damage(t, [{"amount": int(t.hp) + int(t.get("temp_hp", 0)) + 999, "type": "slashing"}], c, {"magic": true, "ignore_resist": "slashing"})
	return true

## Hammer of Thunderbolts: a thrown hit spends a charge on a thunderclap. The target and every creature within 30 ft of
## it make a Constitution save or are stunned until the end of the wielder's next turn.
static func _thunderclap(eng: CombatEngine, c: Dictionary, t: Dictionary, atk: Dictionary, dc: int) -> void:
	var uid := str(atk.get("item_uid", ""))
	var ent := find(c, uid) if uid != "" else {}
	if ent.is_empty() or int(ent.get("charges", 0)) <= 0:
		return
	ent.charges = int(ent.charges) - 1
	eng.log_line("  [color=#9fd8ff]The hammer booms: a thunderclap rolls out (%d charge%s left).[/color]" % [int(ent.charges), "" if int(ent.charges) == 1 else "s"])
	eng.fx("burst", t.pos, t.pos, "#9fd8ff", [], "lightning")
	for o in eng.all_combatants():
		if not eng.alive(o) or not o.has("pos") or int(o.hp) <= 0 or eng.dist(t, o) > 30:
			continue
		if eng.saving_throw(o, "con", dc, c, {"magic": true, "cond": "stunned", "dmg_type": "thunder"}):
			continue
		eng.add_effect(o, {"name": "Stunned (Hammer of Thunderbolts)", "cond": "stunned", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
		eng.log_line("  %s is stunned by the thunderclap." % eng.nm(o))

## What one magic item (the weapon, or the ammunition shot from it) does to a creature it has just hit.
static func _item_riders(eng: CombatEngine, c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary, d: Dictionary) -> void:
	var fx: Dictionary = d.get("effects", {})
	var ttype := str(t.get("type", "")).to_lower()
	var nat20: bool = res.get("crit", false) and int(res.get("nat", 0)) == 20
	# Armory chat 10: a staff's hit power (Power Strike, Striking, Withering, Thunder and Lightning).
	if fx.get("ws_hit", null) is Dictionary:
		WS.on_hit(eng, c, t, atk, res, d)
		if not eng.alive(t):
			return
	# Sword of Life Stealing: a 20 against a living creature leaves the wielder with 10 temporary hit points.
	if int(fx.get("crit_heal", 0)) > 0 and nat20 and not fx.get("crit_not", []).any(func(x): return ttype.begins_with(str(x))):
		eng.grant_temp_hp(c, int(fx.crit_heal), str(d.name))
	# Vorpal Sword: a natural 20 against a creature with a head takes it off (or 6d8 more when it can't be beheaded).
	if fx.get("vorpal", false) and nat20 and wtype_of(atk) == "slashing":
		if _vorpal(eng, c, t, d):
			return
	# Nine Lives Stealer: a 20 against a creature under 100 hit points that isn't a construct or undead is slain
	# unless a DC 15 Constitution save holds; each death costs a charge.
	var nl = fx.get("nine_lives", null)
	if nl is Dictionary and nat20 and not ttype.begins_with("construct") and not ttype.begins_with("undead") and int(t.hp) < int(nl.get("hp", 100)):
		var uid := str(atk.get("item_uid", ""))
		var ent := find(c, uid) if uid != "" else {}
		if not ent.is_empty() and int(ent.get("charges", 0)) > 0:
			if eng.saving_throw(t, "con", int(nl.get("dc", 15)), c, {"magic": true}):
				eng.log_line("  %s clings to life as the sword tears at it." % eng.nm(t))
			else:
				eng.log_line("  [color=#ffd166]The %s tears the life from %s![/color]" % [str(d.name), eng.nm(t)])
				ent.charges = int(ent.charges) - 1
				eng.apply_damage(t, [{"amount": int(t.hp) + int(t.get("temp_hp", 0)) + 999, "type": "necrotic"}], c, {"magic": true, "ignore_resist": "necrotic"})
				return
	# Hammer of Thunderbolts at full power (Belt of Giant Strength + Gauntlets of Ogre Power worn): a 20 against a
	# giant must make a DC 17 Constitution save or die, and a thrown hit can spend a charge for a thunderclap.
	var gb = fx.get("giants_bane", null)
	if gb is Dictionary and c.get("tags", {}).has("giants_bane"):
		if nat20 and ttype.begins_with("giant") and eng.alive(t):
			if eng.saving_throw(t, "con", int(gb.get("dc", 17)), c, {"magic": true}):
				eng.log_line("  %s staggers but stays on its feet." % eng.nm(t))
			else:
				eng.log_line("  [color=#ffd166]Giant's Bane! %s falls dead.[/color]" % eng.nm(t))
				eng.apply_damage(t, [{"amount": int(t.hp) + int(t.get("temp_hp", 0)) + 999, "type": "bludgeoning"}], c, {"magic": true, "ignore_resist": "bludgeoning"})
				return
		if atk.get("thrown", false):
			_thunderclap(eng, c, t, atk, int(gb.get("dc", 17)))
	# Mace of Smiting: a construct left with 25 hit points or fewer after a 20 is destroyed.
	var sm = fx.get("smash_construct", null)
	if sm is Dictionary and nat20 and ttype.begins_with("construct") and int(t.hp) <= int(sm.get("hp", 25)):
		eng.log_line("  [color=#ffd166]%s shatters under the mace![/color]" % eng.nm(t))
		eng.apply_damage(t, [{"amount": int(t.hp) + int(t.get("temp_hp", 0)) + 999, "type": "bludgeoning"}], c, {"magic": true, "ignore_resist": "bludgeoning"})
		return
	# Sword of Wounding: once a turn a hit wounds; each wound costs 1d4 necrotic at the start of the creature's turns
	# until a DC 15 Constitution save at the end of one of them closes them all.
	var wd = fx.get("wound", null)
	if wd is Dictionary and not ttype.begins_with("construct") and not ttype.begins_with("undead") and eng._once_per_turn_free(c, "sword_wound"):
		eng._use_once_per_turn(c, "sword_wound")
		var old: Dictionary = {}
		for e in t.effects:
			if str(e.get("tag", "")) == "wounded" and str(e.get("src", "")) == str(c.id):
				old = e
		var n := int(old.get("wounds", 0)) + 1
		var tick := {"dice": "%dd4" % n, "type": "necrotic", "when": "start"}
		if old.is_empty():
			eng.add_effect(t, {"name": "Wounded (%s)" % str(d.name), "tag": "wounded", "wounds": 1, "src": c.id, "rounds": 100, "tick_cid": "none", "dc": int(wd.get("dc", 15)),
				"tick_damage": tick, "save_ends": {"ability": "con", "dc": int(wd.get("dc", 15))}})
		else:
			old.wounds = n
			old.tick_damage = tick
		eng.log_line("  %s is wounded (%d): %s necrotic damage at the start of each of their turns." % [eng.nm(t), n, tick.dice])
	# Walloping Ammunition: a DC 10 Strength save or prone.
	var wl = fx.get("wallop", null)
	if wl is Dictionary and not eng.has_cond(t, "prone") and str(t.get("size", "medium")) != "gargantuan":
		if not eng.saving_throw(t, "str", int(wl.get("dc", 10)), c, {"cond": "prone", "magic": true}):
			eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
			eng.log_line("  The shot wallops %s onto their back!" % eng.nm(t))
	# An Arrow of Slaying: its quarry makes a DC 17 Constitution save, or takes 6d10 more (half on a save).
	var sl = fx.get("slay", null)
	if sl is Dictionary and sl.get("types", []).any(func(x): return ttype.begins_with(str(x))) and eng.alive(t):
		var sdice := str(sl.get("dice", "6d10"))
		if res.get("crit", false):
			sdice = Dice.add(sdice, sdice)
		var sdmg := int(Dice.roll(sdice).total)
		var saved: bool = eng.saving_throw(t, "con", int(sl.get("dc", 17)), c, {"dmg_type": "piercing", "magic": true})
		eng.log_line("  [color=#ffd166]The %s finds its mark![/color]" % str(d.name))
		eng.apply_damage(t, [{"amount": eng.save_dmg(t, "con", saved, sdmg), "type": "piercing"}], c, {"magic": true})
		if not eng.alive(t):
			return
	var sp = fx.get("slayer_prone", null)
	if sp is Dictionary and sp.get("types", []).any(func(x): return ttype.begins_with(str(x))) and not eng.has_cond(t, "prone"):
		if not eng.saving_throw(t, "str", int(sp.get("dc", 15)), c, {"cond": "prone"}):
			eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 9999, "tick_cid": "none"})
			eng.log_line("  The %s knocks %s flat!" % [str(d.name), eng.nm(t)])
	var dis = fx.get("disrupt", null)
	if dis is Dictionary and dis.get("types", []).any(func(x): return ttype.begins_with(str(x))) and int(t.hp) <= int(dis.get("hp", 25)):
		if not eng.saving_throw(t, "wis", int(dis.get("dc", 15)), c, {"magic": true}):
			eng.log_line("  [color=#ffd166]%s is destroyed by the mace's holy light![/color]" % eng.nm(t))
			eng.apply_damage(t, [{"amount": int(t.hp) + int(t.get("temp_hp", 0)) + 999, "type": "radiant"}], c, {"magic": true, "ignore_resist": "radiant"})

## Artificer levels and the infusions the sheet has chosen (its "infusions" list), for `h` and its sheet.
static func _artificer_level(h: Dictionary, sheet: Dictionary) -> int:
	if h.get("class_levels", null) is Dictionary and h.class_levels.has("artificer"):
		return int(h.class_levels.artificer)
	for c in sheet.get("classes", []):
		if str(c.get("id", "")) == "artificer":
			return int(c.get("level", 0))
	return 0

## How many items an artificer can keep infused (Tasha's: 2 at 2nd level, 3 at 6th, 4 at 10th...).
static func infusion_limit(level: int) -> int:
	return Progression.table_count(Progression.INFUSIONS_ACTIVE, level)

static func infused(h: Dictionary) -> Array:
	return list(h).filter(func(e): return str(e.get("infused", "")) != "")

## Armor Modifications (Armorer 9th): the infusion on part `part` ("weapon") of the armor `h` wears ("" if none).
static func armor_part(h: Dictionary, part: String) -> String:
	for e in list(h):
		if e.get("eq", false) and not armor_def(e).is_empty() and e.get("parts", null) is Dictionary:
			return str(e.parts.get(part, ""))
	return ""

## Infusions sitting on parts of worn or carried arcane armor (Armor Modifications).
static func part_infusions(h: Dictionary) -> Array:
	var out: Array = []
	for e in list(h):
		if e.get("parts", null) is Dictionary:
			for k in e.parts:
				if str(e.parts[k]) != "":
					out.append(str(e.parts[k]))
	return out

## Armor Modifications: an Armorer of 9th level or higher (a combatant's features, or a sheet's classes).
static func armorer_mods(h: Dictionary, sheet: Dictionary) -> bool:
	if h.get("features", null) is Dictionary:
		return h.features.has("armor_modifications")
	for c in sheet.get("classes", []):
		if str(c.get("id", "")) == "artificer" and str(c.get("subclass", "")) == "armorer" and int(c.get("level", 0)) >= 9:
			return true
	return false

## Infusions in use (items plus armor parts), and how many the artificer may keep (two more for armor parts).
static func infusions_in_use(h: Dictionary) -> int:
	return infused(h).size() + part_infusions(h).size()

static func infusion_cap(h: Dictionary, sheet: Dictionary) -> int:
	return infusion_limit(_artificer_level(h, sheet)) + (2 if armorer_mods(h, sheet) else 0)

## Which entries infusion `inf` can go on: Enhanced Weapon on a mundane weapon, Repeating Shot on one that
## shoots ammunition, Enhanced Defense on mundane armor or a shield, Enhanced Arcane Focus on a rod, staff or wand.
static func infusion_fits(inf: String, e: Dictionary) -> bool:
	if e.is_empty() or is_magic(def(e)) or str(e.get("in", "")) != "":
		return false
	match inf:
		"enhanced_weapon", "radiant_weapon":
			return not weapon_def(e).is_empty()
		"repeating_shot":
			return "ammunition" in weapon_def(e).get("props", [])
		"returning_weapon":
			return "thrown" in weapon_def(e).get("props", [])
		"enhanced_defense":
			return not armor_def(e).is_empty() or is_shield(e)
		"mind_sharpener":
			return not armor_def(e).is_empty() or str(e.get("id", "")) == "robes"
		"enhanced_arcane_focus":
			var id := str(e.get("id", ""))
			return str(def(e).get("cat", "")) == "focus" and (id.ends_with("_rod") or id.ends_with("_staff") or id.ends_with("_wand"))
	return false

## Infuse an item, or end an infusion (Tasha's Cauldron, artificer). op: {"infusion", "uid"} to infuse that
## entry; {"infusion": "replicate_magic_item", "item": magic item id} to create the item; {"infusion": "", "uid"}
## to end an infusion (a replicated item vanishes). Outside combat only. Returns "" or why not.
static func infuse(h: Dictionary, sheet: Dictionary, op: Dictionary, in_combat: bool) -> String:
	var lv := _artificer_level(h, sheet)
	var inf := str(op.get("infusion", ""))
	if lv < 2:
		return "Only an artificer of 2nd level or higher can infuse items."
	if in_combat:
		return "Infusing an item is done between fights."
	if inf == "" and str(op.get("part", "")) != "":
		var pe := find(h, str(op.get("uid", "")))
		if pe.is_empty() or not pe.get("parts", null) is Dictionary or str(pe.parts.get(str(op.part), "")) == "":
			return "That part of the armor isn't infused."
		pe.parts.erase(str(op.part))
		if pe.parts.is_empty():
			pe.erase("parts")
		return ""
	if inf == "":
		var e := find(h, str(op.get("uid", "")))
		if e.is_empty() or str(e.get("infused", "")) == "":
			return "That item isn't infused."
		if str(e.infused) == "replicate_magic_item":
			take(h, str(e.uid))
		else:
			if str(e.infused) == "mind_sharpener":
				e.erase("charges")
			e.erase("infused")
		return ""
	if not inf in sheet.get("infusions", []):
		return "You don't know the %s infusion." % Data.pretty(inf)
	if lv < int(INFUSION_LEVEL.get(inf, 2)):
		return "%s needs artificer level %d." % [Data.pretty(inf), int(INFUSION_LEVEL[inf])]
	if infused(h).any(func(o): return str(o.infused) == inf) or inf in part_infusions(h):
		return "%s is already on another item." % Data.pretty(inf)
	# Armor Modifications: the arcane armor's special weapon takes an infusion of its own, using the two extra slots
	# first (the other infusions can't use those).
	if str(op.get("part", "")) == "weapon":
		if not armorer_mods(h, sheet):
			return "Only an Armorer of 9th level can infuse a part of the armor."
		var arm := find(h, str(op.get("uid", "")))
		if arm.is_empty() or armor_def(arm).is_empty() or not arm.get("eq", false):
			return "Infuse the armor you are wearing."
		if not inf in PART_INFUSIONS:
			return "%s can't go on the armor's weapon." % Data.pretty(inf)
		if infusions_in_use(h) >= infusion_cap(h, sheet):
			return "You can keep only %d infusions going at a time. End an infusion first." % infusion_cap(h, sheet)
		var pp: Dictionary = arm.get("parts", {})
		pp["weapon"] = inf
		arm.parts = pp
		return ""
	if infused(h).size() + maxi(0, part_infusions(h).size() - (2 if armorer_mods(h, sheet) else 0)) >= infusion_limit(lv):
		return "You can keep only %d items infused at a time. End an infusion first." % infusion_limit(lv)
	if inf == "replicate_magic_item":
		var item := str(op.get("item", ""))
		if not REPLICABLE.has(item) or Data.item(item).is_empty():
			return "That isn't something you can replicate."
		if lv < int(REPLICABLE[item]):
			return "Replicating a %s takes artificer level %d." % [str(Data.item(item).name), int(REPLICABLE[item])]
		if list(h).any(func(o): return str(o.get("infused", "")) == "replicate_magic_item" and str(o.id) == item):
			return "You already have a replicated %s." % str(Data.item(item).name)
		var made := add(h, item, 1)
		made.infused = "replicate_magic_item"
		return ""
	if infused(h).any(func(o): return str(o.infused) == inf):
		return "%s is already on another item." % Data.pretty(inf)
	var t := find(h, str(op.get("uid", "")))
	if not infusion_fits(inf, t):
		return "%s can't go on that." % Data.pretty(inf)
	# A stack gives up one item to be infused (it no longer stacks with the rest).
	if int(t.get("qty", 1)) > 1:
		var one := take(h, str(t.uid), 1)
		one.uid = _new_uid(h)
		one.qty = 1
		list(h).append(one)
		t = one
	t.infused = inf
	if inf == "mind_sharpener":
		t.charges = SHARPENER_CHARGES
	return ""

## Why `sheet`'s wizard can't copy scroll `e` (or spell `sid` out of found spellbook `e`) into the spellbook ("" if
## they can). PHB p.114: a spell of a level you have slots for, 2 hours and 50 gp per level, so not during a fight;
## it must be a wizard spell.
static func copy_problem(sheet: Dictionary, h: Dictionary, e: Dictionary, in_combat: bool, sid := "") -> String:
	if not e.is_empty() and e.get("book", null) is Array:
		if not sid in e.book:
			return "That spell isn't in the book."
	elif e.is_empty() or not def(e).has("scroll") or str(e.get("spell", "")) == "":
		return "That isn't a spell scroll."
	else:
		sid = str(e.spell)
	var wiz := {}
	for c in sheet.get("classes", []):
		if str(c.get("id", "")) == "wizard":
			wiz = c
	if wiz.is_empty():
		return "Only a wizard keeps a spellbook to copy spells into."
	if in_combat:
		return "Copying a spell takes hours: not during a fight."
	var rb := WW.reading_block(h)
	if rb != "":
		return rb
	var sp := Data.spell(sid)
	var lv := int(sp.get("level", 0))
	if lv <= 0:
		return "Cantrips aren't written in a spellbook."
	if not "wizard" in sp.get("classes", []):
		return "%s isn't a wizard spell." % str(sp.get("name", ""))
	if lv > Rules.max_spell_level_for(wiz):
		return "A level %d spell is beyond your wizard level: it can be copied once you can prepare level %d wizard spells." % [lv, lv]
	if sid in Rules.wizard_spellbook(sheet):
		return "%s is already in your spellbook." % str(sp.get("name", ""))
	if wealth_cp(coins(h)) < copy_cost({"spell": sid}, sheet):
		return "Copying it takes %s of rare inks and you don't have that much." % fmt_cp(copy_cost({"spell": sid}, sheet))
	return ""

# ================================================================ found spellbooks
# A "spellbook" item entry can hold spells (entry.book: spell ids, entry.owner: whose it was). PHB p.114: a
# wizard copies a spell from another wizard's book in 2 hours and 50 gp per level, with no check (the DMG's
# Arcana check is for scrolls), and the book is kept. Books come from the DM; a slain spellcaster carries its
# own only when the DM ticks "Spellcasters carry spellbooks" (state.loot_spellbooks, off by default: not a
# 5e rule).

const BOOK_MAX := 80

## `arr` as a clean list of wizard spells of 1st level or higher, each once.
static func clean_book(arr) -> Array:
	var out: Array = []
	if not arr is Array:
		return out
	for sid in arr:
		var sp := Data.spell(str(sid))
		if sp.is_empty() or int(sp.get("level", 0)) <= 0 or not "wizard" in sp.get("classes", []) or str(sid) in out:
			continue
		out.append(str(sid))
		if out.size() >= BOOK_MAX:
			break
	return out

## A random book of `n` wizard spells of level 1 to `max_level`.
static func random_book(rng: RandomNumberGenerator, max_level: int, n: int) -> Array:
	var pool: Array = Data.spells.values().filter(func(s): return int(s.get("level", 0)) >= 1 and int(s.get("level", 0)) <= clampi(max_level, 1, 9) \
		and "wizard" in s.get("classes", []))
	pool.sort_custom(func(a, b): return str(a.id) < str(b.id))
	var out: Array = []
	while out.size() < clampi(n, 1, 40) and not pool.is_empty():
		var i := rng.randi() % pool.size()
		out.append(str(pool[i].id))
		pool.remove_at(i)
	return out

## The spellbook a slain monster carries: the wizard spells it casts with Intelligence spell slots (a mage, an
## archmage). Empty for any other creature.
## Chance a slain spellcaster carries a scroll of one of its own spells.
const CASTER_SCROLL_CHANCE := 0.35

## The scroll a slain monster spellcaster carries ({} most of the time): one of the spells it casts that fits
## on a scroll (cantrip to 5th level), decided by the creature itself so searching twice changes nothing.
static func caster_scroll(c: Dictionary) -> Dictionary:
	if str(c.get("kind", "")) != "monster":
		return {}
	var pool: Array = []
	for e in c.get("casting", []):
		if not e is Dictionary:
			continue
		for sid in e.get("spells", []):
			if is_scroll_spell(Data.spell(str(sid))) and not str(sid) in pool:
				pool.append(str(sid))
	if pool.is_empty():
		return {}
	pool.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([str(c.get("id", "")), str(c.get("name", "")), "scroll"])
	if rng.randf() >= CASTER_SCROLL_CHANCE:
		return {}
	var sid: String = pool[rng.randi() % pool.size()]
	return {"id": scroll_id_for(sid), "qty": 1, "spell": sid}

static func monster_book(c: Dictionary) -> Array:
	if str(c.get("kind", "")) != "monster":
		return []
	for e in c.get("casting", []):
		if str(e.get("ability", "")) == "int" and int(e.get("max_level", 0)) > 0:
			return clean_book(e.get("spells", []))
	return []

## 50 gp per spell level (PHB p.114). A wizard's School Savant halves it for spells of their own school.
static func copy_cost(e: Dictionary, sheet: Dictionary = {}) -> int:
	var cp := 5000 * int(Data.spell(str(e.get("spell", ""))).get("level", 1))
	return cp / 2 if savant_halves(sheet, str(e.get("spell", ""))) else cp

## How long copying spell `spell_id` into `sheet`'s spellbook takes, in rounds of game time: 2 hours per spell
## level (PHB p.114), halved by School Savant, or 2 minutes per level with the Wizardly Quill (Order of Scribes).
static func copy_rounds(sheet: Dictionary, spell_id: String) -> int:
	var lv := maxi(1, int(Data.spell(spell_id).get("level", 1)))
	if Crafting.has_wizardly_quill(sheet):
		return 2 * lv * GameCalendar.MINUTE
	return (1 if savant_halves(sheet, spell_id) else 2) * lv * GameCalendar.HOUR

## "6 hours", "1 hour", "4 minutes".
static func copy_time_text(rounds: int) -> String:
	if rounds < GameCalendar.HOUR:
		var m := maxi(1, rounds / GameCalendar.MINUTE)
		return "%d minute%s" % [m, "" if m == 1 else "s"]
	var h := rounds / GameCalendar.HOUR
	return "%d hour%s" % [h, "" if h == 1 else "s"]

## The time and gold of copying `spell_id`, for a button: "2 hours, 50 gp".
static func copy_label(sheet: Dictionary, spell_id: String) -> String:
	return "%s, %s" % [copy_time_text(copy_rounds(sheet, spell_id)), fmt_cp(copy_cost({"spell": spell_id}, sheet))]

## School Savant (2nd level wizard): the gold and time to copy a spell of the wizard's school are halved.
static func savant_halves(sheet: Dictionary, spell_id: String) -> bool:
	var school := str(Data.spell(spell_id).get("school", ""))
	if school == "":
		return false
	# A combatant carries class_levels + subclasses; a sheet carries a classes list.
	if int(sheet.get("class_levels", {}).get("wizard", 0)) >= 2 and str(sheet.get("subclasses", {}).get("wizard", "")) == school:
		return true
	for c in sheet.get("classes", []):
		if str(c.get("id", "")) == "wizard" and int(c.get("level", 0)) >= 2 and str(c.get("subclass", "")) == school:
			return true
	return false

static func _arcana_bonus(h: Dictionary, sheet: Dictionary) -> int:
	if h.get("skills", null) is Dictionary and h.skills.has("arcana"):
		return int(h.skills.arcana)
	return int(Rules.derive(sheet).skills.get("arcana", 0))

## Copy scroll `e`'s spell (or spell `book_sid` from found spellbook `e`) into `sheet`'s spellbook: pay the ink (from `h`, the sheet or its token), spend the
## hours, and make the DMG's Intelligence (Arcana) check, DC 10 + the spell's level (DMG p.200). Win or lose,
## the scroll is used up. Returns {"ok", "text"}.
static func copy_spell(sheet: Dictionary, h: Dictionary, e: Dictionary, arcana: int, book_sid := "") -> Dictionary:
	var from_book: bool = e.get("book", null) is Array
	var sid := book_sid if from_book else str(e.spell)
	var sp := Data.spell(sid)
	var lv := int(sp.get("level", 1))
	var cost := copy_cost({"spell": sid}, sheet)
	pay(h, cost)
	# The Wizardly Quill (Order of Scribes) copies in 2 minutes per spell level instead of 2 hours.
	var head := "%s%s and %s of inks later" % [copy_time_text(copy_rounds(sheet, sid)),
		" with the Wizardly Quill" if Crafting.has_wizardly_quill(sheet) else "", fmt_cp(cost)]
	if from_book:
		# Copying from another wizard's book needs no check, and the book is kept (PHB p.114).
		_book_append(sheet, sid)
		return {"ok": true, "text": "%s, %s is copied out of the %s into the spellbook." % [head, str(sp.get("name", sid)), display_name(e).to_lower() if str(e.get("owner", "")) == "" else display_name(e)]}
	take(h, str(e.uid), 1)
	var r: Dictionary = Dice.roll_d20(0)
	var total := int(r.roll) + arcana
	var dc := 10 + lv
	if total < dc:
		return {"ok": false, "text": "%s, the copy of %s won't hold (Arcana %d vs DC %d): the scroll is spent." % [head, str(sp.get("name", sid)), total, dc]}
	_book_append(sheet, sid)
	return {"ok": true, "text": "%s, %s is written into the spellbook (Arcana %d vs DC %d). The scroll crumbles." % [head, str(sp.get("name", sid)), total, dc]}

## A copied spell goes into the sheet's spellbook, on top of the two free ones per wizard level (Rules.spellbook_cap).
static func _book_append(sheet: Dictionary, sid: String) -> void:
	sheet.book_extra = Rules.spellbook_extra(sheet) + 1
	if not sheet.has("spellbook"):
		sheet.spellbook = Rules.wizard_spellbook(sheet)
	sheet.spellbook.append(sid)

## Levels of spells a Ring of Spell Storing holds now.
static func stored_levels(e: Dictionary) -> int:
	var n := 0
	for st in e.get("stored", []):
		n += int(st.get("level", 1))
	return n

## Spells `c` (a combatant in play) could cast into ring `e` now: [[spell id, slot level], ...], each at the
## lowest slot it has free that still fits in the ring.
static func storable(c: Dictionary, e: Dictionary) -> Array:
	var out: Array = []
	var room := int(effects(e).get("store", 0)) - stored_levels(e)
	var used: Array = c.get("slots_used", [])
	var mx: Array = c.get("slots_max", [])
	var seen := {}
	for ce in c.get("casting", []):
		for sid in ce.get("spells", []):
			var sp := Data.spell(str(sid))
			var lv := int(sp.get("level", 0))
			if lv <= 0 or seen.has(sid) or not sp.get("combat", null) is Dictionary:
				continue
			for L in range(lv, mini(room, mx.size()) + 1):
				if L - 1 < used.size() and int(used[L - 1]) < int(mx[L - 1]):
					out.append([str(sid), L])
					seen[sid] = true
					break
	return out

## Cast spell `sid` at slot level `level` into Ring of Spell Storing `uid` (DMG p.192): the caster spends the
## slot; the ring remembers the spell, its level and the caster's save DC and attack bonus. Up to 5 levels.
static func store_spell(c: Dictionary, uid: String, sid: String, level: int, in_combat: bool) -> String:
	var e := find(c, uid)
	if e.is_empty() or int(effects(e).get("store", 0)) <= 0:
		return "That isn't a ring that stores spells."
	if in_combat:
		return "Store spells in the ring between fights."
	if not e.get("eq", false):
		return "Put the ring on first."
	var sp := Data.spell(sid)
	var entry := {}
	for ce in c.get("casting", []):
		if sid in ce.get("spells", []):
			entry = ce
	if sp.is_empty() or entry.is_empty() or not c.has("slots_used"):
		return "You don't have that spell ready."
	level = maxi(level, int(sp.get("level", 1)))
	if level < 1 or stored_levels(e) + level > int(effects(e).store):
		return "The ring can only hold %d more level%s of spells." % [int(effects(e).store) - stored_levels(e), "" if int(effects(e).store) - stored_levels(e) == 1 else "s"]
	var used: Array = c.slots_used
	var mx: Array = c.get("slots_max", [])
	if level - 1 >= mx.size() or int(used[level - 1]) >= int(mx[level - 1]):
		return "No level %d spell slot left." % level
	used[level - 1] = int(used[level - 1]) + 1
	var stored: Array = e.get("stored", [])
	stored.append({"spell": sid, "level": level, "dc": int(entry.get("dc", 13)), "attack": int(entry.get("attack", 5)), "by": str(c.get("name", ""))})
	e.stored = stored
	return ""

## Wipe off whatever coat of poison is on `c`'s weapon (a new one replaces it).
static func remove_coat(c: Dictionary) -> void:
	for e in c.get("effects", []).duplicate():
		if e.get("coat", null) is Dictionary:
			c.effects.erase(e)

## The attack as it lands right now: Oil of Sharpness on the weapon (+3, magical) or a Potion of Hill Giant
## Strength (Strength 21 for Strength attacks). Returns `atk` itself when nothing applies.
static func boost_attack(c: Dictionary, atk: Dictionary) -> Dictionary:
	if atk.get("spell_attack", false) or c.get("effects", []).is_empty():
		return atk
	var out := atk
	for e in c.effects:
		var sharp := int(e.get("sharp", 0))
		if sharp > 0 and str(e.get("sharp_weapon", "")) == str(atk.get("weapon", "")) and str(atk.get("weapon", "")) != "":
			var add := maxi(0, sharp - int(atk.get("wb", 0)))
			out = out.duplicate(true)
			out.to_hit = int(out.to_hit) + add
			if not out.get("damage", []).is_empty():
				out.damage[0].dice = bump_dice(str(out.damage[0].dice), add)
			out.magic = true
		var ss := int(e.get("set_str", 0))
		if ss > 0 and str(atk.get("ability", "")) == "str":
			var add2 := maxi(0, Rules.mod(ss) - int(c.get("mods", {}).get("str", 0)))
			if add2 > 0:
				out = out.duplicate(true)
				out.to_hit = int(out.to_hit) + add2
				if not out.get("damage", []).is_empty():
					out.damage[0].dice = bump_dice(str(out.damage[0].dice), add2)
	return out

# ================================================================ ammunition (PHB p.146-147)

## The ammunition a PC's attack shoots ("arrows", "crossbow_bolts"...), or "" when it needs none. Monsters
## (no inventory) don't count arrows.
static func ammo_for(c: Dictionary, atk: Dictionary) -> String:
	if c.get("kind", "") != "pc" or not c.get("inventory", null) is Array:
		return ""
	if atk.get("thrown", false) or atk.get("held_obj", false) or atk.get("no_ammo", false):
		return ""
	var w := Data.item(str(atk.get("weapon", "")))
	if not "ammunition" in w.get("props", []):
		return ""
	return str(w.get("ammo", ""))

## Pieces of special ammunition (magic, silvered) of kind `ammo` that `c` carries outside containers.
static func special_ammo(c: Dictionary, ammo: String) -> Array:
	return list(c).filter(func(e): return str(e.get("base", "")) == ammo and str(e.get("in", "")) == "" and int(e.get("qty", 0)) > 0)

## The attack shooting special ammunition entry `e`: its bonus, magic and silver added to `atk`.
static func ammo_attack(atk: Dictionary, e: Dictionary) -> Dictionary:
	var a: Dictionary = atk.duplicate(true)
	var fx := effects(e)
	a.ammo_item = str(def(e).get("id", ""))   # its riders (slaying, walloping) run on a hit (hit_extra / on_weapon_hit)
	var b := int(fx.get("bonus", 0))
	if b != 0:
		a.to_hit = int(a.get("to_hit", 0)) + b
		if not a.get("damage", []).is_empty():
			a.damage[0].dice = bump_dice(str(a.damage[0].dice), b)
	if b > 0 or is_magic(def(e)):
		a.magic = true
	if fx.get("silver", false):
		a.silver = true
	a.name = "%s · %s" % [str(atk.name), display_name(e)]
	return a

## A dice expression with `b` added to its flat modifier ("1d6+4" + 1 = "1d6+5").
static func bump_dice(dice: String, b: int) -> String:
	if b == 0:
		return dice
	var re := RegEx.create_from_string("^(.*\\d+d\\d+)([+-]\\d+)$")
	var m := re.search(dice)
	if m == null:
		return Dice.add(dice, str(b))
	var n := int(m.get_string(2)) + b
	return m.get_string(1) + ("" if n == 0 else ("+%d" % n if n > 0 else str(n)))

## Attack actions built for an ammunition weapon: the plain shot (counting what's left, disabled with none)
## and one per kind of special ammunition carried. `a` is the engine's action for the weapon.
static func ammo_actions(eng: CombatEngine, c: Dictionary, a: Dictionary) -> Array:
	var ammo := ammo_for(c, a.get("atk", {}))
	if ammo == "":
		return [a]
	var out: Array = []
	var n := count(c, ammo)
	var nm := str(Data.item(ammo).get("name", ammo)).to_lower()
	a.ammo = ammo
	a.name = "%s (%d)" % [str(a.name), n]
	a.desc = "%s Uses one of your %s (%d left)." % [str(a.desc), nm, n]
	if n <= 0 and a.enabled:
		a.enabled = false
		a.reason = "No %s" % nm
	out.append(a)
	for e in special_ammo(c, ammo):
		var atk2 := ammo_attack(a.atk, e)
		var v := eng._act(str(a.id) + "@" + str(e.uid), "%s (%d)" % [str(atk2.name), int(e.qty)], "weapon", str(a.cost), "enemy", int(a.range), eng._weapon_desc(atk2), {"atk": atk2, "cat": "attack", "ammo": ammo, "ammo_uid": str(e.uid)})
		if not a.enabled and str(a.reason) != "No %s" % nm:
			v.enabled = false
			v.reason = a.reason
		out.append(v)
	return out

## Spend the shot for weapon action `a` (before the attack roll). Returns the loose piece used ({} if the
## attack needs no ammunition), or {"none": true} when there's nothing left to shoot.
static func spend_ammo(c: Dictionary, a: Dictionary) -> Dictionary:
	var ammo := str(a.get("ammo", ""))
	if ammo == "":
		return {}
	var uid := str(a.get("ammo_uid", ""))
	if uid != "":
		var got := take(c, uid, 1)
		return got if not got.is_empty() else {"none": true}
	for e in list(c):
		if str(e.get("id", "")) == ammo and str(e.get("base", "")) == "" and (str(e.get("in", "")) == "" or WT.in_quiver(c, e)):
			return take(c, str(e.uid), 1)
	return {"none": true}

## One coated piece of ammunition has left the bow: its dose went with it, whether it hit or missed.
static func _spend_ammo_coat(c: Dictionary) -> void:
	for e in c.get("effects", []).duplicate():
		var coat = e.get("coat", null)
		if coat is Dictionary and str(coat.get("for", "")) == "ammo":
			coat.hits = int(coat.get("hits", 3)) - 1
			if int(coat.hits) <= 0:
				c.effects.erase(e)
			return

## Note a piece shot in a fight, to be gathered up afterwards. A magic piece that hits loses its magic
## (DMG p.150); silvered ones stay silvered.
static func note_spent(c: Dictionary, piece: Dictionary, hit: bool) -> void:
	if piece.is_empty() or piece.get("none", false):
		return
	_spend_ammo_coat(c)
	var p := {"id": str(piece.id), "qty": 1}
	var pfx := effects(piece)
	# Walloping Ammunition is destroyed by the hit it makes.
	if hit and pfx.get("spent_on_hit", false):
		return
	if str(piece.get("base", "")) != "":
		p.base = str(piece.base)
		if pfx.get("unbreakable", false):
			p.all = true   # an Unbreakable Arrow keeps its magic and every one can be gathered up
		elif hit and is_magic(def(piece)):
			p = {"id": str(piece.base), "qty": 1}
	var spent: Array = c.get("ammo_spent", [])
	for s in spent:
		if str(s.id) == str(p.id) and str(s.get("base", "")) == str(p.get("base", "")) and bool(s.get("all", false)) == bool(p.get("all", false)):
			s.qty = int(s.qty) + 1
			c.ammo_spent = spent
			return
	spent.append(p)
	c.ammo_spent = spent

## End of a fight: half the ammunition each PC shot can be gathered up (rounded down, PHB p.146), and weapons
## they threw that still lie on the map go back to their throwers (in hand if a hand is free). Logs who has what.
static func combat_over(eng: CombatEngine) -> void:
	MapObjects.gather_thrown(eng)   # thrown daggers and javelins are picked up again once the fight is over
	for c in eng.all_combatants():
		var spent: Array = c.get("ammo_spent", [])
		c.erase("ammo_spent")
		var back: Array = []
		for s in spent:
			var n := int(s.qty) if s.get("all", false) else int(s.qty) / 2
			if n > 0:
				var e: Dictionary = s.duplicate()
				e.erase("all")
				e.qty = n
				back.append(e)
		if back.is_empty():
			c.erase("ammo_recover")
			continue
		c.ammo_recover = back
		eng.log_line("[color=#a59cb5]%s could gather up %s from the battlefield (Recover Ammunition).[/color]" % [eng.nm(c), _ammo_list(back)])

static func _ammo_list(arr: Array) -> String:
	var bits: PackedStringArray = []
	for e in arr:
		bits.append("%d %s" % [int(e.qty), display_name(e).to_lower()])
	return ", ".join(bits)

# ================================================================ thrown weapons (PHB p.147-148, 190)
# A weapon thrown from the sheet (a dagger, handaxe, javelin, spear, dart) leaves the hand: it lands by the target
# as a "weapon on the ground" map object (MapObjects kind "item" with the full entry in o.entry), for anyone to pick
# up. Drawing another is an object interaction: done for you after the throw if the hand is empty and you still
# have this turn's free one, otherwise not. A Dwarven Thrower ("returns") and the Returning Weapon infusion come back.

## Whether `atk` throws a weapon from the sheet (not an object picked up off the map, not a monster's attack).
static func is_sheet_throw(atk: Dictionary) -> bool:
	if atk.get("held_obj", false) or str(atk.get("weapon", "")) == "":
		return false
	if atk.get("thrown", false):
		return true
	return not atk.get("melee", true) and "thrown" in atk.get("props", [])   # a dart

## Whether thrown weapon `e` flies straight back to the hand.
static func returns_when_thrown(e: Dictionary) -> bool:
	return str(e.get("infused", "")) == "returning_weapon" or bool(effects(e).get("returns", false))

## The weapon in hand that `atk` throws: the magic item behind the attack if it names one, else one of that weapon.
static func thrown_source(c: Dictionary, atk: Dictionary) -> Dictionary:
	var wid := str(atk.get("weapon", ""))
	var iu := str(atk.get("item_uid", ""))
	var best := {}
	for o in held(c, false):
		if iu != "" and str(o.get("uid", "")) == iu:
			return o
		if best.is_empty() and str(weapon_def(o).get("id", "")) == wid:
			best = o
	return best

## Whether `c` holds a weapon of kind `wid` (a dagger...).
static func wielding(c: Dictionary, wid: String) -> bool:
	return held(c, false).any(func(o): return str(weapon_def(o).get("id", "")) == wid)

## Weapons in hand from one entry: a stack of two or more light weapons is one in each hand.
static func _hand_units(o: Dictionary) -> int:
	return 2 if int(o.get("qty", 1)) >= 2 and "light" in weapon_def(o).get("props", []) else 1

## Add loose entry `item` to `h`, in hand when `eq` (merging into a matching stack). Keeps its magic details.
static func _add_loose(h: Dictionary, item: Dictionary, eq: bool) -> Dictionary:
	var skip := ["uid", "id", "qty", "eq", "alt", "in", "att", "pend", "pend_n", "att_by"]
	var extra := {}
	for k in item:
		if not str(k) in skip:
			extra[k] = item[k]
	if eq:
		extra.eq = true
	var got := add(h, str(item.get("id", "")), int(item.get("qty", 1)), extra)
	if not got.is_empty() and not stackable(got):
		for k in item:
			if not str(k) in skip:
				got[k] = item[k].duplicate(true) if (item[k] is Dictionary or item[k] is Array) else item[k]
	return got

## Put loose weapon entry `item` back into `c`'s inventory: in hand if `wield` and it fits in the free hands
## (nothing is put away for it), else in the pack. `att`: it was attuned to `c` before it left the hand.
static func put_back(c: Dictionary, item: Dictionary, wield: bool, att := false) -> Dictionary:
	if wield:
		var trial := {"inventory": list(c).duplicate(true)}
		_add_loose(trial, item, true)
		wield = hands_used(trial, false) <= 2
	var got := _add_loose(c, item, wield)
	if att and not got.is_empty() and not stackable(got):
		got.att = true
	return got

## After `c` throws a weapon from its sheet with `atk` (PHB p.147: it leaves the hand). It lands at `land` unless it
## returns by magic; with no weapon of that kind left in hand, another carried loose is drawn if `c` still has the
## free object interaction of its own turn (PHB p.190). Monsters (no inventory) keep their stat-block attacks.
static func after_throw(eng: CombatEngine, c: Dictionary, atk: Dictionary, land: Vector2i) -> void:
	if c.get("kind", "") != "pc" or not c.get("inventory", null) is Array or not is_sheet_throw(atk):
		return
	var e := thrown_source(c, atk)
	if e.is_empty():
		return
	if returns_when_thrown(e):
		eng.log_line("  The %s flies back to %s's hand." % [display_name(e).to_lower(), eng.nm(c)])
		return
	var wid := str(weapon_def(e).get("id", ""))
	var uid := str(e.uid)
	var u := _hand_units(e)
	var was_att: bool = e.get("att", false)
	var loose := take(c, uid, 1)
	if loose.is_empty():
		return
	MapObjects.drop_thrown(eng, c, loose, land, was_att)
	# The rest of an equipped stack: what isn't in a hand any more is carried, not held. (A pair of light weapons
	# keeps one in the other hand; a single weapon's hand is now empty.)
	var left := find(c, uid)
	if not left.is_empty() and left.get("eq", false):
		var q := int(left.get("qty", 1))
		if u >= 2 and q >= 2:
			var rest := take(c, uid, q - 1)
			_add_loose(c, rest, false)
		elif u == 1:
			left.erase("eq")
	if not wielding(c, wid):
		_draw_another(eng, c, wid)
	c.gear_dirty = true
	if not wielding(c, wid):
		# Its attacks go until the sheet is rebuilt (Session._sync_gear after this request).
		var gone := ["w_" + wid, "wt_" + wid, "speed_" + wid]
		c.attacks = c.get("attacks", []).filter(func(a): return not (str(a.get("id", "")) in gone or (str(a.get("id", "")) in ["offhand", "offhand_throw"] and str(a.get("weapon", "")) == wid)))

## Draw one more weapon of kind `wid` from the pack after a throw: the turn's free object interaction, on `c`'s
## own turn (out of a fight it's free). A magic one of the same kind is drawn only if there is no plain one.
static func _draw_another(eng: CombatEngine, c: Dictionary, wid: String) -> bool:
	var spare := {}
	for o in list(c):
		if o.get("eq", false) or o.get("alt", false) or str(o.get("in", "")) != "" or str(weapon_def(o).get("id", "")) != wid:
			continue
		if o.get("att", false) or lock_problem(c, {"op": "equip", "uid": str(o.get("uid", ""))}) != "":
			continue
		if spare.is_empty() or (is_magic(def(spare)) and not is_magic(def(o))):
			spare = o
	if spare.is_empty():
		return false
	var nm := str(weapon_def(spare).get("name", wid)).to_lower()
	var fighting: bool = eng.s.get("in_combat", false)
	if fighting:
		if not eng.is_turn_of(c) or not c.get("turn", null) is Dictionary:
			return false
		if c.turn.get("obj_used", false):
			eng.log_line("[color=#a59cb5]  %s has more %ss but no free object interaction left to draw one this turn.[/color]" % [eng.nm(c), nm])
			return false
	var one := take(c, str(spare.uid), 1)
	var got := put_back(c, one, true)
	if not got.get("eq", false):
		return false   # no free hand for it after all: it stays in the pack
	if fighting:
		c.turn.obj_used = true
	eng.log_line("  %s draws another %s%s." % [eng.nm(c), nm, " (free object interaction)" if fighting else ""])
	return true

## Thrown weapon object `o` (MapObjects "item" with an entry) picked up by `c`: in hand if `wield` and a hand is
## free, else in the pack. Its thrower gets back an attunement it had. Returns the entry it became.
static func pick_up_thrown(c: Dictionary, o: Dictionary, wield: bool) -> Dictionary:
	var item: Dictionary = o.get("entry", {})
	if item.is_empty():
		return {}
	var mine := str(o.get("thrown_by", "")) == str(c.get("id", ""))
	c.gear_dirty = true
	return put_back(c, item, wield, mine and o.get("att", false))

## The hotbar actions for what `c` carries: potions, thrown flasks, a healer's kit, light sources, wands
## and scrolls, a pearl of power. Items in a container can't be used until taken out.
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	if c.get("kind", "") != "pc" or not c.get("inventory", null) is Array:
		return out
	WW.global_actions(eng, c, out)   # armory chat 11: snatching an ioun stone
	WM.global_actions(eng, c, out)   # armory chat 13: pink toads, illusions, a hung mirror, the Well
	AF.global_actions(eng, c, out)   # armory chat 14: steering a Sphere of Annihilation, pulling someone out of a bag
	var t: Dictionary = c.get("turn", {})
	var interact := "free" if not eng.s.in_combat or not t.get("obj_used", false) else "action"
	# After a fight: gather up the arrows and bolts that can still be used (a minute's search).
	if not eng.s.in_combat and not c.get("ammo_recover", []).is_empty():
		out.append(eng._act("inv:recover:ammo", "Recover Ammunition", "object", "free", "self", 0,
			"Spend a minute searching the battlefield for what you shot: %s (half of it, PHB p.146)." % _ammo_list(c.ammo_recover), {"cat": "basic"}))
	# Swap to the other weapon set: each weapon put away or drawn is an object interaction (the first in a
	# turn free, then the Use an Object action) and a shield on or off is an action (hand_plan).
	if has_other_set(c):
		var sw_cost := "free"
		var sw_why := ""
		if eng.s.in_combat:
			var plan := hand_plan(c, {"op": "swap"}, t.get("obj_used", false))
			sw_cost = "action" if int(plan.get("actions", 0)) > 0 else "free"
			sw_why = " " + str(plan.get("why", ""))
		out.append(eng._act("inv:swap:set", "Swap Weapons", "object", sw_cost, "self", 0,
			"Put away %s and ready %s.%s" % [set_text(held(c, false)), set_text(held(c, true)), sw_why], {"cat": "basic"}))
	# A burning torch or candle has left the pack: it can still be put out.
	for le in c.get("effects", []):
		if str(le.get("light_uid", "")).begins_with("burning_"):
			out.append(eng._act("inv:douse:" + str(le.light_uid), "Douse " + str(Data.item(str(le.get("light_id", ""))).get("name", "light")), "object", interact, "self", 0,
				"Put out the flame (an object interaction). A doused torch is spent.", {"cat": "basic"}))
	for e in c.inventory:
		if str(e.get("in", "")) != "":
			continue
		var d := def(e)
		var uid := str(e.uid)
		var nm := display_name(e)
		var n := int(e.get("qty", 1))
		var cnt := (" (%d)" % n) if n > 1 else ""
		# Armory chat 8: an unknown item. A potion or an oil can be tasted (or simply drunk); a dust can be thrown;
		# anything else waits until someone learns how it is used (DMG p.136). A disguised item reads as what it
		# passes for.
		var unk := unknown(e)
		var sd := def(_seen_copy(e))
		var ut := str(sd.get("type", ""))
		var dsc := identify_hint(e) if unk else str(sd.get("desc", ""))
		if unk and ut in ["potion", "oil"]:
			out.append(eng._act("inv:taste:" + uid, "Taste %s%s" % [nm, cnt], "object", interact, "self", 0, "A little taste tells you what it does (DMG p.136): an object interaction.", {"cat": "basic", "uid": uid}))
		var use0 = d.get("use", null)
		if unk and not d.has("potion") and ut != "oil" and not (use0 is Dictionary and str(use0.get("type", "")) == "dust"):
			continue
		if d.has("potion"):
			out.append(eng._act("inv:drink:" + uid, "%s%s" % [nm, cnt], "object", "action", "ally", 5, "Drink it, or give it to a creature within 5 ft (an action). %s" % dsc, {"cat": "basic", "uid": uid}))
			continue
		var use = d.get("use", null)
		if use is Dictionary:
			match str(use.get("type", "")):
				"throw":
					out.append(eng._act("inv:throw:" + uid, "Throw %s%s" % [nm, cnt], "object", "action", "enemy", int(use.get("range", 20)), str(d.get("desc", "")), {"cat": "basic", "uid": uid}))
				"drink":
					out.append(eng._act("inv:drink:" + uid, "%s%s" % [nm, cnt], "object", "action", "self", 0, str(d.get("desc", "")), {"cat": "basic", "uid": uid}))
				"stabilize":
					var a := eng._act("inv:kit:" + uid, "Healer's Kit (%d)" % int(e.get("charges", 0)), "object", "action", "ally", 5, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
					if int(e.get("charges", 0)) <= 0:
						a.enabled = false
						a.reason = "No uses left"
					out.append(a)
				"zone":
					# Caltrops and ball bearings: scattered on the ground next to you.
					out.append(eng._act("inv:zone:" + uid, "Scatter %s%s" % [nm, cnt], "object", "action", "point", 5, str(d.get("desc", "")),
						{"cat": "basic", "uid": uid, "area": ZONES[str(use.zone)].area}))
				"burst":
					# Bombs and gunpowder (DMG): an explosion at a point, a Dexterity save for half. A thrown or set
					# explosive lies in one square, so "within 5 ft of it" is measured from that square ("at": "square").
					out.append(eng._act("inv:burst:" + uid, ("Light %s" if str(d.id) != "bomb" else "Throw %s") % nm + cnt, "object", "action", "point", int(use.get("range", 20)), str(d.get("desc", "")),
						{"cat": "basic", "uid": uid, "area": {"shape": "sphere", "size": int(use.get("radius", 5)), "at": "square"}}))
				"net":
					out.append(eng._act("inv:net:" + uid, "Throw Net%s" % cnt, "object", "action", "enemy", int(use.get("long_range", 15)),
						"%s (Ranged attack %s.)" % [str(d.get("desc", "")), Rules.fmt_mod(_net_to_hit(c))], {"cat": "basic", "uid": uid}))
				"dose":
					# Armory chat 17: the DMG's inhaled and ingested poisons, given straight to a creature within 5 feet.
					var how := str(use.get("how", "ingested"))
					var dz := eng._act("inv:dose:" + uid, "%s %s%s" % ["Release" if how == "inhaled" else "Give", nm.trim_suffix(" (vial)"), cnt], "object", "action", "creature", 5, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
					if use.get("at_midnight", false) and eng.s.in_combat:
						dz.enabled = false
						dz.reason = "Slipped into food or drink: not in a fight"
					out.append(dz)
				"coat":
					var pdesc := str(d.get("desc", "")) if not e.get("venom", null) is Dictionary else venom_text(e)
					var plabel := "Poison Weapon" if str(d.id) == "poison_basic" else "Poison Weapon: " + nm.trim_suffix(" (vial)")
					out.append(eng._act("inv:coat:" + uid, "%s%s" % [plabel, cnt], "object", "action", "self", 0, pdesc, {"cat": "basic", "uid": uid}))
					if held(c).any(func(o): return not str(weapon_def(o).get("ammo", "")).is_empty()):
						out.append(eng._act("inv:coatammo:" + uid, "Poison 3 Arrows%s" % cnt, "object", "action", "self", 0, "Coat three pieces of ammunition instead: each of your next three shots carries the poison to whatever it hits, and a miss wastes that arrow's dose.", {"cat": "basic", "uid": uid}))
				"apply":
					# Oils of Etherealness and Slipperiness: 10 minutes to rub on a creature within reach.
					var ap := eng._act("inv:apply:" + uid, "Apply %s%s" % [nm, cnt], "object", "free", "ally", 5, dsc + " (Applying it takes 10 minutes.)", {"cat": "basic", "uid": uid})
					if eng.s.in_combat:
						ap.enabled = false
						ap.reason = "Takes 10 minutes: not in a fight"
					out.append(ap)
					if use.get("pour", false) and not unk:
						out.append(eng._act("inv:pour:" + uid, "Pour Out %s" % nm, "object", "action", "point", 5, "Pour it on the ground: a 10-ft square as slick as the grease spell for 8 hours (DC 13 Dexterity save or fall prone).",
							{"cat": "basic", "uid": uid, "area": {"shape": "cube", "size": 10}}))
				"dust":
					out.append(eng._act("inv:dust:" + uid, "Throw %s%s" % [nm, cnt], "object", "action", "self", 0, dsc, {"cat": "basic", "uid": uid}))
				"dryness":
					var dl := int(e.get("charges", 0))
					var da := eng._act("inv:dry:" + uid, "Dry Up Water (%d)" % dl, "object", "action", "point", int(use.get("range", 20)), "Sprinkle a pinch over water: up to a 15-ft cube of it shrinks into a marble you keep.",
						{"cat": "basic", "uid": uid, "area": {"shape": "cube", "size": 15}})
					var dt := eng._act("inv:drythrow:" + uid, "Throw Dust of Dryness (%d)" % dl, "object", "action", "enemy", int(use.get("range", 20)), "Throw a pinch at a creature formed mostly of water (a water elemental, a water weird): DC %d Constitution save, %s necrotic damage, half on a success." % [int(use.get("dc", 13)), str(use.get("dice", "10d6"))],
						{"cat": "attack", "uid": uid})
					if dl <= 0:
						da.enabled = false
						da.reason = "Empty"
						dt.enabled = false
						dt.reason = "Empty"
					out.append(da)
					out.append(dt)
				"pellet":
					out.append(eng._act("inv:pellet:" + uid, "Smash %s" % nm, "object", "action", "point", int(use.get("range", 20)), str(d.get("desc", "")), {"cat": "basic", "uid": uid, "area": {"shape": "cube", "size": 15}}))
				"ointment":
					var om := eng._act("inv:ointment:" + uid, "%s (%d)" % [nm, int(e.get("charges", 0))], "object", "action", "ally", 5, dsc, {"cat": "basic", "uid": uid})
					if int(e.get("charges", 0)) <= 0:
						om.enabled = false
						om.reason = "Empty"
					out.append(om)
				"bead":
					out.append(eng._act("inv:bead:" + uid, "Throw %s%s" % [nm, cnt], "object", "action", "point", int(use.get("range", 60)), dsc,
						{"cat": "attack", "uid": uid, "area": {"shape": "sphere", "size": int(use.get("radius", 10)), "at": "square"}}))
				"pigments":
					var left := int(e.get("charges", 0))
					var pa0 := eng._act("inv:paint:" + uid, "Paint with %s (%d sq ft left)" % [nm, left], "object", "free", "point", 5, dsc, {"cat": "basic", "uid": uid})
					pa0.choices = PIGMENT_SHAPES.keys().map(func(k): return [k, "%s (%d sq ft, %d minutes)" % [str(PIGMENT_SHAPES[k].name), int(PIGMENT_SHAPES[k].sqft), int(PIGMENT_SHAPES[k].sqft) / 10]])
					pa0.choice_key = "shape"
					pa0.choice_title = "Nolzur's Marvelous Pigments: paint what?"
					var pi0 := eng._act("inv:paintitem:" + uid, "Paint an Object (%d sq ft)" % PIGMENT_ITEM_SQFT, "object", "free", "self", 0, "Paint an ordinary object worth no more than 25 gp: it becomes real when you finish.", {"cat": "basic", "uid": uid})
					pi0.choices = pigment_items().map(func(it): return [str(it.id), "%s (%s)" % [str(it.name), fmt_cp(int(it.get("price", 0)))]])
					pi0.choice_key = "item"
					pi0.choice_title = "Paint which object (25 gp or less)?"
					for pa1 in [pa0, pi0]:
						if eng.s.in_combat:
							pa1.enabled = false
							pa1.reason = "Painting takes minutes: not in a fight"
						elif left < PIGMENT_ITEM_SQFT:
							pa1.enabled = false
							pa1.reason = "The pot is empty"
						out.append(pa1)
				"glue":
					out.append(eng._act("inv:glue:" + uid, "Glue a Door Shut (%d oz)" % int(e.get("charges", 0)), "object", "action", "point", 5, dsc, {"cat": "basic", "uid": uid}))
				"solvent":
					out.append(eng._act("inv:solvent:" + uid, "Pour %s" % nm, "object", "action", "point", 5, dsc, {"cat": "basic", "uid": uid}))
				"token":
					var tk := str(use.get("kind", ""))
					var ttgt := "point" if tk == "tree" else "self"
					var ta0 := eng._act("inv:token:" + uid, "Use %s" % nm, "object", "action", ttgt, int(use.get("range", 5)) if ttgt == "point" else 0, dsc, {"cat": "basic", "uid": uid})
					if tk in ["anchor", "fan"] and Hauling.aboard(eng, c).is_empty():
						ta0.enabled = false
						ta0.reason = "Stand aboard a boat or ship"
					out.append(ta0)
				"oil":
					var oa := eng._act("inv:oil:" + uid, "Apply %s" % nm, "object", "free", "self", 0, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
					if eng.s.in_combat:
						oa.enabled = false
						oa.reason = "Takes a minute: not in a fight"
					elif _sharp_target(c).is_empty():
						oa.enabled = false
						oa.reason = "Hold a slashing or piercing weapon"
					out.append(oa)
			continue
		if d.has("light"):
			var lit := _light_effect(c, uid)
			var fuel := str(d.light.get("fuel", ""))
			var a := eng._act("inv:light:" + uid, ("Douse " if not lit.is_empty() else "Light ") + nm, "object", interact, "self", 0,
				"%s%s Lighting or dousing it is an object interaction." % [str(d.get("desc", "")), (" Lighting it uses a flask of oil (%d left)." % count(c, "oil")) if fuel == "oil" else ""], {"cat": "basic", "uid": uid})
			if lit.is_empty() and fuel == "oil" and count(c, "oil") <= 0:
				a.enabled = false
				a.reason = "No oil"
			out.append(a)
			continue
		var fx := effects(e)
		# Armory chat 11: ioun stones, manuals, the Helm of Brilliance's gems, the Cloak of the Bat, the Gem of Seeing.
		WW.actions(eng, c, e, fx, out)
		# Armory chat 12: flying, boats, the fortress, cubes, tools and pipes (WT.actions).
		if fx.has("wt") and (e.get("eq", false) or not equippable(e)) and active(e):
			WT.actions(eng, c, e, fx, out)
		# Armory chat 13: figurines, horns, bags, elementals, candles, beans, crystal balls, robes, the mirror (WM.actions).
		if fx.has("wm") and (e.get("eq", false) or not equippable(e)) and active(e):
			WM.actions(eng, c, e, fx, out)
		# Armory chat 16: Tasha items (TC.actions).
		if (fx.has("tc") or fx.has("tc_sw") or fx.has("tc_shard") or e.has("teeth_in")) and (e.get("eq", false) or not equippable(e)) and active(e) and str(e.get("in", "")) == "":
			TC.actions(eng, c, e, fx, out)
		# Armory chat 17: the last DMG and TCoE items (FN.actions).
		if fx.has("fn") and (e.get("eq", false) or not equippable(e)) and (active(e) or not needs_attunement(e)) and str(e.get("in", "")) == "":
			FN.actions(eng, c, e, fx, out)
		# Armory chat 15: Xanathar common items (XG.actions).
		if fx.has("xg") and (e.get("eq", false) or not equippable(e)) and active(e) and str(e.get("in", "")) == "":
			XG.actions(eng, c, e, fx, out)
		# Armory chat 14: talismans, the sphere, the deck, an artifact's powers and once-a-dawn spells (AF.actions).
		if (fx.has("af") or fx.has("daily") or e.get("art", null) is Dictionary) and (e.get("eq", false) or not equippable(e)) and str(e.get("in", "")) == "":
			AF.actions(eng, c, e, fx, out)
		# Armory chat 9: rings and rods with powers of their own (RR.actions) and spells with no combat automation.
		if (fx.has("acts") or fx.has("casts")) and (e.get("eq", false) or not equippable(e)) and active(e):
			RR.actions(eng, c, e, fx, out)
		# Armory chat 10: a wand's or staff's own powers (WS.actions).
		if fx.has("ws") and active(e):
			WS.actions(eng, c, e, fx, out)
		# Switched-on powers of what's worn or wielded: Flame Tongue's fire, a Sun Blade's blade, Boots of Speed.
		if not ignite_of(e).is_empty() and e.get("eq", false) and active(e):
			var on: bool = e.get("lit", false)
			var ig0 := ignite_of(e)
			var ig_label := ("Quench " if on else "Ignite ") + nm
			if str(ig0.get("verb", "")) != "":
				ig_label = str(ig0.get("off", "Put it away")) if on else str(ig0.verb)
			out.append(eng._act("inv:ignite:" + uid, ig_label, "object", "bonus", "self", 0,
				str(d.get("desc", "")), {"cat": "basic", "uid": uid}))
		if fx.has("toggle") and e.get("eq", false) and active(e):
			var on2 := not _toggle_effect(c, uid).is_empty()
			var ta := eng._act("inv:toggle:" + uid, ("Stop: " if on2 else "") + nm, "object", "bonus", "self", 0,
				"%s %s left today." % [str(d.get("desc", "")), _rounds_text(int(e.get("charges", 0)))], {"cat": "basic", "uid": uid})
			if not on2 and int(e.get("charges", 0)) <= 0:
				ta.enabled = false
				ta.reason = "Used up until dawn"
			out.append(ta)
		if fx.has("bolt") and e.get("eq", false):
			var ba := eng._act("inv:bolt:" + uid, "Lightning Javelin", "object", "action", "enemy", int(fx.bolt.get("len", 120)), str(d.get("desc", "")), {"cat": "attack", "uid": uid})
			if int(e.get("charges", 0)) <= 0:
				ba.enabled = false
				ba.reason = "Used: recharges at dawn"
			out.append(ba)
		# Armor and shield powers: Armor of Invulnerability, Etherealness, an Animated Shield, Dragon Scale Mail's dragon sense.
		if fx.get("power", null) is Dictionary and e.get("eq", false) and active(e):
			var pw: Dictionary = fx.power
			var pk := str(pw.get("kind", ""))
			var pname := ("Stop: " if pk == "animate" and e.get("anim", false) else "") + str(pw.get("name", nm))
			var pa := eng._act("inv:power:" + uid, pname, "object", str(pw.get("cost", "action")), "self", 0, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
			if pk != "animate" and pk != "defender" and int(e.get("charges", 0)) <= 0:
				pa.enabled = false
				pa.reason = "No wishes left" if pk == "wish" else "Used: recharges at dawn"
			# Defender: how much of the +3 goes to AC this turn, before the first attack with the sword.
			if pk == "defender":
				var cur := 0
				for x in c.get("effects", []):
					if str(x.get("tag", "")) == "defender":
						cur = int(x.get("shift", 0))
				pa.choices = [["0", "Keep it all on attack and damage (+3)"], ["1", "Shift 1 to AC (+2 attack, +1 AC)"], ["2", "Shift 2 to AC (+1 attack, +2 AC)"], ["3", "Shift all 3 to AC (+0 attack, +3 AC)"]]
				pa.choice_key = "shift"
				pa.choice_title = "Defender: how much of the bonus goes to your AC? (now %d)" % cur
				if c.get("turn", {}).get("def_locked", false) and eng.s.in_combat:
					pa.enabled = false
					pa.reason = "You've already attacked with it this turn"
			# Luck Blade: pick the spell Wish copies (8th level or lower), then cast it (a free choice first, then the spell's own action).
			if pk == "wish":
				pa.choices = eng.wish_choices(int(pw.get("level", 8)))
				pa.choice_key = "spell"
				pa.choice_title = str(pw.get("title", "Luck Blade: which spell does the wish copy?"))
				if str(c.get("wish_spell", "")) != "":
					pa.enabled = false
					pa.reason = "A wish is already spoken: cast the spell"
			out.append(pa)
		# Dancing Sword: toss it (a bonus action), then each later turn a bonus action sends it at another creature;
		# after its fourth attack it flies back to the wielder's hand.
		if fx.get("dancing", null) is Dictionary and e.get("eq", false) and active(e):
			var dn: Dictionary = fx.dancing
			var flying := int(e.get("dance", 0)) > 0
			var da := eng._act("inv:dance:" + uid, "Dancing Sword: strike (%d of %d)" % [int(e.get("dance", 0)) + 1, int(dn.get("attacks", 4))] if flying else "Toss the Dancing Sword",
				"object", "bonus", "enemy", int(dn.get("reach", 35)), str(d.get("desc", "")), {"cat": "attack", "uid": uid})
			out.append(da)
			if flying:
				out.append(eng._act("inv:catch:" + uid, "Catch the Dancing Sword", "object", "free", "self", 0, "Grasp the sword out of the air: it stops dancing.", {"cat": "basic", "uid": uid}))
		if fx.has("venom") and e.get("eq", false):
			var va := eng._act("inv:venom:" + uid, "Coat %s with Venom" % nm, "object", "action", "self", 0, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
			if int(e.get("charges", 0)) <= 0:
				va.enabled = false
				va.reason = "Used: recharges at dawn"
			out.append(va)
		if fx.has("casts") and active(e):
			for cs in fx.casts:
				var sp := Data.spell(str(cs.spell))
				if sp.is_empty() or not sp.get("combat", null) is Dictionary:
					continue
				var cinfo := {"cost": int(cs.cost), "multi": true, "dc": int(cs.get("dc", 0)) if int(cs.get("dc", 0)) > 0 else null, "label": str(cs.get("label", "staff")),
					"act": str(cs.get("act", "")), "dim": bool(cs.get("dim", false)), "level": int(cs.get("level", 0)), "per_level": bool(cs.get("per_level", false)),
					"max_level": int(cs.get("max_level", 0))}
				if cs.has("attack"):
					cinfo.attack = int(cs.attack)   # a Circlet of Blasting's +5
				var a := _cast_action(eng, c, e, str(cs.spell), int(sp.get("level", 1)), cinfo)
				if not a.is_empty():
					out.append(a)
		# Spell-Storing Item (artificer 11th): whoever holds it casts the stored spell with the artificer's numbers.
		if e.get("ssi", null) is Dictionary and int(e.ssi.get("uses", 0)) > 0:
			var ssp := Data.spell(str(e.ssi.get("spell", "")))
			if not ssp.is_empty():
				var sa := _cast_action(eng, c, e, str(e.ssi.spell), int(ssp.get("level", 1)), {"ssi": true, "dc": int(e.ssi.get("dc", 13)), "attack": int(e.ssi.get("attack", 5)), "mod": int(e.ssi.get("mod", 0))})
				if not sa.is_empty():
					out.append(sa)
		if fx.has("store") and active(e):
			var stored: Array = e.get("stored", [])
			for i in stored.size():
				var st0: Dictionary = stored[i]
				var a := _cast_action(eng, c, e, str(st0.spell), int(st0.level), {"stored": i, "dc": int(st0.dc), "attack": int(st0.attack)})
				if not a.is_empty():
					out.append(a)
		if fx.has("cast") and active(e):
			var a := _cast_action(eng, c, e, str(fx.cast.spell), int(Data.spell(str(fx.cast.spell)).get("level", 1)), fx.cast)
			if not a.is_empty():
				out.append(a)
		elif d.has("scroll") and str(e.get("spell", "")) != "":
			var a := _cast_action(eng, c, e, str(e.spell), int(d.scroll.level), _scriv_info(eng, c) if str(e.get("scriv", "")) != "" else d.scroll)
			if not a.is_empty():
				out.append(a)
		elif fx.has("pearl") and active(e):
			var a := eng._act("inv:pearl:" + uid, nm, "object", "action", "self", 0, str(d.get("desc", "")), {"cat": "basic", "uid": uid})
			if int(e.get("charges", 0)) <= 0:
				a.enabled = false
				a.reason = "Used: recharges at dawn"
			elif _pearl_slot(eng, c, int(fx.pearl)) <= 0:
				a.enabled = false
				a.reason = "No spent spell slot of level %d or lower" % int(fx.pearl)
			out.append(a)
	# Armory chat 8: a potion's at-will spell (Animal Friendship), and effects that can be ended early (Gaseous Form:
	# a bonus action; the feather token's whip: an action).
	for fe in c.get("effects", []):
		var gc = fe.get("grant_cast", null)
		if gc is Dictionary:
			var ga := _fx_cast_action(eng, c, fe, gc)
			if not ga.is_empty():
				out.append(ga)
		if str(fe.get("dismiss", "")) != "":
			out.append(eng._act("inv:dismiss:" + str(fe.get("eid", "x")), "End %s" % str(fe.get("name", "it")), "object", str(fe.dismiss), "self", 0, "End the effect now.", {"cat": "basic"}))
	# A Potion of Fire Breath still working: breathe fire as a bonus action.
	for fe in c.get("effects", []):
		var br = fe.get("breath", null)
		if br is Dictionary and int(br.get("uses", 0)) > 0:
			out.append(eng._act("inv:breath:" + str(fe.get("eid", "x")), "Fire Breath (%d)" % int(br.uses), "object", "bonus", "enemy", int(br.get("range", 30)),
				"Exhale fire at a creature within %d ft: DC %d Dexterity save, %s %s (half on a save)." % [int(br.get("range", 30)), int(br.get("dc", 13)), str(br.dice), str(br.type)], {"cat": "attack"}))
	# Someone next to you is caught in a net: cut or pull it off them.
	for o in eng.all_combatants():
		if o.id != c.id and not _net_effect(o).is_empty() and eng.alive(o) and eng.within(c, o, 5):
			out.append(eng._act("inv:freenet:" + str(o.id), "Free %s from the Net" % str(o.name), "object", "action", "ally_other", 5,
				"Cut the net (an attack against AC 10 with a slashing weapon; 5 slashing damage destroys it) or pull it away (a DC 10 Strength check).", {"cat": "basic"}))
	# Armory chat 14: a sentient item that won the last clash of wills, and was refused, sulks until dawn: it lends
	# none of its powers (its spells and charges included).
	for x in list(c):
		if not x.get("sulk", false):
			continue
		var u := str(x.get("uid", ""))
		for a in out:
			var aid := str(a.get("id", ""))
			if str(a.get("uid", "")) == u or aid.contains(":%s:" % u) or aid.ends_with(":" + u):
				a.enabled = false
				a.reason = "%s refuses you until dawn" % CS._cap(CS.item_name(x))
	return out

## A spell an effect lets its bearer cast at will (a Potion of Animal Friendship: effect "grant_cast" {spell, dc}).
static func _fx_cast_action(eng: CombatEngine, c: Dictionary, fe: Dictionary, gc: Dictionary) -> Dictionary:
	var sid := str(gc.get("spell", ""))
	var sp := Data.spell(sid)
	if sp.is_empty():
		return {}
	var lv := int(sp.get("level", 0))
	var entry := {"class": "item", "name": str(fe.get("name", "")), "ability": "wis", "mod": 0, "dc": int(gc.get("dc", 13)), "attack": int(gc.get("attack", 5)),
		"spells": [sid], "bonus_spells": [], "pact": false, "max_level": lv}
	var a: Dictionary = eng._spell_action(c, entry, sid)
	a.id = "inv:fxcast:" + str(fe.get("eid", "x"))
	a["class"] = "item"
	a.fx_cast = str(fe.get("eid", ""))
	a.slots = [lv]
	a.innate = false
	a.name = "%s (at will)" % str(sp.name)
	a.desc = "%s: at will, save DC %d. %s" % [str(fe.get("name", "")), int(gc.get("dc", 13)), str(sp.get("summary", ""))]
	if str(a.get("reason", "")) == "No spell slots":
		a.enabled = true
		a.reason = ""
	return a

## Nolzur's Marvelous Pigments (DMG p.183): what the menu paints, in square feet of paint (10 minutes per 100).
const PIGMENT_SHAPES := {
	"door": {"name": "A door in a wall", "sqft": 40},
	"wall": {"name": "A 10-ft stretch of wall", "sqft": 100},
	"bridge": {"name": "A 10-ft bridge over water or a pit", "sqft": 100},
	"ladder": {"name": "A ladder down into a pit", "sqft": 40},
	"pit": {"name": "A 10-ft-deep pit", "sqft": 100},
}
const PIGMENT_ITEM_SQFT := 25

## Ordinary objects the pigments can paint: mundane gear, weapons, armor and shields worth 25 gp or less.
static func pigment_items() -> Array:
	var out: Array = Data.items.values().filter(func(it): return str(it.get("kind", "")) in ["gear", "weapon", "armor", "shield"] and int(it.get("price", 0)) > 0 and int(it.get("price", 0)) <= 2500 \
		and not str(it.get("cat", "")) in ["treasure", "quest", "elixir", "mount", "vehicle", "ship", "tack", "material", "pack", "siege"] and not (is_firearm(it) and not firearms_on) and not it.has("contents"))
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	return out

## Dust of Sneezing and Choking (or a dust trap) catches `t`: a Constitution save or it can't breathe, sneezing
## uncontrollably (incapacitated and suffocating), repeating the save at the end of each of its turns.
static func sneeze(eng: CombatEngine, t: Dictionary, dc: int, src_id := "") -> bool:
	if str(t.get("type", "")) in ["undead", "construct"] or "no_breath" in t.get("tags", {}):
		return false
	if eng.saving_throw(t, "con", dc, eng.C(src_id), {"magic": true, "cond": "incapacitated"}):
		return false
	eng.add_effect(t, {"name": "Sneezing and choking", "cond": "incapacitated", "tag": "sneezing", "src": src_id if src_id != "" else str(t.id), "rounds": 100,
		"tick_cid": t.id, "tick_on": "end", "save_ends": {"ability": "con", "dc": dc}})
	eng.log_line("  %s can't stop sneezing and can't draw breath!" % eng.nm(t))
	return true

## Whether `t` is formed mostly of water (what Dust of Dryness can harm).
static func watery(t: Dictionary) -> bool:
	var mid := str(t.get("monster_id", t.get("mid", ""))) + " " + str(t.get("name", "")).to_lower()
	return "water_elemental" in mid or "water elemental" in mid or "water weird" in mid or "water_weird" in mid or "watery" in mid

## The ground code for a map cell, when the map keeps one.
static func _set_ground(eng: CombatEngine, q: Vector2i, g: int) -> void:
	var gr = eng.s.get("ground", null)
	if gr is PackedByteArray and gr.size() == int(eng.s.w) * int(eng.s.h):
		gr[q.y * int(eng.s.w) + q.x] = g
		eng.s.ground = gr

## Item zones: caltrops (5-foot square) and ball bearings (10-foot square), PHB p.151-152.
const ZONES := {
	"caltrops": {"name": "Caltrops", "area": {"shape": "cube", "size": 5}, "dc": 15, "color": "#9aa0a6",
		"data": {"trigger": "enter", "save": "dex", "damage": [{"dice": "1", "type": "piercing"}], "stop_on_fail": true,
			"effect": {"name": "Caltrop in the foot", "mods": {"speed": -10}, "duration_rounds": 4800, "until_healed": true}}},
	"ball_bearings": {"name": "Ball Bearings", "area": {"shape": "cube", "size": 10}, "dc": 10, "color": "#c9ccd1",
		"data": {"trigger": "enter", "save": "dex", "effect": {"name": "Slipped on ball bearings", "condition": "prone"}}},
}

## A net's attack bonus: Dexterity, plus proficiency for those trained in martial weapons (PHB p.148).
static func _net_to_hit(c: Dictionary) -> int:
	var prof: bool = "martial" in c.get("weapon_prof", []) or "net" in c.get("weapon_prof", [])
	return int(c.get("mods", {}).get("dex", 0)) + (int(c.get("prof", 2)) if prof else 0)

static func _net_effect(c: Dictionary) -> Dictionary:
	for e in c.get("effects", []):
		if e.get("net", false):
			return e
	return {}

## The weapon in hand Oil of Sharpness (or poison) can go on: slashing or piercing. {} if none.
static func _sharp_target(c: Dictionary) -> Dictionary:
	for o in held(c):
		var w := weapon_def(o)
		if not w.is_empty() and str(w.get("type", "")) in ["slashing", "piercing"]:
			return o
	return {}

static func _toggle_effect(c: Dictionary, uid: String) -> Dictionary:
	for e in c.get("effects", []):
		if str(e.get("toggle_uid", "")) == uid:
			return e
	return {}

static func _rounds_text(r: int) -> String:
	if r >= 600:
		return "%s hour%s" % [_lb_txt(snappedf(r / 600.0, 0.1)), "" if r == 600 else "s"]
	if r >= 10:
		return "%d minute%s" % [r / 10, "" if r / 10 == 1 else "s"]
	return "%d round%s" % [r, "" if r == 1 else "s"]

## A spell action cast from a wand or scroll: the engine's own spell action, with the item's DC / attack and
## the slot levels its charges allow.
static func _cast_action(eng: CombatEngine, c: Dictionary, e: Dictionary, sid: String, level: int, info: Dictionary) -> Dictionary:
	var sp := Data.spell(sid)
	if sp.is_empty():
		return {}
	var mine: Dictionary = eng.caster_entry(c, "") if not c.get("casting", []).is_empty() else {}
	var dc := int(info.get("dc", mine.get("dc", 13))) if info.get("dc", null) != null else int(mine.get("dc", 13))
	var atk := int(info.get("attack", mine.get("attack", 5)))
	var entry := {"class": "item", "name": display_name(e), "ability": str(mine.get("ability", "int")), "mod": int(info.get("mod", mine.get("mod", 0))),
		"dc": dc, "attack": atk, "spells": [sid], "bonus_spells": [], "pact": false, "max_level": level}
	var a: Dictionary = eng._spell_action(c, entry, sid)
	var d := def(e)
	a.id = "inv:cast:" + str(e.uid)
	if info.get("multi", false):
		a.id = "inv:cast:%s:%s" % [str(e.uid), sid]   # a staff with several spells
	if info.has("stored"):
		a.id = "inv:ring:%s:%d" % [str(e.uid), int(info.stored)]
	if info.get("ssi", false):
		a.id = "inv:ssi:" + str(e.uid)
	a.item_uid = str(e.uid)
	a["class"] = "item"
	if info.get("ssi", false):
		# Spell-Storing Item: cast at the spell's own level, as often as the artificer's uses allow.
		a.ssi = true
		a.slots = [level]
		a.innate = false
		a.free_at = 0
		a.name = "%s (stored, %d left)" % [str(sp.name), int(e.ssi.get("uses", 0))]
		a.desc = "Spell-Storing Item: %s's %s holds it (save DC %d, spell attack %+d). %s" % [str(e.ssi.get("by", "an artificer")), display_name(e), dc, atk, str(a.get("desc", ""))]
		if a.reason == "No spell slots":
			a.enabled = true
			a.reason = ""
		return a
	# A Necklace of Fireballs bead is thrown, not cast: 60 feet.
	if int(info.get("range", 0)) > 0:
		a.range = int(info.range)
	var slots: Array = []
	if info.has("stored"):
		# A spell held in a Ring of Spell Storing: cast at the level it was stored at, with its caster's numbers.
		a.ring_index = int(info.stored)
		a.slots = [level]
		a.innate = false
		a.name = "%s (ring, level %d)" % [str(sp.name), level]
		if a.reason == "No spell slots":
			a.enabled = true
			a.reason = ""
		return a
	if info.has("cost"):
		# A staff spends a fixed number of charges per spell, cast at its own level.
		var chg := int(e.get("charges", 0))
		a.item_cost = int(info.cost)
		a.slots = [maxi(level, int(info.get("level", 0)))]
		a.innate = false
		a.name = "%s (%s, %d)" % [str(sp.name), str(info.get("label", "staff")), int(info.cost)] if int(info.cost) > 0 else "%s (%s)" % [str(sp.name), str(info.get("label", "item"))]
		if int(info.get("level", 0)) > level:
			a.name = "%s (%s, %d, level %d)" % [str(sp.name), str(info.get("label", "staff")), int(info.cost), int(info.level)]
		if info.get("per_level", false) and int(info.cost) > 0:
			# Staff of Healing: cure wounds costs a charge per spell level, up to its cap.
			a.item_per_level = true
			var cap := int(info.get("max_level", 0)) if int(info.get("max_level", 0)) > 0 else 9
			var top := mini(cap, chg / int(info.cost))
			var sl: Array = []
			for L in range(level, maxi(level, top) + 1):
				sl.append(L)
			a.slots = sl
			a.name = "%s (%s, %d a level)" % [str(sp.name), str(info.get("label", "staff")), int(info.cost)]
		a.desc = "%s: %d charge%s (%d left). %s" % [display_name(e), int(info.cost), "" if int(info.cost) == 1 else "s", chg, str(a.get("desc", ""))] if int(info.cost) > 0 else "%s: at will. %s" % [display_name(e), str(a.get("desc", ""))]
		if str(info.get("act", "")) != "":
			a.cost = str(info.act)
		if bool(info.get("dim", false)) and str(eng.s.get("light", "bright")) in ["bright", "daylight"]:
			a.enabled = false
			a.reason = "Only in dim light or darkness"
			return a
		if chg < int(info.cost):
			a.enabled = false
			a.reason = "Not enough charges"
		elif a.reason == "No spell slots":
			a.enabled = true
			a.reason = ""
		return a
	if d.has("scroll"):
		slots = [level]
		a.name = "%s (scroll)" % str(sp.name)
		if str(e.get("scriv", "")) != "":
			# Master Scrivener (Tasha's): only its scribe can read it; the spell counts as one level higher.
			a.name = "%s (scrivener's scroll, level %d)" % [str(sp.name), level]
			if str(e.scriv) != str(c.id):
				a.enabled = false
				a.reason = "Unintelligible to anyone but its scribe"
				a.slots = slots
				return a
		# 2014 rules: the spell must be on one of your classes' spell lists.
		elif not _on_class_list(c, sp):
			a.enabled = false
			a.reason = "Not on your class's spell list"
			a.slots = slots
			return a
	else:
		var ch := int(e.get("charges", 0))
		var top := mini(int(info.get("max_level", level)), level + ch - 1) if not info.get("fixed", false) else level
		for L in range(level, top + 1):
			slots.append(L)
		a.name = "%s (%s, %d)" % [str(sp.name), str(d.get("type", "wand")), ch]
		a.desc = "%s: %d charge%s left. %s" % [display_name(e), ch, "" if ch == 1 else "s", str(a.get("desc", ""))]
	a.slots = slots
	a.innate = false
	if slots.is_empty() or (not d.has("scroll") and int(e.get("charges", 0)) <= 0):
		a.enabled = false
		a.reason = "No charges left"
		a.slots = [level]
	elif str(a.get("reason", "")) == "No spell slots":
		a.enabled = true
		a.reason = ""
	return a

static func _on_class_list(c: Dictionary, sp: Dictionary) -> bool:
	# Use Magic Device (Thief 13th), Magic Item Savant (artificer 14th): any spell scroll can be read.
	if c.get("features", {}).has("use_magic_device") or c.get("features", {}).has("magic_item_savant"):
		return true
	for cid in c.get("class_levels", {}):
		if int(c.class_levels[cid]) > 0 and cid in sp.get("classes", []):
			return true
	return false

## Called by the engine when an item spell is cast: spend the wand's charges or use up the scroll. A scroll
## of a higher level than the reader can cast needs a check (DC 10 + level) or it's wasted. Returns false
## when the spell fails.
static func spend_for_cast(eng: CombatEngine, c: Dictionary, a: Dictionary, slot: int) -> bool:
	var e := find(c, str(a.get("item_uid", "")))
	if e.is_empty():
		return false
	var d := def(e)
	if d.has("scroll"):
		return read_scroll(eng, c, e)
	# Spell-Storing Item: one use gone; with none left the spell is gone from the item.
	if a.get("ssi", false):
		if not e.get("ssi", null) is Dictionary or int(e.ssi.get("uses", 0)) <= 0:
			return false
		e.ssi.uses = int(e.ssi.uses) - 1
		eng.log_line("%s releases the spell stored in the %s (%d use%s left)." % [eng.nm(c), str(def(e).get("name", "item")).to_lower(), int(e.ssi.uses), "" if int(e.ssi.uses) == 1 else "s"])
		if int(e.ssi.uses) <= 0:
			e.erase("ssi")
		return true
	# A Ring of Spell Storing: the stored spell is used up.
	if a.has("ring_index"):
		var stored: Array = e.get("stored", [])
		var i := int(a.ring_index)
		if i < 0 or i >= stored.size():
			return false
		stored.remove_at(i)
		e.stored = stored
		eng.log_line("%s releases a spell stored in the %s." % [eng.nm(c), display_name(e)])
		return true
	if a.has("wm_bead"):
		return WM.spend_bead(eng, c, e, a)   # a prayer bead is spent until dawn
	if a.has("tc_cast"):
		return TC.spend_cast(eng, c, e, a)   # a tattoo's spell, a tooth's once-a-dawn spell
	if a.has("af_daily"):
		return AF.spend_daily(eng, c, e, a)   # an artifact's once-a-dawn spell
	if a.has("fn_tome"):
		return FN.spend_cast(eng, c, e, a)   # the Tome of the Stilled Tongue's once-a-dawn spell
	if a.has("gem"):
		return WW.spend_gem(eng, c, e, a)   # the Helm of Brilliance uses up a gem
	var need := 1 + maxi(0, slot - int(Data.spell(str(a.get("spell", ""))).get("level", 1)))
	if effects(e).get("cast", {}).get("fixed", false):
		need = 1
	if a.has("item_cost"):
		need = int(a.item_cost)   # a staff's fixed price per spell
		if a.get("item_per_level", false):
			need = int(a.item_cost) * maxi(1, slot)   # Staff of Healing: per spell level
		if need == 0:
			return true   # at will (a ring's jump, a rod's detect spells)
	if int(e.get("charges", 0)) < need:
		return false
	e.charges = maxi(0, int(e.get("charges", 0)) - need)
	# Necklace of Fireballs: beads are pulled off and thrown; with none left the necklace is gone.
	if effects(e).get("cast", {}).get("beads", false):
		eng.log_line("%s pulls %d bead%s from the necklace and throws %s." % [eng.nm(c), need, "" if need == 1 else "s", "it" if need == 1 else "them"])
		if int(e.charges) <= 0:
			eng.log_line("  That was the last bead.")
			take(c, str(e.uid), 1)
		return true
	if int(e.charges) <= 0 and bool(d.get("vanish", false)):
		# A fey court's charm (Feywild): its last use spent, it fades away.
		eng.log_line("[color=#d8b8ff]The %s's magic is spent, and it fades away.[/color]" % display_name(e))
		take(c, str(e.uid), 1)
		return true
	if int(e.charges) <= 0 and not d.has("charges_roll"):
		# DMG: the last charge's d20 (a wand crumbles to ash on a 1; staffs as their data says: WS.last_charge).
		WS.last_charge(eng, c, e)
	return true

## `c` reads scroll `e` (used up either way). A scroll of a higher level than the reader can cast needs a check
## with the casting ability (DC 10 + level) or the magic fizzles: returns false then.
static func read_scroll(eng: EngineBase, c: Dictionary, e: Dictionary) -> bool:
	var lv := int(def(e).get("scroll", {}).get("level", 1))
	take(c, str(e.uid), 1)
	if str(e.get("scriv", "")) != "":
		eng.log_line("%s reads a scrivener's scroll; the spell vanishes from it." % eng.nm(c))
		return true
	if lv > int(_max_castable(c)):
		var ab := _casting_ability(c)
		var r: Dictionary = Dice.roll_d20(0, c.get("tags", {}).has("halfling_lucky"))
		var b := int(c.get("mods", {}).get(ab, 0))
		var total := int(r.roll) + b
		eng.dice_event(c.id, "Read scroll (%s)" % ab.to_upper(), EngineBase.d20_faces(r), b, total, "SUCCESS" if total >= 10 + lv else "FAIL")
		if total < 10 + lv:
			eng.log_line("%s tries to read a scroll of %s (%s check %d vs DC %d) and fails: the magic fizzles and the scroll crumbles." % [eng.nm(c), str(Data.spell(str(e.spell)).get("name", "")), ab.to_upper(), total, 10 + lv])
			return false
	eng.log_line("%s reads a scroll; it crumbles to dust." % eng.nm(c))
	return true

static func _max_castable(c: Dictionary) -> int:
	var best := 0
	for e in c.get("casting", []):
		best = maxi(best, int(e.get("max_level", 0)))
	return best

static func _casting_ability(c: Dictionary) -> String:
	var best := "int"
	var bv := -99
	for e in c.get("casting", []):
		if int(c.mods.get(str(e.ability), 0)) > bv:
			bv = int(c.mods.get(str(e.ability), 0))
			best = str(e.ability)
	return best

static func _light_effect(c: Dictionary, uid: String) -> Dictionary:
	for e in c.get("effects", []):
		if str(e.get("light_uid", "")) == uid:
			return e
	return {}

## Feet of light `c`'s lit torches and lanterns give it to see by (fog of war).
static func light_ft(c: Dictionary) -> int:
	var best := 0
	for src in light_sources(c):
		best = maxi(best, int(src.ft))
	return best

## Every light `c` carries: lit torches and lanterns (effects with "light_uid"), a burning Flame Tongue or Sun
## Blade, a Mace of Disruption. [{"ft": reach in feet (bright + dim), "cone": a bullseye lantern's beam}].
static func light_sources(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.get("effects", []):
		if e.has("light_uid") and int(e.get("light_ft", 0)) > 0:
			var li: Dictionary = Data.item(str(e.get("light_id", ""))).get("light", {})
			out.append({"ft": int(e.light_ft), "bright": int(e.get("light_bright", li.get("bright", int(e.light_ft) / 2))), "cone": bool(li.get("cone", false)), "eid": str(e.get("eid", ""))})
		elif str(e.get("spell", "")) != "" and int(e.get("light_ft", 0)) > 0:
			# A light spell on the creature or something it holds (Light, Continual Flame).
			out.append({"ft": int(e.light_ft), "bright": int(e.get("light_bright", int(e.light_ft) / 2)), "cone": false,
				"spell": str(e.spell), "level": int(e.get("light_level", Data.spell(str(e.spell)).get("level", 0))), "eid": str(e.get("eid", ""))})
	if c.get("inventory", null) is Array:
		for e in c.inventory:
			# Magical Tinkering: a tinkered object sheds bright light in a 5-foot radius and dim light 5 feet more.
			if str(e.get("tinker", "")) == "light" and str(e.get("in", "")) == "":
				out.append({"ft": 10, "bright": 5, "cone": false})
			if not e.get("eq", false) or not active(e):
				continue
			var fx := effects(e)
			if int(fx.get("light_ft", 0)) > 0:
				out.append({"ft": int(fx.light_ft), "cone": false})
			elif not ignite_of(e).is_empty() and e.get("lit", false):
				out.append({"ft": int(ignite_of(e).get("ft", 40)), "cone": false})
			if str(e.get("infused", "")) == "radiant_weapon":
				out.append({"ft": 60, "cone": false})   # Radiant Weapon: bright 30 ft, dim 30 more
	return out

## The highest spent slot of level `max_lv` or lower (0 if none).
static func _pearl_slot(eng: CombatEngine, c: Dictionary, max_lv: int) -> int:
	var used: Array = c.get("slots_used", [])
	for L in range(mini(max_lv, used.size()), 0, -1):
		if int(used[L - 1]) > 0:
			return L
	return 0

## Run an "inv:" action. Returns false (and logs why) when it can't be done.
static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell := Vector2i(-1, -1)) -> bool:
	var parts := str(a.id).split(":")
	if parts.size() < 3:
		return false
	var what := parts[1]
	if what == "rx":
		return RR.execute(eng, c, a, targets, cell, parts)
	if what == "ws":
		return WS.execute(eng, c, a, targets, cell, parts)
	if what == "ww":
		return WW.execute(eng, c, a, targets, cell, parts)
	if what == "wm":
		return WM.execute(eng, c, a, targets, cell, parts)
	if what == "af":
		return AF.execute(eng, c, a, targets, cell, parts)
	if what == "wt":
		return WT.execute(eng, c, a, targets, cell, parts)
	if what == "xg":
		return XG.execute(eng, c, a, targets, cell, parts)
	if what == "tc":
		return TC.execute(eng, c, a, targets, cell, parts)
	if what == "fn":
		return FN.execute(eng, c, a, targets, cell, parts)
	if what == "douse":
		var lit := _light_effect(c, parts[2])
		if lit.is_empty():
			return false
		if eng.s.in_combat:
			if str(a.cost) == "free":
				c.turn.obj_used = true
			else:
				eng.pay(c, "action")
		c.effects.erase(lit)
		eng.log_line("%s puts out the %s." % [eng.nm(c), str(Data.item(str(lit.get("light_id", ""))).get("name", "light")).to_lower()])
		return true
	if what == "breath":
		var fe: Dictionary = {}
		for x in c.effects:
			if str(x.get("eid", "")) == parts[2] and x.get("breath", null) is Dictionary:
				fe = x
		if fe.is_empty() or targets.is_empty() or int(fe.breath.get("uses", 0)) <= 0:
			return false
		var br: Dictionary = fe.breath
		var t0: Dictionary = targets[0]
		eng.pay(c, "bonus")
		br.uses = int(br.uses) - 1
		eng.log_line("%s breathes a gout of fire at %s!" % [eng.nm(c), eng.nm(t0)])
		eng.fx("bolt", c.pos, t0.pos, "#ff7a2a", [], "fire")
		var saved: bool = eng.saving_throw(t0, "dex", int(br.get("dc", 13)), c, {"dmg_type": str(br.type)})
		var amt := int(Dice.roll(str(br.dice)).total)
		eng.apply_damage(t0, [{"amount": eng.save_dmg(t0, "dex", saved, amt), "type": str(br.type)}], c, {"magic": true})
		if int(br.uses) <= 0:
			c.effects.erase(fe)
		return true
	if what == "dismiss":
		for x in c.effects.duplicate():
			if str(x.get("eid", "")) == parts[2]:
				if eng.s.in_combat:
					eng.pay(c, str(a.get("cost", "action")))
				eng.remove_effect(c, str(x.eid))
				eng.sync_move(c)
				eng.log_line("%s ends %s." % [eng.nm(c), str(x.get("name", "it"))])
				return true
		return false
	if what == "freenet":
		var o: Dictionary = targets[0] if not targets.is_empty() else eng.C(parts[2])
		var ne := _net_effect(o)
		if ne.is_empty() or eng.dist(c, o) > 5:
			return false
		eng.pay(c, "action")
		var blade: Dictionary = {}
		for atk0 in eng.attacks_of(c):
			if atk0.get("melee", false) and not atk0.get("damage", []).is_empty() and str(atk0.damage[0].type) == "slashing":
				blade = atk0
				break
		var freed := false
		if not blade.is_empty():
			# Cut it: an attack against the net's AC 10; 5 slashing damage destroys it.
			var r0: Dictionary = Dice.roll_d20(0, c.get("tags", {}).has("halfling_lucky"))
			var hit_total := int(r0.roll) + int(blade.to_hit)
			var dmg := int(Dice.roll(str(blade.damage[0].dice)).total) if hit_total >= 10 and int(r0.roll) != 1 else 0
			freed = dmg >= 5
			eng.log_line("%s slashes at the net around %s with the %s (%d vs AC 10, %d damage): %s" % [eng.nm(c), eng.nm(o), str(blade.name).to_lower(), hit_total, dmg, "it falls apart!" if freed else "it holds."])
		else:
			var chk: Dictionary = eng.skill_check(c, "str")
			freed = int(chk.total) >= 10
			eng.log_line("%s pulls at the net around %s (%s vs DC 10): %s" % [eng.nm(c), eng.nm(o), str(chk.text), "free!" if freed else "it holds."])
		if freed:
			eng.remove_effect(o, ne.eid)
			eng.sync_move(o)
		return true
	if what == "swap":
		if not has_other_set(c):
			return false
		if eng.s.in_combat:
			var plan := hand_plan(c, {"op": "swap"}, c.turn.get("obj_used", false))
			if plan.has("err") or not plan.ok:
				eng.log_line("[color=#888]%s[/color]" % str(plan.get("err", plan.get("why", ""))))
				return false
			if int(plan.actions) > 0 and not eng.can_pay(c, "action"):
				eng.log_line("[color=#888]%s %s has no action left.[/color]" % [str(plan.why), c.name])
				return false
			if plan.obj:
				c.turn.obj_used = true
			if int(plan.actions) > 0:
				eng.pay(c, "action")
		var was := set_text(held(c, false))
		swap_sets(c)
		eng.log_line("%s puts away %s and readies %s." % [eng.nm(c), was, set_text(held(c, false))])
		# The game server rebuilds the attacks and AC from the sheet (Session._sync_gear).
		c.gear_dirty = true
		return true
	if what == "recover":
		var back: Array = c.get("ammo_recover", [])
		if back.is_empty() or eng.s.in_combat:
			return false
		for r in back:
			add_entry(c, r)
		eng.log_line("%s gathers up %s." % [eng.nm(c), _ammo_list(back)])
		c.erase("ammo_recover")
		return true
	var e := find(c, parts[2])
	if e.is_empty():
		eng.log_line("[color=#888]%s doesn't have that any more.[/color]" % c.name)
		return false
	var d := def(e)
	match what:
		"taste":
			if eng.s.in_combat:
				if str(a.cost) == "free":
					c.turn.obj_used = true
				else:
					eng.pay(c, "action")
			var was := display_name(e).to_lower()
			var got := identify_entry(c, e, "taste")
			eng.log_line("%s tastes the %s: it is %s." % [eng.nm(c), was.trim_prefix("unknown "), _a(display_name(got))])
			c.gear_dirty = true
		"drink":
			var t: Dictionary = targets[0] if not targets.is_empty() else c
			if t.get("dead", false) or t.get("death", {}).get("dead", false):
				eng.log_line("[color=#888]A potion can't help the dead.[/color]")
				return false
			eng.pay(c, "action")
			# Armory chat 8: an unknown or disguised potion shows what it really was once it works.
			var hid := unknown(e) or seen_id(e) != str(e.get("id", ""))
			var truth := display_name(e, true)
			take(c, str(e.uid), 1)
			if t.id == c.id:
				eng.log_line("%s drinks %s." % [eng.nm(c), _a(display_name(e))])
			else:
				eng.log_line("%s gives %s %s." % [eng.nm(c), eng.nm(t), _a(display_name(e))])
			eng.sfx("potion", t.id)
			if hid:
				eng.log_line("  [color=#c8a0ff]It was %s.[/color]" % _a(truth))
			_drink(eng, c, t, e, d)
		"apply":
			var t2: Dictionary = targets[0] if not targets.is_empty() else c
			if eng.s.in_combat or eng.dist(c, t2) > 5:
				return false
			var hid2 := unknown(e)
			take(c, str(e.uid), 1)
			eng.pass_time(int(d.use.get("minutes", 10)) * 10)
			eng.log_line("%s spends ten minutes rubbing %s into %s." % [eng.nm(c), _a(display_name(e, true) if hid2 else display_name(e)), "their own skin" if t2.id == c.id else eng.nm(t2)])
			_apply_oil(eng, c, t2, d)
		"pour":
			take(c, str(e.uid), 1)
			if eng.s.in_combat:
				eng.pay(c, "action")
			var gcells: Array = eng.area_cells(c, {"shape": "cube", "size": 10}, cell, false)
			eng.s.zones.append({"zid": eng.new_id("z"), "src": c.id, "spell": "", "name": "Slippery oil", "cells": gcells,
				"data": {"trigger": "start_turn", "save": "dex", "effect": {"name": "Slipped on oil", "condition": "prone", "duration_rounds": 0}, "difficult": true},
				"dc": 13, "upl": 0, "conc": false, "rounds": int(d.use.get("rounds", 4800)), "color": "#3a3328", "center": cell, "area": {"shape": "cube", "size": 10}, "item": true})
			eng.log_line("%s pours out the oil of slipperiness: the ground there is slick as grease for 8 hours." % eng.nm(c))
		"dust":
			eng.pay(c, "action")
			var dk := str(d.use.get("kind", ""))
			var looked := display_name(e)
			take(c, str(e.uid), 1)
			eng.log_line("%s throws a handful of %s into the air." % [eng.nm(c), looked.to_lower().trim_prefix("unknown ")])
			var reach := int(d.use.get("radius", 10)) / 5
			if dk == "sneeze":
				if looked != display_name(e, true):
					eng.log_line("  [color=#ff9c8f]It is no dust of disappearance: it is Dust of Sneezing and Choking![/color]")
				eng.fx("burst", c.pos, c.pos, "#d8d0b0", [], "")
				for o in eng.all_combatants():
					if eng.alive(o) and o.has("pos") and eng.cheb(o.pos, c.pos) <= reach:
						sneeze(eng, o, int(d.use.get("dc", 15)), str(c.id))
			else:
				var mins := int(Dice.roll("2d4").total)
				eng.fx("burst", c.pos, c.pos, "#e8e4ff", [], "")
				var gone: PackedStringArray = []
				for o in eng.all_combatants():
					if eng.alive(o) and o.has("pos") and eng.cheb(o.pos, c.pos) <= reach:
						eng.add_effect(o, {"name": "Invisible (dust)", "cond": "invisible", "breaks": true, "src": "dust_" + str(c.id), "rounds": mins * 10, "tick_cid": o.id, "tick_on": "end"})
						gone.append(eng.nm(o))
				eng.log_line("  %s vanish%s from sight for %d minutes (until they attack or cast a spell)." % [", ".join(gone), "es" if gone.size() == 1 else "", mins])
		"dry":
			var cube: Array = eng.area_cells(c, {"shape": "cube", "size": 15}, cell, false)
			var wet: Array = cube.filter(func(q): return eng.cell(q) == EngineBase.WATER and Hauling.ship_at(eng.s, q).is_empty())
			if wet.is_empty() or int(e.get("charges", 0)) <= 0:
				eng.log_line("[color=#888]There's no open water there to dry up.[/color]")
				return false
			eng.pay(c, "action")
			for q in wet:
				eng.set_cell(q, EngineBase.FLOOR)
				_set_ground(eng, q, MapGenerator.G_SAND)
			add(c, "dryness_pellet", 1)
			_spend_charge(eng, c, e)
			eng.fx("burst", c.pos, cell, "#d8c89a", wet, "")
			eng.log_line("%s sprinkles a pinch of dust over the water: it shrinks to a marble-sized pellet (%d squares dried)." % [eng.nm(c), wet.size()])
		"drythrow":
			if targets.is_empty() or int(e.get("charges", 0)) <= 0:
				return false
			var t3: Dictionary = targets[0]
			eng.pay(c, "action")
			_spend_charge(eng, c, e)
			eng.fx("bolt", c.pos, t3.pos, "#d8c89a", [], "throw")
			if not watery(t3):
				eng.log_line("%s throws a pinch of dust of dryness at %s. Nothing happens." % [eng.nm(c), eng.nm(t3)])
				return true
			eng.log_line("%s throws a pinch of dust of dryness at %s!" % [eng.nm(c), eng.nm(t3)])
			var dsaved: bool = eng.saving_throw(t3, "con", int(d.use.get("dc", 13)), c, {"dmg_type": "necrotic", "magic": true})
			var damt := int(Dice.roll(str(d.use.get("dice", "10d6"))).total)
			eng.apply_damage(t3, [{"amount": eng.save_dmg(t3, "con", dsaved, damt), "type": "necrotic"}], c, {"magic": true})
		"pellet":
			var dry: Array = eng.area_cells(c, {"shape": "cube", "size": 15}, cell, false).filter(func(q): return eng.cell(q) in [EngineBase.FLOOR, EngineBase.DIFFICULT] and MapObjects.at(eng.s, q).is_empty())
			if dry.is_empty():
				eng.log_line("[color=#888]Nowhere there for the water to go.[/color]")
				return false
			eng.pay(c, "action")
			take(c, str(e.uid), 1)
			for q in dry:
				eng.set_cell(q, EngineBase.WATER)
				_set_ground(eng, q, MapGenerator.G_NONE)
			for o in eng.all_combatants():
				if eng.alive(o) and o.has("pos") and o.pos in dry:
					eng.sync_move(o)
			eng.log_line("%s smashes the marble: a flood of water bursts out (%d squares)." % [eng.nm(c), dry.size()])
		"ointment":
			var t4: Dictionary = targets[0] if not targets.is_empty() else c
			if int(e.get("charges", 0)) <= 0 or eng.dist(c, t4) > 5:
				return false
			eng.pay(c, "action")
			_spend_charge(eng, c, e)
			var hr: Dictionary = Dice.roll(str(d.use.get("heal", "2d8+2")))
			eng.heal_creature(t4, int(hr.total), c, "Keoghtom's Ointment")
			for x in t4.effects.duplicate():
				if str(x.get("cond", "")) == "poisoned" or x.get("disease", false):
					eng.remove_effect(t4, str(x.eid))
			eng.log_line("  The ointment soothes %s: no longer poisoned or diseased." % eng.nm(t4))
		"bead":
			eng.pay(c, "action")
			take(c, str(e.uid), 1)
			_bead_of_force(eng, c, d.use, cell)
		"paint":
			return _paint(eng, c, e, a, cell)
		"paintitem":
			var pid := str(a.get("picked", {}).get("item", ""))
			var pit := Data.item(pid)
			if eng.s.in_combat or not pigment_items().any(func(it): return str(it.id) == pid) or int(e.get("charges", 0)) < PIGMENT_ITEM_SQFT:
				eng.log_line("[color=#888]The pigments can paint an ordinary object worth 25 gp or less, out of a fight.[/color]")
				return false
			e.charges = int(e.charges) - PIGMENT_ITEM_SQFT
			eng.pass_time(PIGMENT_ITEM_SQFT)
			add(c, pid, 1)
			eng.log_line("%s paints %s with Nolzur's Marvelous Pigments, and it becomes real (%d sq ft of paint left)." % [eng.nm(c), _a(str(pit.get("name", pid)).to_lower()), int(e.charges)])
			_empty_pigments(eng, c, e)
		"glue":
			var door := MapObjects.door_at(eng.s, cell)
			if door.is_empty() or eng.cheb(c.pos, cell) > 1 or int(e.get("charges", 0)) <= 0:
				eng.log_line("[color=#888]Sovereign glue needs a door within 5 ft.[/color]")
				return false
			if door.get("open", false):
				eng.log_line("[color=#888]Close the door first.[/color]")
				return false
			eng.pay(c, "action")
			_spend_charge(eng, c, e)
			door.glued = true
			eng.log_line("%s works sovereign glue into the edges of the %s: it is stuck fast in its frame." % [eng.nm(c), MapObjects.name_of(door).to_lower()])
		"solvent":
			var sdoor := MapObjects.door_at(eng.s, cell)
			var held_c: Dictionary = eng.creature_at(cell)
			var freed2 := false
			if not sdoor.is_empty() and sdoor.get("glued", false):
				sdoor.erase("glued")
				freed2 = true
				eng.log_line("%s pours universal solvent on the %s: the glue dissolves." % [eng.nm(c), MapObjects.name_of(sdoor).to_lower()])
			elif not held_c.is_empty() and eng.cheb(c.pos, cell) <= 1:
				for x in held_c.effects.duplicate():
					if x.get("net", false) or (str(x.get("cond", "")) == "restrained" and (str(x.get("spell", "")) == "web" or "web" in str(x.get("name", "")).to_lower())):
						eng.remove_effect(held_c, str(x.eid))
						freed2 = true
				if freed2:
					eng.sync_move(held_c)
					eng.log_line("%s pours universal solvent over %s: what held them dissolves." % [eng.nm(c), eng.nm(held_c)])
			if not freed2:
				eng.log_line("[color=#888]Nothing stuck there for the solvent to dissolve.[/color]")
				return false
			eng.pay(c, "action")
			take(c, str(e.uid), 1)
		"token":
			return _feather_token(eng, c, e, d, cell)
		"throw":
			if targets.is_empty():
				return false
			var t: Dictionary = targets[0]
			eng.pay(c, "action")
			take(c, str(e.uid), 1)
			var use: Dictionary = d.use
			var atk := {"id": "inv_throw", "name": display_name(e), "melee": false, "ability": "dex", "to_hit": int(c.mods.get("dex", 0)),
				"damage": [], "range": int(use.get("range", 20)), "long_range": int(use.get("range", 20)) * 3, "props": ["thrown"], "improvised": true}
			eng.log_line("%s throws %s at %s." % [eng.nm(c), _a(display_name(e)), eng.nm(t)])
			var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": false})
			t = res.get("target", t)
			eng.fx("bolt", c.pos, t.pos, "#ffb347", [], "glass")
			if not res.hit:
				return true
			var vs: Array = use.get("vs", [])
			if not vs.is_empty() and not str(t.get("type", "")) in vs:
				eng.log_line("  It splashes harmlessly over %s." % eng.nm(t))
				return true
			var dice := str(use.damage)
			if res.get("crit", false):
				dice = Dice.add(dice, dice.split("+")[0])
			eng.apply_damage(t, [{"amount": Dice.roll(dice).total, "type": str(use.dtype)}], c, {"attack": true, "crit": res.get("crit", false)})
			if use.get("burn", false) and eng.alive(t):
				eng.add_effect(t, {"name": "Burning (alchemist's fire)", "tag": "burning", "src": c.id, "rounds": 100, "tick_cid": t.id, "tick_on": "end",
					"tick_damage": {"dice": "1d4", "type": "fire", "when": "start"}, "escape_dc": 10, "escape_with": ["dex"]})
				eng.log_line("  %s catches fire! (an action and a DC 10 Dexterity check puts it out)" % eng.nm(t))
		"kit":
			if targets.is_empty():
				return false
			var t: Dictionary = targets[0]
			if int(t.get("hp", 1)) > 0 or t.get("kind", "") != "pc":
				eng.log_line("[color=#888]A healer's kit stabilizes a creature at 0 hit points.[/color]")
				return false
			if t.death.get("stable", false) or t.death.get("dead", false):
				eng.log_line("[color=#888]%s is %s.[/color]" % [t.name, "already stable" if t.death.get("stable", false) else "dead"])
				return false
			eng.pay(c, "action")
			e.charges = maxi(0, int(e.get("charges", 0)) - 1)
			t.death.stable = true
			t.death.s = 0
			t.death.f = 0
			eng.log_line("%s uses a healer's kit on %s, who is now stable (%d use%s left)." % [eng.nm(c), eng.nm(t), int(e.charges), "" if int(e.charges) == 1 else "s"])
			if int(e.charges) <= 0:
				take(c, str(e.uid), 1)
		"light":
			var lit := _light_effect(c, str(e.uid))
			if eng.s.in_combat:
				if str(a.cost) == "free":
					c.turn.obj_used = true
				else:
					eng.pay(c, "action")
			if not lit.is_empty():
				c.effects.erase(lit)
				eng.log_line("%s puts out the %s." % [eng.nm(c), display_name(e).to_lower()])
				return true
			var li: Dictionary = d.light
			if str(li.get("fuel", "")) == "oil" and not consume(c, "oil", 1):
				eng.log_line("[color=#888]The %s needs a flask of oil.[/color]" % display_name(e).to_lower())
				return false
			# A torch or candle burns away; a lantern keeps its oil burning for 6 hours.
			var hours := int(li.get("hours", 1))
			if str(li.get("fuel", "")) == "" and not d.has("effects") and not is_magic(d):
				take(c, str(e.uid), 1)
				e = {"uid": "burning_" + str(d.id), "id": d.id}
			eng.add_effect(c, {"name": "%s (lit)" % str(d.name), "src": c.id, "light_uid": str(e.uid), "light_ft": int(li.get("ft", 20)), "light_bright": int(li.get("bright", int(li.get("ft", 20)) / 2)), "light_id": str(d.id),
				"rounds": hours * 600, "tick_cid": c.id, "tick_on": "end", "mods": ({"see_invisible_ft": int(d.reveals)} if d.has("reveals") else {})})   # Lantern of Revealing
			eng.log_line("%s lights %s: light out to %d ft." % [eng.nm(c), _a(str(d.name).to_lower()), int(li.get("ft", 20))])
		"zone":
			var z0: Dictionary = ZONES.get(str(d.get("use", {}).get("zone", "")), {})
			if z0.is_empty():
				return false
			if eng.s.in_combat:
				eng.pay(c, "action")
			take(c, str(e.uid), 1)
			var cells: Array = eng.area_cells(c, z0.area, cell, false)
			eng.s.zones.append({"zid": eng.new_id("z"), "src": c.id, "spell": "", "name": str(z0.name), "cells": cells, "data": z0.data.duplicate(true),
				"dc": int(z0.dc), "upl": 0, "conc": false, "rounds": 0, "color": str(z0.color), "center": cell, "area": z0.area, "item": true})
			eng.log_line("%s scatters %s on the ground." % [eng.nm(c), str(z0.name).to_lower()])
		"burst":
			var bu: Dictionary = d.get("use", {})
			if eng.s.in_combat:
				eng.pay(c, "action")
			take(c, str(e.uid), 1)
			var bcells: Array = eng.area_cells(c, {"shape": "sphere", "size": int(bu.get("radius", 5)), "at": "square"}, cell, false)
			eng.log_line("%s %s." % [eng.nm(c), str(bu.get("verb", "sets off an explosive"))])
			eng.fx("bolt", c.pos, cell, "#ff8a2a", bcells, "fire")
			for o in eng.all_combatants():
				if not eng.alive(o) or not o.has("pos") or not eng.occupied_cells(o).any(func(p): return p in bcells):
					continue
				var bsaved: bool = eng.saving_throw(o, "dex", int(bu.get("dc", 12)), c, {"dmg_type": str(bu.get("dtype", "fire"))})
				var bamt := int(Dice.roll(str(bu.get("dice", "3d6"))).total)
				eng.apply_damage(o, [{"amount": eng.save_dmg(o, "dex", bsaved, bamt, true, false), "type": str(bu.get("dtype", "fire"))}], c, {})
		"net":
			if targets.is_empty():
				return false
			var t: Dictionary = targets[0]
			eng.pay(c, "action")
			# A net is the only attack you make with that action (PHB p.148).
			if c.get("turn", {}).has("attacks"):
				c.turn.attacks = 99
			take(c, str(e.uid), 1)
			var use: Dictionary = d.use
			var atk := {"id": "inv_net", "name": "Net", "melee": false, "ability": "dex", "to_hit": _net_to_hit(c), "damage": [],
				"range": int(use.get("range", 5)), "long_range": int(use.get("long_range", 15)), "props": ["thrown"]}
			eng.log_line("%s throws a net at %s." % [eng.nm(c), eng.nm(t)])
			var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": false})
			t = res.get("target", t)
			eng.fx("bolt", c.pos, t.pos, "#c9b27a", [], "throw")
			if not res.hit:
				return true
			if str(t.get("size", "medium")) in ["huge", "gargantuan"]:
				eng.log_line("  %s is too big to be held by a net." % eng.nm(t))
				return true
			eng.add_effect(t, {"name": "Netted", "cond": "restrained", "net": true, "src": c.id, "rounds": 9999, "tick_cid": "none",
				"escape_dc": 10, "escape_with": ["str"]})
			eng.sync_move(t)
			eng.log_line("  %s is caught in the net! (DC 10 Strength check to break free, or 5 slashing damage to the net)" % eng.nm(t))
		"dose":
			return _give_dose(eng, c, e, targets)
		"coat", "coatammo":
			if eng.s.in_combat:
				eng.pay(c, "action")
			take(c, str(e.uid), 1)
			var use2: Dictionary = d.use
			var ammo := what == "coatammo"
			remove_coat(c)
			var coat := {"dice": str(use2.get("dice", "1d4")), "dc": int(use2.get("dc", 10)), "for": "ammo" if ammo else "weapon", "hits": 3 if ammo else 1}
			# Harvested venom and the DMG's named poisons carry a whole on-hit rider (save, damage, condition).
			var voh = e.get("venom", use2.get("oh", null))
			if voh is Dictionary:
				coat.oh = voh.duplicate(true)
				coat.what = display_name(e).trim_suffix(" (vial)")
			# Basic poison dries after 1 minute (PHB); the DMG's injury poisons (and harvested venom) stay potent
			# until delivered through a wound or washed off (DMG p.257), so they get no timer.
			var cfx := {"name": "Poisoned %s" % ("ammunition" if ammo else "weapon"), "src": c.id, "coat": coat}
			if not voh is Dictionary:
				cfx.merge({"rounds": 10, "tick_cid": c.id, "tick_on": "end"})
			eng.add_effect(c, cfx)
			eng.log_line("%s coats %s with poison." % [eng.nm(c), "three pieces of ammunition" if ammo else "a weapon"])
		"oil":
			var w := _sharp_target(c)
			if w.is_empty() or eng.s.in_combat:
				return false
			take(c, str(e.uid), 1)
			eng.add_effect(c, {"name": "Oil of Sharpness (%s)" % display_name(w), "src": c.id, "rounds": int(d.use.get("rounds", 600)), "tick_cid": c.id, "tick_on": "end",
				"sharp": int(d.use.get("bonus", 3)), "sharp_weapon": str(weapon_def(w).id)})
			eng.log_line("%s works Oil of Sharpness into the %s: +%d for an hour." % [eng.nm(c), display_name(w).to_lower(), int(d.use.get("bonus", 3))])
		"ignite":
			if eng.s.in_combat:
				eng.pay(c, "bonus")
			var on: bool = not e.get("lit", false)
			if on:
				e.lit = true
			else:
				e.erase("lit")
			if str(ignite_of(e).get("verb", "")) != "":
				eng.log_line("%s %s" % [eng.nm(c), ("turns the %s into a longsword." % display_name(e).to_lower()) if on else ("turns the %s back into a cane." % display_name(e).to_lower())])
			else:
				eng.log_line("%s %s" % [eng.nm(c), ("calls up the %s: it blazes with light." % display_name(e)) if on else ("lets the %s go dark." % display_name(e))])
			c.gear_dirty = true   # the attack changes (Session._sync_gear rebuilds it)
		"toggle":
			var tg: Dictionary = effects(e).toggle
			var cur := _toggle_effect(c, str(e.uid))
			if eng.s.in_combat:
				eng.pay(c, "bonus")
			if not cur.is_empty():
				e.charges = maxi(0, int(cur.get("rounds", 0)))
				c.effects.erase(cur)
				eng.sync_move(c)
				eng.log_line("%s turns off the %s (%s left today)." % [eng.nm(c), display_name(e), _rounds_text(int(e.charges))])
				return true
			var left := int(e.get("charges", 0))
			if left <= 0:
				return false
			e.charges = 0   # the time left travels with the effect, and comes back when it's switched off
			if str(tg.kind) == "invis":
				# Armory chat 11: the Cloak of Invisibility, up for two hours a day in whole rounds; attacking or casting ends it.
				eng.add_effect(c, {"name": str(tg.name), "tag": "cloak_invis", "cond": "invisible", "breaks": true, "toggle_uid": str(e.uid),
					"src": c.id, "rounds": left, "tick_cid": c.id, "tick_on": "end"})
				eng.log_line("%s pulls up the hood and vanishes, with everything worn and carried." % eng.nm(c))
				return true
			var mods := {"speed_mult": 2} if str(tg.kind) == "speed" else {"fly": int(c.get("speed", 30))}
			eng.add_effect(c, {"name": str(tg.name), "tag": "boots_of_speed" if str(tg.kind) == "speed" else "winged_boots", "toggle_uid": str(e.uid),
				"src": c.id, "rounds": left, "tick_cid": c.id, "tick_on": "end", "mods": mods})
			eng.sync_move(c)
			eng.log_line("%s %s." % [eng.nm(c), "clicks the boots' heels together: speed doubled" if str(tg.kind) == "speed" else "spreads the boots' little wings: flying"])
		"bolt":
			if targets.is_empty() or int(e.get("charges", 0)) <= 0:
				return false
			var t: Dictionary = targets[0]
			var bolt: Dictionary = effects(e).bolt
			eng.pay(c, "action")
			e.charges = 0
			eng.log_line("%s hurls the javelin and it becomes a bolt of lightning!" % eng.nm(c))
			eng.fx("bolt", c.pos, t.pos, "#9fd8ff", [], "lightning")
			var dist_ft: int = maxi(5, eng.dist(c, t))
			for p in eng.area_cells(c, {"shape": "line", "size": dist_ft, "width": 5}, t.pos, true):
				var o: Dictionary = eng.creature_at(p)
				if o.is_empty() or o.id == c.id or o.id == t.id or not eng.alive(o):
					continue
				var ok: bool = eng.saving_throw(o, "dex", int(bolt.get("dc", 13)), c, {"dmg_type": "lightning", "magic": true})
				var amt := int(Dice.roll(str(bolt.get("dice", "4d6"))).total)
				eng.apply_damage(o, [{"amount": eng.save_dmg(o, "dex", ok, amt), "type": "lightning"}], c, {"magic": true})
			var jav: Dictionary = {}
			for atk1 in eng.attacks_of(c):
				if str(atk1.get("id", "")) == "wt_javelin":
					jav = atk1
			if jav.is_empty():
				jav = {"id": "wt_javelin", "name": "Javelin of Lightning", "melee": false, "to_hit": int(c.mods.get("str", 0)) + int(c.get("prof", 2)), "range": 30, "long_range": 120,
					"damage": [{"dice": Dice.add("1d6", str(int(c.mods.get("str", 0)))), "type": "piercing"}], "magic": true, "thrown": true}
			jav = jav.duplicate(true)
			jav.range = int(bolt.get("len", 120))
			jav.long_range = int(bolt.get("len", 120))
			var res2: Dictionary = eng.roll_attack(c, t, jav, {"melee": false})
			t = res2.get("target", t)
			if res2.hit:
				eng._attack_hit(c, t, jav, res2, false, {})
				var ld := str(bolt.get("dice", "4d6"))
				if res2.get("crit", false):
					ld = Dice.add(ld, ld)
				if eng.alive(t):
					eng.apply_damage(t, [{"amount": int(Dice.roll(ld).total), "type": "lightning"}], c, {"magic": true})
		"power":
			var pw2: Dictionary = effects(e).power
			var pk2 := str(pw2.get("kind", ""))
			if pk2 != "animate" and pk2 != "defender" and int(e.get("charges", 0)) <= 0:
				return false
			if eng.s.in_combat:
				eng.pay(c, str(pw2.get("cost", "action")))
			match pk2:
				"defender":
					# Defender: move 0-3 of the +3 from attack and damage to AC until the start of the next turn.
					if eng.s.in_combat and c.get("turn", {}).get("def_locked", false):
						eng.log_line("[color=#888]%s has already attacked with the sword this turn.[/color]" % c.name)
						return false
					var shift := clampi(int(str(a.get("picked", {}).get("shift", "0"))), 0, 3)
					for x in c.effects.duplicate():
						if str(x.get("tag", "")) == "defender":
							c.effects.erase(x)
					if shift > 0:
						eng.add_effect(c, {"name": "Defender (+%d AC)" % shift, "tag": "defender", "shift": shift, "src": c.id, "mods": {"ac": shift},
							"rounds": 1, "tick_cid": c.id, "tick_on": "start"})
						eng.log_line("%s turns %d of the Defender's bonus into armor: +%d AC, but +%d to attack and damage rolls." % [eng.nm(c), shift, shift, 3 - shift])
					else:
						eng.log_line("%s keeps all of the Defender's bonus on the blade (+3 to attack and damage)." % eng.nm(c))
				"wish":
					# Luck Blade: the wish names a spell (8th level or lower); it is cast next with no slot and no components.
					var wsp := str(a.get("picked", {}).get("spell", ""))
					if wsp == "" or Data.spell(wsp).is_empty() or str(c.get("wish_spell", "")) != "":
						return false
					c.wish_spell = wsp
					c.wish_src = str(e.uid)
					eng.log_line("%s speaks a wish through the Luck Blade: %s is theirs to cast once, with its action, no slot and no components (the charge is spent when it is cast)." % [eng.nm(c), str(Data.spell(wsp).get("name", wsp))])
				"invuln":
					e.charges = 0
					eng.add_effect(c, {"name": "Invulnerable", "tag": "mundane_imm", "src": c.id, "rounds": 100, "tick_cid": c.id, "tick_on": "end"})
					eng.log_line("%s: the armor hums, and no nonmagical blow can hurt %s for ten minutes." % [eng.nm(c), eng.nm(c)])
				"ether":
					e.charges = 0
					eng.add_effect(c, {"name": "Ethereal", "tag": "ethereal", "cond": "invisible", "src": c.id, "rounds": 100, "tick_cid": c.id, "tick_on": "end", "mods": {"pass_creatures": true}})
					eng.log_line("%s steps into the Ethereal Plane (unseen and unhindered by creatures for ten minutes)." % eng.nm(c))
				"animate":
					if e.get("anim", false):
						e.erase("anim")
						eng.log_line("%s takes hold of the shield again." % eng.nm(c))
					else:
						e.anim = true
						eng.log_line("%s speaks the command word: the shield floats beside %s, leaving both hands free." % [eng.nm(c), eng.nm(c)])
					c.gear_dirty = true
				"terror":
					# Mace of Terror: every enemy within 30 ft that can see it saves (Wisdom) or is frightened for a minute.
					e.charges = maxi(0, int(e.get("charges", 0)) - 1)
					eng.log_line("%s raises the Mace of Terror: a dread light spills from it (%d charge%s left)." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
					eng.fx("bolt", c.pos, c.pos, "#9a4dff")
					for o in eng.all_combatants():
						if o.id == c.id or not eng.alive(o) or int(o.hp) <= 0 or not eng.hostile(c, o) or not o.has("pos") or eng.dist(c, o) > 30:
							continue
						if eng.has_cond(o, "blinded") or not eng.can_see(o, c):
							continue
						if not eng.saving_throw(o, "wis", int(pw2.get("dc", 15)), c, {"magic": true, "cond": "frightened"}):
							eng.add_effect(o, {"name": "Frightened (Mace of Terror)", "cond": "frightened", "src": c.id, "rounds": 10, "tick_cid": o.id, "tick_on": "end",
								"save_ends": {"ability": "wis", "dc": int(pw2.get("dc", 15))}})
							eng.log_line("  %s is gripped by terror." % eng.nm(o))
				"douse":
					# Frost Brand: nonmagical flames within 30 ft go out (carried lights, burning creatures, lamps and torches).
					e.charges = 0
					var snuffed := 0
					for o in eng.all_combatants():
						if not o.has("pos") or eng.dist(c, o) > 30:
							continue
						for le in o.get("effects", []).duplicate():
							var lid := str(le.get("light_id", ""))
							if (str(le.get("light_uid", "")) != "" and not is_magic(Data.item(lid))) or str(le.get("tag", "")) == "burning":
								o.effects.erase(le)
								snuffed += 1
					for ob in MapObjects.list(eng.s):
						if MapObjects.lamp_lit(ob) and not ob.get("on_picture", false) and ob.has("pos") and maxi(absi(int(ob.pos.x) - int(c.pos.x)), absi(int(ob.pos.y) - int(c.pos.y))) * 5 <= 30:
							ob.out = true
							snuffed += 1
					c.gear_dirty = true
					eng.log_line("%s draws the Frost Brand: %s." % [eng.nm(c), "%d flame%s gutter out in its chill" % [snuffed, "" if snuffed == 1 else "s"] if snuffed > 0 else "no flames to put out"])
				"detect":
					e.charges = 0
					var col := str(pw2.get("color", ""))
					var best: Dictionary = {}
					for o in eng.all_combatants():
						if o.id != c.id and eng.alive(o) and str(o.get("type", "")) == "dragon" and str(o.get("name", "")).to_lower().contains(col):
							if best.is_empty() or eng.dist(c, o) < eng.dist(c, best):
								best = o
					if best.is_empty():
						eng.log_line("%s reaches out with the mail: no %s dragon within 30 miles." % [eng.nm(c), col])
					else:
						eng.log_line("%s senses a %s dragon %d ft away." % [eng.nm(c), col, eng.dist(c, best)])
		"dance":
			if targets.is_empty() or not e.get("eq", false):
				return false
			var dn: Dictionary = effects(e).get("dancing", {})
			var t: Dictionary = targets[0]
			var swing: Dictionary = {}
			for atk0 in eng.attacks_of(c):
				if str(atk0.get("item_uid", "")) == str(e.uid) and atk0.get("melee", true) and not atk0.get("thrown", false) and not str(atk0.id).begins_with("speed_"):
					swing = atk0
					break
			if swing.is_empty():
				return false
			eng.pay(c, "bonus")
			if int(e.get("dance", 0)) <= 0:
				eng.log_line("%s tosses the %s into the air: it hovers and flies at %s." % [eng.nm(c), display_name(e), eng.nm(t)])
			swing = swing.duplicate(true)
			swing.reach = int(dn.get("reach", 35))
			swing.id = "dance_" + str(e.uid)
			e.dance = int(e.get("dance", 0)) + 1
			eng.fx("bolt", c.pos, t.pos, "#c8d0e0", [], "slash")
			eng._attack_with(c, t, swing, {"opportunity": true, "bonus_attack": true})
			if int(e.dance) >= int(dn.get("attacks", 4)):
				e.erase("dance")
				eng.log_line("  After its fourth blow the sword flies back to %s's hand." % eng.nm(c))
		"catch":
			if int(e.get("dance", 0)) <= 0:
				return false
			e.erase("dance")
			eng.log_line("%s snatches the %s out of the air." % [eng.nm(c), display_name(e)])
		"venom":
			if int(e.get("charges", 0)) <= 0:
				return false
			eng.pay(c, "action")
			e.charges = 0
			var vn: Dictionary = effects(e).venom
			remove_coat(c)
			eng.add_effect(c, {"name": "Venom (%s)" % display_name(e), "src": c.id, "rounds": int(vn.get("rounds", 10)), "tick_cid": c.id, "tick_on": "end",
				"coat": {"dice": str(vn.get("dice", "2d10")), "dc": int(vn.get("dc", 15)), "for": "weapon", "hits": 1, "item": str(d.id), "poisoned": 10}})
			eng.log_line("Thick black poison seeps over %s's %s." % [eng.nm(c), display_name(e).to_lower()])
		"pearl":
			var L := _pearl_slot(eng, c, int(effects(e).get("pearl", 3)))
			if L <= 0 or int(e.get("charges", 0)) <= 0:
				return false
			eng.pay(c, "action")
			c.slots_used[L - 1] = int(c.slots_used[L - 1]) - 1
			e.charges = 0
			eng.log_line("%s speaks the pearl's command word and regains a level %d spell slot." % [eng.nm(c), L])
			eng.float_text(c.id, "+L%d slot" % L, "#c8a0ff")
	return true

static func _drink(eng: CombatEngine, c: Dictionary, t: Dictionary, e: Dictionary, d: Dictionary) -> void:
	if str(e.get("elixir", "")) != "":
		drink_elixir(eng, t, e)
		return
	var p = d.get("potion", null)
	if p is Dictionary:
		if p.has("heal"):
			var r: Dictionary = Dice.roll(str(p.heal))
			eng.dice_event(c.id, str(d.name), r.dice, int(r.total) - int(r.rolls.reduce(func(x, y): return x + y, 0)), int(r.total), "", t.id, "damage")
			eng.heal_creature(t, int(r.total), c, str(d.name))
		var rounds := int(p.get("rounds", 600))
		if int(p.get("temp_hp", 0)) > 0:
			eng.grant_temp_hp(t, int(p.temp_hp), str(d.name))
		if p.get("bless", false):
			eng.add_effect(t, {"name": "Heroism (potion)", "src": "potion_" + str(t.id), "mods": {"attack_dice": "1d4", "save_dice": "1d4"},
				"rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
		var fx_src := "potion_" + str(t.id)
		if p.get("climb", false):
			eng.add_effect(t, {"name": "Climbing (potion)", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s can climb as fast as they walk for an hour." % eng.nm(t))
		if p.get("breath", null) is Dictionary:
			eng.add_effect(t, {"name": "Fire Breath (potion)", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end", "breath": p.breath.duplicate(true)})
			eng.log_line("  Smoke curls from %s's mouth: fire breath, %d uses (a bonus action each)." % [eng.nm(t), int(p.breath.get("uses", 3))])
		if int(p.get("set_str", 0)) > 0:
			eng.add_effect(t, {"name": "%s (Str %d)" % [str(d.name).trim_prefix("Potion of "), int(p.set_str)], "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end", "set_str": int(p.set_str)})
			eng.log_line("  %s swells with a giant's strength (Strength %d)." % [eng.nm(t), int(p.set_str)])
		_drink_more(eng, c, t, d, p, rounds)
		if p.get("haste", false):
			eng.add_effect(t, {"name": "Hasted (potion)", "tag": "haste", "src": fx_src, "mods": {"ac": 2, "speed_mult": 2, "save_adv": ["dex"]}, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
			eng.sync_move(t)
			eng.log_line("  %s moves in a blur: hasted for a minute." % eng.nm(t))
		if p.get("invisible", false):
			eng.add_effect(t, {"name": "Invisible (potion)", "cond": "invisible", "breaks": true, "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s fades from sight." % eng.nm(t))
		if p.get("cure", []) is Array and not p.get("cure", []).is_empty():
			var cured: Array = p.cure
			var gone: PackedStringArray = []
			for e2 in t.effects.duplicate():
				if str(e2.get("cond", "")) in cured:
					gone.append(str(e2.cond))
					eng.remove_effect(t, e2.eid)
			eng.log_line("  %s feels cleansed%s." % [eng.nm(t), (": no longer " + ", ".join(gone)) if not gone.is_empty() else ""])
		var rs := str(p.get("resist", ""))
		if rs != "":
			var types: Array = Data.DAMAGE_TYPES.duplicate() if rs == "all" else [str(e.get("dtype", "fire"))]
			eng.add_effect(t, {"name": str(d.name), "src": "potion_" + str(t.id), "mods": {"resist": types}, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s resists %s damage." % [eng.nm(t), "all" if rs == "all" else types[0]])
	var use = d.get("use", null)
	if use is Dictionary and str(use.get("effect", "")) == "antitoxin":
		eng.add_effect(t, {"name": "Antitoxin", "src": "antitoxin_" + str(t.id), "mods": {"poison_save_adv": true}, "rounds": 600, "tick_cid": t.id, "tick_on": "end"})
		eng.log_line("  %s has advantage on saves against poison for an hour." % eng.nm(t))

## Armory chat 8: the DMG potions that came with the consumables chat.
static func _drink_more(eng: CombatEngine, c: Dictionary, t: Dictionary, d: Dictionary, p: Dictionary, rounds: int) -> void:
	var fx_src := "potion_" + str(t.id)
	var gc = p.get("grant_cast", null)
	if gc is Dictionary:
		eng.add_effect(t, {"name": str(gc.get("name", d.name)), "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end", "grant_cast": gc.duplicate(true)})
		eng.log_line("  For an hour %s can cast %s at will (save DC %d)." % [eng.nm(t), str(Data.spell(str(gc.get("spell", ""))).get("name", "the spell")).to_lower(), int(gc.get("dc", 13))])
	if str(p.get("narrate", "")) != "":
		eng.add_effect(t, {"name": str(p.narrate), "src": fx_src, "tag": str(p.narrate).to_snake_case(), "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
		var ln := str(p.get("line", "")) % eng.nm(t)
		eng.log_line("  %s" % (ln.substr(0, 1).to_upper() + ln.substr(1)))
	if str(p.get("size", "")) != "":
		var hrs := int(Dice.roll(str(p.get("hours_dice", "1d4"))).total)
		if str(p.size) == "enlarge":
			eng.add_effect(t, {"name": "Enlarged (potion)", "tag": "potion_growth", "src": fx_src, "rounds": hrs * 600, "tick_cid": t.id, "tick_on": "end",
				"mods": {"extra_damage": {"dice": "1d4", "type": "bludgeoning"}, "save_adv": ["str"]}})
			eng.log_line("  %s grows to twice their size for %d hour%s." % [eng.nm(t), hrs, "" if hrs == 1 else "s"])
		else:
			eng.add_effect(t, {"name": "Reduced (potion)", "tag": "potion_diminution", "src": fx_src, "rounds": hrs * 600, "tick_cid": t.id, "tick_on": "end",
				"mods": {"weapon_damage_penalty": "1d4", "save_dis": ["str"]}})
			eng.log_line("  %s shrinks to half their size for %d hour%s." % [eng.nm(t), hrs, "" if hrs == 1 else "s"])
	if p.get("fly_walk", false):
		var walk := maxi(5, int(t.get("speed", 30)))
		eng.add_effect(t, {"name": "Flying (potion)", "tag": "potion_flying", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end", "mods": {"fly": walk}})
		eng.sync_move(t)
		eng.log_line("  %s rises into the air: fly %d ft (and hover) for an hour." % [eng.nm(t), walk])
	if p.get("gaseous", false):
		eng.add_effect(t, {"name": "Gaseous Form (potion)", "tag": "gaseous", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end", "dismiss": "bonus",
			"mods": {"fly": 10, "max_speed": 10, "no_spells": true, "save_adv": ["str", "dex", "con"]}})
		eng.sync_move(t)
		eng.log_line("  %s turns into a drifting cloud of mist (fly 10 ft, resists nonmagical damage, can't attack or cast spells)." % eng.nm(t))
	if p.get("longevity", false):
		# DMG p.188: each later dose has a cumulative 10% chance of ageing the drinker instead.
		var n := int(t.get("longevity_n", 0))
		var yrs := int(Dice.roll("1d6+6").total)
		var older := n > 0 and Dice.d(100) <= n * 10
		t.longevity_n = n + 1
		t.age_shift = int(t.get("age_shift", 0)) + (yrs if older else -yrs)
		t.align_dirty = true
		eng.log_line("  %s %s %d years%s." % [eng.nm(t), "ages" if older else "grows younger by", yrs, " instead!" if older else " (no younger than 13)"])
	var pz = p.get("poison", null)
	if pz is Dictionary:
		var dn := int(pz.get("dice", 3))
		var pdc := int(pz.get("dc", 13))
		eng.apply_damage(t, [{"amount": int(Dice.roll("%dd6" % dn).total), "type": "poison"}], {}, {"magic": true})
		if eng.alive(t) and not eng.saving_throw(t, "con", pdc, {}, {"cond": "poisoned", "dmg_type": "poison"}):
			eng.add_effect(t, {"name": "Poisoned (Potion of Poison)", "cond": "poisoned", "src": fx_src, "rounds": 100, "tick_cid": t.id, "tick_on": "end",
				"tick_damage": {"dice": "%dd6" % dn, "type": "poison", "when": "start"}, "potion_poison": {"n": dn, "dc": pdc}})
			eng.log_line("  [color=#ff9c8f]%s is poisoned![/color]" % eng.nm(t))
	if p.get("vitality", false):
		var cured: PackedStringArray = []
		for x in t.effects.duplicate():
			if float(x.get("mods", {}).get("exhaustion", 0)) > 0 or str(x.get("cond", "")) == "poisoned" or x.get("disease", false):
				cured.append(str(x.get("name", "")))
				eng.remove_effect(t, str(x.eid))
		eng.add_effect(t, {"name": "Vitality (potion)", "tag": "vitality", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
		eng.log_line("  Warmth floods through %s%s: for 24 hours each Hit Die spent heals its most." % [eng.nm(t), (" (gone: %s)" % ", ".join(cured)) if not cured.is_empty() else ""])
	if p.get("water_breathing", false):
		eng.add_effect(t, {"name": "Water Breathing (potion)", "tag": "water_breathing", "src": fx_src, "rounds": rounds, "tick_cid": t.id, "tick_on": "end"})
		eng.log_line("  %s can breathe underwater for an hour." % eng.nm(t))
	if p.get("philter", false):
		# The next creature seen: the nearest one in sight (the giver, if someone fed it to them).
		var best: Dictionary = {}
		if c.id != t.id:
			best = c
		else:
			for o in eng.all_combatants():
				if o.id == t.id or not eng.alive(o) or not o.has("pos") or not eng.can_see(t, o) or not eng.los(t, o):
					continue
				if best.is_empty() or eng.dist(t, o) < eng.dist(t, best):
					best = o
		if best.is_empty():
			eng.log_line("  No one is in sight: the philter's magic fades unspent.")
		else:
			eng.add_effect(t, {"name": "Charmed by %s (Philter of Love)" % str(best.name), "cond": "charmed", "src": str(best.id), "rounds": 600, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  [color=#ff9cc8]%s gazes at %s with adoring eyes: charmed for an hour.[/color]" % [eng.nm(t), eng.nm(best)])

## Oil of Etherealness / Oil of Slipperiness rubbed into `t`.
static func _apply_oil(eng: CombatEngine, c: Dictionary, t: Dictionary, d: Dictionary) -> void:
	var u: Dictionary = d.use
	match str(u.get("effect", "")):
		"ethereal":
			eng.add_effect(t, {"name": "Ethereal (oil)", "tag": "ethereal", "cond": "invisible", "src": str(t.id), "rounds": int(u.get("rounds", 600)), "tick_cid": t.id, "tick_on": "end", "mods": {"pass_creatures": true}})
			eng.log_line("  %s fades into the Border Ethereal for an hour: unseen, untouchable, moving through creatures." % eng.nm(t))
		"freedom":
			eng.add_effect(t, {"name": "Freedom of Movement (oil)", "tag": "freedom", "src": str(t.id), "rounds": int(u.get("rounds", 4800)), "tick_cid": t.id, "tick_on": "end", "mods": {"cond_immune": ["paralyzed", "restrained"]}})
			eng.log_line("  %s moves freely for 8 hours: nothing can paralyze or restrain them." % eng.nm(t))

## One charge (pinch, dose, ounce) out of `e`; the empty packet, jar or bottle is thrown away.
static func _spend_charge(eng: CombatEngine, c: Dictionary, e: Dictionary) -> void:
	e.charges = maxi(0, int(e.get("charges", 0)) - 1)
	if int(e.charges) <= 0:
		eng.log_line("  The %s is empty." % display_name(e).to_lower())
		take(c, str(e.uid), 1)

static func _empty_pigments(eng: CombatEngine, c: Dictionary, e: Dictionary) -> void:
	if int(e.get("charges", 0)) < PIGMENT_ITEM_SQFT:
		eng.log_line("  The pot of pigments is used up.")
		take(c, str(e.uid), 1)

## Bead of Force (DMG p.154): a 10-ft burst at `cell`, DC 15 Dexterity or 5d4 force; those who fail and are wholly
## inside are shut in a sphere of force for a minute (effect tag "force_sphere", shared "sphere" id: nothing passes
## its wall, see EngineBase.sphere_of), the rest are pushed out of it.
static func _bead_of_force(eng: CombatEngine, c: Dictionary, u: Dictionary, cell: Vector2i) -> void:
	var cells: Array = eng.area_cells(c, {"shape": "sphere", "size": int(u.get("radius", 10)), "at": "square"}, cell, false)
	var sid := eng.new_id("sph")
	eng.log_line("%s throws a bead of force: it bursts, and a shimmering sphere snaps into place." % eng.nm(c))
	eng.fx("burst", c.pos, cell, "#b8c8ff", cells, "")
	var trapped: PackedStringArray = []
	for o in eng.all_combatants():
		if not eng.alive(o) or not o.has("pos"):
			continue
		var occ: Array = eng.occupied_cells(o)
		if not occ.any(func(q): return q in cells):
			continue
		var saved: bool = eng.saving_throw(o, "dex", int(u.get("dc", 15)), c, {"dmg_type": "force", "magic": true})
		if not saved:
			eng.apply_damage(o, [{"amount": int(Dice.roll(str(u.get("dice", "5d4"))).total), "type": "force"}], c, {"magic": true})
		if not eng.alive(o):
			continue
		if not saved and occ.all(func(q): return q in cells):
			eng.add_effect(o, {"name": "Shut in a sphere of force", "tag": "force_sphere", "sphere": sid, "src": c.id, "rounds": int(u.get("rounds", 10)), "tick_cid": o.id, "tick_on": "end", "mods": {"speed_mult": 0.5}})
			trapped.append(eng.nm(o))
			eng.sync_move(o)
		else:
			# Pushed out to the nearest open square beyond the sphere.
			var best := Vector2i(-1, -1)
			var bd := 999
			for r in range(1, 6):
				for dy in range(-r - 2, r + 3):
					for dx in range(-r - 2, r + 3):
						var q: Vector2i = cell + Vector2i(dx, dy)
						if q in cells or not eng.in_bounds(q) or eng.blocks_move(q) or not eng.creature_at(q).is_empty():
							continue
						var dd: int = eng.cheb(q, o.pos)
						if dd < bd:
							bd = dd
							best = q
				if best.x >= 0:
					break
			if best.x >= 0 and eng.teleport(o, best):
				eng.log_line("  %s is shoved out of the sphere." % eng.nm(o))
	if not trapped.is_empty():
		eng.log_line("  [color=#b8c8ff]Trapped inside for a minute: %s.[/color]" % ", ".join(trapped))

## Nolzur's Marvelous Pigments: the menu's shapes painted at `cell` (a.picked.shape), out of a fight.
static func _paint(eng: CombatEngine, c: Dictionary, e: Dictionary, a: Dictionary, cell: Vector2i) -> bool:
	var shape := str(a.get("picked", {}).get("shape", ""))
	if not PIGMENT_SHAPES.has(shape) or eng.s.in_combat or not eng.in_bounds(cell):
		eng.log_line("[color=#888]Pick what to paint (out of a fight).[/color]")
		return false
	var cost := int(PIGMENT_SHAPES[shape].sqft)
	if int(e.get("charges", 0)) < cost:
		eng.log_line("[color=#888]Not enough paint left for that (%d sq ft).[/color]" % int(e.get("charges", 0)))
		return false
	var dir := Vector2i(signi(cell.x - c.pos.x), signi(cell.y - c.pos.y))
	if dir == Vector2i.ZERO:
		dir = Vector2i(1, 0)
	var free := func(q: Vector2i) -> bool: return eng.in_bounds(q) and eng.creature_at(q).is_empty() and MapObjects.at(eng.s, q).is_empty()
	var done := ""
	match shape:
		"door":
			if eng.cell(cell) != EngineBase.WALL or not MapObjects.at(eng.s, cell).is_empty():
				eng.log_line("[color=#888]Paint a door on a stretch of wall.[/color]")
				return false
			MapObjects.place(eng, MapObjects.make("door", cell, EngineBase.FLOOR, {"open": false, "found": true, "painted": true}))
			done = "a door in the wall"
		"wall":
			var perp := Vector2i(-dir.y, dir.x)
			var cells2: Array = [cell, cell + perp]
			cells2 = cells2.filter(func(q): return free.call(q) and eng.cell(q) in [EngineBase.FLOOR, EngineBase.DIFFICULT])
			if cells2.is_empty():
				eng.log_line("[color=#888]Paint the wall on open ground nobody stands on.[/color]")
				return false
			for q in cells2:
				eng.set_cell(q, EngineBase.WALL)
			done = "a stone wall"
		"bridge":
			var span: Array = [cell, cell + dir].filter(func(q): return eng.in_bounds(q) and eng.cell(q) in [EngineBase.WATER, EngineBase.PIT] and Hauling.ship_at(eng.s, q).is_empty())
			if span.is_empty():
				eng.log_line("[color=#888]Paint the bridge across water or a pit.[/color]")
				return false
			var props: Array = eng.s.get("props", [])
			for q in span:
				eng.set_cell(q, EngineBase.FLOOR)
				_set_ground(eng, q, MapGenerator.G_PLANK)
				props.append({"k": "rail", "x": q.x, "y": q.y})
			eng.s.props = props
			done = "a wooden bridge"
		"ladder":
			if eng.cell(cell) != EngineBase.PIT:
				eng.log_line("[color=#888]Paint the ladder down into a pit.[/color]")
				return false
			eng.set_cell(cell, EngineBase.DIFFICULT)
			var props2: Array = eng.s.get("props", [])
			props2.append({"k": "ladder", "x": cell.x, "y": cell.y})
			eng.s.props = props2
			done = "a ladder"
		"pit":
			if not free.call(cell) or not eng.cell(cell) in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
				eng.log_line("[color=#888]Paint the pit on open ground nobody stands on.[/color]")
				return false
			eng.set_cell(cell, EngineBase.PIT)
			done = "a pit 10 ft deep"
	e.charges = int(e.charges) - cost
	eng.pass_time(cost)
	eng.log_line("%s paints %s with Nolzur's Marvelous Pigments, and it becomes real (%d sq ft of paint left)." % [eng.nm(c), done, int(e.charges)])
	_empty_pigments(eng, c, e)
	return true

## Quaal's Feather Tokens (DMG p.188), each used once.
static func _feather_token(eng: CombatEngine, c: Dictionary, e: Dictionary, d: Dictionary, cell: Vector2i) -> bool:
	var kind := str(d.use.get("kind", ""))
	var clock := int(eng.s.get("clock", 0))
	match kind:
		"anchor", "fan":
			var ship := Hauling.aboard(eng, c)
			if ship.is_empty():
				eng.log_line("[color=#888]Stand aboard a boat or ship to use it.[/color]")
				return false
			if kind == "anchor":
				ship.anchored = clock + 14400
				eng.log_line("%s touches a feather token to the %s: it is held fast where it floats for 24 hours." % [eng.nm(c), MapObjects.name_of(ship).to_lower()])
			else:
				ship.fan_until = clock + 4800
				eng.log_line("%s tosses a feather token up: a giant fan fills the %s's sails (+5 mph for 8 hours)." % [eng.nm(c), MapObjects.name_of(ship).to_lower()])
		"swan_boat":
			var boat: Dictionary = Hauling.place_vehicle(eng, c, "swan_boat", c.pos)
			if boat.is_empty():
				return false
			boat.until = clock + 14400
			boat.swan = true
			eng.log_line("[color=#ffd166]A great swan-shaped boat takes the token's place: it lasts 24 hours.[/color]")
		"tree":
			var st: Dictionary = eng.s
			var inside: bool = str(st.get("terrain", "")) in ["dungeon", "indoor", "cave"] or (st.get("stream", null) is Dictionary and Realms.underground(st.stream))
			if inside or not eng.in_bounds(cell) or eng.cheb(c.pos, cell) > 1 or not eng.cell(cell) in [EngineBase.FLOOR, EngineBase.DIFFICULT] \
					or not eng.creature_at(cell).is_empty() or not MapObjects.at(eng.s, cell).is_empty():
				eng.log_line("[color=#888]Touch the token to open ground outdoors, within 5 ft.[/color]")
				return false
			eng.set_cell(cell, EngineBase.WALL)
			var props: Array = st.get("props", [])
			props.append({"k": "tree", "x": cell.x, "y": cell.y})
			st.props = props
			eng.log_line("%s touches a feather token to the ground: a sixty-foot oak springs up." % eng.nm(c))
		"whip":
			eng.add_effect(c, {"name": "Feather Token Whip", "tag": "spiritual_weapon", "whip": true, "src": c.id, "attack": 9, "dice": "1d6+5", "rounds": 600,
				"tick_cid": c.id, "tick_on": "start", "dismiss": "action"})
			eng.log_line("%s throws a feather token: a floating whip cracks in the air beside them (a bonus action attacks, +9, 1d6 + 5 force)." % eng.nm(c))
		"bird":
			var roc: Dictionary = Hauling.buy_animal(eng, c, "quaal_roc")
			if roc.is_empty():
				return false
			roc.quaal_until = clock + 14400
			roc.no_attack = true
			eng.log_line("[color=#ffd166]An enormous, many-coloured bird takes the token's place: it obeys %s for a day and carries up to 500 lb in flight.[/color]" % eng.nm(c))
		_:
			return false
	eng.pay(c, "action")
	take(c, str(e.uid), 1)
	return true

## An Experimental Elixir takes effect on `t` (TCoE p.15). Restorative Reagents (9th): 2d6 + INT temporary HP too.
static func drink_elixir(eng: CombatEngine, t: Dictionary, e: Dictionary) -> void:
	var kind := str(e.get("elixir", "healing"))
	var im := maxi(1, int(e.get("eint", 1)))
	var src := "elixir_" + str(t.id)
	match kind:
		"healing":
			eng.heal_creature(t, int(Dice.roll("2d4").total) + im, t, "Elixir of Healing")
		"swiftness":
			eng.add_effect(t, {"name": "Elixir of Swiftness", "src": src, "mods": {"speed": 10}, "rounds": 600, "tick_cid": t.id, "tick_on": "end"})
			eng.sync_move(t)
			eng.log_line("  %s's stride lengthens: +10 ft speed for an hour." % eng.nm(t))
		"resilience":
			eng.add_effect(t, {"name": "Elixir of Resilience", "src": src, "mods": {"ac": 1}, "rounds": 100, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s's skin hardens: +1 AC for 10 minutes." % eng.nm(t))
		"boldness":
			eng.add_effect(t, {"name": "Elixir of Boldness", "src": src, "mods": {"attack_dice": "1d4", "save_dice": "1d4"}, "rounds": 10, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s feels bold: +1d4 to attack rolls and saves for a minute." % eng.nm(t))
		"flight":
			eng.add_effect(t, {"name": "Elixir of Flight", "tag": "elixir_flight", "src": src, "mods": {"fly": 10}, "rounds": 100, "tick_cid": t.id, "tick_on": "end"})
			eng.sync_move(t)
			eng.log_line("  %s floats off the ground: fly 10 ft for 10 minutes." % eng.nm(t))
		_:
			eng.add_effect(t, {"name": "Elixir of Transformation (Alter Self)", "tag": "alter_self", "src": src, "rounds": 100, "tick_cid": t.id, "tick_on": "end"})
			eng.log_line("  %s's body shifts (Alter Self) for 10 minutes." % eng.nm(t))
	if e.get("reag", false):
		eng.grant_temp_hp(t, int(Dice.roll("2d6").total) + im, "Restorative Reagents")

## Spells a Spell-Storing Item can hold (artificer 11th): 1st- or 2nd-level artificer spells cast with 1 action.
static func ssi_spells() -> Array:
	var out: Array = []
	for sid in Data.spells:
		var sp: Dictionary = Data.spells[sid]
		if "artificer" in sp.get("classes", []) and int(sp.get("level", 0)) in [1, 2] and str(sp.get("casting_time", "action")) == "action":
			out.append(str(sid))
	out.sort_custom(func(a, b): return [int(Data.spells[a].level), str(Data.spells[a].name)] < [int(Data.spells[b].level), str(Data.spells[b].name)])
	return out

## What a Spell-Storing Item can go in: a simple or martial weapon, or a spellcasting focus.
static func ssi_fits(e: Dictionary) -> bool:
	return not e.is_empty() and str(e.get("in", "")) == "" and (not weapon_def(e).is_empty() or str(def(e).get("cat", "")) == "focus")

## Spell-Storing Item (TCoE p.13, artificer 11th): after a long rest, store a 1st- or 2nd-level artificer spell
## (1 action, needn't be prepared) in item `uid`. Twice the artificer's INT modifier uses (at least 2) for whoever
## holds it, with the artificer's save DC, spell attack and modifier. Storing again ends the last one. `h` is the
## artificer in play (it needs its casting numbers and its once-a-long-rest use).
static func store_ssi(h: Dictionary, uid: String, sid: String, in_combat: bool) -> String:
	if not h.get("features", {}).has("spell_storing_item"):
		return "Only an artificer of 11th level can make a spell-storing item."
	if in_combat:
		return "Storing a spell is done between fights (after a long rest)."
	if not h.get("resources", {}).has("spell_storing_item") or int(h.resources.spell_storing_item.cur) <= 0:
		return "You store a spell after a long rest: it's done for today."
	var e := find(h, uid)
	if not ssi_fits(e):
		return "The spell goes in a simple or martial weapon, or a spellcasting focus."
	if not sid in ssi_spells():
		return "Choose a 1st- or 2nd-level artificer spell with a casting time of 1 action."
	var art: Dictionary = {}
	for ce in h.get("casting", []):
		if str(ce.get("class", "")) == "artificer":
			art = ce
	for o in list(h):
		if o.get("ssi", null) is Dictionary and str(o.ssi.get("by_id", "")) == str(h.get("id", "")):
			o.erase("ssi")
	if int(e.get("qty", 1)) > 1:
		var one := take(h, str(e.uid), 1)
		one.uid = _new_uid(h)
		one.qty = 1
		list(h).append(one)
		e = one
	var im := int(h.get("mods", {}).get("int", 0))
	e.ssi = {"spell": sid, "uses": maxi(2, 2 * im), "dc": int(art.get("dc", 8 + int(h.get("prof", 2)) + im)), "attack": int(art.get("attack", int(h.get("prof", 2)) + im)),
		"mod": im, "by": str(h.get("name", "")), "by_id": str(h.get("id", ""))}
	h.resources.spell_storing_item.cur = int(h.resources.spell_storing_item.cur) - 1
	return ""

## Magical Tinkering (artificer 1st): give a Tiny nonmagical object one property (light: dim light in 5 ft; a
## recorded message; a sound; a still image). Up to INT modifier objects (at least one); one more ends the oldest.
## prop "" ends it. `h` is the artificer (sheet or combatant); `sheet` its sheet.
static func tinker(h: Dictionary, sheet: Dictionary, uid: String, prop: String) -> String:
	if _artificer_level(h, sheet) < 1:
		return "Only an artificer can tinker with objects."
	var e := find(h, uid)
	if e.is_empty():
		return "That item is gone."
	if prop == "":
		e.erase("tinker")
		e.erase("tinker_n")
		e.erase("tinker_by")
		return ""
	if not TINKER.has(prop):
		return "Pick light, message, sound or image."
	if not list(h).any(func(o): return str(o.get("id", "")) == "thieves_tools" or str(def(o).get("tool", "")) == "artisan"):
		return "Magical Tinkering needs thieves' tools or artisan's tools."
	if is_magic(def(e)) or unit_lb(e) > 1.0:
		return "Magical Tinkering works on a Tiny nonmagical object (1 lb or less)."
	if int(e.get("qty", 1)) > 1:
		var one := take(h, str(e.uid), 1)
		one.uid = _new_uid(h)
		one.qty = 1
		list(h).append(one)
		e = one
	var im := int(h.get("mods", {}).get("int", 0)) if h.get("mods", null) is Dictionary else int(Rules.derive(sheet).mods.get("int", 0))
	var mine: Array = list(h).filter(func(o): return str(o.get("tinker", "")) != "" and o != e)
	mine.sort_custom(func(a, b): return int(a.get("tinker_n", 0)) < int(b.get("tinker_n", 0)))
	while mine.size() >= maxi(1, im):
		var old: Dictionary = mine.pop_front()
		old.erase("tinker")
		old.erase("tinker_n")
		old.erase("tinker_by")
	var n := int(h.get("tinker_seq", 0)) + 1
	h.tinker_seq = n
	e.tinker = prop
	e.tinker_n = n
	return ""

static func _a(name: String) -> String:
	var l := name.to_lower()
	return ("an " if l.substr(0, 1) in ["a", "e", "i", "o", "u"] else "a ") + name

## Dawn (a long rest): wands regain charges, a pearl of power can be used again.
static func dawn(c: Dictionary) -> void:
	if not c.get("inventory", null) is Array:
		return
	for e in c.inventory:
		var d := def(e)
		if str(e.get("infused", "")) == "mind_sharpener":
			e.charges = mini(SHARPENER_CHARGES, int(e.get("charges", 0)) + int(Dice.roll("1d4").total))
			continue
		RR.dawn(e)
		WS.dawn(e)
		WW.dawn(e)
		WT.dawn(e)
		XG.dawn(e)
		TC.dawn(e)
		FN.dawn(e)
		WM.dawn(e)
		AF.dawn(e)
		CS.dawn_entry(c, e)   # a sulking sentient item comes round; a Bag of Devouring eats what's in it
		if not d.has("charges") or not d.has("recharge"):
			continue
		var mx := int(d.charges)
		if str(d.recharge) == "full":
			e.charges = mx
		else:
			e.charges = mini(mx, int(e.get("charges", 0)) + int(Dice.roll(str(d.recharge)).total))

## Armory chat 17: a dose of an inhaled or ingested poison (DMG p.257-258) given to the creature within 5 feet.
## An inhaled one is released in its face; an ingested one is fed to a creature that is incapacitated or willing
## (in a fight), or to anyone out of a fight (slipped into food or drink). Midnight Tears wait for midnight.
static func _give_dose(eng: CombatEngine, c: Dictionary, e: Dictionary, targets: Array) -> bool:
	var d := def(e)
	var use: Dictionary = d.get("use", {})
	if targets.is_empty():
		return false
	var t: Dictionary = targets[0]
	if not eng.alive(t) or eng.dist(c, t) > 5:
		return false
	var how := str(use.get("how", "ingested"))
	var combat: bool = eng.s.in_combat
	if use.get("at_midnight", false) and combat:
		return false
	if how == "ingested" and combat and eng.hostile(c, t) and not eng.is_incapacitated(t):
		eng.log_line("[color=#888]%s won't swallow it: in a fight, only a creature that is incapacitated or willing can be fed a poison.[/color]" % eng.nm(t))
		return false
	if combat:
		eng.pay(c, "action")
	take(c, str(e.uid), 1)
	var oh: Dictionary = use.get("oh", {}).duplicate(true)
	var pname := display_name(e).trim_suffix(" (vial)")
	var dr = oh.get("duration_rounds", 10)
	if dr is String and str(dr).ends_with("h"):
		oh.duration_rounds = int(Dice.roll(str(dr).trim_suffix("h")).total) * 600
	eng.log_line("%s %s %s." % [eng.nm(c), "releases %s at" % pname if how == "inhaled" else "gives a dose of %s to" % pname, eng.nm(t)])
	if use.get("at_midnight", false):
		t.fn_midnight = {"at": FN.next_midnight(eng), "oh": oh, "src": str(c.id)}
		eng.log_line("  [color=#999](Nothing happens yet. It wakes at midnight.)[/color]")
		return true
	if "poisoned" in t.get("cond_immune", []) and "poison" in t.get("immune", []):
		eng.log_line("  %s is immune to poison." % eng.nm(t))
		return true
	var failed := not eng.saving_throw(t, str(oh.get("save", "con")), int(oh.get("dc", 10)), c, {"cond": "poisoned", "dmg_type": "poison", "gas": how == "inhaled"})
	var parts: Array = []
	for dd in oh.get("damage", []):
		var amt := eng.save_dmg(t, str(oh.get("save", "con")), not failed, int(Dice.roll(str(dd.dice)).total), oh.get("half_on_save", true), false)
		if amt > 0:
			parts.append({"amount": amt, "type": str(dd.type)})
	if not parts.is_empty():
		eng.apply_damage(t, parts, c, {})
	if not failed or not eng.alive(t) or str(oh.get("condition", "")) == "":
		return true
	var rounds := int(oh.get("duration_rounds", 600))
	var tag := "dose_" + str(d.id)
	if not "poisoned" in t.get("cond_immune", []):
		eng.add_effect(t, {"name": "Poisoned (%s)" % pname, "cond": "poisoned", "tag": tag, "src": c.id, "rounds": rounds, "tick_cid": t.id, "tick_on": "start"})
	if oh.has("sleep_by") and (int(oh.sleep_by) == 0 or int(t.get("last_save_margin", -99)) <= -int(oh.sleep_by)):
		eng.add_effect(t, {"name": "Drugged sleep (%s)" % pname, "cond": "unconscious", "tag": tag, "src": c.id, "rounds": rounds, "tick_cid": t.id, "tick_on": "start", "end_on_damage": true})
		eng.log_line("  %s slumps unconscious." % eng.nm(t))
	if oh.get("blind", false):
		eng.add_effect(t, {"name": "Blinded (%s)" % pname, "cond": "blinded", "tag": tag, "src": c.id, "rounds": rounds, "tick_cid": t.id, "tick_on": "start"})
	if oh.get("incapacitated", false):
		eng.add_effect(t, {"name": "Torpid (%s)" % pname, "cond": "incapacitated", "tag": tag, "src": c.id, "rounds": rounds, "tick_cid": t.id, "tick_on": "start"})
	if oh.get("truth", false):
		eng.log_line("  [color=#b0a0ff]%s can't knowingly speak a lie while the serum lasts.[/color]" % eng.nm(t))
	return true

## Loot (coins, potions, magic items, gear) into `c`'s pack. Returns a summary.
static func receive_loot(eng: CombatEngine, c: Dictionary, loot: Dictionary) -> String:
	var bits: PackedStringArray = []
	var got_c := {}
	for k in COINS:
		var n := int(loot.get(k, 0))
		if n > 0:
			got_c[k] = n
			bits.append("%s %s" % [_thousands(n), k])
	if not got_c.is_empty():
		give_coins(c, got_c)
		eng.float_text(c.id, "+" + fmt_coins(got_c), "#ffd166")
	# Old map files list potions by id with a count (found, so unknown until tasted: armory chat 8).
	for pid in ["potion_healing", "potion_greater_healing", "potion_superior_healing", "potion_supreme_healing"]:
		var n := int(loot.get(pid, 0))
		if n > 0:
			add(c, pid, n, {"unid": true})
			bits.append("%d %s%s" % [n, str(Data.item(pid).name).to_lower(), "" if n == 1 else "s"])
	for g in loot.get("gear", []):
		if g is Dictionary and not Data.item(str(g.get("id", ""))).is_empty():
			var got := add_entry(c, g)
			var nm := display_name(got)
			var qn := int(g.get("qty", 1))
			bits.append(("[color=%s]%s[/color]" % [rarity_color(got), nm]) if is_magic(def(got)) else (("%d× %s" % [qn, nm]) if qn > 1 else nm))
	return ", ".join(bits)

## A scrivener's scroll is cast with its scribe's own wizard save DC and spell attack.
static func _scriv_info(eng: CombatEngine, c: Dictionary) -> Dictionary:
	var w: Dictionary = eng.caster_entry(c, "wizard") if not c.get("casting", []).is_empty() else {}
	return {"dc": int(w.get("dc", 13)), "attack": int(w.get("attack", 5))}

# ================================================================ harvesting poison (DMG p.258)

## The DMG's named poisons, by the monster they're harvested from.
const VENOM_ITEMS := {"giant_poisonous_snake": "serpent_venom", "wyvern": "wyvern_poison", "carrion_crawler": "crawler_mucus"}

## What a dose harvested from monster combatant `m` is: {"entry": the inventory entry to add, "oh": the creature's own
## poison rider (what a botched harvest does to the harvester)}, or {} if it
## isn't a poisonous creature. Poisonous: a melee attack of its own whose rider is a poison (damage or the poisoned
## condition). Humanoids only coat their weapons (assassin, drow), so there's nothing in them to harvest.
static func venom_of(m: Dictionary) -> Dictionary:
	if str(m.get("type", "")).to_lower().begins_with("humanoid"):
		return {}
	var mid := str(m.get("monster_id", ""))
	for a in m.get("attacks", []):
		var oh = a.get("on_hit", {})
		if not oh is Dictionary or oh.is_empty() or not a.get("melee", false) or not a.get("monster", false):
			continue
		# (A carrion crawler's paralysis is a poison too: its rider text says so.)
		if not (str(oh.get("condition", "")) == "poisoned" or "poison" in str(oh.get("desc", "")).to_lower() or oh.get("damage", []).any(func(d): return str(d.get("type", "")) == "poison")):
			continue
		if VENOM_ITEMS.has(mid):
			return {"entry": {"id": VENOM_ITEMS[mid]}, "oh": oh}
		var base := str(Data.monster(mid).get("name", m.get("name", "creature"))) if mid != "" else str(m.get("name", "creature"))
		var v: Dictionary = oh.duplicate(true)
		# A dose rated against the DMG's serpent venom (DC 11, 3d6, 200 gp): weaker venom is worth less, deadlier more.
		var avg := 0.0
		for d in v.get("damage", []):
			avg += Dice.average(str(d.get("dice", "0")))
		var gp := 200
		if int(v.get("dc", 10)) <= 10 or (avg > 0.0 and avg < 8.0):
			gp = 50 if avg < 4.0 and str(v.get("condition", "")) == "" else 100
		if avg >= 15.0 or int(v.get("dc", 10)) >= 14:
			gp = 500
		return {"entry": {"id": "harvested_venom", "venom": v, "label": "%s venom (vial)" % base, "price": gp * 100}, "oh": oh}
	return {}

## What harvested venom does, for its button and tooltip.
static func venom_text(e: Dictionary) -> String:
	var v: Dictionary = e.get("venom", {})
	var parts: PackedStringArray = []
	var dmg: PackedStringArray = []
	for d in v.get("damage", []):
		dmg.append("%s %s" % [str(d.get("dice", "")), str(d.get("type", ""))])
	if not dmg.is_empty():
		parts.append("takes %s damage%s" % [" + ".join(dmg), " (half on a success)" if v.get("half_on_save", false) else " on a failure"])
	if str(v.get("condition", "")) != "":
		var r := int(v.get("duration_rounds", 10))
		parts.append("is %s for %s on a failure%s" % [str(v.condition), "%d hour%s" % [r / 600, "" if r / 600 == 1 else "s"] if r >= 600 else "%d minute%s" % [maxi(1, r / 10), "" if r / 10 <= 1 else "s"],
			" (it repeats the save at the end of each of its turns)" if v.get("save_ends", false) else ""])
	var txt := "%s. As an action, coat a slashing or piercing weapon (or three pieces of ammunition): the next creature it hits makes a DC %d %s save and %s." % [
		display_name(e).trim_suffix(" (vial)"), int(v.get("dc", 10)), {"str": "Strength", "dex": "Dexterity", "con": "Constitution", "int": "Intelligence", "wis": "Wisdom", "cha": "Charisma"}.get(str(v.get("save", "con")), "Constitution"),
		", and ".join(parts) if not parts.is_empty() else "suffers its poison"]
	if str(v.get("desc", "")) != "":
		txt += " " + str(v.desc)
	return txt
