class_name Lairs
## Lairs: set pieces out in the wilds of an Adventure map (Adventure, MapStream), each with a garrison and a
## hoard, so the party has places worth going to beyond wandering groups.
##
## - About one region in three (CHANCE) holds a lair, never where the party set out, never in a town's region,
##   and only from danger MIN_DANGER on (600+ ft from home). Its kind follows the region's terrain and the
##   danger there; out at sea it is a sunken wreck.
## - Enclosed lairs (dungeons, spider nests, Underdark hollows, dragon caves) are walled set pieces with one way
##   in, so fights happen at close quarters; they always guard a full hoard. Open lairs (war camps, aeries, a
##   giants' camp, a wreck) sit on open ground, where archers can pick off a melee garrison from afar: their
##   hoard is graded by how much of the garrison can fight back at range or close the gap (reach_share).
## - The grand lairs, the walled fortress and the deep catacomb, are the richest: a curtain wall with arrow slits
##   whose soldiers shoot and then step back out of sight (c.ducks, see CombatAI), or one-square halls full of
##   traps that end in a tomb where a mummy waits. Their hoards run a tier above the danger's.
## - A lair's monsters come once (state.stream.lairs[key].chunks), like a goblin camp's: when its boss falls the
##   lair is cleared for good. Towns' innkeepers pass on rumours of lairs nearby, the bounty board pays to clear
##   them, and the world map marks the ones the party has seen.
##
## Everything here is worked out from the world seed, so the same lair stands in the same place every time (and
## clients can find lairs for rumours and the world map without the host). plan() builds a lair's ground, monsters
## and treasure once (cached); MapStream.chunk / chunk_group take the part that falls in each chunk.

const CHUNK := 20
const CHANCE := 0.42   # rolled per region; about one region in three ends up with a lair (some spots don't fit)
const MIN_DANGER := 3
## Calmer wilds (Adventure pace 2, new adventures): more regions hold a lair, and the smaller ones stand nearer
## home, so a party levels by taking goblin camps, spider nests and barrows rather than random woods.
const PACE_CHANCE := 0.6
const PACE_MIN := {"spider_nest": 1, "orc_camp": 1, "dungeon": 2, "gnoll_camp": 2, "catacomb": 3, "aerie": 3, "hollow": 3, "dragon": 4}
const KEEP := 255   # plan cell / ground: leave the chunk's own terrain

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

## Lair kinds: name, open ground or not, grand, size in chunks a side, lowest danger, and weights by region terrain.
const KINDS := {
	"fortress": {"name": "Walled fortress", "open": false, "grand": true, "n": 3, "min": 4,
		"w": {"forest": 1.2, "mountain": 1.5, "arctic": 1.0, "swamp": 0.8, "graveyard": 0.5, "badlands": 1.2}},
	"catacomb": {"name": "Catacomb", "open": false, "grand": true, "n": 2, "min": 3,
		"w": {"graveyard": 4.0, "forest": 1.0, "mountain": 1.0, "swamp": 1.0, "arctic": 0.8, "cave": 1.2, "badlands": 1.0, "underdark": 0.8}},
	"dungeon": {"name": "Dungeon", "open": false, "grand": false, "n": 2, "min": 3,
		"w": {"forest": 2.0, "mountain": 2.0, "swamp": 1.5, "arctic": 1.5, "graveyard": 1.0, "cave": 2.0, "badlands": 1.5, "underdark": 1.2}},
	"spider_nest": {"name": "Spider nest", "open": false, "grand": false, "n": 2, "min": 3,
		"w": {"forest": 2.5, "swamp": 2.0, "cave": 2.0, "mountain": 0.5, "underdark": 2.5}},
	"hollow": {"name": "Underdark hollow", "open": false, "grand": false, "n": 2, "min": 4,
		"w": {"mountain": 2.0, "cave": 3.0, "arctic": 1.0, "forest": 0.7, "underdark": 3.0}},
	"dragon": {"name": "Dragon's lair", "open": false, "grand": false, "n": 2, "min": 3,
		"w": {"forest": 0.8, "swamp": 1.0, "mountain": 1.3, "arctic": 1.2, "graveyard": 0.4, "cave": 1.0, "badlands": 1.2, "underdark": 0.5}},
	"orc_camp": {"name": "Orc war camp", "open": true, "grand": false, "n": 2, "min": 3,
		"w": {"forest": 2.0, "mountain": 2.0, "arctic": 1.5, "swamp": 1.0, "graveyard": 0.5, "badlands": 2.5}},
	"gnoll_camp": {"name": "Gnoll hunting camp", "open": true, "grand": false, "n": 1, "min": 3,
		"w": {"forest": 1.2, "mountain": 1.5, "swamp": 1.0, "badlands": 3.0}},
	"aerie": {"name": "Aerie", "open": true, "grand": false, "n": 1, "min": 3, "w": {"mountain": 3.0, "arctic": 2.0, "badlands": 0.8}},
	"giant_camp": {"name": "Giants' camp", "open": true, "grand": false, "n": 1, "min": 5, "w": {"mountain": 2.0, "arctic": 2.0, "forest": 0.8, "badlands": 1.2}},
	"wreck": {"name": "Sunken wreck", "open": true, "grand": false, "n": 1, "min": 3, "w": {}},
}

## Garrisons (monster ids the encounter builder may pick from).
const POOLS := {
	# A war camp held by goblins (pace 2: the low-level war camps).
	"goblins": ["goblin", "hobgoblin", "bugbear", "worg", "wolf"],
	"undead": ["skeleton", "zombie", "ghoul", "ghast", "shadow", "specter", "wight", "wraith", "ogre_zombie", "vampire_spawn", "flameskull"],
	"crypt": ["skeleton", "zombie", "ghoul", "ghast", "shadow", "specter", "wight", "wraith", "ogre_zombie", "swarm_of_rats", "flameskull"],
	"cult": ["cultist", "cult_fanatic", "acolyte", "priest", "imp", "quasit", "dretch", "hell_hound", "gargoyle", "mage", "skeleton"],
	"bandits": ["bandit", "thug", "scout", "bandit_captain", "veteran", "spy", "assassin", "mage", "berserker", "wererat"],
	"ruin": ["gelatinous_cube", "gray_ooze", "ochre_jelly", "black_pudding", "mimic", "rust_monster", "animated_armor", "flying_sword",
		"gargoyle", "carrion_crawler", "minotaur", "basilisk", "giant_rat", "swarm_of_rats", "grick", "doppelganger", "spectator"],
	"spiders": ["giant_wolf_spider", "giant_spider", "ettercap", "phase_spider", "drider"],
	"myconid": ["myconid_adult", "myconid_sovereign", "zombie", "ogre_zombie", "gray_ooze"],
	"gnome": ["deep_gnome", "earth_elemental", "giant_badger"],
	"duergar": ["duergar", "hook_horror", "giant_spider", "ogre"],
	"drow": ["drow", "drow_elite_warrior", "giant_spider", "giant_wolf_spider", "drider", "shadow"],
	"aberrant": ["grick", "carrion_crawler", "nothic", "hook_horror", "chuul", "gray_ooze", "ochre_jelly", "black_pudding", "spectator"],
	"kobolds": ["kobold"],
	# What a grown dragon keeps about its lair: things that serve it, or that it lets live.
	"thralls": ["troll", "ettin", "ogre", "wyvern", "basilisk", "manticore", "hill_giant"],
	"orcs": ["orc", "orog", "orc_war_chief", "worg", "ogre", "dire_wolf"],
	"gnolls": ["gnoll", "gnoll_pack_lord", "giant_hyena"],
	"fliers": ["harpy", "griffon", "hippogriff", "manticore", "wyvern", "chimera"],
	"giants": ["ogre", "hill_giant", "stone_giant", "ettin", "troll"],
	"sea": ["giant_octopus", "sahuagin", "merrow", "reef_shark", "hunter_shark", "giant_shark", "plesiosaurus", "killer_whale",
		"swarm_of_quippers", "water_elemental"],
	"renegades": ["bandit", "thug", "scout", "guard", "veteran", "knight", "bandit_captain", "gladiator", "berserker", "mage", "priest", "spy", "assassin"],
	"legion": ["goblin", "hobgoblin", "bugbear", "worg", "ogre"],
	# The Feywild's own: a hag coven's dark halls, and a wild fey revel's walled court.
	"coven": ["green_hag", "night_hag", "redcap", "quickling", "twig_blight", "awakened_tree", "will_o_wisp"],
	"wildfey": ["satyr", "dryad", "blink_dog", "displacer_beast", "pixie", "sprite", "faerie_dragon_violet", "owlbear", "treant"],
}
## Underdark hollows: who holds them, from which danger on.
const HOLLOWS := [["myconid", 4, "Myconid Grotto"], ["gnome", 4, "Svirfneblin Delve"], ["duergar", 4, "Duergar Forgehold"],
	["drow", 5, "Drow Outpost"], ["aberrant", 5, "The Gnawing Deep"]]
const DRAGON_NAMES := ["Vorathrax", "Ixenthyr", "Szalvarix", "Kaurathis", "Mordrenth", "Thalgrimm", "Ysvaria", "Corruskar", "Nyxalor", "Azhrendal"]
const ORC_CHIEFS := ["Grishnak", "Ugdush", "Mogrul", "Throkk", "Varguk", "Ghorza", "Bolgra", "Urzog"]
const GIANTS := ["Thrum", "Gorlag", "Hrodbrand", "Mugga", "Skarn", "Old Boulderback"]
const SHIPS := ["Gilded Gull", "Sea Wraith", "Merrow's Bane", "Lady of Tides", "Salt Crown", "Wandering Star", "Black Pearl of Kesh"]
const MUMMIES := ["Akhet-Ra", "Nephren-Ka", "Setemhat", "Iry-Hor", "Ankhamun", "Mereneith"]
## Magic item rarities a hoard draws from, by tier.
const TIERS := ["uncommon", "rare", "very_rare", "legendary"]

static var _cache := {}
static var _plans := {}

# ================================================================ where lairs are

static func _world_key(st: Dictionary) -> Array:
	return [Adventure._seed(st), st.get("home", null), st.get("first", null), st.get("start", null), Adventure.gen(st), Adventure.pace(st)]

## The lowest danger a lair of `kind` stands at on this map (lower from pace 2).
static func min_of(st: Dictionary, kind: String) -> int:
	if Adventure.pace(st) >= 2 and PACE_MIN.has(kind):
		return int(PACE_MIN[kind])
	return int(KINDS[kind].min)

## The chance a region rolls a lair on this map.
static func chance_of(st: Dictionary) -> float:
	return PACE_CHANCE if Adventure.pace(st) >= 2 else CHANCE

## The lowest danger any lair stands at on this map.
static func min_danger(st: Dictionary) -> int:
	return 1 if Adventure.pace(st) >= 2 else MIN_DANGER

## The lair of region r ({} when it has none): {"key" ("rx,ry"), "kind", "theme", "ck" (north-west chunk), "n"
## (chunks a side), "rect" (world cells), "danger", "side" (the way in faces home), "name", "boss"}.
static func in_region(st: Dictionary, r: Vector2i) -> Dictionary:
	if not bool(st.get("adv", false)):
		return {}
	var key := hash(_world_key(st) + [r])
	if _cache.has(key):
		return _cache[key]
	var out := _place(st, r)
	if _cache.size() > 4096:
		_cache.clear()
	_cache[key] = out
	return out

