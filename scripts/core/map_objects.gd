class_name MapObjects
extends RefCounted
## Things on the map that creatures can interact with, following the 2014 rules:
##   * Breakable walls and furniture: object Armor Class by material and hit points by size (DMG p.246-247).
##     Objects are immune to poison and psychic damage. A broken wall leaves rubble (difficult terrain).
##   * Objects you can pick up and use as improvised weapons (PHB p.147-148): something that resembles a
##     weapon is used as that weapon (a table leg is a club), anything else deals 1d4 with no proficiency
##     bonus. Any of them can be thrown (range 20/60 ft). You can only wield what you can carry
##     (Strength score × 15 lb, doubled for each size above Medium, halved for Tiny).
##   * Chests, crates and loot: opening one, or picking something up, is your one free object interaction on
##     your turn; another one that turn takes the Use an Object action (PHB p.190). A locked chest is opened
##     with thieves' tools (Dexterity check, proficiency for rogues and artificers) or forced open with a
##     Strength (Athletics) check. Potions of healing found inside take an action to drink or give.
##
## Objects live in state.objects: {"id", "k", "pos": Vector2i, "hp", "max_hp", "under", ...}. While an object
## is there its cell has the kind's terrain ("cell": a crate is a wall, a chest difficult terrain, a rock
## leaves the floor alone); "under" is what the cell goes back to when the object is lifted away.
## Map files store objects with "x" / "y" instead of "pos" (see to_map / from_map).

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
## Armory chat 25: walls, trees and rock that break (wall sections, lasting changes, town fines).
const BRK := preload("res://scripts/core/breakable.gd")
## Armory chat 26: digging and earthworks (pits, trenches, tunnels, caches, shaping spells).
const DIG := preload("res://scripts/core/digging.gd")
const BLD := preload("res://scripts/core/building.gd")
const HOLD := preload("res://scripts/core/strongholds.gd")   # armory chat 28: strongholds
const SIEGE := preload("res://scripts/core/siege.gd")   # armory chat 29: siege weapons & machines

## DMG p.246: object Armor Class by material.
const MAT_AC := {"cloth": 11, "glass": 13, "wood": 15, "bone": 15, "stone": 17, "iron": 19}
## DMG p.247: object hit points by size, [fragile, resilient] (the averages of 1d4 / 2d4, 1d6 / 3d6, 1d8 / 4d8, 1d10 / 5d10).
const SIZE_HP := {"tiny": [2, 5], "small": [3, 10], "medium": [4, 18], "large": [5, 27]}
## DMG p.247: objects are immune to poison and psychic damage.
const IMMUNE := ["poison", "psychic"]

## Every kind of object. cell: the terrain it gives its cell (-1 leaves the terrain alone); broken: the terrain
## left when it breaks (-1: whatever was under it). lb: weight (0 = can't be picked up). like: the weapon it is
## used as (PHB: "a table leg is akin to a club"); otherwise dmg / type are its improvised damage.
const KINDS := {
	"weak_wall": {"name": "Rotten timber wall", "mat": "wood", "size": "small", "res": true, "cell": WALL, "broken": DIFFICULT, "lb": 0,
		"desc": "Rotting planks. A few good blows break through and leave rubble."},
	"cracked_wall": {"name": "Cracked stone wall", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": DIFFICULT, "lb": 0,
		"desc": "Crumbling masonry. Enough force knocks a hole through it."},
	"crate": {"name": "Crate", "mat": "wood", "size": "small", "res": true, "cell": WALL, "broken": DIFFICULT, "lb": 50, "container": true,
		"dmg": "1d4", "type": "bludgeoning", "desc": "A heavy wooden crate. Break it open, or lift and throw it."},
	"barrel": {"name": "Barrel", "mat": "wood", "size": "small", "res": true, "cell": WALL, "broken": DIFFICULT, "lb": 70, "container": true,
		"dmg": "1d4", "type": "bludgeoning", "desc": "A full barrel. Break it open, or lift and throw it."},
	"chest": {"name": "Chest", "mat": "wood", "size": "small", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true,
		"desc": "A chest. Open it to take what's inside."},
	"stash": {"name": "Storage chest", "mat": "wood", "size": "medium", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "fixed": true, "storage": true,
		"desc": "A sturdy chest for the party's things. Store what you don't want to carry and take it back later."},
	"chair": {"name": "Chair", "mat": "wood", "size": "small", "res": false, "cell": -1, "broken": -1, "lb": 10, "dmg": "1d4", "type": "bludgeoning",
		"desc": "Improvised weapon: 1d4 bludgeoning."},
	"table_leg": {"name": "Table leg", "mat": "wood", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 3, "like": "club",
		"desc": "Akin to a club (PHB): 1d4 bludgeoning, proficiency applies."},
	"branch": {"name": "Heavy branch", "mat": "wood", "size": "small", "res": true, "cell": -1, "broken": -1, "lb": 10, "like": "greatclub",
		"desc": "Akin to a greatclub: 1d8 bludgeoning, proficiency applies."},
	"rock": {"name": "Rock", "mat": "stone", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 5, "dmg": "1d4", "type": "bludgeoning",
		"desc": "Improvised weapon: 1d4 bludgeoning, best thrown (20/60 ft)."},
	"bottle": {"name": "Bottle", "mat": "glass", "size": "tiny", "res": false, "cell": -1, "broken": -1, "lb": 2, "dmg": "1d4", "type": "bludgeoning",
		"shatter": true, "desc": "Improvised weapon: 1d4 bludgeoning. Shatters when thrown."},
	"pitchfork": {"name": "Pitchfork", "mat": "wood", "size": "small", "res": true, "cell": -1, "broken": -1, "lb": 5, "like": "trident",
		"desc": "Akin to a trident: 1d6 piercing, proficiency applies."},
	"torch": {"name": "Torch", "mat": "wood", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 1, "dmg": "1", "type": "fire",
		"desc": "A burning torch: 1 fire damage as an improvised weapon (PHB p.153)."},
	"item": {"name": "Weapon", "mat": "iron", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 3,
		"desc": "A weapon lying on the ground. Pick it up to fight with it."},
	"pile": {"name": "Loot", "mat": "cloth", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 0, "container": true, "fixed": true,
		"desc": "Whatever spilled out. Take it."},
	# Raw materials for crafting (see Crafting "raw materials" and "materials" below): an enemy camp's kit, opened
	# like a chest once its owners are dealt with, and things to gather in the wilds. `needs`: carried items, any
	# one of which is needed to work it (it can also be smashed open); `gone`: it's used up once taken.
	"anvil": {"name": "Forge and anvil", "mat": "iron", "size": "medium", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true, "fixed": true,
		"desc": "A camp forge: an anvil, a bed of coals and a heap of bar iron and scrap. Open it to take the iron stock, raw metal for smith's and tinker's work."},
	"hide_rack": {"name": "Drying rack", "mat": "wood", "size": "small", "res": false, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true,
		"desc": "Hides stretched on a frame of poles to cure. Take them: raw material for leatherworker's tools."},
	"alchemy_bench": {"name": "Alchemist's bench", "mat": "wood", "size": "small", "res": false, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true,
		"desc": "A bubbling pot among jars of salts, oils and dried herbs. Take the reagents and herbs for alchemy, poisons and herbalism."},
	"ore_vein": {"name": "Ore vein", "mat": "stone", "size": "medium", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true, "gone": true,
		"needs": ["pick_miners", "hammer", "sledgehammer"],
		"desc": "Rust-red ore glints in the rock. Work it with a miner's pick or a hammer (or smash it) to take iron stock."},
	"timber_pile": {"name": "Felled timber", "mat": "wood", "size": "medium", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "container": true, "gone": true,
		"desc": "A storm-felled trunk, dry and sound. Take what's worth working: seasoned timber for woodcarver's and carpenter's tools."},
	"herb_patch": {"name": "Herb patch", "mat": "cloth", "size": "small", "res": false, "cell": -1, "broken": -1, "lb": 0, "container": true, "gone": true, "fixed": true,
		"desc": "Healing and medicinal plants growing wild. Gather them: raw material for an herbalism kit."},
	"clay_bank": {"name": "Clay bank", "mat": "stone", "size": "small", "res": true, "cell": -1, "broken": -1, "lb": 0, "container": true, "gone": true, "fixed": true,
		"desc": "Fine grey clay in the bank by the water. Dig some out: raw material for potter's tools."},
	# Doors (see "doors" below): closed, the cell is a wall (it blocks sight and movement); open, it is floor.
	"door": {"name": "Door", "mat": "wood", "size": "medium", "res": true, "cell": WALL, "broken": FLOOR, "lb": 0, "door": true,
		"desc": "A wooden door. Closed, it blocks sight and movement. Opening or closing it is your free object interaction."},
	"iron_door": {"name": "Iron door", "mat": "iron", "size": "medium", "res": true, "cell": WALL, "broken": FLOOR, "lb": 0, "door": true,
		"desc": "A heavy iron-bound door. Closed, it blocks sight and movement. Opening or closing it is your free object interaction."},
	"secret_door": {"name": "Secret door", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": FLOOR, "lb": 0, "door": true, "secret": true,
		"desc": "A door made to look like the wall around it. Once found, it opens like any other door."},
	# A trap on a square (see "traps" below): its settings are on the object, from one of TRAPS.
	"trap": {"name": "Trap", "mat": "iron", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "trap": true,
		"desc": "A trap. Step around it, or disarm it with thieves' tools."},
	# A fixed light (see "lamps" below): bright light out to o.bright ft and dim light o.dim ft further.
	"lamp": {"name": "Lamp", "mat": "iron", "size": "tiny", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "light": true,
		"desc": "A fixed light: a lamp, brazier, sconce or fire. It lights the squares around it (walls stop the light)."},
	# People to talk to and a bounty board (see Quests): never attacked, never in a fight. Creatures walk through
	# an NPC's square but can't stop there.
	"npc": {"name": "Person", "mat": "cloth", "size": "medium", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "npc": true,
		"desc": "Someone to talk to. Walk up to them and press 💬 Talk (or click them)."},
	"board": {"name": "Bounty board", "mat": "wood", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true,
		"desc": "Notices nailed to a wooden board: work for those who can fight. Walk up and press 💬 Talk to read it."},
	# Things beside an Adventure road (Adventure "the roads"), read like a board: 1 × 1 each.
	"signpost": {"name": "Signpost", "mat": "wood", "size": "small", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A road sign: which towns lie down each road, and how far. Walk up and press 💬 Read."},
	"waymark": {"name": "Milestone shrine", "mat": "stone", "size": "small", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A roadside shrine carved with the miles to the towns down the road. Walk up and press 💬 Read."},
	# Things to use at a minor site (Sites; world generation 7), read like a board: 1 × 1 each.
	"tower_stair": {"name": "Watchtower stair", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "The stair of a ruined watchtower. Walk up and press 💬 to climb it and look out over the land."},
	"shrine": {"name": "Wayside shrine", "mat": "stone", "size": "small", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A shrine out in the wilds. Walk up and press 💬 to pray: its god may have work for the faithful."},
	"standing_stone": {"name": "Standing stone", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A carved stone at the heart of a ring. Walk up and press 💬 to study what it marks."},
	"toll_post": {"name": "Toll post", "mat": "wood", "size": "small", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "Where bandits take a toll on the road. Press 💬 from up to 40 ft away to pay, talk, or refuse."},
	# Armory chat 28 (Strongholds): the foreman of a stronghold going up, then its steward (treasury, staff, repairs).
	"hold_steward": {"name": "Steward", "mat": "cloth", "size": "medium", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "npc": true,
		"desc": "Whoever runs the party's stronghold. Walk up and press 💬 Talk: the treasury, the staff, repairs."},
	# A stair between realms (Adventure world generation 9, Realms): read like a signpost, 💬 to go down or up. 1 × 1.
	"descent": {"name": "Way down", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "Steps cut into the rock, leading down into the dark below. Walk up and press 💬 to take the party down."},
	"ascent": {"name": "Way up", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A stair climbing back up into the rock overhead. Walk up and press 💬 to take the party up."},
	# The Feywild (Adventure world generation 10, Feywild): a fairy ring and a moon-gate between the world and the
	# Feywild (💬 to cross, both ends on one square), a unicorn in its glade, a hag's stall. 1 × 1 each.
	"fey_ring": {"name": "Fairy ring", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A ring of pale mushrooms round a glowing stone. Walk up and press 💬 to step across, into the Feywild or back to the world."},
	"moon_gate": {"name": "Moon-gate", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A ring of pale stone shimmering with moonlight, joining an elf town and the eladrin court on the same ground. Walk up and press 💬 to cross."},
	# Armory chat 13: a hung Mirror of Life Trapping (AC 11, 10 hit points, vulnerable to bludgeoning) and a planar portal.
	"life_mirror": {"name": "Mirror of Life Trapping", "mat": "glass", "size": "small", "res": false, "cell": -1, "broken": -1, "lb": 0, "vuln": ["bludgeoning"],
		"desc": "A tall mirror in an ornate frame. Awake, it traps whoever meets their own eyes in it within 30 feet (DC 15 Charisma). Breaking it frees everyone inside."},
	# Armory chat 14: a Sphere of Annihilation set loose (Inventory.AF steers it; it can't be picked up or broken).
	"sphere": {"name": "Sphere of Annihilation", "mat": "iron", "size": "small", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "immune_all": true,
		"desc": "A 2-foot sphere of utter blackness: a hole in the world. Whatever it touches is gone. Within 60 feet, a DC 25 Intelligence (Arcana) check can steer it."},
	"planar_gate": {"name": "Portal", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A shimmering circle of light onto another plane. Walk up and press 💬 to step through with the party."},
	"unicorn": {"name": "Unicorn", "mat": "stone", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A unicorn in its glade. Walk up and press 💬: it may heal you or lift a curse."},
	"hag_stall": {"name": "Hag's stall", "mat": "wood", "size": "medium", "res": true, "cell": WALL, "broken": -1, "lb": 0, "fixed": true, "npc": true, "sign": true,
		"desc": "A crooked stall hung with bottles and bones. Walk up and press 💬 to see what the hag sells, and for what."},
	# Armory chat 5 (Hauling): a drawn vehicle with cargo (o.veh, o.pullers, o.store), a vessel's hold square and the
	# rest of its deck (o.of: the hold's id; walkable floor laid over the water), and Tenser's Floating Disk.
	"vehicle": {"name": "Wagon", "mat": "wood", "size": "large", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0, "storage": true,
		"desc": "A drawn vehicle. Hitch an animal to it to take it along; open it (📦) to load or unload cargo."},
	"ship": {"name": "Boat", "mat": "wood", "size": "large", "res": true, "cell": FLOOR, "broken": -1, "lb": 0, "fixed": true, "storage": true,
		"desc": "The vessel's hold: open it (📦) to stow cargo. With someone aboard, click open water to sail there."},
	"deck": {"name": "Deck", "mat": "wood", "size": "large", "res": true, "cell": FLOOR, "broken": -1, "lb": 0, "fixed": true,
		"desc": "A vessel's deck. With someone aboard, click open water to sail there."},
	"disk": {"name": "Floating disk", "mat": "stone", "size": "medium", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true, "storage": true,
		"desc": "Tenser's Floating Disk: a plane of force that carries up to 500 lb and follows its caster. Open it (📦) to load it."},
	# A lake's frozen edge in winter (Adventure world generation 8, MapStream seasons): walkable difficult terrain
	# that breaks like an object (AC 13, like glass) and leaves open water; whoever stood on it falls in, prone.
	# Cracked ice is rarer and breaks in a chain: every square of it touching a breaking one goes too. Solid ice is no
	# object, only its cell (difficult) and ground (MapGenerator.G_ICE).
	"thin_ice": {"name": "Thin ice", "mat": "glass", "size": "medium", "res": false, "cell": DIFFICULT, "broken": EngineBase.WATER, "lb": 0, "ice": true,
		"desc": "A lake's frozen edge, thin enough to break: walkable (difficult terrain), but a hard blow, an arrow or a spell cracks it open, and whoever stands on it drops into the icy water."},
	# Armory chat 25 (Building I): a 5-ft section of wall, rock or tree that has been hit (Breakable): AC, HP and damage
	# threshold by its material (o.mat). Plain walls have no object until the first hit.
	# Armory chat 26 (Digging): a dug square, its depth in o.depth (a trench under 10 ft is difficult terrain, deeper an
	# open pit; o.cell follows), and a cache the party buried (o.buried; o.store holds what is in it).
	"dug": {"name": "Pit", "mat": "stone", "size": "large", "res": true, "cell": EngineBase.PIT, "broken": -1, "lb": 0, "fixed": true,
		"desc": "A hole dug in the ground. A trench (5 ft) is hard going and gives cover; a pit is a drop (1d6 per 10 ft) that takes climbing to get out of."},
	"cache": {"name": "Buried cache", "mat": "wood", "size": "small", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true,
		"desc": "A cache in the ground. Dig it up to open it; Fill In to bury it again."},
	"wall_section": {"name": "Wall", "mat": "stone", "size": "large", "res": true, "cell": WALL, "broken": DIFFICULT, "lb": 0, "section": true,
		"desc": "A 5-ft section of wall, rock or tree. Break it (DMG object rules) to open a way through: it leaves rubble, difficult terrain."},
	"brittle_ice": {"name": "Cracked ice", "mat": "glass", "size": "small", "res": false, "cell": DIFFICULT, "broken": EngineBase.WATER, "lb": 0, "ice": true, "chain": true,
		"desc": "Ice webbed with cracks. Break one square and every square of cracked ice touching it gives way too, in a chain, dropping whoever stands on it into the water."},
	# Armory chat 27 (Building): pieces the party builds (Building). A window is a door whose open square is difficult
	# terrain (climbed through) rather than floor; a bridge span is floor over water or a chasm (o.under), falling in
	# when it breaks; a building site holds a blueprint's progress (o.bp, o.need, o.done) over its o.w x o.h squares.
	"window": {"name": "Shuttered window", "mat": "wood", "size": "medium", "res": true, "cell": WALL, "broken": FLOOR, "lb": 0, "door": true, "open_cell": DIFFICULT,
		"desc": "Shutters in a wall. Closed, they block sight; open, you can see and shoot through, and climbing through is difficult terrain."},
	"barricade": {"name": "Barricade", "mat": "wood", "size": "medium", "res": false, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0,
		"desc": "Planks and brush piled up: difficult terrain, and half cover for whoever crouches beside it against attacks from across it."},
	"bridge_span": {"name": "Bridge span", "mat": "wood", "size": "large", "res": true, "cell": FLOOR, "broken": -1, "lb": 0,
		"desc": "A 5-ft span of planks over water or a chasm. Break it and it falls in."},
	"lean_to": {"name": "Lean-to", "mat": "wood", "size": "medium", "res": false, "cell": -1, "broken": -1, "lb": 0, "fixed": true,
		"desc": "A quick shelter of branches. Resting beside it counts as sheltered (as at an inn). It falls apart in a few days."},
	# Armory chat 29 (Siege): a siege engine (o.machine: Siege.MACHINES; AC and HP set on the object), and the parts of
	# one being built or fabricated in stages (o.need, o.done, o.casts).
	"siege": {"name": "Siege engine", "mat": "wood", "size": "large", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0,
		"desc": "A siege engine. Stand beside it to crew it: load, aim and fire are each a crew member's action."},
	"siege_parts": {"name": "Siege engine parts", "mat": "wood", "size": "large", "res": true, "cell": DIFFICULT, "broken": DIFFICULT, "lb": 0,
		"desc": "Beams, ropes and fittings laid out: a siege engine waiting to be finished. Work on it with the right tools, or with more castings of Fabricate."},
	"build_site": {"name": "Building site", "mat": "wood", "size": "large", "res": true, "cell": -1, "broken": -1, "lb": 0, "fixed": true,
		"desc": "Pegs, string and stacked materials: a building waiting to be built. Work on it with the right tools."},
}
## What the DM can place by hand, in menu order.
const PLACEABLE := ["npc", "board", "chest", "stash", "door", "iron_door", "secret_door", "trap", "lamp", "crate", "barrel", "weak_wall", "cracked_wall", "chair", "table_leg", "branch", "rock", "bottle", "pitchfork", "torch"]

## Traps the DM can set (DMG p.120-123). spot: the DC to notice it (passive or Search, with spot_skill:
## perception unless it says investigation); disarm: the thieves' tools DC to disarm it (0: tools can't);
## save + dc: the saving throw (half: half damage on a success, else none); attack: an attack roll instead;
## dmg / dtype: its damage; cond: a condition on a failed save ("restrained" from a net can be broken with a
## DC 10 Strength check); fall: a pit's depth in feet (the square becomes an open pit); area: feet around the
## square that it catches (0: only the creature that set it off); rubble: leaves difficult terrain in its area.
const TRAPS := {
	"pit": {"name": "Hidden pit", "spot": 15, "disarm": 15, "fall": 10,
		"desc": "A covered pit 10 ft deep. Whoever steps on the lid falls in (1d6 bludgeoning, prone). Wedging the lid shut disarms it."},
	"spiked_pit": {"name": "Spiked pit", "spot": 15, "disarm": 15, "fall": 10, "dmg": "2d10", "dtype": "piercing",
		"desc": "A covered pit 10 ft deep with spikes at the bottom: 1d6 for the fall and 2d10 piercing."},
	"darts": {"name": "Poison darts", "spot": 15, "disarm": 15, "attack": 8, "dmg": "1d4", "dtype": "piercing",
		"poison": {"save": "con", "dc": 15, "dmg": "2d10", "dtype": "poison"},
		"desc": "A pressure plate fires darts: +8 to hit, 1d4 piercing, then a DC 15 Constitution save against 2d10 poison (half on a success)."},
	"net": {"name": "Falling net", "spot": 10, "disarm": 15, "area": 5, "cond": "restrained",
		"desc": "A tripwire drops a net over a 15-ft square: everyone under it is restrained until they break free (DC 10 Strength)."},
	"fire_jet": {"name": "Fire jet", "spot": 15, "disarm": 13, "save": "dex", "dc": 13, "dmg": "4d10", "dtype": "fire", "half": true, "area": 5,
		"desc": "A pressure plate and hidden nozzles: everyone within 5 ft makes a DC 13 Dexterity save, 4d10 fire (half on a success)."},
	"collapsing_roof": {"name": "Collapsing roof", "spot": 10, "disarm": 15, "save": "dex", "dc": 15, "dmg": "4d10", "dtype": "bludgeoning", "half": true, "area": 5, "rubble": true,
		"desc": "A tripwire brings the ceiling down: DC 15 Dexterity save, 4d10 bludgeoning (half on a success). Rubble is left behind."},
	"glyph": {"name": "Glyph of Warding", "spot": 15, "spot_skill": "investigation", "disarm": 0, "save": "dex", "dc": 15, "dmg": "5d8", "dtype": "thunder", "half": true, "area": 20,
		"desc": "A magic rune (Investigation to find it). It explodes for 5d8 thunder in a 20-ft radius, DC 15 Dexterity save for half. Thieves' tools can't disarm it."},
	# Armory chat 3: Symbol (PHB p.280). Set off, it fills a 60-ft radius for 10 minutes with its effect (o.symbol,
	# CombatEngine.SYMBOLS): everyone in it when it goes off, and anyone who enters it or ends a turn there.
	# Armory chat 8: a puff of Dust of Sneezing and Choking rigged to a lid or a door.
	"sneezing_dust": {"name": "Sneezing dust", "spot": 15, "disarm": 15, "area": 30, "sneeze": 15,
		"desc": "A cloud of dust of sneezing and choking: everyone within 30 ft who breathes makes a DC 15 Constitution save or sneezes uncontrollably, incapacitated and choking, repeating the save at the end of each turn."},
	"symbol": {"name": "Symbol", "spot": 17, "spot_skill": "investigation", "disarm": 0, "save": "wis", "dc": 17, "symbol": "fear", "area": 0,
		"desc": "A glyph of power (Investigation to find it). Set off, it fills 60 ft around it with its effect for 10 minutes: death, discord, fear, hopelessness, insanity, pain, sleep or stunning. Thieves' tools can't disarm it."},
}
## The fields of a trap the DM may change (Session dm_trap), with their limits.
const TRAP_FIELDS := {"spot": [1, 30], "disarm": [0, 30], "dc": [1, 30], "attack": [0, 20], "fall": [0, 200], "area": [0, 30]}
## How far a creature notices hidden things by passive Perception, and how far the Search action reaches.
const NOTICE_FT := 30
const SEARCH_FT := 10

## Potions found as loot (DMG p.187-188). Drinking one, or giving one to a creature within reach, is an action.
const POTIONS := {
	"potion_healing": {"name": "Potion of Healing", "heal": "2d4+2"},
	"potion_greater_healing": {"name": "Potion of Greater Healing", "heal": "4d4+4"},
	"potion_superior_healing": {"name": "Potion of Superior Healing", "heal": "8d4+8"},
}

# ================================================================ basics

static func list(s: Dictionary) -> Array:
	if not s.has("objects") or not s.objects is Array:
		s.objects = []
	return s.objects

static func kind(o: Dictionary) -> Dictionary:
	return KINDS.get(str(o.get("k", "")), {})

static func name_of(o: Dictionary) -> String:
	if str(o.get("k", "")) == "wall_section":
		return str(BRK.mat(o).name)
	if str(o.get("k", "")) == "item":
		if o.get("entry", null) is Dictionary and not o.entry.is_empty():
			return Inventory.display_name(o.entry)   # a thrown weapon: its own name (a +1 dagger)
		return str(Data.item(str(o.get("item", ""))).get("name", "Weapon"))
	return str(o.get("name", kind(o).get("name", "Object")))

static func ac_of(o: Dictionary) -> int:
	var k := kind(o)
	if str(o.get("k", "")) == "item":
		return 19
	return int(o.get("ac", MAT_AC.get(str(k.get("mat", "wood")), 15)))

## The terrain this object gives its cell (-1: leaves it alone). An object can override its kind's ("cell"):
## a crate standing among furniture keeps that cell difficult terrain instead of walling it.
static func cell_of(o: Dictionary) -> int:
	return int(o.get("cell", kind(o).get("cell", -1)))

static func base_hp(k: String) -> int:
	var d: Dictionary = KINDS.get(k, {})
	var row: Array = SIZE_HP.get(str(d.get("size", "small")), [3, 10])
	return int(row[1] if d.get("res", true) else row[0])

static func destructible(o: Dictionary) -> bool:
	return not kind(o).get("fixed", false) and int(o.get("max_hp", 0)) > 0

static func liftable(o: Dictionary) -> bool:
	return int(kind(o).get("lb", 0)) > 0

static func weight(o: Dictionary) -> int:
	return int(kind(o).get("lb", 0))

static func is_container(o: Dictionary) -> bool:
	return kind(o).get("container", false) and not o.get("opened", false) and (str(o.k) in ["chest", "pile"] or not o.get("loot", {}).is_empty())

# ================================================================ storage

## Somewhere the party can leave things and come back for them: a storage chest, or any chest that has been
## opened (and emptied of its loot). What it holds lives in o.store = {"inventory": [...], "coins": {...}},
## the same shape as a character's belongings, so Inventory's functions work on it.
static func is_storage(o: Dictionary) -> bool:
	if Hauling.is_owned(o):
		return true
	if str(o.get("k", "")) == "cache":
		return not o.get("buried", false)   # armory chat 26: open while dug up
	if kind(o).get("storage", false):
		return true
	if str(o.get("k", "")) == "chest" and o.get("opened", false) and not o.get("locked", false):
		return true
	# Opened through the loot window (polish chat 1): a loot pile, a forge or a rack keeps what nobody took yet.
	return o.get("opened", false) and o.get("store", null) is Dictionary and not store_empty(o)

static func store_of(o: Dictionary) -> Dictionary:
	if not o.get("store", null) is Dictionary:
		o.store = {}
	Inventory.list(o.store)
	Inventory.coins(o.store)
	return o.store

## Whether a chest holds nothing stored.
static func store_empty(o: Dictionary) -> bool:
	var st = o.get("store", null)
	if not st is Dictionary:
		return true
	return st.get("inventory", []).is_empty() and Inventory.coin_count(st.get("coins", {})) == 0

## Storage chests `c` can reach (within 5 ft and in sight), nearest first.
static func storage_near(eng: CombatEngine, c: Dictionary) -> Array:
	if c.is_empty() or not c.has("pos"):
		return []
	var out: Array = list(eng.s).filter(func(o): return is_storage(o) and _in_reach(eng, c, o, 5))
	out.sort_custom(func(a, b): return eng.dist_to_cell(c, a.pos) < eng.dist_to_cell(c, b.pos))
	# Armory chat 5: an owned animal's packs (and the tack fitted in them) open the same way.
	out.append_array(Hauling.packs_near(eng, c))
	return out

## A store-holder by id: an object, or an owned animal (its packs; Hauling).
static func holder(s: Dictionary, id: String) -> Dictionary:
	var o := by_id(s, id)
	if o.is_empty() and s.get("combatants", {}).has(id) and Hauling.is_owned(s.combatants[id]):
		return s.combatants[id]
	return o

## A short summary of what a chest holds ("3 items, 120 gp").
static func store_text(o: Dictionary) -> String:
	if store_empty(o):
		return "nothing"
	var st: Dictionary = o.store
	var bits: PackedStringArray = []
	var n := 0
	for e in st.get("inventory", []):
		n += int(e.get("qty", 1))
	if n > 0:
		bits.append("%d item%s" % [n, "" if n == 1 else "s"])
	if Inventory.coin_count(st.get("coins", {})) > 0:
		bits.append(Inventory.fmt_coins(st.coins))
	return ", ".join(bits)

## What a chest holds, as loot that spills onto the floor when it breaks or is taken away.
static func store_as_loot(o: Dictionary) -> Dictionary:
	if store_empty(o):
		return {}
	var l: Dictionary = {}
	for k in Inventory.COINS:
		if int(o.store.get("coins", {}).get(k, 0)) > 0:
			l[k] = int(o.store.coins[k])
	var gear: Array = []
	for e in o.store.get("inventory", []):
		var q: Dictionary = e.duplicate(true)
		q.erase("uid")
		gear.append(q)
	if not gear.is_empty():
		l.gear = gear
	return l

## Leave whatever a chest held in a loot pile on its cell (the chest broke or the DM took it away).
static func spill_store(eng: CombatEngine, o: Dictionary) -> void:
	var l := store_as_loot(o)
	o.erase("store")
	if l.is_empty():
		return
	place(eng, make("pile", o.pos, FLOOR, {"loot": l}))
	eng.log_line("  What was stored in the %s lies on the floor." % name_of(o).to_lower())

## A new object of kind `k` at `pos` (no id yet). extra: fields to set ("locked", "dc", "loot", "item"...).
static func make(k: String, pos: Vector2i, under := FLOOR, extra := {}) -> Dictionary:
	var hp := base_hp(k)
	var o := {"k": k, "pos": pos, "hp": hp, "max_hp": hp, "under": under}
	if KINDS.get(k, {}).get("light", false):
		o.merge(LAMP_DEFAULT)
	o.merge(extra, true)
	return o

## Put object `o` on the map: it gets an id and its cell takes the kind's terrain.
static func place(eng: CombatEngine, o: Dictionary) -> Dictionary:
	var k := kind(o)
	if k.is_empty() or not eng.in_bounds(o.pos):
		return {}
	o.id = eng.new_id("o")
	var c := cell_of(o)
	if c >= 0:
		o.under = _base_terrain(eng.cell(o.pos)) if not o.has("under") else int(o.under)
		eng.set_cell(o.pos, c)
	list(eng.s).append(o)
	if str(o.get("k", "")) == "siege":
		SIEGE._note_towers(eng.s)   # armory chat 29: los() looks for siege towers only when there are some
	return o

## What a cell is under an object: never a wall (a crate dropped next to a wall stands on floor).
static func _base_terrain(v: int) -> int:
	return v if v in [FLOOR, DIFFICULT, EngineBase.WATER] else FLOOR

static func at(s: Dictionary, p: Vector2i) -> Array:
	return list(s).filter(func(o): return o.pos == p)

static func by_id(s: Dictionary, id: String) -> Dictionary:
	for o in list(s):
		if str(o.get("id", "")) == id:
			return o
	return {}

## Take object `o` off the map; its cell goes back to `terrain` (-1: what was under it, if the object set the cell).
static func remove(eng: CombatEngine, o: Dictionary, terrain := -1) -> void:
	list(eng.s).erase(o)
	var k := kind(o)
	if cell_of(o) >= 0 or terrain >= 0:
		var v := terrain if terrain >= 0 else int(o.get("under", FLOOR))
		# Another object still standing there keeps the cell as it is.
		if at(eng.s, o.pos).any(func(q): return cell_of(q) >= 0):
			return
		eng.set_cell(o.pos, v)

# ================================================================ doors
# A door is an object whose square is a wall while it is closed (so it blocks sight and movement through
# the usual rules) and floor while it is open (o.open, with o.cell following it). Opening or closing one is
# the free object interaction of a turn (PHB p.190). A locked door (o.locked, o.dc) is picked with thieves'
# tools or forced with Strength (Athletics), like a chest, or broken down. A secret door looks like wall to
# the players until someone finds it (o.found: passive Perception on sight, or the Search action).

static func is_door(o: Dictionary) -> bool:
	return kind(o).get("door", false)

static func is_trap(o: Dictionary) -> bool:
	return kind(o).get("trap", false)

static func is_secret(o: Dictionary) -> bool:
	return is_door(o) and (kind(o).get("secret", false) or o.get("secret", false))

## Hidden from the players: a trap or a secret door nobody has found yet. Players' screens don't draw it and
## no action can be aimed at it.
static func hidden(o: Dictionary) -> bool:
	if str(o.get("k", "")) == "cache":
		return o.get("buried", false) and not o.get("found", false)   # armory chat 26: a cache nobody knows is buried here
	return (is_trap(o) or is_secret(o)) and not o.get("found", false)


# ================================================================ lamps
# A lamp object is a light fixed to its square (lamps, braziers, sconces, a campfire; also the lights a Universal
# VTT file carries): bright light out to o.bright ft, dim light o.dim ft further, unless o.out (put out). A lamp
# with o.on_picture is part of the background picture: the players see only its light, the DM a small marker.

const LAMP_DEFAULT := {"bright": 20, "dim": 20}
const LAMP_MAX_FT := 120

static func is_lamp(o: Dictionary) -> bool:
	return kind(o).get("light", false)

static func make_lamp(pos: Vector2i, bright := 20, dim := 20, extra := {}) -> Dictionary:
	var o := make("lamp", pos, FLOOR, {"bright": clampi(bright, 0, LAMP_MAX_FT), "dim": clampi(dim, 0, LAMP_MAX_FT)})
	clean_lamp_into(o, extra)
	return o

## A lamp's settings from a map file or a DM's edit (`q`), checked, onto lamp object `o`.
static func clean_lamp_into(o: Dictionary, q: Dictionary) -> void:
	for k in ["bright", "dim"]:
		if q.has(k):
			o[k] = clampi(int(q[k]) / 5 * 5, 0, LAMP_MAX_FT)
		elif not o.has(k):
			o[k] = int(LAMP_DEFAULT[k])
	for k in ["out", "on_picture"]:
		if q.has(k):
			o[k] = bool(q[k])
	var nm := str(q.get("name", "")).strip_edges().left(40)
	if nm != "":
		o.name = nm

## Whether lamp `o` gives light now.
static func lamp_lit(o: Dictionary) -> bool:
	return int(o.get("bright", 0)) + int(o.get("dim", 0)) > 0 and is_lamp(o) and not o.get("out", false) and int(o.get("hp", 1)) > 0
static func door_at(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in list(s):
		if o.pos == p and is_door(o):
			return o
	return {}

## Open or close door `o`: its square becomes floor or wall again.
## `who`: the creature opening it, if any (a readied action aimed at whoever opens the door shoots it first).
static func set_door(eng: EngineBase, o: Dictionary, open: bool, who: Dictionary = {}) -> void:
	# Readied actions (the Ready action) that wait for this door, or for an enemy to come into view through it.
	var ce: CombatEngine = eng as CombatEngine
	var watch: Dictionary = ce.readied_watch() if open and not o.get("open", false) and ce != null and ce._any_readied() else {}
	o.open = open
	o.cell = int(kind(o).get("open_cell", FLOOR)) if open else WALL   # (a window's open square is climbed through)
	eng.set_cell(o.pos, int(o.cell))
	if not watch.is_empty():
		ce.readied_check(watch, who, o)

## Why door `o` can't be closed now ("" when it can): someone or something is in the doorway.
static func close_blocked(eng: EngineBase, o: Dictionary) -> String:
	var who: Dictionary = eng.creature_at(o.pos)
	if not who.is_empty():
		return "%s is standing in the doorway" % str(who.name)
	if at(eng.s, o.pos).any(func(q): return q != o and not is_trap(q)):
		return "something is in the doorway"
	return ""

## Whether `c` opens doors by itself as it moves (a monster the AI plays): one that can think and handle a door
## (Intelligence 4 or more), not a player's character. The DM's choice (2026-11, plan chat 9).
static func opens_doors(c: Dictionary) -> bool:
	if c.get("kind", "") == "pc" or c.get("kind", "") == "" or int(c.get("owner", 1)) != 1:
		return false
	return int(c.get("scores", {}).get("int", 10)) >= 4

## A closed door `c` may walk through, opening it on the way (see opens_doors): found, not locked.
static func door_passable(eng: EngineBase, c: Dictionary, p: Vector2i) -> bool:
	var d := door_at(eng.s, p)
	if d.is_empty() or d.get("open", false) or d.get("locked", false) or d.get("glued", false) or is_secret(d):
		return false
	if eng.s.get("in_combat", false) and c.get("turn", {}).get("obj_used", false):
		return false
	return opens_doors(c)

## `c` opens door `d` in its way as it moves (a monster): its free object interaction in a fight.
static func open_on_the_way(eng: CombatEngine, c: Dictionary, d: Dictionary) -> bool:
	if eng.s.in_combat:
		if c.get("turn", {}).get("obj_used", false):
			return false
		c.turn.obj_used = true
	eng.log_line("%s opens the %s." % [eng.nm(c), name_of(d).to_lower()])
	eng.sfx("door", c.id)
	set_door(eng, d, true, c)
	return true

# ================================================================ traps
# A trap is an object on a square, set up from one of TRAPS (its fields are copied onto the object so the DM
# can change them): o.armed, o.found, o.spot, o.disarm, o.save, o.dc, o.half, o.attack, o.dmg, o.dtype,
# o.poison, o.cond, o.fall, o.area, o.rubble. A creature of the party that walks onto an armed trap sets it
# off (flying creatures pass over); monsters know their lair's traps unless the trap is set to catch anyone
# (o.any). Following the DM's choice, it all happens by itself: passive Perception spots a trap that comes
# into view, and stepping on one that nobody spotted stops the move and springs it.

## A new trap object from preset `tid` at `pos` (not placed yet).
static func make_trap(tid: String, pos: Vector2i) -> Dictionary:
	var t: Dictionary = TRAPS.get(tid, TRAPS.pit)
	var o := make("trap", pos, FLOOR, {"trap": tid if TRAPS.has(tid) else "pit", "armed": true, "found": false})
	for k in t:
		if k != "desc":
			o[k] = t[k].duplicate(true) if t[k] is Dictionary else t[k]
	return o

## The armed trap on square p, or {}.
static func trap_at(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in list(s):
		if o.pos == p and is_trap(o) and o.get("armed", true):
			return o
	return {}

## Whether trap `o` goes off under creature `c`.
static func catches(eng: EngineBase, o: Dictionary, c: Dictionary) -> bool:
	if not o.get("armed", true) or not eng.alive(c):
		return false
	# Armory chat 3: a caster's glyph spares its own side (the password they share), and may be set to spare, or
	# to wait for, creatures of an alignment (Glyph of Warding, Symbol: Rules.WARDS).
	if str(o.get("safe_team", "")) != "" and str(c.get("team", "")) == str(o.safe_team):
		return false
	if not Rules.ward_lets(str(o.get("ward", "")), c):
		return false
	if not o.get("any", false) and str(c.get("team", "")) != "party":
		return false
	# Pressure plates, lids and tripwires: something flying passes over them (a glyph goes off all the same).
	var flying: bool = (int(c.get("fly", 0)) > 0 and c.get("form", {}).is_empty()) or eng.mod_sum(c, "fly") > 0
	return not flying or str(o.get("trap", "")) == "glyph"

## A known trap a creature of the party won't walk across on its way somewhere else (it may still step on it).
static func avoids(eng: EngineBase, c: Dictionary, p: Vector2i) -> bool:
	var o := trap_at(eng.s, p)
	# Armory chat 26: "found" is what the party knows; a trap a side set for others (a covered pit, a glyph) is news to them.
	if not o.is_empty() and str(o.get("safe_team", "")) != "" and str(c.get("team", "")) != str(o.safe_team):
		return false
	return not o.is_empty() and o.get("found", false) and catches(eng, o, c)

## A short description of a trap's effect, for tips and the DM's panel.
static func trap_text(o: Dictionary) -> String:
	var bits: PackedStringArray = []
	if int(o.get("fall", 0)) > 0:
		bits.append("%d-ft pit (%dd6)" % [int(o.fall), maxi(1, int(o.fall) / 10)])
	if int(o.get("attack", 0)) > 0:
		bits.append("+%d to hit" % int(o.attack))
	elif str(o.get("save", "")) != "":
		bits.append("DC %d %s save" % [int(o.get("dc", 10)), str(o.save).to_upper()])
	if str(o.get("dmg", "")) != "":
		bits.append("%s %s%s" % [str(o.dmg), str(o.get("dtype", "")), " (half on a save)" if o.get("half", false) else ""])
	var po = o.get("poison", {})
	if po is Dictionary and not po.is_empty():
		bits.append("then DC %d %s, %s %s" % [int(po.get("dc", 10)), str(po.get("save", "con")).to_upper(), str(po.get("dmg", "")), str(po.get("dtype", "poison"))])
	if str(o.get("cond", "")) != "":
		bits.append(str(o.cond))
	if int(o.get("area", 0)) > 0:
		bits.append("%d ft around" % int(o.area))
	return ", ".join(bits)

## Party creatures notice hidden traps and secret doors they can see within NOTICE_FT, by passive Perception
## (passive Investigation for a trap that says so), -5 in dim light. `who`: only these creatures look (a creature
## that just took a step); empty: the whole party. Returns the objects found.
static func notice(eng: EngineBase, who: Array = []) -> Array:
	var found: Array = []
	var secrets: Array = list(eng.s).filter(func(o): return hidden(o))
	if secrets.is_empty():
		return found
	var viewers: Array = who if not who.is_empty() else eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "party")
	for o in secrets:
		for c in viewers:
			if not _looks(eng, c) or eng.dist_to_cell(c, o.pos) > NOTICE_FT or not _sees_cell(eng, c, o.pos):
				continue
			var skill := str(o.get("spot_skill", "perception"))
			var score: int = eng.passive_score(c, skill)
			if Lighting.seen_level(eng, c, o.pos) == Lighting.DIM:
				score -= 5
			if score >= int(o.get("spot", 15)):
				_reveal(eng, o, c, "passive %s %d" % [skill.capitalize(), score])
				found.append(o)
				break
	return found

static func _looks(eng: EngineBase, c: Dictionary) -> bool:
	return eng.alive(c) and int(c.get("hp", 0)) > 0 and c.has("pos") and not eng.is_incapacitated(c) \
		and not eng.has_cond(c, "blinded") and eng.rope_space(c) == ""

## Whether `c` can see square p: a line of sight from one of its squares, and enough light for its eyes.
static func _sees_cell(eng: EngineBase, c: Dictionary, p: Vector2i) -> bool:
	if Lighting.seen_level(eng, c, p) == Lighting.DARK:
		return false
	for q in eng.occupied_cells(c):
		if eng.los_cells(q, p):
			return true
	return false

static func _reveal(eng: EngineBase, o: Dictionary, c: Dictionary, how: String) -> void:
	o.found = true
	var cache := str(o.get("k", "")) == "cache"
	var what := "a secret door" if is_door(o) else ("a patch of freshly turned earth: something is buried here" if cache else "a trap (%s)" % name_of(o).to_lower())
	eng.log_line("[color=#ffd166]🔍 %s finds %s (%s).[/color]" % [eng.nm(c), what, how])
	eng.float_text(str(c.id), "Secret door!" if is_door(o) else ("Disturbed earth!" if cache else "Trap!"), "#ffd166")
	if cache:
		DIG._record(eng, o)
		return
	eng.sfx("danger", str(c.id))

## The Search action (PHB p.192-193): a Wisdom (Perception) check, Intelligence (Investigation) for a trap that
## needs it, against every hidden trap and secret door within SEARCH_FT that `c` can see.
static func search(eng: CombatEngine, c: Dictionary) -> Array:
	var near: Array = list(eng.s).filter(func(o): return hidden(o) and eng.dist_to_cell(c, o.pos) <= SEARCH_FT and _sees_cell(eng, c, o.pos))
	var rolls := {}
	var found: Array = []
	for skill in ["perception", "investigation"]:
		var r: Dictionary = eng.ability_check(c, {"skill": skill, "label": skill.capitalize(), "log": false})
		rolls[skill] = int(r.total)
	eng.log_line("%s searches the area (Perception %d, Investigation %d)." % [eng.nm(c), int(rolls.perception), int(rolls.investigation)])
	for o in near:
		var skill := str(o.get("spot_skill", "perception"))
		if int(rolls.get(skill, 0)) >= int(o.get("spot", 15)):
			_reveal(eng, o, c, "%s %d" % [skill.capitalize(), int(rolls[skill])])
			found.append(o)
	if found.is_empty():
		eng.log_line("  [color=#888]%s finds nothing.[/color]" % eng.nm(c))
	return found

## Trap `o` goes off: `c` set it off (it is caught even if the trap only hurts whoever is on its square).
static func spring(eng: CombatEngine, o: Dictionary, c: Dictionary) -> void:
	o.armed = false
	o.found = true
	eng.log_line("[color=#ff9c8f][b]⚠ %s sets off a trap: %s![/b][/color]" % [eng.nm(c), name_of(o)])
	eng.float_text(str(c.id), name_of(o), "#ff9c8f")
	eng.sfx("trap", str(c.id))
	if str(o.get("trap", "")) == "symbol":
		eng.symbol_activate(o, c)
		return
	var area := int(o.get("area", 0)) / 5
	var victims: Array = []
	if area <= 0:
		victims.append(c)
		var up: Dictionary = eng.rider_of(c) if c.has("rider") else {}
		if not up.is_empty():
			victims.append(up)
	else:
		for t in eng.all_combatants():
			if eng.alive(t) and t.has("pos") and eng.rope_space(t) == "" and eng.occupied_cells(t).any(func(q): return eng.cheb(q, o.pos) <= area):
				victims.append(t)
		var cells: Array = []
		for dx in range(-area, area + 1):
			for dy in range(-area, area + 1):
				var q: Vector2i = o.pos + Vector2i(dx, dy)
				if eng.in_bounds(q) and eng.cell(q) != WALL:
					cells.append(q)
		eng.fx("burst", o.pos, o.pos, "#ff9c6a" if str(o.get("dtype", "")) == "fire" else "#c8a070", cells, "")
		if o.get("rubble", false):
			var props: Array = eng.s.get("props", [])
			for q in cells:
				if eng.cell(q) == FLOOR:
					eng.set_cell(q, DIFFICULT)
					props.append({"k": "rubble", "x": q.x, "y": q.y})
			eng.s.props = props
	var fallers: Array = []
	for t in victims:
		_trap_hits(eng, o, t)
		if int(o.get("fall", 0)) > 0 and eng.alive(t):
			fallers.append(t.id)
	if int(o.get("fall", 0)) > 0:
		# The lid gives way: the square is an open pit from now on (whoever fell in climbs out on their move).
		o.cell = EngineBase.PIT
		o.under = FLOOR
		eng.set_cell(o.pos, EngineBase.PIT)
		if not fallers.is_empty():
			eng.fall(fallers, int(o.fall))
	for t in victims:
		eng.sync_move(t)

## What trap `o` does to one creature `t`: an attack roll or a saving throw, damage, poison, a condition.
static func _trap_hits(eng: CombatEngine, o: Dictionary, t: Dictionary) -> void:
	var dmg := str(o.get("dmg", ""))
	var dtype := str(o.get("dtype", "bludgeoning"))
	var hit := true
	var mult := 1.0
	if int(o.get("attack", 0)) > 0:
		var rr: Dictionary = Dice.roll_d20(0)
		var total := int(rr.roll) + int(o.attack)
		var ac: int = eng.eff_ac(t)
		hit = int(rr.roll) == 20 or (int(rr.roll) != 1 and total >= ac)
		eng.dice_event(str(t.id), name_of(o), EngineBase.d20_faces(rr), int(o.attack), total, "HIT" if hit else "MISS", str(t.id))
		eng.log_line("  The %s %s %s (%d vs AC %d)." % [name_of(o).to_lower(), "hits" if hit else "misses", eng.nm(t), total, ac])
	elif str(o.get("save", "")) != "":
		var ok: bool = eng.saving_throw(t, str(o.save), int(o.get("dc", 10)), {}, {"dmg_type": dtype, "cond": str(o.get("cond", ""))})
		hit = not ok
		# Evasion (monk and rogue 7th) and Circle of Power: the same rule as any save for half damage.
		mult = float(eng.save_dmg(t, str(o.save), ok, 100, o.get("half", false), o.get("magic", false) or str(o.get("preset", "")) in ["glyph", "symbol"])) / 100.0
	if dmg != "" and mult > 0.0:
		var amount := int(floor(Dice.roll(dmg).total * mult))
		if amount > 0:
			eng.apply_damage(t, [{"amount": amount, "type": dtype}], {}, {"trap": true})
	if not hit:
		return
	if int(o.get("sneeze", 0)) > 0:
		Inventory.sneeze(eng, t, int(o.sneeze))
	var po = o.get("poison", {})
	if po is Dictionary and not po.is_empty() and eng.alive(t):
		var pok: bool = eng.saving_throw(t, str(po.get("save", "con")), int(po.get("dc", 10)), {}, {"dmg_type": str(po.get("dtype", "poison"))})
		var pa := int(Dice.roll(str(po.get("dmg", "1d10"))).total)
		if pok:
			pa = pa / 2
		if pa > 0:
			eng.apply_damage(t, [{"amount": pa, "type": str(po.get("dtype", "poison"))}], {}, {"trap": true})
	match str(o.get("cond", "")):
		"restrained":
			if not str(t.get("size", "medium")) in ["huge", "gargantuan"]:
				eng.add_effect(t, {"name": "Netted", "cond": "restrained", "net": true, "src": t.id, "rounds": 9999, "tick_cid": "none",
					"escape_dc": 10, "escape_with": ["str"]})
				eng.log_line("  %s is caught in the net (DC 10 Strength check to break free)." % eng.nm(t))
		"poisoned":
			eng.add_effect(t, {"name": "Poisoned", "cond": "poisoned", "src": t.id, "rounds": 600, "tick_cid": t.id})
		"prone":
			if not eng.has_cond(t, "prone"):
				eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 99, "tick_cid": t.id})

## Disarm a found trap with thieves' tools (DMG p.120): a Dexterity check against o.disarm. Failing by 5 or more
## sets it off.
static func _disarm(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	var dc := int(o.get("disarm", 15))
	var b := Crafting.check_bonus(c, "thieves_tools", "dex") if c.get("kind", "") == "pc" and c.has("tools") else int(c.get("mods", {}).get("dex", 0)) + (int(c.get("prof", 2)) if _has_thieves_tools(c) else 0)
	var adv := -1 if eng.has_cond(c, "poisoned") or eng.has_cond(c, "frightened") or eng.exhaustion(c) >= 1 else 0
	var rr: Dictionary = Dice.roll_d20(adv, c.get("tags", {}).has("halfling_lucky"))
	var total := int(rr.roll) + b
	eng.dice_event(c.id, "Disarm trap", EngineBase.d20_faces(rr), b, total, "SUCCESS" if total >= dc else "FAIL")
	if total >= dc:
		o.armed = false
		eng.log_line("%s disarms the %s (thieves' tools %d vs DC %d)." % [eng.nm(c), name_of(o).to_lower(), total, dc])
		eng.sfx("unlock", c.id)
	elif total <= dc - 5:
		eng.log_line("%s fumbles with the %s (thieves' tools %d vs DC %d) and sets it off!" % [eng.nm(c), name_of(o).to_lower(), total, dc])
		spring(eng, o, c)
	else:
		eng.log_line("%s fails to disarm the %s (thieves' tools %d vs DC %d)." % [eng.nm(c), name_of(o).to_lower(), total, dc])

# ================================================================ strength and carrying

## PHB p.176: carrying capacity is Strength × 15 lb, doubled for each size category above Medium
## (halved for Tiny); Powerful Build counts as one size larger.
static func carry_capacity(c: Dictionary) -> int:
	var st: int = int(c.get("scores", {}).get("str", 10))
	var mult: float = {"tiny": 0.5, "small": 1.0, "medium": 1.0, "large": 2.0, "huge": 4.0, "gargantuan": 8.0}.get(str(c.get("size", "medium")), 1.0)
	if c.get("tags", {}).has("powerful_build"):
		mult *= 2.0
	return int(st * 15 * mult)

static func held(c: Dictionary) -> Dictionary:
	var h = c.get("held_obj", {})
	return h if h is Dictionary else {}

# ================================================================ improvised weapons

## Whether `c` is proficient with weapon `w` (an items.json entry). Monsters are proficient with weapons.
static func _proficient(c: Dictionary, w: Dictionary) -> bool:
	if c.get("kind", "") != "pc":
		return true
	var profs: Array = c.get("weapon_prof", [])
	return str(w.get("category", "")) in profs or str(w.get("id", "")) in profs

## The attack `c` makes with held object `o` (thrown = a ranged throw). PHB p.147-148.
static func improvised_attack(eng: CombatEngine, c: Dictionary, o: Dictionary, thrown: bool) -> Dictionary:
	var k := kind(o)
	var like_id := str(o.get("item", "")) if str(o.get("k", "")) == "item" else str(k.get("like", ""))
	var w: Dictionary = Data.item(like_id) if like_id != "" else {}
	var mods: Dictionary = c.get("mods", {})
	var strm := int(mods.get("str", 0))
	var dexm := int(mods.get("dex", 0))
	var nm := name_of(o)
	var die: String
	var dtype: String
	var prof := false
	var ability := "str"
	var real_thrown := false
	var props: Array = []
	if not w.is_empty():
		# Resembles (or is) a real weapon: use it as that weapon.
		die = str(w.damage)
		dtype = str(w.type)
		prof = _proficient(c, w)
		props = w.get("props", [])
		if "finesse" in props and dexm > strm:
			ability = "dex"
		if not w.get("melee", true):
			ability = "dex"
		real_thrown = "thrown" in props
	else:
		die = str(k.get("dmg", "1d4"))
		dtype = str(k.get("type", "bludgeoning"))
		# Tavern Brawler (if the game has it) makes you proficient with improvised weapons.
		prof = "tavern_brawler" in c.get("feats", [])
	var bonus := int(mods.get(ability, 0))
	var to_hit := bonus + (int(c.get("prof", 2)) if prof else 0)
	var dmg := Dice.add(die, str(bonus)) if bonus != 0 else die
	var atk := {"id": "held" if not thrown else "held_throw", "name": ("Throw " if thrown else "") + nm, "weapon": "", "melee": not thrown,
		"ability": ability, "to_hit": to_hit, "damage": [{"dice": dmg, "type": dtype}], "die": die, "reach": 10 if "reach" in props else 5,
		"range": 0, "long_range": 0, "props": props, "magic": false, "finesse": "finesse" in props, "heavy": "heavy" in props,
		"held_obj": true, "improvised": w.is_empty(),
		"desc": ("Improvised weapon%s." % ("" if prof else ", no proficiency bonus")) if w.is_empty() else ("Used as a %s." % str(w.name).to_lower())}
	if thrown:
		# A thrown weapon keeps its own range; anything else thrown is improvised: 20/60 ft (PHB p.148).
		atk.range = int(w.get("range", 20)) if real_thrown else 20
		atk.long_range = int(w.get("long_range", 60)) if real_thrown else 60
		atk.thrown = true
		if not real_thrown and not w.is_empty():
			# A melee weapon that isn't made for throwing is an improvised weapon when thrown.
			atk.damage = [{"dice": Dice.add("1d4", str(strm)) if strm != 0 else "1d4", "type": dtype}]
			atk.to_hit = strm + (int(c.get("prof", 2)) if "tavern_brawler" in c.get("feats", []) else 0)
			atk.ability = "str"
			atk.improvised = true
			atk.desc = "Thrown, it's an improvised weapon: 1d4, no proficiency bonus."
	return atk

# ================================================================ actions

## The best spell-attack cantrip c knows, as an attack on an object: {"name", "melee", "to_hit", "damage" [{dice, type}],
## "range" / "reach" (ft), "spell_attack"}; {} when c knows none. Damage scales with level as the spell does (one
## beam of Eldritch Blast).
static func _cantrip_attack(eng: CombatEngine, c: Dictionary) -> Dictionary:
	var best := {}
	var best_avg := -1.0
	var cl := int(c.get("cl", c.get("level", 1)))
	var tier := 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	for e in c.get("casting", []):
		var ids: Array = e.get("spells", []) + e.get("at_will", [])
		for sid in ids:
			var sp: Dictionary = Data.spell(str(sid))
			var cb = sp.get("combat", null)
			if sp.is_empty() or int(sp.get("level", 0)) != 0 or not cb is Dictionary or not cb.get("attack", null) in ["ranged", "melee"] or cb.get("damage", []).is_empty():
				continue
			if str(cb.get("special", "")) == "magic_stone":
				continue
			var dmg: Array = []
			var avg := 0.0
			for d in cb.damage:
				var dice := str(d.dice) if cb.get("beams_scale", false) else Dice.scale_dice(str(d.dice), tier)
				dmg.append({"dice": dice, "type": str(d.get("type", "force"))})
				avg += Dice.average(dice)
			if avg > best_avg:
				best_avg = avg
				var melee: bool = str(cb.attack) == "melee"
				best = {"name": str(sp.name), "melee": melee, "to_hit": int(e.get("attack", 0)), "damage": dmg, "range": maxi(5, int(sp.get("range", 30))),
					"long_range": 0, "reach": 5, "magic": true, "spell_attack": true}
	return best

## Object actions for `c` (added to CombatEngine.get_actions). kind "object" actions run through execute();
## attacks with a held object are ordinary weapon actions (kind "weapon").
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	var objs: Array = list(eng.s)
	var h := held(c)
	var t: Dictionary = c.get("turn", {})
	var free_left: bool = not eng.s.in_combat or not t.get("obj_used", false)
	var interact_cost := "free" if free_left else "action"
	var use_note := "" if free_left else " (Use an Object: you've had your free object interaction this turn)"
	if not h.is_empty():
		var melee := improvised_attack(eng, c, h, false)
		var throw := improvised_attack(eng, c, h, true)
		out.append(eng._act("atk:held", melee.name, "weapon", "attack", "enemy", int(melee.reach), eng._weapon_desc(melee), {"atk": melee, "cat": "attack"}))
		out.append(eng._act("atk:held_throw", throw.name, "weapon", "attack", "enemy", int(throw.long_range), eng._weapon_desc(throw), {"atk": throw, "cat": "attack"}))
		out.append(eng._act("obj_drop", "Drop " + name_of(h), "object", "free", "self", 0, "Let go of it (no action needed). It lands in your space, or beside you if it's bulky.", {"cat": "basic"}))
	# Armory chat 25: with a changeable world (Breakable) walls, trees and rock can be attacked too. With nothing else
	# breakable about, these sit in the More fold (no new buttons on the bar).
	var loose := objs.any(func(o): return destructible(o) and not BRK.is_section(o))
	if loose or BRK.on(eng.s):
		var n0 := out.size()
		var best := _best_attack(eng, c, true)
		if not best.is_empty():
			out.append(eng._act("obj_smash", "Attack Object", "object", "attack", "object", int(best.reach), "Replaces one attack: hit a wall, crate, chest or other object with %s (%s to hit). Objects have AC by material and HP by size (DMG); they're immune to poison and psychic damage." % [best.name, Rules.fmt_mod(int(best.to_hit))], {"cat": "basic", "atk": best}))
		var rbest := _best_attack(eng, c, false)
		if not rbest.is_empty():
			out.append(eng._act("obj_shoot", "Shoot Object", "object", "attack", "object", int(rbest.long_range if int(rbest.long_range) > 0 else rbest.range), "Replaces one attack: shoot or throw at an object with %s (%s to hit)." % [rbest.name, Rules.fmt_mod(int(rbest.to_hit))], {"cat": "basic", "atk": rbest}))
		# A spell-attack cantrip (Fire Bolt, Ray of Frost...) cast at an object: the caster's action.
		var cant := _cantrip_attack(eng, c)
		if not cant.is_empty():
			out.append(eng._act("obj_cantrip", "Cantrip at Object", "object", "action", "object", int(cant.reach) if cant.melee else int(cant.range), "Your action: cast %s at an object (%s to hit, %s). Ice, crates, doors and walls break like any object." % [cant.name, Rules.fmt_mod(int(cant.to_hit)), " + ".join(cant.damage.map(func(d): return "%s %s" % [d.dice, d.type]))], {"cat": "basic", "atk": cant}))
		# Disintegrate cast at an object (PHB): a Large or smaller object is gone, a wall loses a 10-ft cube.
		if eng.knows_spell(c, "disintegrate") and c.has("slots_max"):
			var dl := eng.lowest_slot(c, 6)
			var di := eng._act("obj_disint", "Disintegrate Object", "object", "action", "object", 60,
				"Your action and a spell slot of 6th level or higher: cast Disintegrate at an object or a wall within 60 ft. A Large or smaller object turns to dust; a wall loses a 10-ft cube.", {"cat": "basic", "slot": dl})
			if dl <= 0:
				di.enabled = false
				di.reason = "No spell slot of 6th level or higher left"
			out.append(di)
		if not loose:
			for i in range(n0, out.size()):
				out[i].more = true
	if objs.any(func(o): return liftable(o)):
		var a := eng._act("obj_lift", "Pick Up", "object", interact_cost, "object", 5, "Pick up an object within 5 ft: swing it or throw it as an improvised weapon. You can wield up to %d lb (Strength × 15)%s." % [carry_capacity(c), use_note], {"cat": "basic"})
		if not h.is_empty():
			a.enabled = false
			a.reason = "Your hands are full: drop the %s first" % name_of(h).to_lower()
		out.append(a)
	if objs.any(func(o): return is_container(o)):
		out.append(eng._act("obj_open", "Open / Loot", "object", interact_cost, "object", 5, "Open a chest (or a broken crate) within 5 ft and take what's inside%s." % use_note, {"cat": "basic"}))
	if objs.any(func(o): return is_door(o) and not hidden(o)):
		out.append(eng._act("obj_door", "Open / Close Door", "object", interact_cost, "object", 5, "Open or close a door within 5 ft%s. A closed door blocks sight and movement; a locked one has to be picked, forced or broken first." % use_note, {"cat": "basic"}))
	# Armory chat 27: a door the party built: it has the key.
	if objs.any(func(o): return BLD.own_door(c, o) and not o.get("open", false)):
		out.append(eng._act("obj_lock", "Lock / Unlock Door", "object", interact_cost, "object", 5, "Lock or unlock a door or window your party built, within 5 ft (you have the key)%s." % use_note, {"cat": "basic", "more": true}))
	if objs.any(func(o): return is_trap(o) and o.get("found", false) and o.get("armed", true)):
		var da :=eng._act("obj_disarm", "Disarm Trap", "object", "action", "object", 5, "Dexterity check with thieves' tools against the trap's DC. Fail by 5 or more and it goes off.", {"cat": "basic"})
		if not _carries_thieves_tools(c):
			da.enabled = false
			da.reason = "No thieves' tools in your pack"
		out.append(da)
	# The Search action: look for traps and secret doors nearby (PHB p.192).
	if str(c.get("team", "")) == "party" and c.get("kind", "") in ["pc", "summon"]:
		out.append(eng._act("search", "Search", "object", "action" if eng.s.in_combat else "free", "self", 0,
			"Look for hidden traps and secret doors within %d ft that you can see: a Wisdom (Perception) check (Intelligence (Investigation) for magic runes) against each one's DC. Takes an action in a fight." % SEARCH_FT, {"cat": "basic"}))
	if objs.any(func(o): return o.get("locked", false) and not o.get("opened", false) and not hidden(o) and not (is_door(o) and o.get("open", false))):
		var prof := _has_thieves_tools(c)
		var pa := eng._act("obj_picklock", "Pick Lock", "object", "action", "object", 5, "Dexterity check with thieves' tools against the lock's DC%s." % (" (proficient: + proficiency bonus)" if prof else " (not proficient: Dexterity only)"), {"cat": "basic"})
		# PHB p.154: picking a lock takes thieves' tools.
		if not _carries_thieves_tools(c):
			pa.enabled = false
			pa.reason = "No thieves' tools in your pack"
		out.append(pa)
		out.append(eng._act("obj_force", "Force Open", "object", "action", "object", 5, "Strength (Athletics) check against the lock's DC to break the lock or wrench the lid open.", {"cat": "basic"}))
	# A weapon lying on the ground (or held) can go into the pack instead (Inventory).
	if c.get("kind", "") == "pc":
		if objs.any(func(o): return str(o.get("k", "")) == "item"):
			out.append(eng._act("obj_stow", "Stow Weapon", "object", interact_cost, "object", 5, "Pick up a weapon within 5 ft and put it in your pack, to keep it after the fight%s." % use_note, {"cat": "basic"}))
		if str(h.get("k", "")) == "item":
			out.append(eng._act("obj_stow_held", "Stow " + name_of(h), "object", interact_cost, "self", 0, "Put the weapon you're holding into your pack%s." % use_note, {"cat": "basic"}))
		# The bodies of slain monsters can be searched for the coins they carried (DMG individual treasure).
		if not corpses(eng).is_empty():
			out.append(eng._act("obj_search", "Search Body", "object", "action" if eng.s.in_combat else "free", "object", 5,
				"Go through the pockets of a slain creature within 5 ft for coins (DMG individual treasure, by challenge rating). Takes an action in a fight.", {"cat": "basic"}))
		# A slain (or helpless) poisonous creature's venom can be drawn off into a vial (DMG p.258).
		if not venom_bodies(eng).is_empty():
			var ha := eng._act("obj_harvest", "Harvest Poison", "object", "free", "object", 5,
				"Spend 1d6 minutes drawing a dose of poison from a dead or incapacitated poisonous creature within 5 ft: a DC 20 Intelligence (Nature) check. Proficiency with a poisoner's kit you carry adds your proficiency bonus (advantage if you're proficient in Nature too). Fail by 5 or more and the poison gets you instead.", {"cat": "basic"})
			if eng.s.in_combat:
				ha.enabled = false
				ha.reason = "Takes 1d6 minutes: not in a fight"
			out.append(ha)
	# Carts and wagons: hitch, unhitch, and after a theft look for clues and follow the tracks (Hauling).
	out.append_array(Hauling.actions(eng, c))
	# Armory chat 26: digging (the Build entry in the More fold, only with a shovel or a miner's pick).
	out.append_array(DIG.actions(eng, c))
	# Armory chat 27: building (the same Build entry, with carpenter's or mason's tools, a miner's pick or Fabricate).
	out.append_array(BLD.actions(eng, c))
	# Armory chat 29: crewing a siege engine beside you, and building, fabricating, loading and setting one up.
	out.append_array(SIEGE.actions(eng, c))
	# Potions, thrown flasks, torches and lanterns, wands and scrolls from the character's pack.
	out.append_array(Inventory.actions(eng, c))
	return out

## Proficient with thieves' tools: a PC's tool proficiencies (class, background, race; see Inventory.tool_profs).
## A creature without a character sheet counts as proficient if it has rogue or artificer levels.
static func _has_thieves_tools(c: Dictionary) -> bool:
	if c.get("kind", "") == "pc" and c.has("tools"):
		return "thieves_tools" in c.tools
	var cl: Dictionary = c.get("class_levels", {})
	return int(cl.get("rogue", 0)) > 0 or int(cl.get("artificer", 0)) > 0

## Carrying thieves' tools to pick a lock with. Creatures without an inventory (monsters) bring their own.
static func _carries_thieves_tools(c: Dictionary) -> bool:
	if c.get("kind", "") != "pc" or not c.get("inventory", null) is Array:
		return true
	return Inventory.has_item(c, "thieves_tools")

## The attack `c` would use on an object: its best melee (or ranged) attack by average damage, a held object included.
static func _best_attack(eng: CombatEngine, c: Dictionary, melee: bool) -> Dictionary:
	var cands: Array = []
	for a in eng.attacks_of(c):
		if bool(a.get("melee", true)) == melee and str(a.get("cost", "attack")) == "attack" and not a.get("offhand", false):
			# A bow with no arrows left can't shoot at anything.
			var ammo: String = Inventory.ammo_for(c, a)
			if ammo != "" and Inventory.count(c, ammo) <= 0:
				continue
			cands.append(a)
	var h := held(c)
	if not h.is_empty():
		cands.append(improvised_attack(eng, c, h, not melee))
	var best: Dictionary = {}
	var bv := -1.0
	for a in cands:
		var v := 0.0
		for d in a.get("damage", []):
			v += Dice.average(str(d.dice))
		v += float(int(a.get("to_hit", 0))) * 0.5
		if v > bv:
			bv = v
			best = a
	if not best.is_empty() and not melee and int(best.get("range", 0)) <= 0:
		return {}
	return best

## Slain monsters not yet searched, as stand-in objects {"k": "corpse", "pos", "cid", "name"} so the object
## actions (targeting, highlighting) can aim at them.
static func corpses(eng: CombatEngine) -> Array:
	var out: Array = []
	for m in eng.all_combatants():
		if m.get("kind", "") == "monster" and (m.get("dead", false) or m.get("death", {}).get("dead", false)) and not m.get("searched", false) and m.has("pos"):
			out.append({"k": "corpse", "pos": m.pos, "cid": m.id, "name": "Body of %s" % str(m.name)})
	return out

## Poisonous creatures whose venom can be harvested (DMG p.258): the dead (once each) and, out of a fight, the
## living but incapacitated (once a day each: my call, the venom has to build up again). Same stand-in shape as corpses().
const VENOM_REFILL := 14400   # rounds: 24 hours
static func venom_bodies(eng: CombatEngine) -> Array:
	var out: Array = []
	var clock := int(eng.s.get("clock", 0))
	for m in eng.all_combatants():
		if m.get("kind", "") == "pc" or not m.has("pos") or m.get("harvested", false):
			continue
		var dead: bool = m.get("dead", false) or m.get("death", {}).get("dead", false)
		if not dead:
			if eng.s.in_combat or not eng.alive(m) or not eng.is_incapacitated(m):
				continue
			if m.has("venom_clock") and clock - int(m.venom_clock) < VENOM_REFILL:
				continue
		if Inventory.venom_of(m).is_empty():
			continue
		out.append({"k": "corpse", "pos": m.pos, "cid": m.id, "name": ("Body of %s" if dead else "%s") % str(m.name)})
	return out

## Objects action `a` could be used on (for target highlighting and validation).
static func valid_targets(eng: CombatEngine, c: Dictionary, a: Dictionary) -> Array:
	var aid := str(a.get("id", ""))
	if aid == "obj_harvest":
		return venom_bodies(eng).filter(func(o): return _in_reach(eng, c, o, int(a.get("range", 5))))
	if aid == "obj_search":
		return corpses(eng).filter(func(o): return _in_reach(eng, c, o, int(a.get("range", 5))))
	if aid in SIEGE.VERBS:
		return SIEGE.targets(eng, c, a)
	if aid in BLD.VERBS:
		return BLD.spots(eng, c, aid)
	if aid.begins_with("bld_"):
		return DIG.spots(eng, c, aid)
	var out: Array = list(eng.s).filter(func(o): return _fits_action(aid, o) and _in_reach(eng, c, o, int(a.get("range", 5))) and not BRK.is_section(o))
	# Armory chat 25: wall squares within reach (sections already hit come with them).
	if aid in ATTACK_VERBS or aid == "obj_disint":
		out.append_array(BRK.wall_targets(eng, c, int(a.get("range", 5))))
	return out

static func _fits_action(aid: String, o: Dictionary) -> bool:
	if hidden(o):
		return false
	match aid:
		"obj_door": return is_door(o)
		"obj_lock": return is_door(o) and o.get("built", false) and not o.get("open", false)
		"obj_disarm": return is_trap(o) and o.get("armed", true)
		"obj_smash", "obj_shoot", "obj_cantrip", "obj_disint": return destructible(o)
		"obj_lift": return liftable(o)
		"obj_open": return is_container(o)
		"obj_picklock", "obj_force": return o.get("locked", false) and not o.get("opened", false)
		"obj_stow": return str(o.get("k", "")) == "item"
		"veh_hitch", "veh_unhitch", "veh_clues", "veh_track": return Hauling.fits(aid, null, o) if aid in ["veh_hitch", "veh_unhitch"] else o.get("robbed", null) is Dictionary
	return false

static func _in_reach(eng: CombatEngine, c: Dictionary, o: Dictionary, rng: int) -> bool:
	if rng > 0 and eng.dist_to_cell(c, o.pos) > rng:
		return false
	for q in eng.occupied_cells(c):
		if eng.los_cells(q, o.pos):
			return true
	return false

## The object action `a` aimed at an object at `cell`, the first one there it fits.
static func target_at(eng: CombatEngine, c: Dictionary, a: Dictionary, cell: Vector2i) -> Dictionary:
	if str(a.id) == "obj_search":
		for o in corpses(eng):
			if o.pos == cell:
				return o
		return {}
	if str(a.id) == "obj_harvest":
		for o in venom_bodies(eng):
			if o.pos == cell:
				return o
		return {}
	if str(a.id) in SIEGE.VERBS:
		return SIEGE.target_at(eng, c, a, cell)
	if str(a.id) in BLD.VERBS:
		return BLD.spot_info(eng, c, str(a.id), cell, a.get("picked", {}))
	if str(a.id).begins_with("bld_"):
		return DIG.spot_at(eng, c, str(a.id), cell)
	for o in at(eng.s, cell):
		if _fits_action(str(a.id), o) and not BRK.is_section(o):
			return o
	# Armory chat 25: a wall square (a stand-in section until the first hit puts it on the map).
	if str(a.id) in ATTACK_VERBS or str(a.id) == "obj_disint":
		var ft := mini(int(a.get("range", 5)) if int(a.get("range", 5)) > 0 else 5, BRK.WALL_REACH)
		if eng.dist_to_cell(c, cell) <= ft and BRK.exposed(eng, cell) and eng.occupied_cells(c).any(func(q): return eng.los_cells(q, cell)):
			return BRK.section_at(eng, cell)
	return {}

## Run a kind "object" action. Returns false (and logs why) when it can't be done.
static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cellp: Vector2i) -> bool:
	var aid := str(a.id)
	if aid == "obj_drop":
		return drop(eng, c, true)
	if aid.begins_with("inv:"):
		# Combat test chat 14: what a magic item does is magic (an Antimagic Field suppresses it).
		var fx_before: Dictionary = eng.effect_ids()
		var inv_ok := Inventory.execute(eng, c, a, targets, cellp)
		eng.mark_item_magic(c, a, fx_before)
		return inv_ok
	if aid == "obj_stow_held":
		var h := held(c)
		if str(h.get("k", "")) != "item":
			return false
		_pay_interaction(eng, c, a)
		c.erase("held_obj")
		Inventory.add(c, str(h.get("item", "")), 1)
		eng.log_line("%s stows the %s." % [eng.nm(c), name_of(h).to_lower()])
		eng.sfx("pickup", c.id)
		return true
	if aid == "search":
		if eng.s.in_combat:
			eng.pay(c, "action")
		search(eng, c)
		return true
	if aid in SIEGE.VERBS:
		return SIEGE.execute(eng, c, a, cellp)
	if aid in BLD.VERBS:
		return BLD.execute(eng, c, a, cellp)
	if aid.begins_with("bld_"):
		return DIG.execute(eng, c, aid, cellp)
	var o := target_at(eng, c, a, cellp)
	if o.get("virtual", false):
		o = BRK.materialize(eng, o)
	if o.is_empty():
		eng.log_line("[color=#888]There's nothing there to %s.[/color]" % str(a.name).to_lower())
		return false
	if not _in_reach(eng, c, o, int(a.range)):
		eng.log_line("[color=#888]The %s is out of reach (%d ft).[/color]" % [name_of(o).to_lower(), int(a.range)])
		return false
	if aid.begins_with("veh_"):
		if eng.s.in_combat:
			eng.pay(c, "action")
		return Hauling.execute(eng, c, aid, o)
	match aid:
		"obj_door":
			var opening: bool = not o.get("open", false)
			if o.get("rod", false):
				var rchk: Dictionary = eng.skill_check(c, "str")
				if int(rchk.total) < 30:
					eng.log_line("[color=#888]The Immovable Rod holds the %s fast (%s vs DC 30).[/color]" % [name_of(o).to_lower(), str(rchk.text)])
					return false
				o.erase("rod")
				eng.log_line("%s heaves the Immovable Rod out of the %s (%s)." % [eng.nm(c), name_of(o).to_lower(), str(rchk.text)])
			if opening and o.get("glued", false):
				eng.log_line("[color=#888]The %s is stuck fast in its frame with sovereign glue: only universal solvent frees it.[/color]" % name_of(o).to_lower())
				return false
			if opening and o.get("locked", false) and BLD.own_door(c, o):
				o.locked = false   # armory chat 27: the party has the key to a door it built
				eng.log_line("%s unlocks the %s with the party's key." % [eng.nm(c), name_of(o).to_lower()])
			if opening and o.get("locked", false):
				eng.log_line("[color=#888]The %s is locked (DC %d). Pick the lock, force it, or break it down.[/color]" % [name_of(o).to_lower(), int(o.get("dc", 15))])
				eng.float_text(c.id, "Locked", "#e8b84a")
				return false
			if not opening:
				var why := close_blocked(eng, o)
				if why != "":
					eng.log_line("[color=#888]Can't close the %s: %s.[/color]" % [name_of(o).to_lower(), why])
					return false
			_pay_interaction(eng, c, a)
			eng.log_line("%s %s the %s." % [eng.nm(c), "opens" if opening else "closes", name_of(o).to_lower()])
			eng.sfx("door", c.id)
			set_door(eng, o, opening, c)
		"obj_lock":
			if not BLD.toggle_lock(eng, c, o):
				return false
			_pay_interaction(eng, c, a)
		"obj_disarm":
			if not _carries_thieves_tools(c):
				eng.log_line("[color=#888]%s has no thieves' tools.[/color]" % c.name)
				return false
			eng.pay(c, "action")
			_disarm(eng, c, o)
		"obj_search":
			var body: Dictionary = eng.C(str(o.cid))
			if body.is_empty():
				return false
			_pay_interaction(eng, c, a)
			body.searched = true
			if a.get("window", false):
				_search_to_window(eng, c, body)
				return true
			var purse: Dictionary = {}
			if Inventory.carries_treasure(body, str(eng.s.get("treasure", "mindless"))):
				purse = Inventory.roll_individual(float(body.get("cr", 0)))
			# A spellcaster now and then carries a scroll of one of its own spells.
			if str(eng.s.get("treasure", "mindless")) != "off":
				var sc: Dictionary = Inventory.caster_scroll(body)
				if not sc.is_empty():
					purse = purse.duplicate()
					purse.gear = purse.get("gear", []) + [sc]
			purse = _with_stolen(eng, body, purse)
			var got := Inventory.receive_loot(eng, c, purse) if not purse.is_empty() else ""
			# A wizard-type caster's spellbook, only when the DM ticks "Spellcasters carry spellbooks" (not a 5e rule).
			var book: Array = Inventory.monster_book(body) if eng.s.get("loot_spellbooks", false) else []
			if not book.is_empty():
				Inventory.add(c, "spellbook", 1, {"book": book, "owner": str(body.name)})
				got = (got + ", " if got != "" else "") + "a spellbook (%d spells)" % book.size()
			eng.log_line("%s searches the body of %s%s" % [eng.nm(c), str(body.name), (": " + got + ".") if got != "" else " and finds nothing of value."])
			eng.sfx("pickup", c.id)
		"obj_harvest":
			return harvest(eng, c, eng.C(str(o.cid)))
		"obj_cantrip":
			eng.pay(c, "action")
			_attack_object(eng, c, o, a.atk)
		"obj_disint":
			var lv := eng.lowest_slot(c, 6)
			if lv <= 0 or not eng.spend_slot(c, lv):
				eng.log_line("[color=#888]%s has no spell slot of 6th level or higher left.[/color]" % eng.nm(c))
				return false
			eng.pay(c, "action")
			eng.log_line("%s casts Disintegrate (level %d) at the %s." % [eng.nm(c), lv, name_of(o).to_lower()])
			eng.fx("bolt", c.pos, o.pos, "#9fffb0", [], "bow")
			BRK.disintegrate(eng, c, o)
		"obj_smash", "obj_shoot":
			var piece: Dictionary = Inventory.spend_ammo(c, {"ammo": Inventory.ammo_for(c, a.atk)})
			if piece.get("none", false):
				return false
			eng.pay(c, "attack")
			_attack_object(eng, c, o, a.atk)
			Inventory.note_spent(c, piece, false)
			Inventory.after_throw(eng, c, a.atk, o.pos)   # a dagger thrown at a crate lands by it
		"obj_lift":
			# A weapon a PC threw (or anyone's thrown weapon) picked up by a PC goes back on the sheet, in hand if a
			# hand is free: picking it up is the one object interaction (PHB p.190).
			if o.get("entry", null) is Dictionary and c.get("kind", "") == "pc" and c.get("inventory", null) is Array:
				_pay_interaction(eng, c, a)
				remove(eng, o)
				var ge: Dictionary = Inventory.pick_up_thrown(c, o, true)
				eng.log_line("%s picks up the %s%s." % [eng.nm(c), name_of(o).to_lower(), " and holds it ready" if ge.get("eq", false) else " (no free hand: it goes in the pack)"])
				eng.sfx("pickup", c.id)
				return true
			var lb := weight(o)
			if lb > carry_capacity(c):
				eng.log_line("[color=#888]%s can't wield the %s: %d lb is more than %d lb (Strength × 15).[/color]" % [c.name, name_of(o).to_lower(), lb, carry_capacity(c)])
				return false
			if not held(c).is_empty():
				return false
			_pay_interaction(eng, c, a)
			remove(eng, o)
			o.erase("pos")
			c.held_obj = o
			eng.log_line("%s picks up the %s." % [eng.nm(c), name_of(o).to_lower()])
			eng.sfx("pickup", c.id)
		"obj_stow":
			_pay_interaction(eng, c, a)
			remove(eng, o)
			if o.get("entry", null) is Dictionary:
				Inventory.pick_up_thrown(c, o, false)
			else:
				Inventory.add(c, str(o.get("item", "")), 1)
			eng.log_line("%s picks up the %s and stows it." % [eng.nm(c), name_of(o).to_lower()])
			eng.sfx("pickup", c.id)
		"obj_open":
			if o.get("locked", false):
				eng.log_line("[color=#888]The %s is locked (DC %d). Pick the lock, force it, or smash it.[/color]" % [name_of(o).to_lower(), int(o.get("dc", 15))])
				eng.float_text(c.id, "Locked", "#e8b84a")
				return false
			var needs: Array = kind(o).get("needs", [])
			if not needs.is_empty() and not needs.any(func(id): return Inventory.has_item(c, str(id))):
				eng.log_line("[color=#888]%s needs %s to work the %s (or smash it open).[/color]" % [eng.nm(c),
					" or ".join(needs.map(func(id): return "a " + str(Data.item(str(id)).get("name", id)).to_lower())), name_of(o).to_lower()])
				eng.float_text(c.id, "Needs a tool", "#e8b84a")
				return false
			_pay_interaction(eng, c, a)
			_open(eng, c, o, a.get("window", false))
		"obj_picklock", "obj_force":
			if o.get("glued", false):
				eng.log_line("[color=#888]The %s is stuck fast with sovereign glue: no lock to pick, nothing to force.[/color]" % name_of(o).to_lower())
				return false
			if aid == "obj_picklock" and not _carries_thieves_tools(c):
				eng.log_line("[color=#888]%s has no thieves' tools to pick the lock with.[/color]" % c.name)
				return false
			eng.pay(c, "action")
			var dc := int(o.get("dc", 15))
			var total := 0
			var what := ""
			if aid == "obj_force":
				var r: Dictionary = eng.skill_check(c, "str")
				total = int(r.total)
				what = str(r.text)
			else:
				var adv := -1 if eng.has_cond(c, "poisoned") or eng.has_cond(c, "frightened") or eng.exhaustion(c) >= 1 else 0
				var rr: Dictionary = Dice.roll_d20(adv, c.get("tags", {}).has("halfling_lucky"))
				# A PC: proficiency, expertise (rogue, artificer) or Jack of All Trades (Crafting.check_bonus).
				var b := Crafting.check_bonus(c, "thieves_tools", "dex") if c.get("kind", "") == "pc" and c.has("tools") else int(c.get("mods", {}).get("dex", 0)) + (int(c.get("prof", 2)) if _has_thieves_tools(c) else 0)
				b += 5 if c.get("tags", {}).has("thievery") else 0   # Gloves of Thievery
				total = int(rr.roll) + b
				what = "Thieves' tools %d" % total
				eng.dice_event(c.id, "Thieves' tools", EngineBase.d20_faces(rr), b, total, "SUCCESS" if total >= dc else "FAIL")
			if total >= dc:
				o.locked = false
				eng.log_line("%s %s the %s (%s vs DC %d)." % [eng.nm(c), "forces open" if aid == "obj_force" else "picks the lock of", name_of(o).to_lower(), what, dc])
				eng.sfx("unlock", c.id)
				if is_door(o):
					# A picked or forced lock opens the door as well (polish chat 1: one verb, no second Open).
					set_door(eng, o, true, c)
				else:
					_open(eng, c, o, a.get("window", false))
			else:
				eng.log_line("%s fails to %s the %s (%s vs DC %d)." % [eng.nm(c), "force open" if aid == "obj_force" else "pick the lock of", name_of(o).to_lower(), what, dc])
	return true

## Harvest Poison (DMG p.258): 1d6 minutes, a DC 20 Intelligence (Nature) check. A poisoner's kit the harvester is
## proficient with and carries adds the proficiency bonus (XGtE p.79: with Nature proficiency too, advantage
## instead). Success: one dose. Failing by 5 or more: the creature's poison takes effect on the harvester.
## One try per body, success or not.
static func harvest(eng: CombatEngine, c: Dictionary, body: Dictionary) -> bool:
	if body.is_empty() or eng.s.in_combat:
		return false
	var v: Dictionary = Inventory.venom_of(body)
	if v.is_empty():
		return false
	var dead: bool = body.get("dead", false) or body.get("death", {}).get("dead", false)
	var mins: int = Dice.roll("1d6").total
	eng.pass_time(mins * 10)
	var o := {"skill": "nature", "ability": "int", "dc": 20, "label": "Harvest poison", "against": body}
	var kit: bool = ("poisoners_kit" in c.get("tools", []) or "poisoners_kit" in c.get("tool_exp", [])) and Inventory.has_item(c, "poisoners_kit")
	if kit:
		if eng.skill_proficient(c, "nature"):
			o.adv = 1
		else:
			o.mod = int(c.get("prof", 2))
	var r: Dictionary = eng.ability_check(c, o)
	if dead:
		body.harvested = true
	else:
		body.venom_clock = int(eng.s.get("clock", 0))
	var what := "the body of %s" % str(body.name) if dead else str(body.name)
	if int(r.total) >= 20:
		var got: Dictionary = Inventory.add(c, str(v.entry.id), 1, v.entry)
		eng.log_line("%s spends %d minute%s on %s and draws off a dose: %s (Nature %d vs DC 20)." % [eng.nm(c), mins, "" if mins == 1 else "s", what,
			Inventory.display_name(got if not got.is_empty() else v.entry), int(r.total)])
		eng.sfx("pickup", c.id)
	elif int(r.total) <= 15:
		eng.log_line("%s botches the harvest from %s and the poison gets in (Nature %d vs DC 20)!" % [eng.nm(c), what, int(r.total)])
		eng.apply_on_hit(body, c, v.oh, false, str(c.id))
	else:
		eng.log_line("%s spends %d minute%s on %s but the venom is spoiled (Nature %d vs DC 20)." % [eng.nm(c), mins, "" if mins == 1 else "s", what, int(r.total)])
	return true

static func _pay_interaction(eng: CombatEngine, c: Dictionary, a: Dictionary) -> void:
	if not eng.s.in_combat:
		return
	if str(a.cost) == "free":
		c.turn.obj_used = true
	else:
		eng.pay(c, "action")

## Take what's inside: coins and potions go to the opener, weapons are laid on the ground beside the chest.
## window (a player opening it from the map, polish chat 1): nothing is taken yet; what's inside goes into the
## chest's store, which the loot window shows (Take all, or one thing at a time), and the rest stays there.
static func _open(eng: CombatEngine, c: Dictionary, o: Dictionary, window := false) -> void:
	if window and c.get("kind", "") == "pc" and not kind(o).get("gone", false):
		_open_to_window(eng, c, o)
		return
	o.opened = true
	var loot: Dictionary = o.get("loot", {})
	var got := take_loot(eng, c, loot, o.pos)
	o.loot = {}
	if str(o.k) == "pile":
		list(eng.s).erase(o)
	elif kind(o).get("gone", false):
		# Gathered: nothing worth taking is left there.
		remove(eng, o)
		eng.log_line("%s gathers from the %s%s" % [eng.nm(c), name_of(o).to_lower(), (": " + got + ".") if got != "" else ". There's nothing worth taking."])
		eng.sfx("pickup", c.id)
		return
	eng.log_line("%s opens the %s%s" % [eng.nm(c), name_of(o).to_lower(), (": " + got + ".") if got != "" else ". It's empty."])
	eng.sfx("chest", c.id)

## Opening for the loot window: the loot moves into the object's store. c.turn.opened_obj lets the opener take
## it all in the same object interaction (Session "stash" op take_all).
static func _open_to_window(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	o.opened = true
	var loot: Dictionary = o.get("loot", {})
	o.loot = {}
	var got := loot_into_store(store_of(o), loot)
	if c.get("turn", null) is Dictionary:
		c.turn.opened_obj = str(o.get("id", ""))
	eng.log_line("%s opens the %s%s" % [eng.nm(c), name_of(o).to_lower(), (": " + got + ".") if got != "" else ". It's empty."])
	eng.sfx("chest", c.id)
	if str(o.k) == "pile" and store_empty(o):
		list(eng.s).erase(o)

## Searching a body for the loot window: what it carried is left in a loot pile on its square (one already there
## gets it), for the searcher to take or leave.
static func _search_to_window(eng: CombatEngine, c: Dictionary, body: Dictionary) -> void:
	var purse: Dictionary = {}
	if Inventory.carries_treasure(body, str(eng.s.get("treasure", "mindless"))):
		purse = Inventory.roll_individual(float(body.get("cr", 0)))
	if str(eng.s.get("treasure", "mindless")) != "off":
		var sc: Dictionary = Inventory.caster_scroll(body)
		if not sc.is_empty():
			purse = purse.duplicate()
			purse.gear = purse.get("gear", []) + [sc]
	purse = _with_stolen(eng, body, purse)
	var book: Array = Inventory.monster_book(body) if eng.s.get("loot_spellbooks", false) else []
	if not has_loot(purse) and book.is_empty():
		eng.log_line("%s searches the body of %s and finds nothing of value." % [eng.nm(c), str(body.name)])
		eng.sfx("pickup", c.id)
		return
	var pile: Dictionary = {}
	for q in at(eng.s, body.pos):
		if str(q.get("k", "")) == "pile" and q.get("opened", false):
			pile = q
	if pile.is_empty():
		pile = place(eng, make("pile", body.pos, FLOOR, {"opened": true}))
	var st := store_of(pile)
	var got := loot_into_store(st, purse)
	if not book.is_empty():
		Inventory.add(st, "spellbook", 1, {"book": book, "owner": str(body.name)})
		got = (got + ", " if got != "" else "") + "a spellbook (%d spells)" % book.size()
	if c.get("turn", null) is Dictionary:
		c.turn.opened_obj = str(pile.get("id", ""))
	eng.log_line("%s searches the body of %s: %s." % [eng.nm(c), str(body.name), got])
	eng.sfx("pickup", c.id)

## A thief's body (Hauling): what it stole from the party's vehicle comes back with whatever else it carried.
static func _with_stolen(eng: CombatEngine, body: Dictionary, purse: Dictionary) -> Dictionary:
	if not body.get("stolen", null) is Dictionary:
		return purse
	var back := store_as_loot({"store": body.stolen})
	body.erase("stolen")
	if back.is_empty():
		return purse
	var out: Dictionary = purse.duplicate(true)
	merge_loot(out, back)
	eng.log_line("[color=#9fe39f]  Among the thief's things: what was taken from your vehicle.[/color]")
	return out

## Put the coins, potions, gear and weapons of `loot` into store `st` (a chest's o.store). Returns a summary.
static func loot_into_store(st: Dictionary, loot: Dictionary) -> String:
	var bits: PackedStringArray = []
	var got_c := {}
	for k in Inventory.COINS:
		if int(loot.get(k, 0)) > 0:
			got_c[k] = int(loot[k])
	if not got_c.is_empty():
		Inventory.give_coins(st, got_c)
		bits.append(Inventory.fmt_coins(got_c))
	for pid in ["potion_healing", "potion_greater_healing", "potion_superior_healing", "potion_supreme_healing"]:
		var n := int(loot.get(pid, 0))
		if n > 0:
			Inventory.add(st, pid, n, {"unid": true})
			bits.append("%d %s%s" % [n, str(Data.item(pid).name).to_lower(), "" if n == 1 else "s"])
	for g in loot.get("gear", []):
		if g is Dictionary and not Data.item(str(g.get("id", ""))).is_empty():
			var got := Inventory.add_entry(st, g)
			var nm := Inventory.display_name(got)
			var qn := int(g.get("qty", 1))
			bits.append(("[color=%s]%s[/color]" % [Inventory.rarity_color(got), nm]) if Inventory.is_magic(Inventory.def(got)) else (("%d× %s" % [qn, nm]) if qn > 1 else nm))
	for wid in loot.get("items", []):
		if not Data.item(str(wid)).is_empty():
			Inventory.add(st, str(wid), 1)
			bits.append("a %s" % str(Data.item(str(wid)).name).to_lower())
	return ", ".join(bits)

# ================================================================ using a thing on the map (polish chat 1)
# One verb per object: a click on a chest, door, body or weapon on the ground does its main verb; the right-click
# (long press) menu lists every verb that applies right now. The rules underneath are the object actions above.

## Object action ids the map's click and menu now carry (they leave the hotbar unless the classic bar is on).
const MAP_VERBS := ["obj_open", "obj_door", "obj_picklock", "obj_force", "obj_disarm", "obj_smash", "obj_shoot", "obj_cantrip",
	"obj_lift", "obj_stow", "obj_search", "obj_harvest", "veh_hitch", "veh_unhitch", "veh_clues", "veh_track"]
const ATTACK_VERBS := ["obj_smash", "obj_cantrip", "obj_shoot"]

## Whether hotbar action `a` is one of the map verbs (a Fast Hands / Mage Hand copy counts as its base action).
static func is_map_verb(a: Dictionary) -> bool:
	return str(a.get("fast_hands", a.get("id", ""))) in MAP_VERBS

## What `c` could do with the thing at `cell`: {"obj": the object (or a body's stand-in), "cell": the square to aim
## at, "main": the verb a click does ({} = none: the click walks), "verbs": every verb, main first}. A verb is
## {"id": action id ("stash" opens a storage chest, "pick_up" asks Wield or Pack), "base", "label", "icon",
## "enabled", "reason", "range", "reach": within range now, "group": "attack" for the ways to break it}. A locked
## main verb carries "locked" and "choices" (disarm first, pick, force, smash) with odds in their labels.
## acts: c's actions (CombatEngine.get_actions) when the caller already has them.
static func verbs_at(eng: CombatEngine, c: Dictionary, cell: Vector2i, acts: Array = []) -> Dictionary:
	if c.is_empty() or not c.has("pos"):
		return {}
	if acts.is_empty():
		acts = eng.get_actions(c)
	var cands: Array = []
	for o in at(eng.s, cell):
		if not hidden(o) and not kind(o).get("npc", false) and not is_lamp(o):
			cands.append(o)
	var seen_cid := {}
	for b in corpses(eng) + venom_bodies(eng):
		var m: Dictionary = eng.C(str(b.cid))
		if seen_cid.has(b.cid) or m.is_empty() or not cell in eng.occupied_cells(m):
			continue
		seen_cid[b.cid] = true
		cands.append(b)
	var best: Dictionary = {}
	for o in cands:
		var r := _verbs_for(eng, c, o, acts, cands)
		if r.verbs.is_empty():
			continue
		if not r.main.is_empty():
			return r
		if best.is_empty():
			best = r
	return best

static func _verbs_for(eng: CombatEngine, c: Dictionary, o: Dictionary, acts: Array, here: Array) -> Dictionary:
	var verbs: Array = []
	var corpse: bool = str(o.get("k", "")) == "corpse"
	if not corpse and is_storage(o) and c.get("kind", "") == "pc":
		verbs.append({"id": "stash", "base": "stash", "label": "Open", "icon": "📦", "enabled": true, "reason": "",
			"range": 5, "reach": _in_reach(eng, c, o, 5), "group": ""})
	for a in acts:
		if str(a.get("target", "")) != "object" or str(a.get("kind", "")) != "object":
			continue
		var base := str(a.get("fast_hands", a.id))
		if not base in MAP_VERBS:
			continue
		if corpse:
			if not ((base == "obj_search" and corpses(eng).any(func(b): return b.cid == o.cid)) or (base == "obj_harvest" and venom_bodies(eng).any(func(b): return b.cid == o.cid))):
				continue
		elif not _fits_action(base, o):
			continue
		verbs.append({"id": str(a.id), "base": base, "label": _verb_label(eng, c, base, o, a), "icon": _verb_icon(base),
			"enabled": bool(a.get("enabled", true)), "reason": str(a.get("reason", "")), "range": int(a.get("range", 5)),
			"reach": _in_reach(eng, c, o, int(a.get("range", 5))), "group": "attack" if base in ATTACK_VERBS else "",
			"quick": str(a.id) != base})
	# The main verb: what a click does.
	var main: Dictionary = {}
	for want in ["stash", "obj_door", "obj_open", "obj_search"]:
		for v in verbs:
			if v.id == want:
				main = v.duplicate()
				break
		if not main.is_empty():
			break
	var lift := _first_verb(verbs, "obj_lift")
	var stow := _first_verb(verbs, "obj_stow")
	if main.is_empty() and str(o.get("k", "")) == "item" and not (lift.is_empty() and stow.is_empty()):
		main = {"id": "pick_up", "base": "pick_up", "label": "Pick up", "icon": "✋", "enabled": true, "reason": "",
			"range": 5, "reach": _in_reach(eng, c, o, 5), "group": "", "choices": [stow, lift].filter(func(v): return not v.is_empty())}
		main.enabled = main.choices.any(func(v): return v.enabled)
		if not main.enabled:
			main.reason = str(main.choices[0].reason)
	if not main.is_empty() and main.base in ["obj_open", "obj_door"] and o.get("locked", false) and not o.get("opened", false) and not o.get("open", false):
		main.locked = true
		main.label = "Open (locked)"
		main.choices = lock_choices(eng, c, o, verbs, acts, here)
	if not main.is_empty():
		var rest: Array = verbs.filter(func(v): return v.id != main.id and not (main.base == "pick_up" and v.base in ["obj_lift", "obj_stow"]))
		verbs = [main] + rest
	return {"obj": o, "cell": o.pos, "main": main, "verbs": verbs}

static func _first_verb(verbs: Array, base: String) -> Dictionary:
	for v in verbs:
		if v.base == base and not v.get("quick", false):
			return v
	return {}

## The choices a locked chest or door offers when Open meets the lock: Disarm first (a found trap on the same
## square), Pick the lock, Force it open, and Smash it (the best way to break it: a weapon, a cantrip or a shot).
static func lock_choices(eng: CombatEngine, c: Dictionary, o: Dictionary, verbs: Array, acts: Array, here: Array) -> Array:
	var out: Array = []
	for t in here:
		if is_trap(t) and t.get("found", false) and t.get("armed", true):
			for a in acts:
				if str(a.get("fast_hands", a.id)) == "obj_disarm" and str(a.id) == "obj_disarm":
					out.append({"id": "obj_disarm", "base": "obj_disarm", "label": "Disarm the trap first", "icon": "🪤", "cell": t.pos,
						"enabled": bool(a.get("enabled", true)), "reason": str(a.get("reason", "")), "range": 5, "reach": _in_reach(eng, c, t, 5), "group": ""})
	var odds := lock_odds(eng, c, o)
	for v in verbs:
		if v.base == "obj_picklock" or v.base == "obj_force":
			var w: Dictionary = v.duplicate()
			var pct: int = int(odds.pick if v.base == "obj_picklock" else odds.force)
			w.label = "%s  (%d%%)" % [str(v.label), pct] if w.enabled else str(v.label)
			w.odds = pct
			out.append(w)
	for want in ["obj_smash", "obj_cantrip", "obj_shoot"]:
		var s := _first_verb(verbs, want)
		if not s.is_empty() and s.enabled and s.reach:
			var w2: Dictionary = s.duplicate()
			w2.label = "Smash it (%s)" % str(s.label).trim_prefix("Hit it with ").trim_prefix("Cast ").trim_prefix("Shoot it with ").trim_suffix(" at it")
			w2.small = true
			out.append(w2)
			break
	return out

## The chance (in %) that `c` picks / forces the lock of `o`: a d20 + bonus against its DC (checks have no
## automatic success or failure on a 20 or a 1).
static func lock_odds(eng: CombatEngine, c: Dictionary, o: Dictionary) -> Dictionary:
	var dc := int(o.get("dc", 15))
	var pb := _pick_bonus(c)
	var fb: int = eng.skill_bonus(c, "athletics")
	return {"dc": dc, "pick_bonus": pb, "force_bonus": fb,
		"pick": clampi(21 - (dc - pb), 0, 20) * 5, "force": clampi(21 - (dc - fb), 0, 20) * 5}

## A creature's thieves' tools bonus: proficiency, expertise or Jack of All Trades for a PC (Crafting.check_bonus).
static func _pick_bonus(c: Dictionary) -> int:
	var glove := 5 if c.get("tags", {}).has("thievery") else 0   # Gloves of Thievery
	if c.get("kind", "") == "pc" and c.has("tools"):
		return Crafting.check_bonus(c, "thieves_tools", "dex") + glove
	return int(c.get("mods", {}).get("dex", 0)) + (int(c.get("prof", 2)) if _has_thieves_tools(c) else 0) + glove

static func _verb_label(eng: CombatEngine, c: Dictionary, base: String, o: Dictionary, a: Dictionary) -> String:
	var how := ""
	if str(a.id).begins_with("fh:"):
		how = " (Fast Hands)"
	elif str(a.id).begins_with("mh:"):
		how = " (Mage Hand)"
	match base:
		"obj_open":
			if kind(o).get("gone", false):
				return "Gather" + how
			return ("Search" if str(o.get("k", "")) == "pile" else "Open") + how
		"obj_door": return ("Close" if o.get("open", false) else "Open") + how
		"obj_picklock": return "Pick the lock" + how
		"obj_force": return "Force it open"
		"obj_disarm": return "Disarm" + how
		"obj_search": return "Search"
		"obj_harvest": return "Harvest poison"
		"obj_lift": return ("Wield it" if str(o.get("k", "")) == "item" else "Pick up") + how
		"obj_stow": return "Put in pack" + how
		"obj_smash": return "Hit it with %s" % str(a.get("atk", {}).get("name", "a weapon"))
		"obj_shoot": return "Shoot it with %s" % str(a.get("atk", {}).get("name", "a weapon"))
		"obj_cantrip": return "Cast %s at it" % str(a.get("atk", {}).get("name", "a cantrip"))
		"veh_hitch": return "Hitch an animal"
		"veh_unhitch": return "Unhitch"
		"veh_clues": return "Look for clues"
		"veh_track": return "Follow the tracks"
	return str(a.get("name", base))

static func _verb_icon(base: String) -> String:
	return {"obj_open": "🔓", "obj_door": "🚪", "obj_picklock": "🗝", "obj_force": "💪", "obj_disarm": "🪤", "obj_search": "🔍",
		"obj_harvest": "🧪", "obj_lift": "✋", "obj_stow": "🎒", "obj_smash": "⚔", "obj_shoot": "🏹", "obj_cantrip": "✨", "veh_hitch": "🐴", "veh_unhitch": "↩", "veh_clues": "🔍", "veh_track": "👣"}.get(base, "•")

## Take everything a store holds into `c`'s pack and purse. Returns a summary ("" when it held nothing).
static func take_all(st: Dictionary, c: Dictionary) -> String:
	var bits: PackedStringArray = []
	var coins: Dictionary = Inventory.coins(st).duplicate()
	if Inventory.coin_count(coins) > 0:
		var moved := Inventory.transfer_coins(st, c, coins)
		if not moved.is_empty():
			bits.append(Inventory.fmt_coins(moved))
	for e in Inventory.list(st).duplicate():
		var qn := int(e.get("qty", 1))
		var moved2 := Inventory.transfer(st, c, str(e.get("uid", "")), 0)
		if not moved2.is_empty():
			bits.append((("%d× " % qn) if qn > 1 else "") + Inventory.display_name(moved2))
	return ", ".join(bits)

## Give `c` the coins, potions and items in `loot`; weapons are put on the map at (or next to) `p`. Returns a summary.
static func take_loot(eng: CombatEngine, c: Dictionary, loot: Dictionary, p: Vector2i) -> String:
	# Coins, potions, magic items and gear go into the opener's pack (Inventory), and are saved with the character.
	var bits: PackedStringArray = []
	var got := Inventory.receive_loot(eng, c, loot)
	if got != "":
		bits.append(got)
	for wid in loot.get("items", []):
		if Data.item(str(wid)).is_empty():
			continue
		var spot := _drop_spot(eng, p, false)
		place(eng, make("item", spot, FLOOR, {"item": str(wid)}))
		bits.append("a %s" % str(Data.item(str(wid)).name).to_lower())
	return ", ".join(bits)

## Whether a loot dictionary holds anything.
static func has_loot(l: Dictionary) -> bool:
	if l.get("items", []).size() > 0 or l.get("gear", []).size() > 0:
		return true
	for k in Inventory.COINS:
		if int(l.get(k, 0)) > 0:
			return true
	return POTIONS.keys().any(func(pid): return int(l.get(pid, 0)) > 0)

## Put down what `c` holds: in its own space, or the nearest open cell for something bulky.
static func drop(eng: CombatEngine, c: Dictionary, voluntary: bool) -> bool:
	var h := held(c)
	if h.is_empty():
		return false
	c.erase("held_obj")
	var bulky := int(kind(h).get("cell", -1)) == WALL
	var spot := _drop_spot(eng, c.pos, bulky)
	if spot.x < 0:
		return false
	h.pos = spot
	h.erase("under")
	h.erase("cell")
	place(eng, h)
	if voluntary:
		eng.log_line("%s drops the %s." % [eng.nm(c), name_of(h).to_lower()])
	else:
		eng.log_line("  %s drops the %s." % [eng.nm(c), name_of(h).to_lower()])
	return true

## Where something lands near `p`: `p` itself for small things; for a bulky one (a crate) the nearest cell with
## no creature, no wall and no other bulky object.
static func _drop_spot(eng: CombatEngine, p: Vector2i, bulky: bool) -> Vector2i:
	if not bulky and eng.in_bounds(p):
		return p
	for r in 4:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := p + Vector2i(dx, dy)
				if not eng.in_bounds(q) or eng.blocks_move(q):
					continue
				if bulky and (not eng.creature_at(q).is_empty() or not at(eng.s, q).is_empty()):
					continue
				return q
	return p if eng.in_bounds(p) else Vector2i(-1, -1)

## After a weapon attack with a held object: a thrown one leaves the hand and lands at the target's feet
## (a bottle shatters).
static func after_attack(eng: CombatEngine, c: Dictionary, atk: Dictionary, t: Dictionary) -> void:
	if not atk.get("held_obj", false):
		# A weapon thrown from the sheet (a dagger, a javelin) leaves the hand too (Inventory.after_throw).
		Inventory.after_throw(eng, c, atk, t.get("pos", c.pos))
		return
	if not atk.get("thrown", false):
		return
	var h := held(c)
	if h.is_empty():
		return
	c.erase("held_obj")
	if kind(h).get("shatter", false):
		eng.log_line("  The %s shatters." % name_of(h).to_lower())
		eng.sfx("glass", t.get("id", ""))
		return
	var bulky := int(kind(h).get("cell", -1)) == WALL
	var spot := _drop_spot(eng, t.get("pos", c.pos), bulky)
	if spot.x < 0:
		return
	h.pos = spot
	h.erase("under")
	h.erase("cell")
	place(eng, h)

## A weapon thrown from `c`'s sheet (`entry`, one weapon, taken from its inventory) lands at `land` as a weapon on
## the ground that anyone can pick up. `att`: it was attuned to `c` (given back if `c` picks it up again).
static func drop_thrown(eng: CombatEngine, c: Dictionary, entry: Dictionary, land: Vector2i, att := false) -> void:
	var spot := _drop_spot(eng, land, false)
	if spot.x < 0:
		spot = c.pos
	var extra := {"item": str(Inventory.weapon_def(entry).get("id", "")), "entry": entry, "thrown_by": str(c.get("id", ""))}
	if att:
		extra.att = true
	place(eng, make("item", spot, FLOOR, extra))
	eng.log_line("  [color=#a59cb5]The %s lands on the ground: pick it up within 5 ft (an object interaction).[/color]" % Inventory.display_name(entry).to_lower())

## When a fight ends, weapons PCs threw that still lie on this map go back to whoever threw them, if they are
## still alive (in hand if a hand is free, else in the pack).
static func gather_thrown(eng: CombatEngine) -> void:
	var got := {}
	for o in list(eng.s).duplicate():
		if str(o.get("k", "")) != "item" or not o.get("entry", null) is Dictionary or str(o.get("thrown_by", "")) == "":
			continue
		var c: Dictionary = eng.C(str(o.thrown_by))
		if c.is_empty() or c.get("dead", false) or c.get("kind", "") != "pc" or not c.get("inventory", null) is Array:
			continue
		remove(eng, o)
		var e: Dictionary = Inventory.pick_up_thrown(c, o, true)
		if e.is_empty():
			continue
		if not got.has(c.id):
			got[c.id] = []
		got[c.id].append(Inventory.display_name(o.entry).to_lower())
	for cid in got:
		eng.log_line("[color=#a59cb5]%s gathers up what they threw: %s.[/color]" % [eng.nm(eng.C(cid)), ", ".join(got[cid])])

# ================================================================ damaging objects

## A weapon attack against an object: d20 + the attack's bonus against the object's AC (a natural 20 is a
## critical hit, a natural 1 misses).
static func _attack_object(eng: CombatEngine, c: Dictionary, o: Dictionary, atk: Dictionary) -> void:
	var melee: bool = atk.get("melee", true)
	var adv := 0
	if eng.has_cond(c, "poisoned") or eng.has_cond(c, "blinded") or eng.has_cond(c, "restrained") or eng.has_cond(c, "frightened"):
		adv = -1
	if not melee and int(atk.get("range", 0)) > 0 and eng.dist_to_cell(c, o.pos) > int(atk.range) \
			and not c.get("feats", []).has("sharpshooter"):
		adv = -1   # past normal range (Sharpshooter ignores this)
	if not melee and eng.has_cond(c, "prone"):
		adv = -1
	var rr: Dictionary = Dice.roll_d20(adv, c.get("tags", {}).has("halfling_lucky"))
	var nat := int(rr.roll)
	var total := nat + int(atk.get("to_hit", 0))
	var ac := ac_of(o)
	var crit := nat == 20
	var hit := crit or (nat != 1 and total >= ac)
	eng.dice_event(c.id, str(atk.get("name", "Attack")), EngineBase.d20_faces(rr), int(atk.get("to_hit", 0)), total, "CRIT" if crit else ("HIT" if hit else "MISS"))
	eng.fx("slash" if melee else "bolt", c.pos, o.pos, "#ffffff", [], "blunt" if melee else ("throw" if atk.get("thrown", false) else "bow"))
	if eng.is_turn_of(c):
		c.turn.attacked_any = true
	if not hit:
		eng.log_line("%s attacks the %s with %s and misses (%d vs AC %d)." % [eng.nm(c), name_of(o).to_lower(), atk.get("name", "a weapon"), total, ac])
		after_attack(eng, c, atk, {"pos": o.pos})
		return
	var parts: Array = []
	# A Sword of Sharpness deals maximum damage to an object.
	var maxed: bool = bool(Data.item(str(atk.get("item", ""))).get("effects", {}).get("maximize_objects", false))
	var mul := BRK.mult(c, o, atk)   # armory chat 25: mason's tools double damage against masonry
	for d in atk.get("damage", []):
		var r: Dictionary = Dice.roll(str(d.dice), {"crit": crit})
		parts.append({"amount": (Dice.max_value(str(d.dice)) if maxed else int(r.total)) * mul, "type": str(d.get("type", "bludgeoning"))})
	if mul > 1:
		eng.log_line("  %s knows where masonry is weakest (mason's tools): double damage." % eng.nm(c))
	eng.log_line("%s %s the %s with %s (%d vs AC %d)." % [eng.nm(c), "crits" if crit else "hits", name_of(o).to_lower(), atk.get("name", "a weapon"), total, ac])
	after_attack(eng, c, atk, {"pos": o.pos})
	damage(eng, o, parts, c)

## Damage parts [{"amount", "type"}] to an object. Poison and psychic do nothing; damage below the object's
## damage threshold (if it has one) does nothing either. Returns the damage taken.
static func damage(eng: CombatEngine, o: Dictionary, parts: Array, _src: Dictionary = {}) -> int:
	if not destructible(o) or not o in list(eng.s):
		return 0
	var total := 0
	for p in parts:
		if str(p.get("type", "")) in IMMUNE:
			continue
		var amt := maxi(0, int(p.get("amount", 0)))
		if str(p.get("type", "")) in kind(o).get("vuln", []):
			amt *= 2   # a Mirror of Life Trapping is vulnerable to bludgeoning
		total += amt
	var thr := int(o.get("threshold", 0))
	if thr > 0 and total < thr:
		eng.log_line("  The %s shrugs it off (damage threshold %d)." % [name_of(o).to_lower(), thr])
		return 0
	if total <= 0:
		return 0
	o.hp = int(o.hp) - total
	if not _src.is_empty() and str(_src.get("id", "")) != "":
		o.last_by = str(_src.id)
	eng.events.append({"t": "objfloat", "pos": o.pos, "text": "-%d" % total})
	if int(o.hp) > 0:
		eng.log_line("  The %s takes %d damage (%d / %d HP left)." % [name_of(o).to_lower(), total, int(o.hp), int(o.max_hp)])
		BRK.lasting_damage(eng, o)
		return total
	destroy(eng, o)
	return total

## The object breaks: a wall leaves rubble, a crate or barrel spills what was in it, a chest stays broken open.
static func destroy(eng: CombatEngine, o: Dictionary) -> void:
	var k := kind(o)
	var nm := name_of(o)
	var broken := int(k.get("broken", -1))
	var loot: Dictionary = o.get("loot", {}).duplicate(true)
	# Whatever the party stored in it spills out with the rest.
	var kept := store_as_loot(o)
	o.erase("store")
	for key in kept:
		if key == "gear":
			loot.gear = loot.get("gear", []) + kept.gear
		else:
			loot[key] = int(loot.get(key, 0)) + int(kept[key])
	var section := BRK.is_section(o)
	if section and o.get("dust", false):
		broken = FLOOR   # Disintegrate: fine dust, no rubble
	remove(eng, o, broken)
	var mark := 0
	if section:
		# The tree, statue or stalagmite drawn on the square goes with it.
		eng.s.props = eng.s.get("props", []).filter(func(pr): return not Rect2i(int(pr.get("x", 0)), int(pr.get("y", 0)), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(o.pos))
		if not o.get("dust", false):
			var left := str(BRK.mat(o).left)
			mark = int(BRK.MARK.get(left, 1))
			if left != "rubble":
				var props2: Array = eng.s.get("props", [])
				props2.append({"k": left, "x": o.pos.x, "y": o.pos.y})
				eng.s.props = props2
	elif broken == DIFFICULT and cell_of(o) == WALL:
		mark = 1
	# Armory chat 25: kept with the world (endless maps), and a town fines whoever broke its property.
	# (Only what stood on its square: a crate, a door, a wall. A thrown bottle or a dropped weapon leaves no mark.)
	if not kind(o).get("ice", false) and cell_of(o) >= 0:
		BRK.lasting_break(eng, o, broken, mark)
		BRK.town_fine(eng, o)
	if str(o.get("k", "")) == "life_mirror":
		load("res://scripts/core/wondrous_summons.gd").mirror_broken(eng, o)   # armory chat 13: the prisoners come out
	if k.get("ice", false):
		_ice_breaks(eng, o)
		return
	if broken == DIFFICULT and cell_of(o) == WALL and mark == 1:
		# Rubble where the wall stood (drawn only; the cell is difficult terrain).
		var props: Array = eng.s.get("props", [])
		props.append({"k": "rubble", "x": o.pos.x, "y": o.pos.y})
		eng.s.props = props
	eng.log_line("  [color=#ffb347]The %s breaks%s![/color]" % [nm.to_lower(), " apart, leaving rubble" if cell_of(o) == WALL and broken == DIFFICULT else ""])
	eng.fx("burst", o.pos, o.pos, "#c8a070", [o.pos], "smash")
	var spill: bool = has_loot(loot)
	if spill:
		var pile := make("pile", o.pos, FLOOR, {"loot": loot})
		place(eng, pile)
		eng.log_line("  Something spills out of the wreckage.")

## Ice gives way (world generation 8): open water where it was, whoever stood there falls in and is knocked prone,
## and cracked ice breaks every square of cracked ice touching it, in a chain.
static func _ice_breaks(eng: CombatEngine, o: Dictionary) -> void:
	var todo: Array = [o.pos]
	var broke: Array = [o.pos]
	if kind(o).get("chain", false):
		var i := 0
		while i < todo.size() and broke.size() < 400:
			var p: Vector2i = todo[i]
			i += 1
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var q := p + Vector2i(dx, dy)
					for n in at(eng.s, q):
						if kind(n).get("chain", false):
							remove(eng, n, int(kind(n).get("broken", EngineBase.WATER)))
							todo.append(q)
							broke.append(q)
	var fell: Array = []
	for q in broke:
		var c: Dictionary = eng.creature_at(q)
		if c.is_empty() or c in fell or not eng.alive(c) or int(c.get("fly", 0)) > 0 and str(c.get("kind", "")) == "monster":
			continue
		fell.append(c)
		if not eng.has_cond(c, "prone"):
			eng.add_effect(c, {"name": "Prone", "cond": "prone", "src": c.id, "rounds": 99, "tick_cid": c.id})
	eng.fx("burst", o.pos, o.pos, "#cfeaff", broke, "smash")
	if broke.size() > 1:
		eng.log_line("  [color=#9fd0ff]The cracked ice gives way in a chain: %d squares break up into open water![/color]" % broke.size())
	else:
		eng.log_line("  [color=#9fd0ff]The ice cracks open into black water![/color]")
	for c in fell:
		eng.log_line("  [color=#ffb347]%s drops through the ice into the freezing water and is knocked prone.[/color]" % eng.nm(c))

## An area spell or effect dealing damage over `cells`: every breakable object there takes it.
static func area_damage(eng: CombatEngine, cells: Array, parts: Array, src: Dictionary = {}) -> void:
	var hit: Array = []
	for o in list(eng.s):
		if destructible(o) and o.pos in cells and not BRK.is_section(o):   # (walls: Breakable.spell_walls)
			hit.append(o)
	for o in hit:
		damage(eng, o, parts, src)

## Server, after every request: creatures that drop (0 HP, unconscious, dead) let go of what they hold.
static func sweep(eng: CombatEngine) -> void:
	for c in eng.all_combatants():
		if held(c).is_empty():
			continue
		if c.get("dead", false) or int(c.get("hp", 0)) <= 0 or eng.has_cond(c, "unconscious") or eng.in_rope(c):
			drop(eng, c, false)

# ================================================================ loot

## How much treasure a generated map holds (generator setting "loot"). chests: how many chests, relative to
## Normal; crate: chance a breakable crate or barrel has something in it; extra: chance each chest gets a second
## helping of treasure (2 = always two).
const LOOT := {
	"none": {"name": "None", "chests": 0.0, "crate": 0.0, "extra": 0.0,
		"desc": "No treasure: no chests, and crates and barrels are empty."},
	"sparse": {"name": "Sparse", "chests": 0.5, "crate": 0.15, "extra": 0.0,
		"desc": "A chest or so, and the odd crate with a few coins in it."},
	"normal": {"name": "Normal", "chests": 1.0, "crate": 0.35, "extra": 0.0,
		"desc": "A couple of chests on a typical map, about what the DMG's treasure tables expect."},
	"rich": {"name": "Rich", "chests": 1.75, "crate": 0.55, "extra": 0.5,
		"desc": "More chests, often with a second helping of treasure, and more crates worth breaking open."},
	"hoard": {"name": "Hoard", "chests": 2.5, "crate": 0.7, "extra": 2.0,
		"desc": "A dragon's worth: many chests, each holding twice the usual treasure. Expect the party to level up their gear."},
}

static func loot_level(id) -> Dictionary:
	return LOOT.get(str(id), LOOT.normal)

## Add loot `b` into loot `a` (coins and potion counts add up; item and gear lists join).
static func merge_loot(a: Dictionary, b: Dictionary) -> void:
	for k in b:
		if b[k] is Array:
			a[k] = a.get(k, []) + b[k]
		elif b[k] is int or b[k] is float:
			a[k] = int(a.get(k, 0)) + int(b[k])

## Loot for a chest at average party level `level`: coins on the DMG treasure-hoard scale, potions of healing
## (greater / superior at higher tiers), sometimes a weapon, supplies or a magic item (Inventory.roll_magic).
static func roll_loot(rng: RandomNumberGenerator, level: int, rich := true) -> Dictionary:
	var out := {}
	var tier := 0 if level <= 4 else (1 if level <= 10 else 2)
	var mult: int = [10, 100, 400][tier]
	var dice := 2 if rich else 1
	var gp := 0
	for i in dice:
		gp += rng.randi_range(1, 6)
	out.gp = gp * mult / (1 if rich else 4)
	# Low-tier hoards also hold silver and copper (DMG treasure tables).
	if tier == 0:
		out.sp = rng.randi_range(0, 6) * (10 if rich else 2)
		out.cp = rng.randi_range(0, 6) * (10 if rich else 3)
	var pid: String = ["potion_healing", "potion_greater_healing", "potion_superior_healing"][tier]
	var n := rng.randi_range(0, 2) if rich else (1 if rng.randf() < 0.3 else 0)
	if n > 0:
		out[pid] = n
	if rich and rng.randf() < 0.4:
		var ws: Array = Data.items.values().filter(func(it): return it.get("kind", "") == "weapon" and not "ammunition" in it.get("props", []) and str(it.id) != "lance" and not Inventory.is_firearm(it))
		ws.sort_custom(func(a, b): return str(a.id) < str(b.id))
		if not ws.is_empty():
			out.items = [str(ws[rng.randi() % ws.size()].id)]
	# Magic items: now and then one rolled on the DMG's Magic Item Tables (Inventory.roll_magic).
	var magic := Inventory.roll_magic(rng, Inventory.hoard_band(level), rich)
	# Adventuring supplies left behind by earlier explorers.
	if rich and rng.randf() < 0.35:
		var supplies := ["torch", "rations", "oil", "rope_hempen", "alchemists_fire", "acid_vial", "healers_kit", "antitoxin", "holy_water", "arrows", "crossbow_bolts"]
		var sid: String = supplies[rng.randi() % supplies.size()]
		# (Ammunition is counted in pieces: a few bundles' worth.)
		magic.append({"id": sid, "qty": (rng.randi_range(1, 3) * Inventory.bundle_of(Data.item(sid))) if sid in ["torch", "rations", "oil", "arrows", "crossbow_bolts"] else 1})
	# A treasure hoard's gems and art objects: trade goods a shop pays full value for (Inventory.roll_hoard_goods).
	if rich and rng.randf() < 0.45:
		magic.append_array(Inventory.roll_hoard_goods(rng, tier))
	# Raw materials for crafting, now and then (a side roll: the rest of the treasure is what it always was).
	var mr := side_rng(rng, "mat")
	if mr.randf() < (0.3 if rich else 0.2):
		magic.append(_lot(mr, str(LOOT_MATS[mr.randi() % LOOT_MATS.size()]), 2 if rich else 1, [5, 20, 60], level))
	# Armory chat 6: firearms and gunpowder turn up in chests and crates only when the DM has switched them on (a
	# side roll of their own, so a world without them rolls exactly what it always did).
	if Inventory.firearms_on:
		var gr := side_rng(rng, "gun")
		if gr.randf() < (0.14 if rich else 0.05):
			var gid: String = ["pistol", "pistol", "musket", "bomb", "bomb", "gunpowder_horn", "firearm_bullets"][gr.randi() % 7]
			if gid == "firearm_bullets":
				magic.append({"id": gid, "qty": gr.randi_range(1, 3) * 10})
			else:
				magic.append({"id": gid, "qty": 1})
				if gid in ["pistol", "musket"]:
					magic.append({"id": "firearm_bullets", "qty": gr.randi_range(5, 20)})
	if not magic.is_empty():
		out.gear = magic
	return out

# ================================================================ materials

## Raw materials for crafting (Crafting "raw materials"), found where they'd logically be. Enemy camps keep the
## kit of their trade: a forge with bar iron where hobgoblins, orcs, duergar or soldiers camp, hides drying where
## gnolls, goblins or giants do, an alchemist's bench among cultists and casters, crates of mixed goods with
## bandits. The wilds have ore veins in rock, felled timber in forests, herbs in forests and swamps, clay by the
## water. Chests and crates sometimes hold a lot too (the only source of glass, silver and paper stock).
## Lots grow with danger: each piece is 1 gp, and a tier's lot is dice × its multiplier.
const KIT_OF := {
	"hobgoblin": "forge", "orc": "forge", "duergar": "forge", "stone_giant": "forge", "veteran": "forge", "knight": "forge", "gladiator": "forge",
	"cultist": "alchemy", "cult_fanatic": "alchemy", "acolyte": "alchemy", "priest": "alchemy", "mage": "alchemy", "drow": "alchemy",
	"assassin": "alchemy", "wererat": "alchemy", "spy": "alchemy", "oni": "alchemy",
	"gnoll": "hides", "lizardfolk": "hides", "kobold": "hides", "goblin": "hides", "bugbear": "hides", "ogre": "hides", "hill_giant": "hides",
	"troll": "hides", "ettin": "hides", "berserker": "hides", "werewolf": "hides",
	"bandit": "supplies", "bandit_captain": "supplies", "thug": "supplies", "scout": "supplies", "guard": "supplies", "noble": "supplies",
}
const KIT_RANK := ["forge", "alchemy", "hides", "supplies"]
## The object a camp's kit is, and what it holds: [[material, dice, multipliers by tier]].
const KITS := {
	"forge": {"k": "anvil", "lots": [["mat_iron", 2, [10, 40, 150]]]},
	"hides": {"k": "hide_rack", "lots": [["mat_hide", 2, [5, 20, 60]]]},
	"alchemy": {"k": "alchemy_bench", "lots": [["mat_reagents", 2, [5, 20, 60]], ["mat_herbs", 1, [4, 12, 40]]]},
	"supplies": {"k": "crate", "lots": []},   # two of SUPPLY_MATS, see kit_loot
}
const SUPPLY_MATS := ["mat_iron", "mat_timber", "mat_hide", "mat_cloth"]
## Gathering nodes: what each holds, and the terrain they grow in ([kind, weight]).
const NODES := {
	"ore_vein": ["mat_iron", 1, [8, 25, 80]], "timber_pile": ["mat_timber", 1, [6, 20, 60]],
	"herb_patch": ["mat_herbs", 1, [3, 10, 30]], "clay_bank": ["mat_clay", 1, [4, 12, 40]],
}
const NODES_IN := {
	"mountain": [["ore_vein", 3.0], ["herb_patch", 1.0]], "cave": [["ore_vein", 1.0]], "underdark": [["ore_vein", 1.0]],
	"forest": [["timber_pile", 2.0], ["herb_patch", 1.0]], "swamp": [["herb_patch", 2.0], ["clay_bank", 1.0]],
	"arctic": [["ore_vein", 1.0]], "badlands": [["ore_vein", 2.0], ["herb_patch", 0.5]], "lake": [["clay_bank", 2.0], ["herb_patch", 1.0]], "coast": [["clay_bank", 1.0]],
	"dungeon": [["ore_vein", 1.0], ["herb_patch", 1.0]], "graveyard": [], "ocean": [], "town": [],
}
const NODES_ELSE := [["herb_patch", 2.0], ["timber_pile", 1.0]]   # any other habitat: open country
const NODE_CHANCE := 0.4   # chance a wild chunk has a node
## Materials a chest or crate can hold (roll_loot).
const LOOT_MATS := ["mat_iron", "mat_iron", "mat_timber", "mat_hide", "mat_cloth", "mat_glass", "mat_glass", "mat_silver", "mat_paper", "mat_reagents", "mat_herbs"]

static func _tier(level: int) -> int:
	return 0 if level <= 4 else (1 if level <= 10 else 2)

## A lot of material `mid`: `dice` d6 × the tier's multiplier pieces.
static func _lot(rng: RandomNumberGenerator, mid: String, dice: int, mults: Array, level: int) -> Dictionary:
	var n := 0
	for i in dice:
		n += rng.randi_range(1, 6)
	return {"id": mid, "qty": n * int(mults[_tier(level)])}

## The kit of a camp of monsters `mids` (KITS key, or "" for creatures with no trade: beasts, undead...).
static func camp_kit(mids: Array) -> String:
	var best := ""
	for mid in mids:
		var k := str(KIT_OF.get(str(mid), ""))
		if k != "" and (best == "" or KIT_RANK.find(k) < KIT_RANK.find(best)):
			best = k
	return best

## What a camp's kit holds at danger `level`: loot {"gear": [lots]}.
static func kit_loot(rng: RandomNumberGenerator, kit: String, level: int) -> Dictionary:
	var gear: Array = []
	if kit == "supplies":
		var pool: Array = SUPPLY_MATS.duplicate()
		StructureBuilder.shuffle(pool, rng)
		for mid in pool.slice(0, 2):
			gear.append(_lot(rng, str(mid), 1, [6, 20, 60], level))
	else:
		for lot in KITS.get(kit, {}).get("lots", []):
			gear.append(_lot(rng, str(lot[0]), int(lot[1]), lot[2], level))
	return {"gear": gear}

## A gathering node's loot at danger `level`.
static func node_loot(rng: RandomNumberGenerator, k: String, level: int) -> Dictionary:
	var n: Array = NODES[k]
	return {"gear": [_lot(rng, str(n[0]), int(n[1]), n[2], level)]}

## Which node (if any) a wild chunk of habitat `habitat` gets: a NODES key or "".
static func pick_node(rng: RandomNumberGenerator, habitat: String) -> String:
	var opts: Array = NODES_IN.get(habitat, NODES_ELSE)
	if rng.randf() >= NODE_CHANCE or opts.is_empty():
		return ""
	var tot := 0.0
	for o in opts:
		tot += float(o[1])
	var r := rng.randf() * tot
	for o in opts:
		r -= float(o[1])
		if r <= 0.0:
			return str(o[0])
	return str(opts[-1][0])

## A random number generator for materials, split off `rng` without moving it on (so adding materials changes
## no other roll on the map).
static func side_rng(rng: RandomNumberGenerator, tag: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([rng.seed, rng.state, tag])
	return r

# ================================================================ drawing

const DRAWN := {"chest": "chest", "stash": "chest", "crate": "crate", "barrel": "barrel", "chair": "chair", "rock": "stone", "bottle": "bottle",
	"table_leg": "table_leg", "branch": "branch", "pitchfork": "pitchfork", "torch": "torch", "item": "weapon_item", "pile": "loot_pile",
	"weak_wall": "weak_wall", "cracked_wall": "cracked_wall", "board": "board", "signpost": "signpost", "waymark": "waymark", "tower_stair": "stairs", "shrine": "shrine", "standing_stone": "pillar", "toll_post": "signpost", "anvil": "camp_forge", "hide_rack": "hide_rack",
	"alchemy_bench": "cauldron", "ore_vein": "ore_vein", "timber_pile": "timber_pile", "herb_patch": "herb_patch", "clay_bank": "clay_bank",
	"thin_ice": "thin_ice", "brittle_ice": "brittle_ice", "descent": "stairs", "ascent": "stairs",
	"fey_ring": "fey_ring", "moon_gate": "moon_gate", "planar_gate": "moon_gate", "life_mirror": "pillar", "unicorn": "unicorn", "hag_stall": "stall", "deck": "deck", "ship": "ship_hold", "disk": "force_disk", "sphere": "annihilation",
	"barricade": "barricade", "bridge_span": "bridge_planks", "lean_to": "lean_to"}

## Objects (state form with "pos", or map-file form with "x" / "y") as MapDecor props to draw. dm: also draw what
## the players can't see yet (traps and secret doors nobody has found), marked as such. `s`: the map, so a door
## can be drawn along its wall.
static func as_props(objs: Array, dm := false, s: Dictionary = {}) -> Array:
	var out: Array = []
	for o in objs:
		if is_door(o) or is_trap(o):
			var dp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			if hidden(o) and not dm:
				continue
			var pr := {"x": dp.x, "y": dp.y}
			if is_trap(o):
				if int(o.get("fall", 0)) > 0 and not o.get("armed", true):
					continue   # an open pit: the terrain shows it
				pr.k = "trap" if o.get("armed", true) else "trap_off"
				pr.hidden = hidden(o)
			else:
				pr.k = "door_open" if o.get("open", false) else ("secret_door" if hidden(o) else "door_obj")
				pr.vert = _door_vertical(s, dp)
				pr.locked = o.get("locked", false)
				pr.iron = str(o.get("k", "")) == "iron_door"
				pr.window = str(o.get("k", "")) == "window"
			out.append(pr)
			continue
		if is_lamp(o):
			# One that is part of the background picture: only the DM sees a marker for it.
			if o.get("on_picture", false) and not dm:
				continue
			var lp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			out.append({"k": "lamp" if lamp_lit(o) else "lamp_out", "x": lp.x, "y": lp.y, "hidden": o.get("on_picture", false)})
			continue
		if str(o.get("k", "")) == "wall_section":
			# Armory chat 25: a wall that has been hit shows its cracks.
			if int(o.get("hp", 0)) < int(o.get("max_hp", 0)):
				var wp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
				out.append({"k": "cracked_wall", "x": wp.x, "y": wp.y})
			continue
		if str(o.get("k", "")) in ["siege", "siege_parts"]:
			var sgp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			out.append({"k": ("siege_" + str(o.get("machine", "ballista"))) if str(o.k) == "siege" else "siege_parts", "x": sgp.x, "y": sgp.y,
				"loaded": SIEGE.loaded(o) if str(o.k) == "siege" else false, "foe": str(o.get("team", "")) == "enemy"})
			continue
		if str(o.get("k", "")) == "vehicle":
			var vp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			out.append({"k": "veh_" + str(o.get("veh", "wagon")), "x": vp.x, "y": vp.y})
			continue
		if str(o.get("k", "")) in ["dug", "cache"]:
			# Armory chat 26: a trench's sides (a pit shows as the open pit it is), a cache's mound or its open hole.
			var gp: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			if str(o.k) == "dug":
				out.append({"k": "trench" if int(o.get("depth", 5)) < DIG.SOIL_FT else "pit_rim", "x": gp.x, "y": gp.y})
				if str(o.get("aid", "")) != "":
					out.append({"k": "stairs" if str(o.aid) == "stairs" else "ladder", "x": gp.x, "y": gp.y})   # armory chat 27
			elif not o.get("buried", false):
				out.append({"k": "chest_open", "x": gp.x, "y": gp.y})
			elif not hidden(o) or dm:
				out.append({"k": "dirt_mound", "x": gp.x, "y": gp.y, "hidden": hidden(o)})
			continue
		if str(o.get("k", "")) == "build_site":
			# Armory chat 27: pegs and string round the site, the stacked materials in its corner.
			var sp0: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
			for yy in int(o.get("h", 1)):
				for xx in int(o.get("w", 1)):
					out.append({"k": "site_mark", "x": sp0.x + xx, "y": sp0.y + yy})
			out.append({"k": "timber_pile", "x": sp0.x, "y": sp0.y})
			continue
		var k := str(DRAWN.get(str(o.get("k", "")), ""))
		if k == "" or (Quests.secret_npc(o) and not dm):
			continue
		if k == "chest" and o.get("opened", false):
			k = "chest_open"
		var p: Vector2i = o.pos if o.get("pos", null) is Vector2i else Vector2i(int(o.get("x", 0)), int(o.get("y", 0)))
		out.append({"k": k, "x": p.x, "y": p.y})
	return out

## Whether a door at p runs up and down (walls above and below it) rather than across (walls left and right).
static func _door_vertical(s: Dictionary, p: Vector2i) -> bool:
	if s.is_empty() or not s.has("cells"):
		return false
	var w := int(s.w)
	var h := int(s.h)
	var wall := func(q: Vector2i) -> bool:
		return q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or int(s.cells[q.y * w + q.x]) == WALL
	var across: int = int(wall.call(p + Vector2i(-1, 0))) + int(wall.call(p + Vector2i(1, 0)))
	var updown: int = int(wall.call(p + Vector2i(0, -1))) + int(wall.call(p + Vector2i(0, 1)))
	return updown > across

## A short description of an object for a hover tip (BBCode). dm: also show what's inside.
static func tip(o: Dictionary, dm := false) -> String:
	var k := kind(o)
	if k.get("npc", false):
		var nt := "[b]%s[/b]" % Quests.npc_heading(o).replace("[", "[lb]")
		if dm and o.get("hidden", false):
			nt += "\n[color=#c8a0ff]Hidden from the players[/color]"
		nt += "\n[color=#a59cb5]%s[/color]" % str(k.desc)
		return nt
	var txt := "[b]%s[/b]" % name_of(o).replace("[", "[lb]")
	if str(o.get("k", "")) == "dig_spot":
		return txt + "\n" + str(o.get("what", "")).replace("[", "[lb]")   # armory chat 26: a Build verb's square
	if str(o.get("k", "")) == "cache":
		txt += "\n" + ("Buried%s" % ((" by " + str(o.by)) if str(o.get("by", "")) != "" else "") if o.get("buried", false) else "Dug up: " + store_text(o))
	if str(o.get("k", "")) == "siege":
		var sst := SIEGE.status(null, o) if not o.get("aim", null) is Dictionary else ""
		if sst != "":
			txt += "
[color=#ffd166]%s[/color]" % sst
		txt += "
[color=#a59cb5]%s[/color]" % str(SIEGE.machine_of(o).get("desc", ""))
	elif str(o.get("k", "")) == "siege_parts":
		txt += "
" + SIEGE.parts_text(o)
	if destructible(o):
		var frac := float(o.hp) / maxf(1.0, float(o.max_hp))
		var col := "#5cc892" if frac > 0.5 else ("#e8b84a" if frac > 0.25 else "#ff7a6a")
		txt += "\nAC %d  ·  [color=%s]HP %d / %d[/color]" % [ac_of(o), col, int(o.hp), int(o.max_hp)]
		if int(o.get("threshold", 0)) > 0:
			txt += "  ·  damage threshold %d" % int(o.threshold)
	if is_door(o):
		txt += "\n%s" % ("Open" if o.get("open", false) else "Closed")
		if dm and is_secret(o):
			txt += "\n[color=#c8a0ff]Secret: %s (spotted on DC %d)[/color]" % ["found" if o.get("found", false) else "not found yet", int(o.get("spot", 15))]
	if is_lamp(o):
		txt += "\n" + ("Bright light %d ft, dim light %d ft more" % [int(o.get("bright", 0)), int(o.get("dim", 0))] if lamp_lit(o) else "Not lit")
		if dm and o.get("on_picture", false):
			txt += "\n[color=#888]Part of the background picture: players see only its light[/color]"
	if is_trap(o):
		txt += "\n[color=#ff9c8f]%s[/color]" % trap_text(o)
		if not o.get("armed", true):
			txt += "\n[color=#a59cb5]Sprung or disarmed: harmless now.[/color]"
		elif int(o.get("disarm", 0)) > 0:
			txt += "\nDisarm: thieves' tools, DC %d" % int(o.disarm)
		else:
			txt += "\nThieves' tools can't disarm it."
		if dm:
			txt += "\n[color=#c8a0ff]%s · spotted on DC %d (%s)%s[/color]" % ["Found" if o.get("found", false) else "Hidden", int(o.get("spot", 15)),
				str(o.get("spot_skill", "perception")).capitalize(), " · catches monsters too" if o.get("any", false) else ""]
	if o.get("locked", false) and not o.get("opened", false):
		txt += "\n[color=#e8b84a]Locked (DC %d)[/color]" % int(o.get("dc", 15))
	if is_storage(o):
		txt += "\n[color=#ffd166]Holds: %s[/color]\n[color=#a59cb5]Stand next to it and press 📦 Storage under your portrait to store or take things.[/color]" % store_text(o)
	if liftable(o):
		txt += "\n%d lb" % weight(o)
	if str(k.get("desc", "")) != "" and str(o.get("k", "")) != "item":
		txt += "\n[color=#a59cb5]%s[/color]" % str(k.desc)
	elif str(o.get("k", "")) == "item":
		var w: Dictionary = Data.item(str(o.get("item", "")))
		txt += "\n[color=#a59cb5]%s %s, %s %s[/color]" % [str(w.get("category", "")).capitalize(), "melee weapon" if w.get("melee", true) else "ranged weapon", str(w.get("damage", "")), str(w.get("type", ""))]
	if dm and not o.get("loot", {}).is_empty():
		txt += "\n[color=#ffd166]Inside: %s[/color]" % loot_text(o.loot)
	return txt

static func loot_text(l: Dictionary) -> String:
	var bits: PackedStringArray = []
	for k in Inventory.COINS:
		if int(l.get(k, 0)) > 0:
			bits.append("%d %s" % [int(l[k]), k])
	for pid in POTIONS:
		if int(l.get(pid, 0)) > 0:
			bits.append("%d× %s" % [int(l[pid]), POTIONS[pid].name])
	for w in l.get("items", []):
		bits.append(str(Data.item(str(w)).get("name", w)))
	for g in l.get("gear", []):
		if g is Dictionary:
			bits.append(("%d× " % int(g.qty) if int(g.get("qty", 1)) > 1 else "") + Inventory.display_name(g))
	return ", ".join(bits) if not bits.is_empty() else "nothing"

# ================================================================ map files

## Objects as stored in a map file: "x" / "y" instead of a Vector2i, no ids.
static func to_map(objs: Array) -> Array:
	var out: Array = []
	for o in objs:
		var q: Dictionary = o.duplicate(true)
		q.erase("id")
		# A vessel's deck square points at its hold by where the hold lies (ids are made afresh on loading).
		if str(o.get("k", "")) == "deck":
			var hold := by_id({"objects": objs}, str(o.get("of", "")))
			if not hold.is_empty():
				q.of_at = [hold.pos.x, hold.pos.y]
		q.erase("pullers")
		q.erase("pos")
		q.x = o.pos.x
		q.y = o.pos.y
		out.append(q)
	return out

## Objects from a map file, checked, placed on the map (their cells take their terrain).
static func load_into(eng: CombatEngine, arr) -> void:
	eng.s.objects = []
	if not arr is Array:
		return
	for q in arr:
		if not q is Dictionary or not KINDS.has(str(q.get("k", ""))):
			continue
		var p := Vector2i(int(q.get("x", -1)), int(q.get("y", -1)))
		if not eng.in_bounds(p):
			continue
		var o := from_map(q, p)
		var c := cell_of(o)
		list(eng.s).append(o)
		o.id = eng.new_id("o")
		if c >= 0:
			eng.set_cell(p, c)
		if list(eng.s).size() >= 2000:
			break
	SIEGE._note_towers(eng.s)
	# Decks find their hold again.
	for o in list(eng.s):
		if o.get("of_at", null) is Array:
			for h in at(eng.s, Vector2i(int(o.of_at[0]), int(o.of_at[1]))):
				if str(h.get("k", "")) == "ship":
					o.of = str(h.id)
			o.erase("of_at")

## One object from its map-file form `q` (a map file, or armory chat 23's square-level edits, DetailPaint), checked, at
## square p: not placed yet (no id; its cell not set).
static func from_map(q: Dictionary, p: Vector2i) -> Dictionary:
	var o := make(str(q.k), p, int(q.get("under", FLOOR)))
	o.hp = clampi(int(q.get("hp", o.hp)), 1, 999)
	o.max_hp = clampi(int(q.get("max_hp", o.max_hp)), 1, 999)
	if q.get("locked", false):
		o.locked = true
		o.dc = clampi(int(q.get("dc", 15)), 5, 30)
	if q.get("opened", false):
		o.opened = true
	if q.get("loot", null) is Dictionary:
		o.loot = _clean_loot(q.loot)
	if q.get("store", null) is Dictionary:
		var st := clean_store(q.store)
		if not st.is_empty():
			o.store = st
	if str(q.get("item", "")) != "" and not Data.item(str(q.item)).is_empty():
		o.item = str(q.item)
		# A thrown weapon keeps the item it is (checked like a chest's contents).
		if q.get("entry", null) is Dictionary:
			var est := clean_store({"inventory": [q.entry]})
			if not est.get("inventory", []).is_empty():
				var en: Dictionary = est.inventory[0]
				en.erase("uid")
				o.entry = en
				if str(q.get("thrown_by", "")) != "":
					o.thrown_by = str(q.thrown_by).left(40)
				if q.get("att", false):
					o.att = true
	# Armory chat 5: vehicles, vessels and their decks, the floating disk.
	if str(q.k) in ["vehicle", "ship", "deck", "disk"]:
		if Hauling.VEHICLES.has(str(q.get("veh", ""))):
			o.veh = str(q.veh)
		for key in ["name", "owner", "by"]:
			if q.has(key):
				o[key] = str(q[key]).left(60)
		if q.has("horiz"):
			o.horiz = bool(q.horiz)
		if q.has("until"):
			o.until = int(q.until)
		if q.get("of_at", null) is Array and q.of_at.size() == 2:
			o.of_at = [int(q.of_at[0]), int(q.of_at[1])]
		if str(q.k) == "vehicle":
			o.pullers = []
	if q.has("cell") and int(q.cell) in [-1, FLOOR, WALL, DIFFICULT]:
		o.cell = int(q.cell)
	if str(q.k) == "wall_section":
		BRK.setup(o, str(q.get("mat", "stone")), true)
	if str(q.k) in ["dug", "cache"]:
		DIG.clean_into(o, q)
	# Armory chat 27: whose it is, a fortified lock, a site's progress, a lean-to's last day.
	BLD.clean_into(o, q)
	# Armory chat 29: a siege engine's machine, side, load and aim; parts' progress.
	if str(q.k) in ["siege", "siege_parts"]:
		SIEGE.clean_into(o, q)
	if is_door(o):
		if q.get("open", false):
			o.open = true
			o.cell = FLOOR
		if q.get("found", false):
			o.found = true
		if q.has("spot"):
			o.spot = clampi(int(q.spot), 1, 30)
	if is_lamp(o):
		clean_lamp_into(o, q)
	if kind(o).get("npc", false):
		Quests.clean_npc_into(o, q)
	if is_trap(o):
		clean_trap_into(o, q)
		if int(o.get("fall", 0)) > 0 and not o.armed and q.get("cell", -1) == EngineBase.PIT:
			o.cell = EngineBase.PIT
	return o

## A trap's settings from a map file or a DM's edit (`q`), checked, onto trap object `o`: a known preset, numbers
## within TRAP_FIELDS, a dice expression for damage, known damage types, saves and conditions.
static func clean_trap_into(o: Dictionary, q: Dictionary) -> void:
	var tid := str(q.get("trap", o.get("trap", "pit")))
	if not TRAPS.has(tid):
		tid = "pit"
	o.trap = tid
	# Anything the file doesn't say comes from the preset.
	for k in TRAPS[tid]:
		if k != "desc" and not o.has(k) and not q.has(k):
			o[k] = TRAPS[tid][k].duplicate(true) if TRAPS[tid][k] is Dictionary else TRAPS[tid][k]
	for k in ["armed", "found", "half", "rubble", "any"]:
		if q.has(k):
			o[k] = bool(q[k])
	if not o.has("armed"):
		o.armed = true
	if not o.has("found"):
		o.found = false
	for k in TRAP_FIELDS:
		if q.has(k):
			o[k] = clampi(int(q[k]), int(TRAP_FIELDS[k][0]), int(TRAP_FIELDS[k][1]))
	var nm := str(q.get("name", "")).strip_edges().left(40)
	if nm != "":
		o.name = nm
	if q.has("dmg"):
		var d := str(q.dmg).replace(" ", "").to_lower()
		if d == "" or RegEx.create_from_string("^\\d{1,2}d\\d{1,3}([+-]\\d{1,3})?$").search(d) != null:
			o.dmg = d
	if q.has("dtype") and str(q.dtype) in Data.DAMAGE_TYPES:
		o.dtype = str(q.dtype)
	if q.has("save") and str(q.save) in ["", "str", "dex", "con", "int", "wis", "cha"]:
		o.save = str(q.save)
	if q.has("cond") and str(q.cond) in ["", "restrained", "poisoned", "prone"]:
		o.cond = str(q.cond)
	if q.has("spot_skill") and str(q.spot_skill) in ["perception", "investigation"]:
		o.spot_skill = str(q.spot_skill)
	# Armory chat 3: who sets a glyph off (Rules.WARDS), and a Symbol's effect.
	if q.has("ward") and Rules.ward_ok(str(q.ward)):
		o.ward = str(q.ward)
	if q.has("symbol") and CombatEngine.SYMBOLS.has(str(q.symbol)):
		o.symbol = str(q.symbol)
		o.save = str(CombatEngine.SYMBOLS[o.symbol].save)
	if q.has("safe_team") and str(q.safe_team) in ["", "party", "enemy"]:
		o.safe_team = str(q.safe_team)
	if q.get("poison", null) is Dictionary:
		var p: Dictionary = q.poison
		o.poison = {"save": str(p.get("save", "con")) if str(p.get("save", "con")) in ["str", "dex", "con", "int", "wis", "cha"] else "con",
			"dc": clampi(int(p.get("dc", 15)), 1, 30), "dmg": str(p.get("dmg", "2d10")).left(12), "dtype": "poison"}

## What a storage chest holds, from a map file, checked: known items only, sane quantities, fresh uids.
static func clean_store(st: Dictionary) -> Dictionary:
	var out := {"inventory": [], "coins": {}}
	for k in Inventory.COINS:
		out.coins[k] = clampi(int(st.get("coins", {}).get(k, 0)) if st.get("coins", null) is Dictionary else 0, 0, 10000000)
	var inv = st.get("inventory", [])
	if inv is Array:
		for g in inv:
			if not g is Dictionary or Data.item(str(g.get("id", ""))).is_empty():
				continue
			var extra := {}
			for k in ["base", "spell", "dtype", "disguise"]:
				if str(g.get(k, "")) != "":
					extra[k] = str(g[k])
			# Armory chat 8: whether it has been identified yet.
			for k in ["unid", "revealed"]:
				if g.get(k, false):
					extra[k] = true
			if g.has("charges"):
				extra.charges = clampi(int(g.charges), 0, maxi(50, int(Data.item(str(g.id)).get("charges", 0))))
			if g.get("stored", null) is Array:
				extra.stored = g.stored.filter(func(s): return s is Dictionary and s.has("spell")).slice(0, 5)
			var qty := clampi(int(g.get("qty", 1)), 1, 9999) if Inventory.stackable(g) else 1
			Inventory.add(out, str(g.id), qty, extra)
			if out.inventory.size() >= 300:
				break
	if out.inventory.is_empty() and Inventory.coin_count(out.coins) == 0:
		return {}
	return out

static func _clean_loot(l: Dictionary) -> Dictionary:
	var out := {}
	for k in Inventory.COINS:
		if int(l.get(k, 0)) > 0 or k == "gp":
			out[k] = clampi(int(l.get(k, 0)), 0, 1000000)
	for pid in POTIONS:
		if int(l.get(pid, 0)) > 0:
			out[pid] = clampi(int(l[pid]), 0, 20)
	var items: Array = []
	for w in l.get("items", []):
		if not Data.item(str(w)).is_empty():
			items.append(str(w))
	if not items.is_empty():
		out.items = items.slice(0, 6)
	var gear: Array = []
	for g in l.get("gear", []):
		if g is Dictionary and not Data.item(str(g.get("id", ""))).is_empty():
			var e := {"id": str(g.id), "qty": clampi(int(g.get("qty", 1)), 1, 100)}
			for k in ["base", "spell", "dtype", "label", "quest", "disguise"]:
				if str(g.get(k, "")) != "":
					e[k] = str(g[k])
			for k in ["unid", "revealed"]:
				if g.get(k, false):
					e[k] = true
			if g.has("charges"):
				e.charges = clampi(int(g.charges), 0, maxi(50, int(Data.item(str(g.id)).get("charges", 0))))
			gear.append(e)
	if not gear.is_empty():
		out.gear = gear.slice(0, 12)
	return out

# ================================================================ generation

## Scatter interactables over a freshly generated map (MapGenerator instance `g`; `density` 0..1).
## Turns some of the generator's crates and barrels into breakable ones, lays chests (locked now and then) with
## loot, loose objects to pick up, and weak walls where a wall is one cell thick between two open spaces.
## `loot`: how much treasure (a LOOT key). Chests come from it alone, so a map can hold treasure without clutter
## (Objects at 0) or clutter without treasure (loot "none").
## Returns objects in map-file form ({"k", "x", "y", ...}).
## The doorways the structure builder drew as pictures become real doors, closed (the user's choice, 2026-11):
## a door object per "door" prop, which is taken off the prop list. Map-file form ({k, x, y, under}).
static func doors_from_props(g) -> Array:
	var out: Array = []
	var keep: Array = []
	for p in g.props:
		if str(p.get("k", "")) == "door" and int(p.get("w", 1)) == 1 and int(p.get("h", 1)) == 1:
			var pos := Vector2i(int(p.x), int(p.y))
			if g._in(pos) and g._at(pos) != WALL:
				out.append({"k": "door", "x": pos.x, "y": pos.y, "under": FLOOR})
				continue
		keep.append(p)
	g.props = keep
	return out

## `chests` false: no chests (endless-map chunks, where a chest comes only with a wandering group: MapStream._fill).
static func scatter(g, density: float, level: int, layout: String, loot := "normal", chests_ok := true) -> Array:
	var out: Array = []
	var lv := loot_level(loot)
	var clutter := density > 0.01
	if not clutter and (float(lv.chests) <= 0.0 or not chests_ok):
		return out
	var rng: RandomNumberGenerator = g.rng
	var taken := {}
	# Walking distance from the party's start (a generated map has it; endless-map chunks don't). Treasure is
	# kept out of easy reach of the start: the reward comes after the challenge.
	var dist: PackedInt32Array = g.dist if g.dist.size() == g.w * g.h else PackedInt32Array()
	var maxd := 0
	for d in dist:
		maxd = maxi(maxd, d)
	var near_start := maxi(6, int(maxd * 0.3))
	var by_start := func(q: Vector2i) -> bool:
		return not dist.is_empty() and dist[q.y * g.w + q.x] < near_start
	# Crates and barrels the structure builder already put down (on furniture or wall cells).
	var keep_props: Array = []
	for p in g.props:
		var k := str(p.get("k", ""))
		var pos := Vector2i(int(p.x), int(p.y))
		if clutter and k in ["crate", "barrel"] and int(p.get("w", 1)) == 1 and int(p.get("h", 1)) == 1 and not taken.has(pos) and rng.randf() < 0.35 + density * 0.6:
			var o := {"k": k, "x": pos.x, "y": pos.y, "under": FLOOR}
			# (The roll is made either way, so the rest of the map doesn't change with where the party starts.)
			if rng.randf() < float(lv.crate) and not by_start.call(pos):
				o.loot = roll_loot(rng, level, false)
			# It keeps the terrain it already had (furniture is difficult terrain), so no room gets sealed off.
			if g._at(pos) != WALL:
				o.cell = g._at(pos)
			out.append(o)
			taken[pos] = true
			continue
		if clutter and k == "chair" and int(p.get("w", 1)) == 1 and int(p.get("h", 1)) == 1 and not taken.has(pos) and rng.randf() < density * 0.5:
			out.append({"k": "chair", "x": pos.x, "y": pos.y})
			taken[pos] = true
			continue
		keep_props.append(p)
	g.props = keep_props
	var covered := {}
	for p in g.props:
		for dx in int(p.get("w", 1)):
			for dy in int(p.get("h", 1)):
				covered[Vector2i(int(p.x) + dx, int(p.y) + dy)] = true
	var free_floor := func(q: Vector2i) -> bool:
		return g._in(q) and g._at(q) == FLOOR and not covered.has(q) and not taken.has(q) and not g.keep_clear.has(q)
	# Chests: tucked against a wall, mostly, and guarded: beside or behind the monsters, or (with no monsters)
	# toward the far side of the map. How many is the loot setting's call (Normal: one per 500 squares or so,
	# plus one in a dungeon, building or town).
	var chests := int(round((g.w * g.h * 0.002 + (1.0 if layout in ["rooms", "interior", "town"] else 0.0)) * float(lv.chests))) if chests_ok else 0
	var spots: Array = _chest_spots(g, dist, maxd, near_start, free_floor) if chests > 0 else []
	var placed: Array = []
	for i in chests:
		var q: Vector2i = _pick_chest_spot(rng, spots, placed, taken)
		if q.x < 0:
			# Endless-map chunks (no party start, no monsters), or no room away from the start: against a wall.
			for tries in 60:
				var r := Vector2i(rng.randi_range(1, g.w - 2), rng.randi_range(1, g.h - 2))
				if free_floor.call(r) and (not by_start.call(r) or tries >= 50) and (g._near(r, WALL, 1) or tries >= 40):
					q = r
					break
		if q.x < 0:
			continue
		var o := {"k": "chest", "x": q.x, "y": q.y, "under": FLOOR, "loot": roll_loot(rng, level, true)}
		# Rich and Hoard maps: a second helping of treasure (sometimes / always).
		for extra in int(lv.extra) + (1 if rng.randf() < fmod(float(lv.extra), 1.0) else 0):
			merge_loot(o.loot, roll_loot(rng, level, true))
		if rng.randf() < 0.4:
			o.locked = true
			o.dc = [10, 12, 15, 15, 18][rng.randi() % 5]
		g._put(q, DIFFICULT)
		out.append(o)
		placed.append(q)
		taken[q] = true
	# Loose things to pick up, by setting.
	var loose: Array = ["rock", "rock", "branch"]
	match layout:
		"rooms", "cave": loose = ["rock", "rock", "torch", "table_leg"]
		"interior": loose = ["bottle", "bottle", "chair", "table_leg"]
		"town": loose = ["bottle", "pitchfork", "rock", "table_leg"]
	var n_loose := int(round(g.w * g.h * density * 0.012))
	for i in n_loose:
		var q := Vector2i(rng.randi_range(0, g.w - 1), rng.randi_range(0, g.h - 1))
		if free_floor.call(q) or (g._in(q) and g._at(q) == DIFFICULT and not covered.has(q) and not taken.has(q)):
			out.append({"k": loose[rng.randi() % loose.size()], "x": q.x, "y": q.y})
			taken[q] = true
	# Weak walls: a one-cell-thick wall with open ground on both sides, so breaking it opens a shortcut.
	if clutter and layout in ["rooms", "interior", "town", "cave"]:
		var cands: Array = []
		for y in range(1, g.h - 1):
			for x in range(1, g.w - 1):
				var q := Vector2i(x, y)
				if g._at(q) != WALL or covered.has(q) or taken.has(q):
					continue
				var ew: bool = g._passable(q + Vector2i(1, 0)) and g._passable(q + Vector2i(-1, 0)) and not g._passable(q + Vector2i(0, 1)) and not g._passable(q + Vector2i(0, -1))
				var ns: bool = g._passable(q + Vector2i(0, 1)) and g._passable(q + Vector2i(0, -1)) and not g._passable(q + Vector2i(1, 0)) and not g._passable(q + Vector2i(-1, 0))
				if ew or ns:
					cands.append(q)
		StructureBuilder.shuffle(cands, rng)
		var want := int(round(cands.size() * density * 0.12)) + (1 if not cands.is_empty() else 0)
		for q in cands.slice(0, want):
			var stone: bool = layout in ["rooms", "cave"] or g.gat(q) in [MapGenerator.G_COBBLE, MapGenerator.G_FLAG]
			out.append({"k": "cracked_wall" if stone else "weak_wall", "x": q.x, "y": q.y, "under": FLOOR})
			taken[q] = true
	return out

## Where a chest could go on a generated map, each as [score, cell] (lower is better): out of easy reach of the
## party's start; a few squares from a monster and in the same part of the map, beside or behind it rather than
## between it and the party; with no monsters, toward the far side. Against a wall is better. Empty without
## walking distances (endless-map chunks).
static func _chest_spots(g, dist: PackedInt32Array, maxd: int, near_start: int, free_floor: Callable) -> Array:
	var out: Array = []
	if dist.is_empty():
		return out
	var foes: Array = []
	var foe_at := {}
	for f in g.foes:
		if g._in(f):
			foes.append(f)
			foe_at[f] = true
	for y in range(1, g.h - 1):
		for x in range(1, g.w - 1):
			var q := Vector2i(x, y)
			var d: int = dist[y * g.w + x]
			if d < near_start or foe_at.has(q) or not free_floor.call(q):
				continue
			var sc := 0.0 if g._near(q, WALL, 1) else 2.0
			if foes.is_empty():
				sc += absf(float(d) / maxf(1.0, float(maxd)) - 0.85) * 12.0
			else:
				var best := INF
				for f in foes:
					var fd := maxi(absi(f.x - q.x), absi(f.y - q.y))
					var fw: int = dist[f.y * g.w + f.x]
					# Two or three squares off is ideal; nearer the party than the monster is worse; a big gap in
					# walking distance means a wall between them (the monster isn't really guarding it).
					var s2 := absf(fd - 2.5) * 0.8 + (3.0 if d < fw - 1 else 0.0) + maxf(0.0, absf(d - fw) - fd - 1.0) * 0.6
					best = minf(best, s2)
				sc += best
			out.append([sc, q])
	return out

## The best free spot from _chest_spots, with a little randomness, kept apart from the chests already laid.
static func _pick_chest_spot(rng: RandomNumberGenerator, spots: Array, placed: Array, taken: Dictionary) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bs := INF
	for e in spots:
		var q: Vector2i = e[1]
		if taken.has(q):
			continue
		var sc: float = float(e[0]) + rng.randf() * 1.5
		for p in placed:
			if maxi(absi(p.x - q.x), absi(p.y - q.y)) < 6:
				sc += 4.0
		if sc < bs:
			bs = sc
			best = q
	return best