static func _place(st: Dictionary, r: Vector2i) -> Dictionary:
	var R := Adventure.REGION
	if r == Adventure._region_of(Adventure._chunk_of(Adventure._home(st))):
		return {}
	if WorldSpec.quiet_region(st, r):
		return {}   # armory chat 18: by a finite world's edge or a wrapped world's date line
	# Armory chat 21: a lair the DM placed (World Painter), and none of the generator's where another painted thing stands.
	var pl := PlacePaint.in_region(st, "lair", r)
	if not pl.is_empty():
		return _painted(st, r, pl)
	if PlacePaint.blocks(st, r, "lair"):
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), r.x, r.y, "lair"])
	if rng.randf() >= chance_of(st):
		return {}
	# A town's region keeps its town (and the first town's too).
	var town_here: bool = (Adventure.town_of(st, r * R + Vector2i(1, 1)) != Adventure.NO_TOWN) if Adventure.gen(st) < 3 \
			else (Adventure.region_town(st, r) != Adventure.NO_TOWN or r == Adventure._region_of(Adventure.first_town(st)))
	if town_here:
		return {}
	var mid := Vector2(r * R * CHUNK) + Vector2(R * CHUNK, R * CHUNK) * 0.5
	var sea := Adventure.sea_value(st, mid) < Adventure.SEA_LEVEL
	var terrain := Adventure.region_terrain(st, r)
	var danger := Adventure.ring_danger(st, mid)
	var kind := ""
	if sea:
		kind = "wreck"
	else:
		var tot := 0.0
		var cands: Array = []
		for k in KINDS:
			var d: Dictionary = KINDS[k]
			var wt := float(d.w.get(terrain, 0.0))
			if wt <= 0.0 or danger < min_of(st, k):
				continue
			if k == "dragon":
				wt *= 1.0 + danger / 6.0
			if bool(d.grand):
				wt *= 1.0 + danger / 10.0
			cands.append([k, wt])
			tot += wt
		var roll := rng.randf() * tot
		for e in cands:
			roll -= float(e[1])
			if roll <= 0.0:
				kind = str(e[0])
				break
		if kind == "" and not cands.is_empty():
			kind = str(cands[-1][0])
	if kind == "" or danger < min_of(st, kind):
		return {}
	var n := int(KINDS[kind].n)
	# Somewhere in the region that suits it (a few tries).
	var ck := Vector2i.ZERO
	var rect := Rect2i()
	var found := false
	for attempt in 6:
		ck = r * R + Vector2i(rng.randi_range(0, R - n), rng.randi_range(0, R - n))
		rect = Rect2i(ck * CHUNK, Vector2i(n, n) * CHUNK)
		if _spot_ok(st, kind, ck, n, rect):
			found = true
			break
	if not found:
		return {}
	danger = Adventure.ring_danger(st, Vector2(rect.get_center()))
	var to_home := Adventure._home(st) - Vector2(rect.get_center())
	var side := ("east" if to_home.x > 0 else "west") if absf(to_home.x) >= absf(to_home.y) else ("south" if to_home.y > 0 else "north")
	var out := {"key": "%d,%d" % [r.x, r.y], "kind": kind, "theme": "", "ck": ck, "n": n, "rect": rect, "danger": danger, "side": side,
		"terrain": terrain}
	if Adventure.pace(st) >= 2:
		out.goblins = true   # (a war camp near home is a goblin camp)
	_name(out, rng)
	if Adventure._fey(st):
		_fey_theme(out, rng)
	return out

## The lair the DM placed in region r (PlacePaint record pl): its kind (or one the land and its danger pick), its level
## (or the land's danger, never below the kind's lowest), centred on the click and kept inside the region. Poll: it may
## be deadlier than the land round it (PlacePaint.flags warns). "painted": the record's id; "region_danger": the land's.
static func _painted(st: Dictionary, r: Vector2i, pl: Dictionary) -> Dictionary:
	var R := Adventure.REGION
	if Adventure.region_town(st, r) != Adventure.NO_TOWN or r == Adventure._region_of(Adventure.first_town(st)):
		return {}   # (a town keeps its region: the warnings say so)
	var w: Vector2 = pl.w
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), r.x, r.y, "lair", str(pl.id)])
	var terrain := Adventure.region_terrain(st, r)
	var land := Adventure.ring_danger(st, w)
	var kind := str(pl.get("kind", ""))
	if kind == "":
		var d := maxi(land, int(pl.get("lvl", 0)))
		if Adventure.sea_value(st, w) < Adventure.SEA_LEVEL:
			kind = "wreck"
		else:
			var cands: Array = []
			var tot := 0.0
			for k in KINDS:
				var wt := float(KINDS[k].w.get(terrain, 0.0))
				if wt > 0.0 and d >= min_of(st, k):
					cands.append([k, wt])
					tot += wt
			if cands.is_empty():
				kind = "dungeon"
			else:
				var roll := rng.randf() * tot
				kind = str(cands[-1][0])
				for e in cands:
					roll -= float(e[1])
					if roll <= 0.0:
						kind = str(e[0])
						break
	var n := int(KINDS[kind].n)
	var ck := Adventure._chunk_of(w) - Vector2i(n / 2, n / 2)
	ck.x = clampi(ck.x, r.x * R, r.x * R + R - n)
	ck.y = clampi(ck.y, r.y * R, r.y * R + R - n)
	for dy in n:
		for dx in n:
			if Adventure._over_first(st, ck + Vector2i(dx, dy)):
				return {}
	var rect := Rect2i(ck * CHUNK, Vector2i(n, n) * CHUNK)
	var region_danger := Adventure.ring_danger(st, Vector2(rect.get_center()))
	var lvl := int(pl.get("lvl", 0))
	var danger := maxi(lvl if lvl > 0 else region_danger, min_of(st, kind))
	var to_home := Adventure._home(st) - Vector2(rect.get_center())
	var side := ("east" if to_home.x > 0 else "west") if absf(to_home.x) >= absf(to_home.y) else ("south" if to_home.y > 0 else "north")
	var out := {"key": "%d,%d" % [r.x, r.y], "kind": kind, "theme": "", "ck": ck, "n": n, "rect": rect, "danger": danger, "side": side,
		"terrain": terrain, "painted": str(pl.id), "region_danger": region_danger}
	_name(out, rng)
	if str(pl.get("name", "")) != "":
		out.name = str(pl.name)
	return out

## In the Feywild a dungeon is a hag coven's halls, a fortress a wild fey court, and there are no Underdark hollows.
static func _fey_theme(l: Dictionary, rng: RandomNumberGenerator) -> void:
	match str(l.kind):
		"dungeon", "hollow":
			l.kind = "dungeon"
			l.theme = "coven"
			l.name = "The %s Coven" % str(NameGen.pick(rng, ["Thornwood", "Rotmoss", "Bramblemere", "Nettlefen", "Willowmourn", "Hagsbarrow"]))
			l.boss = "%s the %s" % [NameGen.pick(rng, Feywild.HAG_NAMES), NameGen.pick(rng, ["Grandmother", "Eldest", "Withered", "Toothsome"])]
		"fortress":
			l.theme = "wildfey"
			l.name = "The %s Court" % str(NameGen.pick(rng, ["Thistle", "Briar", "Revel", "Wildwood", "Antler", "Moonbriar"]))
			l.boss = "the %s" % str(NameGen.pick(rng, ["Antlered King", "Thorn Queen", "Revel Lord", "Wild Huntsman"]))

## Whether a lair of `kind` fits chunks ck .. ck + n: off the first map, a start's set piece and towns; land
## lairs on dry land, a wreck out at sea; and no lower than the kind's lowest danger.
static func _spot_ok(st: Dictionary, kind: String, ck: Vector2i, n: int, rect: Rect2i) -> bool:
	for dy in n:
		for dx in n:
			var c := ck + Vector2i(dx, dy)
			if Adventure._over_first(st, c) or Adventure.site_of(st, c) != "" or Adventure.town_of(st, c) != Adventure.NO_TOWN:
				return false
	for p in [Vector2(rect.position), Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), Vector2(rect.end), Vector2(rect.get_center())]:
		var v := Adventure.sea_value(st, p)
		if (kind == "wreck" and v >= Adventure.SEA_LEVEL - 0.02) or (kind != "wreck" and v < Adventure.BEACH_TOP + 0.03):
			return false
	return Adventure.ring_danger(st, Vector2(rect.get_center())) >= maxi(min_danger(st), min_of(st, kind))

## A lair's theme (who holds it), name and boss's name.
static func _name(l: Dictionary, rng: RandomNumberGenerator) -> void:
	var dg := int(l.danger)
	var t := str(l.terrain)
	match str(l.kind):
		"fortress":
			l.theme = "legion" if dg <= 5 and rng.randf() < 0.5 else "renegades"
			l.name = "%s Keep" % NameGen.town_name(rng, "human")
			l.boss = ("Warlord %s" if l.theme == "legion" else "Lord-Captain %s") % NameGen.first_name(rng, "human")
		"catacomb":
			l.theme = "crypt"
			var mm: String = NameGen.pick(rng, MUMMIES)
			l.name = "The Catacombs of %s" % mm
			l.boss = "%s the Undying" % mm
		"dungeon":
			l.theme = "undead" if t == "graveyard" else str(NameGen.pick(rng, ["cult", "bandits", "ruin", "undead"]))
			var place := NameGen.town_name(rng, "human")
			l.name = {"undead": "The Barrow of %s", "cult": "The Shrine Below %s", "bandits": "The Smugglers' Vaults of %s", "ruin": "The Ruins of Old %s"}[l.theme] % place
			l.boss = {"undead": "the Barrow Lord", "cult": "the High Priest", "bandits": "%s the Fence" % NameGen.first_name(rng, "human"), "ruin": "the thing in the vault"}[l.theme]
		"spider_nest":
			l.theme = "spiders"
			l.name = "The %s Webs" % str(NameGen.pick(rng, ["Weeping", "Silken", "Black", "Hollow", "Whispering"]))
			l.boss = "the Brood Mother"
		"hollow":
			var ok: Array = HOLLOWS.filter(func(h): return dg >= int(h[1]))
			if ok.is_empty():
				ok = [HOLLOWS[0]]   # (armory chat 21: never an empty pick)
			var h: Array = ok[rng.randi() % ok.size()]
			l.theme = str(h[0])
			l.name = str(h[2])
			l.boss = {"myconid": "the Sovereign", "gnome": "the Burrow Warden", "duergar": "the Forge-Tyrant", "drow": "the Captain of the Outpost", "aberrant": "the Gnawer"}[l.theme]
		"dragon":
			var color := {"forest": "green", "swamp": "black", "arctic": "white", "graveyard": "black", "badlands": "blue"}.get(t, "")
			if color == "":
				color = "blue" if t == "mountain" and rng.randf() < 0.4 else ("red" if t == "mountain" or rng.randf() < 0.5 else "black")
			l.theme = color
			var dn: String = NameGen.pick(rng, DRAGON_NAMES)
			l.name = "Lair of %s" % dn
			l.boss = dn
		"orc_camp" when dg <= 3 and bool(l.get("goblins", false)):
			l.theme = "goblins"
			var gchief: String = NameGen.pick(rng, Adventure.CHIEFS)
			l.name = "%s's Goblin Camp" % gchief
			l.boss = "%s the %s" % [gchief, NameGen.pick(rng, ["Sly", "Biter", "Big", "Knife-Ear", "Rat-King"])]
		"orc_camp":
			l.theme = "orcs"
			var chief: String = NameGen.pick(rng, ORC_CHIEFS)
			l.name = "%s's War Camp" % chief
			l.boss = "%s the %s" % [chief, NameGen.pick(rng, ["Skullsplitter", "Red-Handed", "Bonebreaker", "One-Eye"])]
		"gnoll_camp":
			l.theme = "gnolls"
			l.name = "The Bone Kraal"
			l.boss = "the Pack Lord"
		"aerie":
			l.theme = "fliers"
			l.name = "%s Crag" % str(NameGen.pick(rng, ["Griffon", "Harpy", "Stormwing", "Talon", "Skyclaw"]))
			l.boss = "the eldest of the roost"
		"giant_camp":
			l.theme = "giants"
			var g: String = NameGen.pick(rng, GIANTS)
			l.name = "%s's Steading" % g
			l.boss = g
		"wreck":
			l.theme = "sea"
			l.name = "Wreck of the %s" % str(NameGen.pick(rng, SHIPS))
			l.boss = "the guardian of the wreck"

## The lair whose ground covers chunk ck, or {}.
static func at_chunk(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not bool(st.get("adv", false)):
		return {}
	var l := in_region(st, Adventure._region_of(ck))
	if l.is_empty() or not Rect2i(l.ck, Vector2i(int(l.n), int(l.n))).has_point(ck):
		return {}
	return l

## Lairs in regions within `rad` regions of world cell wp.
static func near(st: Dictionary, wp: Vector2, rad: int) -> Array:
	var r0 := Adventure._region_of(Adventure._chunk_of(wp))
	var out: Array = []
	for ry in range(r0.y - rad, r0.y + rad + 1):
		for rx in range(r0.x - rad, r0.x + rad + 1):
			var l := in_region(st, Vector2i(rx, ry))
			if not l.is_empty():
				out.append(l)
	return out

## A lair by its key ("rx,ry"), or {}.
static func by_key(st: Dictionary, key: String) -> Dictionary:
	var p := key.split(",")
	if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
		return {}
	return in_region(st, Vector2i(int(p[0]), int(p[1])))

## World rects of land lairs near chunk ck that the waters keep dry.
static func dry_near(st: Dictionary, ck: Vector2i) -> Array:
	var out: Array = []
	var r0 := Adventure._region_of(ck)
	for ry in range(r0.y - 1, r0.y + 2):
		for rx in range(r0.x - 1, r0.x + 2):
			var l := in_region(st, Vector2i(rx, ry))
			if not l.is_empty() and str(l.kind) != "wreck":
				var rr: Rect2i = l.rect
				if rr.grow(CHUNK).has_point(ck * CHUNK):
					out.append(rr)
	return out

## The saved record of lair `key` in the stream ({"seen", "cleared", "chunks"}), made when missing.
static func record(st: Dictionary, key: String) -> Dictionary:
	if not st.get("lairs", null) is Dictionary:
		st.lairs = {}
	if not st.lairs.has(key):
		st.lairs[key] = {"seen": false, "cleared": false, "chunks": []}
	return st.lairs[key]

static func cleared(st: Dictionary, key: String) -> bool:
	var rec = st.get("lairs", {}).get(key, null) if st.get("lairs", null) is Dictionary else null
	return rec is Dictionary and bool(rec.get("cleared", false))

## A saved lairs record, checked.
static func clean(v) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for k in v:
		var e = v[k]
		if not e is Dictionary:
			continue
		var ch: Array = []
		for c in e.get("chunks", []):
			ch.append(str(c))
		out[str(k)] = {"seen": bool(e.get("seen", false)), "cleared": bool(e.get("cleared", false)), "chunks": ch.slice(-16)}
	return out

# ================================================================ who can fight back at range

## Whether monster `m` can hurt a party standing far off on open ground, or close the gap fast: a ranged attack
## or ranged power of 80+ ft (or 60+ ft for a save effect), spells, flight, speed 40+, a dash trait like
## Aggressive, and (water lairs) a swimming speed of 40+.
static func reaches(m: Dictionary, water := false) -> bool:
	if int(m.get("fly", 0)) >= 30 or int(m.get("speed", 0)) >= 40:
		return true
	if water and int(m.get("swim", 0)) >= 40:
		return true
	var sc = m.get("spellcasting", null)
	if sc is Dictionary and not sc.is_empty():
		return true
	for t in m.get("traits", []):
		if t is Dictionary and str(t.get("tag", "")) == "aggressive":
			return true
	for a in m.get("actions", []) + m.get("bonus_actions", []):
		if not a is Dictionary:
			continue
		var kd := str(a.get("kind", ""))
		if kd == "ranged" and maxi(int(a.get("range", 0)), int(a.get("long_range", 0))) >= 80:
			return true
		if kd == "save" and (int(a.get("range", 0)) >= 60 or int(a.get("area", {}).get("size", 0) if a.get("area", null) is Dictionary else 0) >= 60):
			return true
	return false

## The share (0..1, by XP) of a garrison that reaches().
static func reach_share(mids: Array, water := false) -> float:
	var tot := 0.0
	var ok := 0.0
	for mid in mids:
		var m: Dictionary = Data.monster(str(mid))
		var xp := float(EncounterBuilder.monster_xp(m))
		tot += xp
		if reaches(m, water):
			ok += xp
	return ok / tot if tot > 0.0 else 0.0

## Whether monster `m` would rather shoot: a ranged attack of 80+ ft.
static func shooter(m: Dictionary) -> bool:
	for a in m.get("actions", []):
		if a is Dictionary and str(a.get("kind", "")) == "ranged" and maxi(int(a.get("range", 0)), int(a.get("long_range", 0))) >= 80:
			return true
	return false

# ================================================================ treasure

static func tier_of(lvl: int) -> int:
	return 0 if lvl < 5 else (1 if lvl < 10 else (2 if lvl < 15 else 3))

static func _item(rng: RandomNumberGenerator, ti: int) -> Array:
	for t in range(clampi(ti, 0, 3), -1, -1):
		var it := Adventure.magic_item(rng, TIERS[t])
		if not it.is_empty():
			return it
	return []

## A lair's hoard at danger `lvl`. `grade` (0..1): how much of an open lair's garrison can reach the party (1
## for enclosed lairs); `grand`: a fortress or catacomb, a tier richer.
## Armory chat 17: a full DMG treasure hoard for the lair's challenge (Inventory.roll_hoard), a band richer for a
## grand one; a lair kept by guards the party can reach always holds at least one magic item. An open lair whose
## guards can be shot down from afar keeps less: half the coins and one magic item at most, or (most exposed)
## a quarter of the coins and only potions.
static func hoard(rng: RandomNumberGenerator, lvl: int, grade: float, grand: bool) -> Dictionary:
	var cr := float(lvl) if not grand else float(lvl) + 6.0
	var loot := Inventory.roll_hoard(rng, cr)
	var t := tier_of(lvl)
	var gear: Array = loot.get("gear", [])
	var potion: String = ["potion_healing", "potion_greater_healing", "potion_superior_healing", "potion_supreme_healing"][t]
	var magic := func(e): return e is Dictionary and Inventory.is_magic(Data.items.get(str(e.get("id", "")), {}))
	if grand or grade >= 0.75:
		if not gear.any(magic):
			gear.append(Inventory.roll_table(rng, Inventory.hoard_letter(rng, Inventory.hoard_band(cr))))
		if grand:
			gear.append({"id": potion, "qty": 2, "unid": true})
	elif grade >= 0.4:
		for k in loot.keys():
			if k in Inventory.COINS:
				loot[k] = int(loot[k]) / 2
		var kept := false
		var g2: Array = []
		for e in gear:
			if magic.call(e):
				if kept:
					continue
				kept = true
			g2.append(e)
		gear = g2
	else:
		# Guards anyone can shoot down from afar keep nothing magic worth the name: coin, and a potion.
		for k in loot.keys():
			if k in Inventory.COINS:
				loot[k] = int(loot[k]) / 4
		gear = gear.filter(func(e): return e is Dictionary and (str(e.get("id", "")).begins_with("potion_") or not Inventory.is_magic(Data.items.get(str(e.get("id", "")), {}))))
		gear.append({"id": "potion_healing", "qty": 1, "unid": true})
	loot.gp = int(loot.get("gp", 0)) + 10
	loot.gear = gear.filter(func(e): return e is Dictionary and Data.items.has(str(e.get("id", ""))))
	return loot

# ================================================================ the plan: ground, garrison, treasure

## Lair `l`'s whole ground, monsters and treasure, in lair-local cells (0..n*CHUNK): {"n", "cells", "ground"
## (KEEP = the chunk's own), "props", "labels", "objects" (map-file form), "foes" [{"mid", "pos", "group",
## "name"?, "boss"?, "ducks"?}], "chests" [{"pos", "loot", "locked"?, "dc"?}], "keep" {cell: true}, "grade"}.
static func plan(st: Dictionary, l: Dictionary) -> Dictionary:
	var key := hash(_world_key(st) + [str(l.key), "plan"])
	if _plans.has(key):
		return _plans[key]
	var N := int(l.n) * CHUNK
	var g := MapGenerator.new()
	g.s = {"obstacles": 0.45, "difficult": 0.08, "water": 0.0, "pits": 0.0, "cover": 0.0, "style": "human"}
	g.w = N
	g.h = N
	g.cells = PackedByteArray()
	g.cells.resize(N * N)
	g.cells.fill(KEEP)
	g.ground = PackedByteArray()
	g.ground.resize(N * N)
	g.ground.fill(KEEP)
	g.rng.seed = hash([Adventure._seed(st), str(l.key), "lairplan"])
	var p := {"n": N, "props": [], "labels": [], "objects": [], "foes": [], "chests": [], "keep": {}, "grade": 1.0, "doors": {}}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), str(l.key), "lairfoes"])
	match str(l.kind):
		"fortress": _fortress(g, p, st, l, rng)
		"catacomb": _dungeon(g, p, st, l, rng, true)
		"dungeon": _dungeon(g, p, st, l, rng, false)
		"spider_nest", "hollow", "dragon": _cave_lair(g, p, st, l, rng)
		"orc_camp", "gnoll_camp": _war_camp(g, p, st, l, rng)
		"aerie": _aerie(g, p, st, l, rng)
		"giant_camp": _giant_camp(g, p, st, l, rng)
		"wreck": _wreck(g, p, st, l, rng)
	p.cells = g.cells
	p.ground = g.ground
	p.props = g.props
	p.labels = g.labels
	for f in p.foes:
		p.keep[f.pos] = true
	for c in p.chests:
		p.keep[c.pos] = true
	if _plans.size() > 24:
		_plans.clear()
	_plans[key] = p
	return p

# ---------------------------------------------------------------- helpers

static func _open(v: int) -> bool:
	return v == FLOOR or v == DIFFICULT or v == WATER

## Walking distance (steps) from `from` over open cells and doors: {cell: steps}.
static func _bfs(g, p: Dictionary, from: Vector2i) -> Dictionary:
	var out := {from: 0}
	var q: Array = [from]
	var i := 0
	while i < q.size():
		var c: Vector2i = q[i]
		i += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if g._in(n) and not out.has(n) and (_open(g._at(n)) or p.doors.has(n)):
				out[n] = int(out[c]) + 1
				q.append(n)
	return out

## The edge cell where the way in starts, and the step inward, for side `side` of an N × N plan.
static func _gate(side: String, N: int) -> Array:
	match side:
		"west": return [Vector2i(0, N / 2), Vector2i(1, 0)]
		"east": return [Vector2i(N - 1, N / 2), Vector2i(-1, 0)]
		"north": return [Vector2i(N / 2, 0), Vector2i(0, 1)]
		_: return [Vector2i(N / 2, N - 1), Vector2i(0, -1)]

## Monsters for lair `l` from `pool`: an encounter of difficulty `diff` (0 easy .. 3 deadly) and composition
## `comp` for the party at the lair's danger, strongest first.
static func _enc(st: Dictionary, l: Dictionary, rng: RandomNumberGenerator, pool: Array, diff: int, comp: String, max_n: int) -> Array:
	var cfg := Adventure.foe_config(st, Vector2i(l.ck) + Vector2i(int(l.n) / 2, int(l.n) / 2), rng)
	if l.has("painted"):
		# Armory chat 21: a placed lair is built for its own level, whatever the land round it.
		cfg.level = int(l.danger)
		for p in cfg.party:
			p.level = int(l.danger)
	cfg.difficulty = diff
	cfg.max_monsters = max_n
	cfg.match_habitat = false
	cfg.types = []
	cfg.erase("no_aquatic")
	cfg.erase("no_land")
	var ex: Array = []
	var have: Array = []
	for m in Data.monsters_sorted():
		if str(m.id) in pool:
			have.append(m)
		else:
			ex.append(str(m.id))
	cfg.exclude = ex
	var mids: Array = []
	for c in [comp, "balanced", "horde"]:
		cfg.composition = c
		for pk in EncounterBuilder.build(cfg, rng).get("picks", []):
			for k in int(pk.count):
				mids.append(str(pk.mid))
		if not mids.is_empty():
			break
	if mids.is_empty() and not have.is_empty():
		have.sort_custom(func(a, b): return EncounterBuilder.monster_xp(a) < EncounterBuilder.monster_xp(b))
		mids = [str(have[0].id), str(have[0].id)]
	mids.sort_custom(func(a, b): return EncounterBuilder.monster_xp(Data.monster(a)) > EncounterBuilder.monster_xp(Data.monster(b)))
	return mids

## Put monsters `mids` down as near `anchor` as they fit (open floor, or water for those that swim), a square
## apart where there's room. `cands`: allowed cells (all open ones when empty). Returns how many were placed.
static func _put_foes(g, p: Dictionary, mids: Array, anchor: Vector2i, group: String, extra := {}, allowed: Array = [], boss := "", radius := 9) -> int:
	var cands: Array = allowed.duplicate()
	if cands.is_empty():
		for y in g.h:
			for x in g.w:
				var q := Vector2i(x, y)
				if Vector2(q - anchor).length() <= radius and _open(g._at(q)):
					cands.append(q)
	cands.sort_custom(func(a, b): return Vector2(a - anchor).length_squared() < Vector2(b - anchor).length_squared())
	var used := {}
	for f in p.foes:
		var sz0: int = CombatantFactory.SIZE_CELLS.get(str(Data.monster(str(f.mid)).get("size", "medium")), 1)
		for dx in range(-1, sz0 + 1):
			for dy in range(-1, sz0 + 1):
				var cq: Vector2i = f.pos + Vector2i(dx, dy)
				if dx >= 0 and dy >= 0 and dx < sz0 and dy < sz0:
					used[cq] = 1
				elif int(used.get(cq, 0)) != 1:
					used[cq] = 2
	for c in p.chests:
		used[c.pos] = 1
	var placed := 0
	for mid in mids:
		var m: Dictionary = Data.monster(str(mid))
		var sz: int = CombatantFactory.SIZE_CELLS.get(str(m.get("size", "medium")), 1)
		var sea := EncounterBuilder.aquatic(m)
		var media: Array = [WATER] if sea else ([FLOOR, DIFFICULT, WATER] if int(m.get("swim", 0)) > 0 else [FLOOR, DIFFICULT])
		var at := Vector2i(-1, -1)
		for pass_i in 2:
			for q in cands:
				var fits := true
				for dx in sz:
					for dy in sz:
						var c: Vector2i = q + Vector2i(dx, dy)
						var u := int(used.get(c, 0))
						if not g._in(c) or not g._at(c) in media or u == 1 or (pass_i == 0 and u == 2) or p.doors.has(c):
							fits = false
				if fits:
					at = q
					break
			if at.x >= 0:
				break
		if at.x < 0:
			continue
		var f := {"mid": str(mid), "pos": at, "group": group}
		f.merge(extra)
		if boss != "" and placed == 0:
			f.name = boss.substr(0, 1).to_upper() + boss.substr(1)
			f.boss = true
		p.foes.append(f)
		placed += 1
		for dx in range(-1, sz + 1):
			for dy in range(-1, sz + 1):
				var c2 := at + Vector2i(dx, dy)
				if dx >= 0 and dy >= 0 and dx < sz and dy < sz:
					used[c2] = 1
				elif int(used.get(c2, 0)) != 1:
					used[c2] = 2
	return placed

## A chest at `at` (moved to the nearest free floor cell).
static func _chest(g, p: Dictionary, at: Vector2i, loot: Dictionary, locked := false, dc := 15) -> void:
	var best := Vector2i(-1, -1)
	var bd := INF
	var taken := {}
	for f in p.foes:
		taken[f.pos] = true
	for c in p.chests:
		taken[c.pos] = true
	for o in p.objects:
		taken[Vector2i(int(o.x), int(o.y))] = true
	for y in range(maxi(1, at.y - 4), mini(g.h - 1, at.y + 5)):
		for x in range(maxi(1, at.x - 4), mini(g.w - 1, at.x + 5)):
			var q := Vector2i(x, y)
			if g._at(q) == FLOOR and not taken.has(q) and not p.doors.has(q):
				var d := Vector2(q - at).length()
				if d < bd:
					bd = d
					best = q
	if best.x < 0:
		return
	var c := {"pos": best, "loot": loot}
	if locked:
		c.locked = true
		c.dc = dc
	p.chests.append(c)

static func _door(g, p: Dictionary, q: Vector2i, k := "door", extra := {}) -> void:
	g._put(q, WALL)
	p.doors[q] = true
	var o := {"k": k, "x": q.x, "y": q.y, "under": FLOOR}
	o.merge(extra)
	p.objects.append(o)

static func _trap(p: Dictionary, q: Vector2i, tid: String) -> void:
	p.objects.append({"k": "trap", "x": q.x, "y": q.y, "trap": tid})

static func _fill(g, r: Rect2i, v: int, gr := -1) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var q := Vector2i(x, y)
			if g._in(q):
				g._put(q, v)
				if gr >= 0:
					g.gset(q, gr)

## Open the way in: clear cells from the plan's edge on `side` inward until open ground is reached, `wide`
## squares across. Returns the first cell inside.
static func _dig_in(g, side: String, wide: int, gr: int, stop_at := 4) -> Vector2i:
	var gt := _gate(side, g.w)
	var at: Vector2i = gt[0]
	var step: Vector2i = gt[1]
	var across := Vector2i(step.y, step.x)
	var guard := 0
	var last := at
	while g._in(at) and guard < g.w:
		guard += 1
		var opened := false
		for k in range(-(wide / 2), wide - wide / 2):
			var q: Vector2i = at + across * k
			if g._in(q):
				if guard > stop_at and _open(g._at(q)) and k == 0:
					opened = true
				if not _open(g._at(q)) or g._at(q) == KEEP:
					g._put(q, FLOOR)
					g.gset(q, gr)
		last = at
		if opened:
			break
		at += step
	return last

# ---------------------------------------------------------------- dungeons and catacombs

static func _dungeon(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator, cata: bool) -> void:
	var N: int = g.w
	var stone := MapGenerator.G_FLAG
	var inner := Rect2i(2, 2, N - 4, N - 4)
	_fill(g, inner, WALL, stone)
	var gt := _gate(str(l.side), N)
	var entry: Vector2i = gt[0] + gt[1] * 3
	# The tomb (or vault): small for a catacomb, as far from the way in as can be.
	var rooms: Array = []
	var bsz := Vector2i(5, 5) if cata else Vector2i(rng.randi_range(7, 9), rng.randi_range(6, 8))
	var boss_r := Rect2i()
	var bd := -1.0
	for t in 60:
		var r := Rect2i(rng.randi_range(4, N - bsz.x - 4), rng.randi_range(4, N - bsz.y - 4), bsz.x, bsz.y)
		var d := Vector2(r.get_center() - entry).length()
		if d > bd:
			bd = d
			boss_r = r
	rooms.append(boss_r)
	# The landing by the way in.
	var hall := Rect2i(entry - Vector2i(1, 1), Vector2i(3, 3)) if cata else Rect2i(entry - Vector2i(2, 2), Vector2i(5, 5))
	hall = Rect2i(hall.position.clamp(Vector2i(3, 3), Vector2i(N - 3 - hall.size.x, N - 3 - hall.size.y)), hall.size)
	rooms.append(hall)
	var want := rng.randi_range(9, 11) if cata else rng.randi_range(7, 9)
	for t in want * 40:
		if rooms.size() >= want:
			break
		var sz := Vector2i(rng.randi_range(3, 5), rng.randi_range(2, 4)) if cata else Vector2i(rng.randi_range(4, 8), rng.randi_range(4, 7))
		var r := Rect2i(rng.randi_range(4, N - sz.x - 4), rng.randi_range(4, N - sz.y - 4), sz.x, sz.y)
		var ok := true
		for o in rooms:
			if r.grow(2).intersects(o):
				ok = false
				break
		if ok:
			rooms.append(r)
	for r in rooms:
		_fill(g, r, FLOOR, stone)
	# Corridors: the way in to the landing, then each room to the nearest one already joined (one square wide,
	# winding in a catacomb); the boss room joined last, by one corridor only.
	_corridor(g, gt[0], hall.get_center(), stone, false, rng)
	var joined: Array = [hall]
	var order: Array = rooms.slice(2)
	order.sort_custom(func(a, b): return Vector2(a.get_center() - entry).length() < Vector2(b.get_center() - entry).length())
	for r in order:
		var near_r: Rect2i = joined[0]
		var nd := INF
		for j in joined:
			var d := Vector2(j.get_center() - r.get_center()).length()
			if d < nd:
				nd = d
				near_r = j
		_corridor(g, r.get_center(), near_r.get_center(), stone, cata, rng, rooms[0])
		joined.append(r)
	for k in (1 if cata else 2):
		if order.size() >= 3:
			var a: Rect2i = order[rng.randi() % order.size()]
			var b: Rect2i = order[rng.randi() % order.size()]
			if a != b:
				_corridor(g, a.get_center(), b.get_center(), stone, cata, rng, rooms[0])
	var far_r: Rect2i = joined[0]
	var fd := INF
	for j in joined:
		var d := Vector2(j.get_center() - boss_r.get_center()).length()
		if d < fd:
			fd = d
			far_r = j
	_corridor(g, boss_r.get_center(), far_r.get_center(), stone, cata, rng)
	# The secret vault: a little room in solid rock, a short straight tunnel from it to the nearest passage,
	# and a secret door where the tunnel leaves the vault.
	var vault := Rect2i()
	for t in 200:
		var r := Rect2i(rng.randi_range(5, N - 8), rng.randi_range(5, N - 8), 3, 3)
		var solid := true
		for y in range(r.position.y - 2, r.end.y + 2):
			for x in range(r.position.x - 2, r.end.x + 2):
				if g._at(Vector2i(x, y)) != WALL:
					solid = false
		if not solid:
			continue
		# A straight way out (any of the four) that meets open floor within 8 squares.
		var c := r.get_center()
		var way := Vector2i.ZERO
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			for k in range(3, 10):
				var q: Vector2i = c + d * k
				if not g._in(q) or q.x < 3 or q.y < 3 or q.x > N - 4 or q.y > N - 4:
					break
				if g._at(q) == FLOOR:
					way = d
					break
			if way != Vector2i.ZERO:
				break
		if way == Vector2i.ZERO:
			continue
		vault = r
		_fill(g, vault, FLOOR, stone)
		var k2 := 2
		while g._at(c + way * k2) != FLOOR and k2 < 10:
			g._put(c + way * k2, FLOOR)
			g.gset(c + way * k2, stone)
			k2 += 1
		_door(g, p, c + way * 2, "secret_door")
		break
	# Doors: one-square openings into rooms (the boss room's always, others often).
	for i in rooms.size():
		var r: Rect2i = rooms[i]
		if i == 1:
			continue
		for q in _openings(g, r):
			if p.doors.has(q):
				continue
			if i == 0 or rng.randf() < (0.45 if cata else 0.6):
				_door(g, p, q)
	# Traps in the corridors (not by a door).
	var halls: Array = []
	for y in range(3, N - 3):
		for x in range(3, N - 3):
			var q := Vector2i(x, y)
			if g._at(q) != FLOOR or rooms.any(func(r): return r.grow(1).has_point(q)) or vault.grow(1).has_point(q):
				continue
			var by_door := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if p.doors.has(q + d):
					by_door = true
			if not by_door and Vector2(q - gt[0]).length() > 5:
				halls.append(q)
	StructureBuilder.shuffle(halls, rng)
	var n_traps := rng.randi_range(6, 9) if cata else rng.randi_range(2, 4)
	var kinds: Array = ["darts", "spiked_pit", "collapsing_roof", "fire_jet", "pit", "darts"] if cata else ["pit", "darts", "net", "spiked_pit"]
	var trapped := {}
	for q in halls:
		if trapped.size() >= n_traps:
			break
		var close := false
		for t in trapped:
			if Vector2(t - q).length() < 4.0:
				close = true
		if close:
			continue
		trapped[q] = true
		_trap(p, q, str(kinds[rng.randi() % kinds.size()]))
	# Dressing.
	for i in rooms.size():
		var r: Rect2i = rooms[i]
		_room_props(g, p, r, str(l.theme), cata, rng, i == 0)
	for q in halls:
		if rng.randf() < 0.05 and not trapped.has(q):
			g.prop("bones" if cata else "rubble", q.x, q.y)
	# Gateposts at the way in, and the approach cleared.
	var across := Vector2i(gt[1].y, gt[1].x)
	for s in [-2, 2]:
		var gp: Vector2i = gt[0] + gt[1] + across * s
		if g._in(gp):
			g._put(gp, WALL)
			g.gset(gp, stone)
			g.prop("statue" if cata else "gatepost", gp.x, gp.y)
	for k in 2:
		for s in range(-1, 2):
			var q: Vector2i = gt[0] + gt[1] * k + across * s
			if g._in(q) and g._at(q) != WALL:
				g._put(q, FLOOR)
				g.gset(q, MapGenerator.G_DIRT)
	g.label(str(l.name), float(gt[0].x) + 0.5 + gt[1].x * 3, float(gt[0].y) + 0.5 + gt[1].y * 3 - (1.5 if gt[1].y == 0 else 0.0), "place", "")
	# The garrison.
	var dist := _bfs(g, p, gt[0])
	var mid_rooms: Array = order.filter(func(r): return r != vault)
	mid_rooms.sort_custom(func(a, b): return int(dist.get(a.get_center(), 999)) < int(dist.get(b.get_center(), 999)))
	var pool: Array = POOLS.crypt if cata else POOLS.get(str(l.theme), POOLS.ruin)
	var n_groups := mini(mid_rooms.size(), 3 if cata else 4)
	for k in n_groups:
		var r: Rect2i = mid_rooms[int(float(k + 1) * mid_rooms.size() / (n_groups + 1))]
		var mids := _enc(st, l, rng, pool, 0 if k % 2 == 0 else 1, "auto", 4)
		_put_foes(g, p, mids, r.get_center(), "%s:r%d" % [str(l.key), k], {}, _room_cells(g, r), "", 6)
	var lvl := int(l.danger)
	if cata:
		# The tomb: the mummy, and at higher danger the dead it keeps.
		var tomb: Array = ["mummy"]
		if lvl >= 5:
			tomb.append_array(_enc(st, l, rng, POOLS.crypt, 0 if lvl < 9 else 1, "balanced", 3))
		_put_foes(g, p, tomb, boss_r.get_center(), "%s:boss" % str(l.key), {}, _room_cells(g, boss_r), str(l.boss), 4)
	else:
		_put_foes(g, p, _enc(st, l, rng, pool, 2, "boss", 5), boss_r.get_center(), "%s:boss" % str(l.key), {}, _room_cells(g, boss_r), str(l.boss), 5)
	# Treasure: the hoard at the back of the boss room, the vault's chest, a chest or two in the rooms.
	var back := boss_r.get_center() + Vector2i(signi(boss_r.get_center().x - entry.x), signi(boss_r.get_center().y - entry.y)) * (boss_r.size.x / 2 - 1)
	_chest(g, p, back, hoard(rng, lvl, 1.0, cata), true, 15 if cata else 13)
	if vault.size != Vector2i.ZERO:
		var vl := MapObjects.roll_loot(rng, lvl, true)
		vl.gp = int(vl.get("gp", 0)) * 2 + 20
		var vg: Array = vl.get("gear", [])
		vg.append_array(_item(rng, tier_of(lvl) - 1))
		vl.gear = vg
		_chest(g, p, vault.get_center(), vl)
	for k in (2 if cata else 1):
		if mid_rooms.size() > k:
			var rr: Rect2i = mid_rooms[mid_rooms.size() - 1 - k]
			_chest(g, p, rr.position + Vector2i(1, 1), MapObjects.roll_loot(rng, lvl, true))

## Carve a one-square corridor from a to b (L-shaped; with jogs when `winding`), through walls only, never
## through room `avoid`.
static func _corridor(g, a: Vector2i, b: Vector2i, gr: int, winding: bool, rng: RandomNumberGenerator, avoid := Rect2i()) -> void:
	var p := a
	var guard := 0
	var xfirst := rng.randf() < 0.5
	while p != b and guard < 400:
		guard += 1
		if g._in(p) and not avoid.has_point(p) and g._at(p) in [WALL, KEEP]:
			g._put(p, FLOOR)
			g.gset(p, gr)
		var dv := b - p
		var go_x := (xfirst and dv.x != 0) or dv.y == 0
		if winding and rng.randf() < 0.25 and dv.x != 0 and dv.y != 0:
			go_x = not go_x
		var step := Vector2i(signi(dv.x), 0) if go_x and dv.x != 0 else Vector2i(0, signi(dv.y))
		var nxt := p + step
		if avoid.has_point(nxt) and not avoid.has_point(b):
			# Go around the boss room.
			step = Vector2i(0, signi(dv.y) if dv.y != 0 else 1) if step.x != 0 else Vector2i(signi(dv.x) if dv.x != 0 else 1, 0)
			nxt = p + step
		p = Vector2i(clampi(nxt.x, 1, g.w - 2), clampi(nxt.y, 1, g.h - 2))
	if g._in(b) and g._at(b) in [WALL, KEEP]:
		g._put(b, FLOOR)
		g.gset(b, gr)

## Cells just outside room r where a one-square passage opens into it.
static func _openings(g, r: Rect2i) -> Array:
	var out: Array = []
	for x in range(r.position.x, r.end.x):
		for y in [r.position.y - 1, r.end.y]:
			var q := Vector2i(x, y)
			if g._in(q) and g._at(q) == FLOOR and g._at(q + Vector2i(-1, 0)) == WALL and g._at(q + Vector2i(1, 0)) == WALL:
				out.append(q)
	for y in range(r.position.y, r.end.y):
		for x in [r.position.x - 1, r.end.x]:
			var q := Vector2i(x, y)
			if g._in(q) and g._at(q) == FLOOR and g._at(q + Vector2i(0, -1)) == WALL and g._at(q + Vector2i(0, 1)) == WALL:
				out.append(q)
	return out

## How many of ring cell q's two neighbours along ring rg are wall.
static func _ring_walls(g, q: Vector2i, rg: Rect2i) -> int:
	var along: Array = [Vector2i(1, 0), Vector2i(-1, 0)] if q.y == rg.position.y or q.y == rg.end.y - 1 else [Vector2i(0, 1), Vector2i(0, -1)]
	var n := 0
	for d in along:
		if g._at(q + d) == WALL:
			n += 1
	return n

static func _room_cells(g, r: Rect2i) -> Array:
	var out: Array = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _open(g._at(Vector2i(x, y))):
				out.append(Vector2i(x, y))
	return out

static func _room_props(g, p: Dictionary, r: Rect2i, theme: String, cata: bool, rng: RandomNumberGenerator, boss: bool) -> void:
	var corners: Array = [r.position, Vector2i(r.end.x - 1, r.position.y), Vector2i(r.position.x, r.end.y - 1), r.end - Vector2i(1, 1)]
	if cata or theme == "undead":
		# Burial niches: sarcophagi along the walls, urns in the corners.
		for c in corners:
			if rng.randf() < 0.6:
				g.prop("urn", c.x, c.y)
		if r.size.x >= 4 and r.size.y >= 3:
			for x in range(r.position.x + 1, r.end.x - 1, 2):
				if rng.randf() < 0.5:
					var q := Vector2i(x, r.position.y)
					if not _near_door(p, q):
						g._put(q, DIFFICULT)
						g.prop("sarcophagus", q.x, q.y)
		if boss:
			var c := r.get_center()
			g.prop("sarcophagus", c.x, c.y - 1)
			g._put(Vector2i(c.x, c.y - 1), DIFFICULT)
		return
	match theme:
		"coven":
			# A hag's halls: a bubbling cauldron in the eldest's room, hanging herbs and bones about the corners.
			if boss:
				var c := r.get_center()
				g.prop("cauldron", c.x, c.y)
				g._put(c, DIFFICULT)
			for c in corners:
				if rng.randf() < 0.4 and not _near_door(p, c):
					g.prop("bones" if rng.randf() < 0.5 else "barrel", c.x, c.y)
		"cult":
			if boss or rng.randf() < 0.3:
				# Against a wall no doorway opens through.
				var c := r.get_center()
				for aq in [Vector2i(c.x, r.position.y), Vector2i(c.x, r.end.y - 1), Vector2i(r.position.x, c.y), Vector2i(r.end.x - 1, c.y)]:
					if not _near_door(p, aq) and not _opening_by(g, aq):
						g.prop("altar", aq.x, aq.y)
						g._put(aq, WALL)
						break
			for c in corners:
				if rng.randf() < 0.5:
					g.prop("brazier", c.x, c.y)
		"bandits":
			for c in corners:
				if rng.randf() < 0.5 and not _near_door(p, c):
					g._put(c, DIFFICULT)
					g.prop("crate" if rng.randf() < 0.6 else "barrel", c.x, c.y)
		_:
			for c in corners:
				if rng.randf() < 0.35:
					g.prop("rubble", c.x, c.y)
			if r.size.x >= 6 and r.size.y >= 6:
				for c in [r.position + Vector2i(1, 1), r.end - Vector2i(2, 2)]:
					if not _near_door(p, c) and not _opening_by(g, c):
						g._put(c, WALL)
						g.prop("pillar", c.x, c.y)

## Whether an open passage (not part of room-sized open ground) runs up to cell q: a square beside it that
## has wall on both sides across it.
static func _opening_by(g, q: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = q + d
		if not g._in(n) or g._at(n) != FLOOR:
			continue
		var across := Vector2i(d.y, d.x)
		if g._at(n + across) == WALL and g._at(n - across) == WALL:
			return true
	return false

static func _near_door(p: Dictionary, q: Vector2i) -> bool:
	for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if p.doors.has(q + d):
			return true
	return false

# ---------------------------------------------------------------- the walled fortress

static func _fortress(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var stone := MapGenerator.G_FLAG
	var a := 5                        # the curtain wall's outer face
	var b := N - 1 - a
	var side := str(l.side)
	# The glacis: open, trampled ground all round, so nobody reaches the wall unseen.
	_fill(g, Rect2i(1, 1, N - 2, N - 2), FLOOR, MapGenerator.G_DIRT)
	# The curtain wall: two squares thick, with towers at the corners.
	var ring := func(q: Vector2i) -> int:
		var dx := mini(q.x - a, b - q.x)
		var dy := mini(q.y - a, b - q.y)
		if q.x < a or q.y < a or q.x > b or q.y > b:
			return -1
		return mini(dx, dy)
	for y in range(a, b + 1):
		for x in range(a, b + 1):
			var q := Vector2i(x, y)
			var d: int = ring.call(q)
			g._put(q, WALL if d <= 1 else FLOOR)
			g.gset(q, stone if d <= 1 else (MapGenerator.G_DIRT if d > 2 else MapGenerator.G_COBBLE))
	for c in [Vector2i(a - 1, a - 1), Vector2i(b - 2, a - 1), Vector2i(a - 1, b - 2), Vector2i(b - 2, b - 2)]:
		_fill(g, Rect2i(c, Vector2i(4, 4)), WALL, stone)
	# Arrow slits in the outer face every few squares, each with a firing step behind it in the inner face.
	var posts := {"north": [], "south": [], "east": [], "west": []}
	var mid := N / 2
	for i in range(a + 4, b - 3, 4):
		for e in [["north", Vector2i(i, a), Vector2i(0, 1)], ["south", Vector2i(i, b), Vector2i(0, -1)],
				["west", Vector2i(a, i), Vector2i(1, 0)], ["east", Vector2i(b, i), Vector2i(-1, 0)]]:
			var outer: Vector2i = e[1]
			if absi((outer.x if e[0] in ["north", "south"] else outer.y) - mid) <= 3:
				continue
			g._put(outer, PIT)
			g.prop("slit", outer.x, outer.y)
			var step: Vector2i = outer + e[2]
			g._put(step, FLOOR)
			g.gset(step, stone)
			posts[e[0]].append(step)
	# The gate, three squares wide, facing home; a locked postern on the far side.
	var gt := _gate(side, N)
	var inward: Vector2i = gt[1]
	var across := Vector2i(inward.y, inward.x)
	var gate_out: Vector2i = Vector2i(mid, a) if side == "north" else (Vector2i(mid, b) if side == "south" else (Vector2i(a, mid) if side == "west" else Vector2i(b, mid)))
	for k in range(-1, 2):
		for dd in 2:
			var q: Vector2i = gate_out + across * k + inward * dd
			g._put(q, FLOOR)
			g.gset(q, MapGenerator.G_COBBLE)
	for s in [-2, 2]:
		var gp: Vector2i = gate_out - inward + across * s
		g._put(gp, WALL)
		g.prop("gatepost", gp.x, gp.y)
	var post_out: Vector2i = Vector2i(N - 1, N - 1) - gate_out
	_door(g, p, post_out, "door", {"locked": true, "dc": 15})
	g._put(post_out - inward, FLOOR)
	g.gset(post_out - inward, stone)
	# The keep in the middle: thick walls, a hall facing the gate, the treasury behind it.
	var kw := 16
	var kr := Rect2i(mid - kw / 2, mid - kw / 2, kw, kw)
	_fill(g, kr, WALL, stone)
	_fill(g, kr.grow(-1), FLOOR, MapGenerator.G_RUG)
	# Treasury: the third of the keep away from the gate.
	var tre := Rect2i()
	match side:
		"north": tre = Rect2i(kr.position.x + 1, kr.end.y - 6, kw - 2, 5)
		"south": tre = Rect2i(kr.position.x + 1, kr.position.y + 1, kw - 2, 5)
		"west": tre = Rect2i(kr.end.x - 6, kr.position.y + 1, 5, kw - 2)
		_: tre = Rect2i(kr.position.x + 1, kr.position.y + 1, 5, kw - 2)
	# The wall between hall and treasury, with one door.
	var wall_line := tre.grow(1).intersection(kr.grow(-1))
	for y in range(wall_line.position.y, wall_line.end.y):
		for x in range(wall_line.position.x, wall_line.end.x):
			var q := Vector2i(x, y)
			if not tre.has_point(q):
				g._put(q, WALL)
				g.gset(q, stone)
	_fill(g, tre, FLOOR, MapGenerator.G_FLAG)
	var kc := kr.get_center()
	var tre_door := Vector2i.ZERO
	match side:
		"north": tre_door = Vector2i(kc.x, tre.position.y - 1)
		"south": tre_door = Vector2i(kc.x, tre.end.y)
		"west": tre_door = Vector2i(tre.position.x - 1, kc.y)
		_: tre_door = Vector2i(tre.end.x, kc.y)
	_door(g, p, tre_door, "iron_door", {"locked": true, "dc": 16})
	# The keep's door, facing the gate, and slits either side of it.
	var keep_face := Vector2i.ZERO
	match side:
		"north": keep_face = Vector2i(kc.x, kr.position.y)
		"south": keep_face = Vector2i(kc.x, kr.end.y - 1)
		"west": keep_face = Vector2i(kr.position.x, kc.y)
		_: keep_face = Vector2i(kr.end.x - 1, kc.y)
	_door(g, p, keep_face, "door")
	var keep_posts: Array = []
	for s in [-5, -3, 3, 5]:
		var sl: Vector2i = keep_face + across * s
		g._put(sl, PIT)
		g.prop("slit", sl.x, sl.y)
		keep_posts.append(sl + inward)
	# A road from the gate to the keep door.
	var q0: Vector2i = gate_out + inward * 2
	var guard := 0
	while q0 != keep_face - inward and guard < N:
		guard += 1
		for k in range(-1, 2):
			var q: Vector2i = q0 + across * k
			if g._at(q) == FLOOR:
				g.gset(q, MapGenerator.G_COBBLE)
		q0 += inward
	# Barracks either side of the road, between wall and keep.
	var mats: Dictionary = StructureBuilder.STYLE_MATS["human"]
	var yard_rects: Array = []
	for s in [-1, 1]:
		var c: Vector2i = (gate_out + keep_face) / 2 + across * s * 11
		var bw := 8 if inward.y != 0 else 6
		var bh := 6 if inward.y != 0 else 8
		var br := Rect2i(c - Vector2i(bw / 2, bh / 2), Vector2i(bw, bh))
		var face := ""
		if inward.y != 0:
			face = "west" if s > 0 else "east"
		else:
			face = "north" if s > 0 else "south"
		StructureBuilder.building(g, br, face, "barracks", "human", mats)
		yard_rects.append(br)
	# A smithy and a stable on the far side of the keep.
	var far_c: Vector2i = kc + inward * 16
	for s in [-1, 1]:
		var fc: Vector2i = far_c + across * s * 10
		var fw := 7 if inward.y != 0 else 6
		var fh := 6 if inward.y != 0 else 7
		var fr := Rect2i(fc - Vector2i(fw / 2, fh / 2), Vector2i(fw, fh))
		var ok := true
		for y in range(fr.position.y - 1, fr.end.y + 1):
			for x in range(fr.position.x - 1, fr.end.x + 1):
				if g._at(Vector2i(x, y)) != FLOOR:
					ok = false
		if ok:
			var fface := "north" if inward.y > 0 else ("south" if inward.y < 0 else ("west" if inward.x > 0 else "east"))
			StructureBuilder.building(g, fr, fface, "smithy" if s < 0 else "stable", "human", mats)
	for d in MapObjects.doors_from_props(g):
		_door(g, p, Vector2i(int(d.x), int(d.y)))
	# Dressing: banners on the keep, braziers by the gate, racks and crates in the yard.
	for s in [-1, 1]:
		var bq: Vector2i = keep_face - inward + across * s * 2
		if g._at(bq) == FLOOR:
			g.prop("banner", bq.x, bq.y)
			g._put(bq, WALL)
		var fq: Vector2i = gate_out + inward * 3 + across * s * 3
		if g._at(fq) == FLOOR:
			g.prop("brazier", fq.x, fq.y)
			g._put(fq, DIFFICULT)
	for t in 14:
		var q := Vector2i(rng.randi_range(a + 3, b - 3), rng.randi_range(a + 3, b - 3))
		if g._at(q) == FLOOR and not kr.grow(2).has_point(q) and not yard_rects.any(func(r): return r.grow(1).has_point(q)) and g.gat(q) != MapGenerator.G_COBBLE \
				and not posts.values().any(func(arr): return arr.any(func(pp): return Vector2(pp - q).length() < 2.5)):
			g._put(q, DIFFICULT)
			g.prop(["crate", "barrel", "rack", "hay"][rng.randi() % 4], q.x, q.y)
	g.label(str(l.name), float(gate_out.x) + 0.5 - inward.x * 3, float(gate_out.y) + 0.5 - inward.y * 3, "place", "")
	# The garrison. Bowmen on the walls (they shoot through the slits and step back out of sight), guards in
	# the gate, soldiers in the yard, the commander and the keep's own archers inside.
	var pool: Array = POOLS[str(l.theme)]
	var shooters: Array = pool.filter(func(m_id): return shooter(Data.monster(m_id)))
	var melee: Array = pool.filter(func(m_id): return not shooter(Data.monster(m_id)) or m_id in ["veteran", "bugbear", "knight"])
	var wall_mids := _enc(st, l, rng, shooters, 2, "horde", 8)
	var order_sides: Array = [side, _turn(side, 1), _turn(side, -1), _turn(side, 2)]
	# Spread along each side (every other slit first), the side facing the way in first.
	var wall_posts: Array = []
	for s in order_sides:
		var arr: Array = posts[s]
		var spread: Array = []
		for k in range(1, arr.size(), 2):
			spread.append(arr[k])
		for k in range(0, arr.size(), 2):
			spread.append(arr[k])
		posts[s] = spread
	for k in 12:
		for s in order_sides:
			var arr2: Array = posts[s]
			if k < arr2.size():
				wall_posts.append(arr2[k])
	var used_posts := {}
	var wi := 0
	for wm in wall_mids:
		while wi < wall_posts.size() and used_posts.has(wall_posts[wi]):
			wi += 1
		if wi >= wall_posts.size():
			break
		used_posts[wall_posts[wi]] = true
		_put_foes(g, p, [wm], wall_posts[wi], "%s:walls" % str(l.key), {"ducks": true}, [wall_posts[wi]])
	# Armory chat 29 (poll: monsters crew siege engines): from danger 4, half the time, a ballista stands in the yard behind
	# the gate, and the gate guards beside it crew it.
	var bal_q: Vector2i = gate_out + inward * 4
	var brng := RandomNumberGenerator.new()
	brng.seed = hash([str(l.key), "siege_ballista"])
	if int(l.danger) >= 4 and brng.randf() < 0.5 and g._at(bal_q) == FLOOR:
		p.objects.append(MapObjects.SIEGE.lair_ballista(bal_q))
		bal_q += inward
	_put_foes(g, p, _enc(st, l, rng, melee, 1, "balanced", 4), bal_q, "%s:gate" % str(l.key), {}, [], "", 4)
	for r in yard_rects:
		_put_foes(g, p, _enc(st, l, rng, pool, 0, "auto", 3), r.get_center(), "%s:yard" % str(l.key), {}, _room_cells(g, r.grow(-1)), "", 5)
	var hall_c: Vector2i = keep_face + inward * 3
	_put_foes(g, p, _enc(st, l, rng, pool, 2, "boss", 4), hall_c, "%s:keep" % str(l.key), {}, [], str(l.boss), 5)
	var kmids := _enc(st, l, rng, shooters, 0, "horde", 3)
	for i in mini(kmids.size(), keep_posts.size()):
		_put_foes(g, p, [kmids[i]], keep_posts[i], "%s:keep" % str(l.key), {"ducks": true}, [keep_posts[i]])
	var lvl := int(l.danger)
	_chest(g, p, tre.get_center(), hoard(rng, lvl, 1.0, true), true, 16)
	for r in yard_rects:
		_chest(g, p, r.get_center(), MapObjects.roll_loot(rng, lvl, true))
	p.gate = gate_out

static func _turn(side: String, k: int) -> String:
	var ring := ["north", "east", "south", "west"]
	return ring[posmod(ring.find(side) + k, 4)]

# ---------------------------------------------------------------- caves: nests, hollows, dragons' lairs

static func _cave_lair(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var cave_g := MapGenerator.BIOME_THEMES.find("cave")
	var gr := MapGenerator.G_BIOME + maxi(0, cave_g)
	var sub := MapGenerator.new()
	sub.s = {"obstacles": 0.5 if str(l.kind) != "dragon" else 0.4, "difficult": 0.06, "water": 0.0, "pits": 0.0, "cover": 0.0}
	sub.w = N - 4
	sub.h = N - 4
	sub.cells = PackedByteArray()
	sub.cells.resize(sub.w * sub.h)
	sub.ground = PackedByteArray()
	sub.ground.resize(sub.w * sub.h)
	sub.rng.seed = g.rng.seed + 7
	sub._cave()
	for y in sub.h:
		for x in sub.w:
			var q := Vector2i(x + 2, y + 2)
			g._put(q, sub.cells[y * sub.w + x])
			g.gset(q, gr)
	var gt := _gate(str(l.side), N)
	var inside := _dig_in(g, str(l.side), 2, gr)
	var dist := _bfs(g, p, gt[0])
	# The deepest place: the boss's chamber (a dragon's is wide and round).
	var deep: Vector2i = inside
	for q in dist:
		if int(dist[q]) > int(dist.get(deep, 0)):
			deep = q
	if str(l.kind) == "dragon":
		var rad := 6.5
		var c := Vector2i(clampi(deep.x, 9, N - 10), clampi(deep.y, 9, N - 10))
		for y in range(c.y - 7, c.y + 8):
			for x in range(c.x - 7, c.x + 8):
				var q := Vector2i(x, y)
				if Vector2(q - c).length() <= rad:
					g._put(q, FLOOR)
					g.gset(q, gr)
		_corridor(g, c, deep, gr, false, rng)
		deep = c
		dist = _bfs(g, p, gt[0])
	var maxd := 1
	for q in dist:
		maxd = maxi(maxd, int(dist[q]))
	var cells_at := func(frac: float) -> Vector2i:
		var best := inside
		var bd := INF
		for q in dist:
			var d := absf(float(dist[q]) / maxd - frac) + rng.randf() * 0.02
			if d < bd and g._at(q) == FLOOR:
				bd = d
				best = q
		return best
	# Dressing by who lives here.
	var lvl := int(l.danger)
	var floor_cells: Array = dist.keys().filter(func(q): return g._at(q) == FLOOR and int(dist[q]) > 4)
	match str(l.kind):
		"spider_nest":
			for q in floor_cells:
				if g._near(q, WALL, 1) and rng.randf() < 0.22:
					g._put(q, DIFFICULT)
					g.prop("web", q.x, q.y)
				elif rng.randf() < 0.02:
					g.prop("bones", q.x, q.y)
			for k in 4:
				var e: Vector2i = cells_at.call(0.6 + 0.1 * k)
				g.prop("eggs", e.x, e.y)
		"hollow":
			for q in floor_cells:
				if rng.randf() < (0.08 if str(l.theme) == "myconid" else 0.03) and g._near(q, WALL, 1):
					g._put(q, DIFFICULT)
					g.prop("mushroom", q.x, q.y)
			if str(l.theme) in ["duergar", "gnome"]:
				var f: Vector2i = cells_at.call(0.5)
				g.prop("camp_forge" if str(l.theme) == "duergar" else "ore_vein", f.x, f.y)
				g._put(f, WALL)
			if str(l.theme) == "drow":
				for q in floor_cells:
					if g._near(q, WALL, 1) and rng.randf() < 0.06:
						g._put(q, DIFFICULT)
						g.prop("web", q.x, q.y)
		"dragon":
			for y in range(deep.y - 5, deep.y + 6):
				for x in range(deep.x - 5, deep.x + 6):
					var q := Vector2i(x, y)
					if g._at(q) == FLOOR and Vector2(q - deep).length() <= 4.5 and Vector2(q - deep).length() >= 2.0 and rng.randf() < 0.18:
						g.prop("hoard", q.x, q.y)
			for q in floor_cells:
				if rng.randf() < 0.015:
					g.prop("bones", q.x, q.y)
	g.label(str(l.name), float(gt[0].x) + 0.5 + gt[1].x * 3, float(gt[0].y) + 0.5 + gt[1].y * 3 - (1.5 if gt[1].y == 0 else 0.0), "place", "")
	# The garrison.
	var key := str(l.key)
	match str(l.kind):
		"dragon":
			var dmid := _dragon_id(str(l.theme), lvl)
			_put_foes(g, p, [dmid], deep, "%s:boss" % key, {}, [], str(l.boss), 5)
			if lvl < 10:
				_put_foes(g, p, _enc(st, l, rng, POOLS.kobolds, 0, "horde", 6), cells_at.call(0.35), "%s:servants" % key)
			else:
				_put_foes(g, p, _enc(st, l, rng, POOLS.thralls, 1, "balanced", 3), cells_at.call(0.4), "%s:servants" % key)
		_:
			var pool: Array = POOLS.get(str(l.theme), POOLS.spiders)
			for k in 3:
				_put_foes(g, p, _enc(st, l, rng, pool, k % 2, "auto", 4), cells_at.call(0.3 + 0.2 * k), "%s:g%d" % [key, k])
			_put_foes(g, p, _enc(st, l, rng, pool, 2, "boss", 5), deep, "%s:boss" % key, {}, [], str(l.boss), 6)
	_chest(g, p, deep + Vector2i(1, 1), hoard(rng, lvl, 1.0, false), true, 14)
	_chest(g, p, cells_at.call(0.55), MapObjects.roll_loot(rng, lvl, true))

## The dragon for colour `color` at danger lvl: a wyrmling, a young or an adult dragon (whichever there is).
static func _dragon_id(color: String, lvl: int) -> String:
	var tries: Array = ["%s_dragon_wyrmling" % color]
	if lvl >= 12:
		tries = ["adult_%s_dragon" % color, "young_%s_dragon" % color, "%s_dragon_wyrmling" % color]
	elif lvl >= 7:
		tries = ["young_%s_dragon" % color, "%s_dragon_wyrmling" % color]
	for t in tries:
		if not Data.monster(t).is_empty():
			return t
	return "red_dragon_wyrmling"

# ---------------------------------------------------------------- open ground: camps, an aerie, a wreck

static func _war_camp(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var gnoll := str(l.kind) == "gnoll_camp"
	var c := Vector2i(N / 2, N / 2)
	var rad := float(N) / 2.0 - 3.0
	var n_gates := 2 if gnoll else 3
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	StructureBuilder.shuffle(dirs, rng)
	var gt := _gate(str(l.side), N)
	dirs.erase(gt[1] * -1)
	dirs.push_front(gt[1] * -1)
	var gate_dirs: Array = dirs.slice(0, n_gates)
	for y in N:
		for x in N:
			var q := Vector2i(x, y)
			var d := Vector2(q - c).length()
			if d > rad + 1.5:
				continue
			g._put(q, FLOOR)
			g.gset(q, MapGenerator.G_DIRT)
			if d >= rad - 0.5 and d <= rad + 0.5:
				var gap := false
				for gd in gate_dirs:
					var v: Vector2i = q - c
					if (gd.x != 0 and signi(v.x) == gd.x and absi(v.y) <= 1) or (gd.y != 0 and signi(v.y) == gd.y and absi(v.x) <= 1):
						gap = true
				if gap:
					continue
				if gnoll:
					# A fence of bones and stakes: rough to cross, but no wall.
					g._put(q, DIFFICULT)
					if (q.x + q.y) % 2 == 0:
						g.prop("bones", q.x, q.y)
				else:
					g._put(q, WALL)
	if not gnoll:
		for gd in gate_dirs:
			for s in [-2, 2]:
				var post: Vector2i = c + gd * int(rad) + Vector2i(gd.y, gd.x) * s
				if g._in(post):
					g._put(post, WALL)
					g.prop("gatepost", post.x, post.y)
	g._put(c, DIFFICULT)
	g.prop("fire", c.x, c.y)
	# Tents in two rings, the first the chief's (with the hoard by it).
	var a0 := rng.randf() * TAU
	var hoard_at := c + Vector2i(2, 2)
	var tents: Array = []
	var rings: Array = [[rad * 0.35, 5], [rad * 0.68, 9]] if not gnoll else [[rad * 0.5, 5]]
	for ri in rings.size():
		for i in int(rings[ri][1]):
			var ang := a0 + TAU * i / float(rings[ri][1]) + ri * 0.3
			var sz := 3 if ri == 0 and i == 0 else 2
			var tp := c + Vector2i(roundi(cos(ang) * float(rings[ri][0])), roundi(sin(ang) * float(rings[ri][0]))) - Vector2i(1, 1)
			var ok := true
			for x in sz:
				for y in sz:
					var q := tp + Vector2i(x, y)
					if not g._in(q) or g._at(q) != FLOOR or maxi(absi(q.x - c.x), absi(q.y - c.y)) < 2:
						ok = false
			if not ok:
				continue
			_fill(g, Rect2i(tp, Vector2i(sz, sz)), WALL)
			g.prop("tent", tp.x, tp.y, sz, sz)
			tents.append(Rect2i(tp, Vector2i(sz, sz)))
			if ri == 0 and i == 0:
				var toward := (Vector2(c) - Vector2(tp) - Vector2(sz, sz) * 0.5).normalized()
				hoard_at = Vector2i((Vector2(tp) + Vector2(sz, sz) * 0.5 + toward * (sz * 0.5 + 0.8)).floor())
	for k in 6:
		var q := c + Vector2i(rng.randi_range(-int(rad) + 2, int(rad) - 2), rng.randi_range(-int(rad) + 2, int(rad) - 2))
		if g._in(q) and g._at(q) == FLOOR and Vector2(q - c).length() > 2.5:
			g.prop(["bedroll", "trophy", "bones", "rack"][rng.randi() % 4], q.x, q.y)
	var bq := c + Vector2i(0, -2)
	if g._at(bq) == FLOOR:
		g._put(bq, WALL)
		g.prop("banner", bq.x, bq.y)
	g.label(str(l.name), float(c.x) + 0.5, float(c.y) - rad - 0.5, "place", "")
	var pool: Array = POOLS.gnolls if gnoll else POOLS.get(str(l.theme), POOLS.orcs)
	var key := str(l.key)
	# (A camp near home, danger 2 or less, is a hard fight rather than a deadly one: a first set piece to take on.)
	var mids := _enc(st, l, rng, pool, 2 if int(l.danger) <= 2 else 3, "boss", 9 if gnoll else 12)
	var inside: Array = []
	for y in N:
		for x in N:
			var q := Vector2i(x, y)
			if _open(g._at(q)) and Vector2(q - c).length() <= rad - 1.0:
				inside.append(q)
	_put_foes(g, p, mids.slice(0, 1), c + Vector2i(1, 1), "%s:camp" % key, {}, inside, str(l.boss), 3)
	# The rest about the camp: by the gates, the tents and the fire.
	var anchors: Array = []
	for gd in gate_dirs:
		anchors.append(c + gd * (int(rad) - 2))
	for tr in tents:
		anchors.append(tr.get_center())
	StructureBuilder.shuffle(anchors, rng)
	var rest: Array = mids.slice(1)
	for i in rest.size():
		var an: Vector2i = anchors[i % anchors.size()] if not anchors.is_empty() else c
		_put_foes(g, p, [rest[i]], an, "%s:camp" % key, {}, inside.filter(func(q): return Vector2(q - an).length() <= 4.0))
	p.grade = reach_share(mids)
	_chest(g, p, hoard_at, hoard(rng, int(l.danger), p.grade, false), true, 13)

static func _aerie(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var c := Vector2i(N / 2, N / 2)
	var rock := MapGenerator.BIOME_THEMES.find("badlands")
	var gr := MapGenerator.G_BIOME + maxi(0, rock)
	# A crag: broken rock all round a stony top, a few ways up between the boulders.
	for y in N:
		for x in N:
			var q := Vector2i(x, y)
			var d := Vector2(q - c).length() + (sin(atan2(q.y - c.y, q.x - c.x) * 5.0) * 1.2)
			if d <= 7.5:
				g._put(q, FLOOR)
				g.gset(q, gr)
			elif d <= 8.6 and rng.randf() < 0.75:
				g._put(q, WALL)
				g.gset(q, gr)
				g.prop("stone", q.x, q.y)
			elif d <= 9.5:
				g._put(q, FLOOR)
				g.gset(q, gr)
	var nests: Array = []
	for k in 4:
		var ang := TAU * k / 4.0 + rng.randf() * 0.6
		var q := c + Vector2i(roundi(cos(ang) * 4.0), roundi(sin(ang) * 4.0))
		if g._at(q) == FLOOR:
			g._put(q, DIFFICULT)
			g.prop("nest", q.x, q.y)
			nests.append(q)
	g._put(c, DIFFICULT)
	g.prop("nest", c.x, c.y)
	for k in 5:
		var q := c + Vector2i(rng.randi_range(-6, 6), rng.randi_range(-6, 6))
		if g._at(q) == FLOOR:
			g.prop("bones", q.x, q.y)
	g.label(str(l.name), float(c.x) + 0.5, float(c.y) - 10.0, "place", "")
	var mids := _enc(st, l, rng, POOLS.fliers, 3, "boss", 6)
	_put_foes(g, p, mids, c, "%s:camp" % str(l.key), {}, [], str(l.boss), 7)
	p.grade = reach_share(mids)
	_chest(g, p, c + Vector2i(1, 0), hoard(rng, int(l.danger), p.grade, false), false)

static func _giant_camp(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var c := Vector2i(N / 2, N / 2)
	for y in range(2, N - 2):
		for x in range(2, N - 2):
			var q := Vector2i(x, y)
			if Vector2(q - c).length() <= 8.0:
				g._put(q, FLOOR)
				g.gset(q, MapGenerator.G_DIRT)
	_fill(g, Rect2i(c - Vector2i(1, 1), Vector2i(2, 2)), DIFFICULT)
	g.prop("fire", c.x - 1, c.y - 1, 2, 2)
	var tent := Rect2i(c + Vector2i(3, -6), Vector2i(4, 4))
	_fill(g, tent, WALL)
	g.prop("tent", tent.position.x, tent.position.y, 4, 4)
	for k in 7:
		var ang := TAU * k / 7.0 + rng.randf() * 0.4
		var q := c + Vector2i(roundi(cos(ang) * 6.5), roundi(sin(ang) * 6.5))
		if g._at(q) == FLOOR and not tent.grow(1).has_point(q):
			g._put(q, WALL)
			g.prop("stone", q.x, q.y)
	for k in 6:
		var q := c + Vector2i(rng.randi_range(-6, 6), rng.randi_range(-6, 6))
		if g._at(q) == FLOOR and Vector2(q - c).length() > 2.5:
			g.prop("bones", q.x, q.y)
	g.label(str(l.name), float(c.x) + 0.5, float(c.y) - 9.0, "place", "")
	var mids := _enc(st, l, rng, POOLS.giants, 3, "boss", 5)
	_put_foes(g, p, mids, c + Vector2i(0, 3), "%s:camp" % str(l.key), {}, [], str(l.boss), 7)
	p.grade = reach_share(mids)
	_chest(g, p, tent.position + Vector2i(-1, 2), hoard(rng, int(l.danger), p.grade, false), true, 14)

static func _wreck(g, p: Dictionary, st: Dictionary, l: Dictionary, rng: RandomNumberGenerator) -> void:
	var N: int = g.w
	var c := Vector2i(N / 2, N / 2)
	var horiz := rng.randf() < 0.5
	# Open water all round (deep away from the hull), then the hull: a timber shell with the deck inside,
	# broken open in two places.
	for y in N:
		for x in N:
			var q := Vector2i(x, y)
			var v := Vector2(q - c)
			if horiz:
				v = Vector2(v.x / 7.5, v.y / 3.2)
			else:
				v = Vector2(v.x / 3.2, v.y / 7.5)
			var e := v.length()
			if e <= 1.0:
				g._put(q, FLOOR)
				g.gset(q, MapGenerator.G_PLANK)
			elif e <= 1.35:
				g._put(q, WALL)
				g.gset(q, MapGenerator.G_PLANK)
			elif Vector2(q - c).length() <= 9.5:
				g._put(q, WATER)
				g.gset(q, MapGenerator.G_DEEP if Vector2(q - c).length() > 6.5 else MapGenerator.G_NONE)
	var along := Vector2i(1, 0) if horiz else Vector2i(0, 1)
	var side_v := Vector2i(along.y, along.x)
	for s in [-1, 1]:
		var br: Vector2i = c + along * (3 * s) + side_v * (4 * s)
		for k in range(-2, 3):
			var q: Vector2i = br + along * k
			for k2 in range(-1, 2):
				var q2: Vector2i = q + side_v * k2
				if g._in(q2) and g._at(q2) == WALL:
					g._put(q2, WATER)
					g.gset(q2, MapGenerator.G_NONE)
	g.prop("rubble", c.x - along.x * 4, c.y - along.y * 4)
	g.label(str(l.name), float(c.x) + 0.5, float(c.y) - 9.5, "place", "")
	var mids := _enc(st, l, rng, POOLS.sea, 3, "boss", 6)
	_put_foes(g, p, mids, c + side_v * 5, "%s:camp" % str(l.key), {}, [], str(l.boss), 9)
	p.grade = reach_share(mids, true)
	_chest(g, p, c + along * 2, hoard(rng, int(l.danger), p.grade, false), true, 14)

# ================================================================ painting it into chunks

## Lay lair `l`'s ground over chunk generator `g` (chunk ck, already built from its terrain). Returns the
## chunk-local objects the lair puts there (map-file form) and the cells nothing else may use.
static func paint(g, st: Dictionary, l: Dictionary, ck: Vector2i) -> Dictionary:
	var p := plan(st, l)
	var N: int = p.n
	var off: Vector2i = (ck - Vector2i(l.ck)) * CHUNK   # this chunk's corner in the plan
	var changed := {}
	for y in CHUNK:
		for x in CHUNK:
			var li := (off.y + y) * N + off.x + x
			var v: int = p.cells[li]
			if v != KEEP:
				g.cells[y * CHUNK + x] = v
				changed[Vector2i(x, y)] = true
				var gv: int = p.ground[li]
				g.ground[y * CHUNK + x] = gv if gv != KEEP else MapGenerator.G_NONE
	g.props = g.props.filter(func(pr):
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				if changed.has(Vector2i(int(pr.x) + dx, int(pr.y) + dy)):
					return false
		return true)
	var r := Rect2i(off, Vector2i(CHUNK, CHUNK))
	for pr in p.props:
		var q := Vector2i(int(pr.x), int(pr.y))
		if r.has_point(q):
			var np: Dictionary = pr.duplicate()
			np.x = q.x - off.x
			np.y = q.y - off.y
			g.props.append(np)
	for lb in p.labels:
		if r.has_point(Vector2i(floori(float(lb.x)), floori(float(lb.y)))):
			var nl: Dictionary = lb.duplicate()
			nl.x = float(lb.x) - off.x
			nl.y = float(lb.y) - off.y
			g.labels.append(nl)
	var objs: Array = []
	for o in p.objects:
		var q := Vector2i(int(o.x), int(o.y))
		if r.has_point(q):
			var no: Dictionary = o.duplicate(true)
			no.x = q.x - off.x
			no.y = q.y - off.y
			objs.append(no)
	var keep := {}
	for q in p.keep:
		if r.has_point(q):
			keep[q - off] = true
	for q in p.doors:
		if r.has_point(q):
			keep[q - off] = true
	return {"objects": objs, "keep": keep, "changed": changed}

## The monsters and treasure of lair `l` that stand in chunk `key` (chunk-local cells), for MapStream.chunk_group:
## once per chunk ever (state.stream.lairs), not again after the lair is cleared.
static func group(st: Dictionary, l: Dictionary, key: Vector2i) -> Dictionary:
	var out := {"rolled": true, "foes": [], "chests": []}
	var rec := record(st, str(l.key))
	var ckey := "%d,%d" % [key.x, key.y]
	if ckey in rec.chunks or bool(rec.cleared):
		return out
	rec.chunks.append(ckey)
	var p := plan(st, l)
	var off: Vector2i = (key - Vector2i(l.ck)) * CHUNK
	var r := Rect2i(off, Vector2i(CHUNK, CHUNK))
	for f in p.foes:
		if r.has_point(f.pos):
			var nf: Dictionary = f.duplicate()
			nf.pos = f.pos - off
			nf.lair = str(l.key)
			out.foes.append(nf)
	for c in p.chests:
		if r.has_point(c.pos):
			var nc: Dictionary = c.duplicate(true)
			nc.pos = c.pos - off
			out.chests.append(nc)
	return out

## World rects (cells) of the enclosed lairs touching world rect `wr`.
static func walled_rects(st: Dictionary, wr: Rect2i) -> Array:
	var out: Array = []
	if not bool(st.get("adv", false)):
		return out
	var c0 := Adventure._region_of(Adventure._chunk_of(Vector2(wr.position)))
	var c1 := Adventure._region_of(Adventure._chunk_of(Vector2(wr.end)))
	for ry in range(c0.y, c1.y + 1):
		for rx in range(c0.x, c1.x + 1):
			var l := in_region(st, Vector2i(rx, ry))
			if not l.is_empty() and not bool(KINDS[str(l.kind)].open) and Rect2i(l.rect).intersects(wr):
				out.append(l.rect)
	return out

# ================================================================ in play: seen, cleared

## Host, after every request: lairs the party comes upon (announced once) and lairs whose boss has fallen (cleared
## for good). Returns log lines.
static func tick(eng: EngineBase) -> Array:
	var out: Array = []
	var s: Dictionary = eng.s
	if not Adventure.on(s):
		return out
	var st: Dictionary = s.stream
	var ox := int(st.ox)
	var oy := int(st.oy)
	var party: Array = eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "party" and c.get("pos", null) is Vector2i and str(c.get("kind", "")) == "pc")
	if party.is_empty():
		return out
	var mid := Vector2(party[0].pos + Vector2i(ox, oy))
	for l in near(st, mid, 1):
		var rec := record(st, str(l.key))
		if bool(rec.seen):
			continue
		var rr: Rect2i = l.rect
		for c in party:
			var wp: Vector2i = c.pos + Vector2i(ox, oy)
			if rr.grow(10).has_point(wp):
				rec.seen = true
				out.append("[color=#ffd166]🏰 You come upon [b]%s[/b]: %s[/color]" % [str(l.name), blurb(st, l)])
				break
	for c in eng.all_combatants():
		var key := str(c.get("lair_boss", ""))
		if key == "" or cleared(st, key):
			continue
		if c.get("dead", false) or int(c.get("hp", 0)) <= 0 or not eng.alive(c):
			var rec2 := record(st, key)
			rec2.cleared = true
			var l2 := by_key(st, key)
			out.append("[color=#ffd166]🏰 [b]%s[/b] has fallen: %s is cleared. Its treasure is yours for the taking.[/color]" % [eng.nm(c), str(l2.get("name", "the lair"))])
	return out

## What the party (or a rumour) knows of lair `l` in a sentence.
static func blurb(st: Dictionary, l: Dictionary) -> String:
	var d: Dictionary = KINDS[str(l.kind)]
	var txt := ""
	match str(l.kind):
		"fortress": txt = "a walled keep, bowmen behind every arrow slit. You won't win this one from a distance: storm the gate, and the treasury in the keep is worth a king's ransom."
		"catacomb": txt = "narrow halls barely wide enough for one, riddled with traps, and something ancient in the tomb at the bottom. The richest hoards are buried with the dead."
		"dungeon": txt = "old halls and rooms beneath the earth, close and dark. Whoever holds them guards a real hoard."
		"spider_nest": txt = "caves choked with webs. What the spiders drag in, they keep."
		"hollow": txt = "a cave into the world below, and those who hold it don't want visitors. They've gathered riches down there."
		"dragon": txt = "the cave of a %s dragon, and its hoard." % str(l.theme)
		"wreck": txt = "a ship broken on the rocks, its hold still full. You'll have to swim, and something guards it."
		_: txt = "%s out in the open." % str(d.name).to_lower()
	if bool(d.open):
		var g := float(plan(st, l).get("grade", 1.0))
		if g < 0.4:
			txt += " Its guards can't hurt anyone who stays out of reach, so it won't be guarding much."
		elif g < 0.75:
			txt += " Some of its guards can fight back at range."
		else:
			txt += " They can fight back at range, or close the gap fast: there's real treasure."
	return txt

# ================================================================ rumours, quests, the world map

## Lairs not yet cleared near world point wp, nearest first (within `rad` regions).
static func open_near(st: Dictionary, wp: Vector2, rad := 4) -> Array:
	var ls: Array = near(st, wp, rad).filter(func(l): return not cleared(st, str(l.key)))
	ls.sort_custom(func(a, b): return Vector2(Rect2i(a.rect).get_center()).distance_to(wp) < Vector2(Rect2i(b.rect).get_center()).distance_to(wp))
	return ls

## What the innkeeper of town `t` has heard about lairs nearby (BBCode-free text), or "".
static func rumour(st: Dictionary, t: Vector2i, n := 2) -> String:
	var c := Quests._town_center(t)
	var ls := open_near(st, c, 4 if n <= 2 else 5).slice(0, n)
	if ls.is_empty():
		return ""
	var lines: PackedStringArray = []
	for l in ls:
		var d := Vector2(Rect2i(l.rect).get_center()) - c
		var b := blurb(st, l)
		lines.append("\"%s, about %s ft %s of here%s. %s\"" % [str(l.name), Inventory._thousands(int(round(d.length() * 5.0 / 50.0)) * 50), Quests.compass(d),
			Adventure.in_region(st, Vector2(Rect2i(l.rect).get_center())), b.substr(0, 1).to_upper() + b.substr(1)])
	return "\n\n".join(lines)

## A lair worth a bounty-board notice near town t: the nearest grand lair within reach, else the nearest one.
static func quest_lair(st: Dictionary, t: Vector2i, taken: Array) -> Dictionary:
	var c := Quests._town_center(t)
	var ls: Array = open_near(st, c, 3).filter(func(l): return not str(l.key) in taken)
	for l in ls:
		if bool(KINDS[str(l.kind)].grand):
			return l
	return ls[0] if not ls.is_empty() else {}

## Lairs the party has seen (on the atlas or announced): [{"name", "kind", "x", "y", "cleared"}].
static func atlas_lairs(st: Dictionary) -> Array:
	var out: Array = []
	var recs = st.get("lairs", {})
	if not recs is Dictionary:
		return out
	for key in recs:
		var rec: Dictionary = recs[key]
		if not bool(rec.get("seen", false)):
			continue
		var l := by_key(st, str(key))
		if l.is_empty():
			continue
		var c := Rect2i(l.rect).get_center()
		out.append({"name": str(l.name), "kind": str(l.kind), "x": c.x, "y": c.y, "cleared": bool(rec.get("cleared", false))})
	return out
