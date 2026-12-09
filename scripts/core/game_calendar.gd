class_name GameCalendar
extends RefCounted

const FOOD := preload("res://scripts/core/survival.gd")   # food and water (PHB p.185): on in Adventure mode, a DM switch
## The calendar: the day and time in the game world, and the timed challenges that come with it.
##
## Time is the table's clock (state.clock, in 6-second rounds), which fight rounds, rests and waiting move on.
## Outside fights, walking costs time by the rules (30 ft at speed 30 = one round); the party walks side by
## side, so the clock follows the party member who has walked furthest since time last passed some other way.
## A run begins on day 1 at 08:00; state.cal.offset turns the clock into time since midnight of day 1.
##
## Seasons last `season_days` days (12 by default): Spring, Summer, Autumn, Winter, then a new year.
## The time of day sets the light when cal.light is on (Adventure maps): daylight 07:00-18:00, dim at dawn
## (05:00) and dusk (18:00), darkness from 20:00.
##
## Timed challenges (cal.events, on in Adventure mode, a DM switch in any game), in the spirit of a survival
## game's hound attacks and seasonal bosses:
##   raids  - every `raid_every` days (3) give or take one, at any hour: a hard fight for the party's level
##            from a band that fits the land the party is in (wolves in a forest, the dead in a graveyard,
##            things from below in the Underdark...). A warning comes RAID_WARN (2 hours) before.
##   bosses - on the last day of every season at 20:00: a deadly fight around one great creature that fits the
##            land and (more likely) the season, a dragon of the land's colour among them (wyrmling, young or
##            adult by level). The warning comes at 08:00 that day. Beating a boss leaves a hoard.
## What comes is chosen when the warning is given (the warning names it in its own way), and built for the
## party when it arrives. An event due during a fight waits for the fight to end; one due during a rest or a
## wait cuts it short (see due_within). The schedule and the next band stay on the host's machine until the
## warning (for_players).
##
## state.cal = {"offset", "events", "light", "raid_every", "season_days", "next_raid", "next_boss",
##   "raid" / "boss" (the warned event: {"theme", "name", "warned"}), "active" ([{kind, name, ids, boss}]),
##   "history" ([{at, kind, name, result}]), "walk" ({cid: rounds}), "walk_done", "walk_at", "lit", "seq", "seed",
##   "food" (food and water are tracked: FOOD), "fed_day" (the last day whose end FOOD has dealt with)}.

const MINUTE := 10
const HOUR := 600
const DAY := 14400
const START_HOUR := 8
const SEASONS := ["Spring", "Summer", "Autumn", "Winter"]
const SEASON_ICONS := ["🌱", "☀️", "🍂", "❄️"]
const SEASON_DAYS := 12
const RAID_EVERY := 3
const RAID_WARN := 2 * HOUR
const BOSS_HOUR := 20
const BOSS_WARN := 12 * HOUR
const HISTORY_MAX := 40
## [from hour, id, name, light, icon]
const PHASES := [[0, "night", "Night", "dark", "🌙"], [5, "dawn", "Dawn", "dim", "🌅"], [7, "day", "Day", "daylight", "☀️"],
	[18, "dusk", "Dusk", "dim", "🌇"], [20, "night", "Night", "dark", "🌙"]]
const PHASE_LINES := {"dawn": "🌅 Dawn: a grey light creeps over the land (dim light).", "day": "☀️ The sun is up: full daylight.",
	"dusk": "🌇 Dusk: the light is failing (dim light).", "night": "🌙 Night falls: darkness, save for what your lights show."}

## Raiding bands: who they are, the lands they raid (EncounterBuilder habitats), and how they announce themselves.
const RAIDS := [
	{"id": "wolves", "name": "Wolf pack", "mids": ["wolf", "dire_wolf", "worg"], "lands": ["forest", "arctic", "mountain", "graveyard"],
		"warn": "🐺 Howls rise in the distance, answered from another direction, then another. A pack has your scent.",
		"arrive": "🐺 The pack bursts from cover, circling for the weakest!"},
	{"id": "sahuagin", "name": "Sahuagin raiders", "mids": ["sahuagin", "giant_crab"], "lands": ["coast", "ocean", "lake"],
		"warn": "🔱 A conch horn sounds from the water, long and low. Fins cut the surf, then vanish.",
		"arrive": "🔱 Sahuagin surge up out of the water, spears raised!"},
	{"id": "goblins", "name": "Goblin raiders", "mids": ["goblin", "hobgoblin", "bugbear", "worg"], "lands": ["forest", "cave", "mountain", "dungeon"],
		"warn": "🥁 War drums beat somewhere out of sight, then fall silent. Goblins are on the move.",
		"arrive": "🥁 Goblins pour in, shrieking for blood and loot!"},
	{"id": "orcs", "name": "Orc war band", "mids": ["orc", "ogre"], "lands": ["forest", "mountain", "arctic", "badlands"],
		"warn": "🔥 Smoke climbs on the horizon: an orc war band is burning its way toward you.",
		"arrive": "🔥 The orcs charge, howling the name of their god!"},
	{"id": "gnolls", "name": "Gnoll hunting party", "mids": ["gnoll", "giant_hyena"], "lands": ["forest", "mountain", "badlands"],
		"warn": "High, cackling laughter carries on the wind. Gnolls are hunting, and they've found a trail.",
		"arrive": "The gnolls lope in, cackling!"},
	{"id": "bandits", "name": "Bandits", "mids": ["bandit", "thug", "scout", "bandit_captain", "berserker", "veteran"], "lands": ["forest", "mountain", "town", "coast", "badlands"],
		"warn": "You've been followed for a while now: figures keep pace with you, just out of bowshot.",
		"arrive": "Bandits close in from every side: \"Your coin or your lives!\""},
	{"id": "dead", "name": "The restless dead", "mids": ["skeleton", "zombie", "ghoul", "ghast", "ogre_zombie", "wight", "specter", "wraith"],
		"lands": ["graveyard", "swamp", "dungeon"],
		"warn": "💀 A chill settles over the land and the birds go quiet. The dead are walking.",
		"arrive": "💀 The dead lurch out of the gloom!"},
	{"id": "spiders", "name": "Spider swarm", "mids": ["giant_wolf_spider", "giant_spider", "phase_spider"], "lands": ["forest", "cave", "underdark"],
		"warn": "🕷 Fresh webs glisten all around, and something skitters just out of sight.",
		"arrive": "🕷 Spiders drop from above and scuttle out of the dark!"},
	{"id": "lizards", "name": "Lizardfolk hunters", "mids": ["lizardfolk", "crocodile", "giant_frog", "giant_toad"], "lands": ["swamp", "lake"],
		"warn": "The reeds rustle with no wind, and a low clicking passes from bank to bank.",
		"arrive": "Lizardfolk rise from the water, spears ready!"},
	{"id": "kobolds", "name": "Kobold ambush", "mids": ["kobold"], "lands": ["cave", "mountain", "dungeon"],
		"warn": "Little scratched warnings and tripwires mark the way: kobolds, and plenty of them.",
		"arrive": "Kobolds swarm out of every crack, yapping!"},
	{"id": "skies", "name": "Terror from the sky", "mids": ["harpy", "hippogriff", "griffon", "manticore", "wyvern"], "lands": ["mountain", "arctic", "badlands"],
		"warn": "🦅 Shrieks echo off the crags, and wide shadows circle overhead.",
		"arrive": "🦅 They dive out of the sky!"},
	{"id": "giants", "name": "Giants' raid", "mids": ["ogre", "hill_giant", "stone_giant", "ettin", "troll"], "lands": ["mountain", "arctic", "forest", "badlands"],
		"warn": "The ground shudders under heavy footfalls, and boulders crash down somewhere close.",
		"arrive": "Giants stride into view, bellowing!"},
	{"id": "deep", "name": "Raiders from below", "mids": ["drow", "duergar", "grick", "carrion_crawler", "giant_spider"], "lands": ["underdark", "cave"],
		"warn": "Whispers in a tongue you don't know echo out of the dark, then stop.",
		"arrive": "Shapes from the deep world strike out of the dark!"},
	{"id": "ice", "name": "Ice hunters", "mids": ["polar_bear", "dire_wolf", "wolf"], "lands": ["arctic"],
		"warn": "❄️ Huge tracks circle your trail in the snow. Something big is stalking you.",
		"arrive": "❄️ The hunters come out of the snow!"},
	{"id": "cult", "name": "Cultists", "mids": ["cultist", "cult_fanatic"], "lands": ["town", "graveyard", "dungeon"],
		"warn": "Hooded figures were watching you in the last place you stopped. They've followed.",
		"arrive": "The cultists close in, chanting!"},
	{"id": "rats", "name": "Wererats", "mids": ["wererat", "giant_rat", "swarm_of_rats"], "lands": ["town", "dungeon"],
		"warn": "🐀 Rats everywhere, more every hour, and they all watch you.",
		"arrive": "🐀 The rats come in a tide, and their masters with them!"},
	{"id": "fiends", "name": "Hellspawn", "mids": ["imp", "quasit", "dretch", "hell_hound"], "lands": ["graveyard", "dungeon"],
		"warn": "Brimstone on the air: something has been called up from below and sent after you.",
		"arrive": "Fiends burst out of a sulphurous rift!"},
]

## Dragons by colour: the lands they rule, the season they're likeliest in, their breath in a warning, minions.
const DRAGONS := {
	"white": {"lands": ["arctic"], "season": 3, "air": "bitterly cold", "minions": ["kobold"]},
	"black": {"lands": ["swamp", "cave"], "season": 2, "air": "sour and acrid", "minions": ["lizardfolk", "kobold"]},
	"green": {"lands": ["forest"], "season": 0, "air": "sickly sweet, like rot", "minions": ["kobold"]},
	"blue": {"lands": ["mountain", "badlands"], "season": 1, "air": "sharp, like a storm about to break", "minions": ["kobold"]},
	"red": {"lands": ["mountain"], "season": 1, "air": "hot and full of ash", "minions": ["kobold"]},
}
const DRAGON_NAMES := ["Vyrathax", "Kalthrax", "Ysmeriel", "Thaxxis", "Orrimund", "Sarvanth", "Glaurex", "Ixenra", "Morrowfang", "Zhaltis",
	"Cindrel", "Vorgrimm", "Asharra", "Belthuun", "Skarnox"]
## Other season bosses: [monster, lands, seasons (indexes), minions].
const BOSSES := [
	["owlbear", ["forest"], [0], []], ["giant_ape", ["forest", "mountain"], [0], ["ape"]], ["hydra", ["swamp"], [0], []],
	["bulette", ["mountain", "forest", "badlands"], [0], []], ["ankheg", ["forest"], [0], []], ["giant_constrictor_snake", ["swamp", "forest"], [0], []],
	["wyvern", ["mountain"], [1], []], ["chimera", ["mountain", "badlands"], [1], []], ["fire_elemental", ["mountain", "cave"], [1], []],
	["salamander", ["cave", "underdark"], [1], []], ["gorgon", ["mountain", "badlands"], [1], []], ["hell_hound", ["graveyard", "dungeon"], [1], ["hell_hound"]],
	["displacer_beast", ["forest"], [2], []], ["werewolf", ["forest"], [2], ["wolf"]], ["troll", ["swamp", "forest", "mountain", "arctic"], [2], []],
	["green_hag", ["swamp", "forest"], [2], ["twig_blight"]], ["manticore", ["mountain", "badlands"], [2], []], ["minotaur", ["cave", "underdark", "dungeon"], [2], []],
	["hill_giant", ["forest", "mountain"], [2], ["ogre"]], ["bandit_captain", ["forest", "town"], [2], ["bandit", "thug"]],
	["wight", ["graveyard", "arctic"], [3], ["zombie", "skeleton"]], ["wraith", ["graveyard", "swamp"], [3], ["specter"]],
	["vampire_spawn", ["graveyard", "town"], [3], ["swarm_of_rats"]], ["banshee", ["graveyard", "swamp"], [3], []], ["mummy", ["graveyard", "dungeon"], [3], ["skeleton"]],
	["oni", ["mountain", "town"], [3], []], ["stone_giant", ["mountain", "arctic"], [3], []], ["polar_bear", ["arctic"], [3], []],
	["spectator", ["underdark", "cave"], [0, 1, 2, 3], []], ["nothic", ["underdark", "cave"], [0, 1, 2, 3], []],
	["black_pudding", ["underdark", "cave"], [2, 3], []], ["cult_fanatic", ["town", "graveyard"], [3], ["cultist"]],
	["ogre", ["mountain", "forest", "arctic"], [2], ["goblin"]], ["griffon", ["mountain"], [1], []], ["harpy", ["mountain"], [0], ["harpy"]],
]
## How a season boss announces itself (not a dragon).
const BOSS_WARN_LINES := [
	"🌱 The earth groans and the trees sway with no wind. Something huge has woken from its winter sleep: it will come for you at nightfall.",
	"☀️ The air shimmers with heat and every spring has run dry. Something is coming with the dark: at nightfall.",
	"🍂 Every animal has fled, and the woods are silent. Something hunts you now, and it will find you at nightfall.",
	"❄️ Frost creeps over everything though the sun is up, and your breath hangs in the air. At nightfall, it comes.",
]
const BOSS_TITLES := [["Old Mossjaw", "Thornback", "the Wakener", "Greatroot"], ["the Scorcher", "Ashmaw", "Sunbane", "Cinderhide"],
	["the Hunter", "Gutripper", "Old Redclaw", "the Stalker"], ["the Pale", "Frostgrave", "the Long Night", "Hollowcrown"]]

# ================================================================ the calendar record

static func cal_of(s: Dictionary) -> Dictionary:
	var c = s.get("cal", null)
	return c if c is Dictionary else {}

## The calendar record, made the first time it's needed (server). Adventure maps have events and the
## day-night light on; other games start with both off (DM switches).
static func ensure(s: Dictionary) -> Dictionary:
	if not s.get("cal", null) is Dictionary:
		s.cal = fresh(s, Adventure.on(s))
	return s.cal

## A new calendar: the run begins now, at 08:00 on day 1.
static func fresh(s: Dictionary, auto: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var cal := {"offset": START_HOUR * HOUR - int(s.get("clock", 0)), "events": auto, "light": auto, "food": auto, "raid_every": RAID_EVERY,
		"season_days": SEASON_DAYS, "history": [], "active": [], "walk": {}, "walk_done": 0, "walk_at": -1, "seq": 0, "seed": rng.randi()}
	schedule(s, cal)
	return cal

## A saved calendar, taking nothing on trust ({} when there's none).
static func clean(c) -> Dictionary:
	if not c is Dictionary or c.is_empty():
		return {}
	var out := {"offset": int(c.get("offset", START_HOUR * HOUR)), "events": bool(c.get("events", false)), "light": bool(c.get("light", false)),
		"raid_every": clampi(int(c.get("raid_every", RAID_EVERY)), 1, 30), "season_days": clampi(int(c.get("season_days", SEASON_DAYS)), 3, 90),
		"walk": {}, "walk_done": 0, "walk_at": -1,
		"food": bool(c.get("food", c.get("events", false)))}   # (saves from before food and water: on where raids were, as in Adventure)
	for k in ["next_raid", "next_boss", "seq", "seed", "fed_day"]:
		if c.has(k):
			out[k] = int(c[k])
	if c.has("lit"):
		out.lit = str(c.lit)
	if c.has("lit_base"):
		out.lit_base = str(c.lit_base)
	for k in ["raid", "boss"]:
		if c.get(k, null) is Dictionary:
			out[k] = (c[k] as Dictionary).duplicate(true)
	var hist: Array = []
	for e in (c.get("history", []) if c.get("history", null) is Array else []):
		if e is Dictionary:
			hist.append({"at": int(e.get("at", 0)), "kind": str(e.get("kind", "raid")), "name": str(e.get("name", "")).substr(0, 120),
				"result": str(e.get("result", "came"))})
	out.history = hist.slice(maxi(0, hist.size() - HISTORY_MAX))
	var act: Array = []
	for a in (c.get("active", []) if c.get("active", null) is Array else []):
		if a is Dictionary and a.get("ids", null) is Array:
			act.append({"kind": str(a.get("kind", "raid")), "name": str(a.get("name", "")), "ids": (a.ids as Array).map(func(x): return str(x)),
				"boss": str(a.get("boss", "")), "level": int(a.get("level", 1))})
	out.active = act
	return out

## Plan the next raid and boss (only those not planned yet).
static func schedule(s: Dictionary, cal: Dictionary) -> void:
	var now := int(s.get("clock", 0))
	if not cal.has("next_boss"):
		cal.next_boss = boss_due(cal, now)
	if not cal.has("next_raid"):
		cal.next_raid = raid_due(cal, now)

static func _rng(cal: Dictionary, salt) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(cal.get("seed", 0)), int(cal.get("seq", 0)), salt])
	return rng

## When the raid after `from` comes (clock rounds): raid_every days, give or take one, at any hour, and never
## within half a day of the season's boss.
static func raid_due(cal: Dictionary, from: int) -> int:
	var rng := _rng(cal, ["raid", from])
	var n := maxi(1, int(cal.get("raid_every", RAID_EVERY)))
	var due := from + rng.randi_range(maxi(1, n - 1) * DAY, (n + 1) * DAY)
	var boss := int(cal.get("next_boss", -1))
	if boss >= 0 and absi(due - boss) < DAY / 2:
		due = boss + DAY / 2
	return due

## When the season's boss comes after `from`: the last day of the season, at BOSS_HOUR.
static func boss_due(cal: Dictionary, from: int) -> int:
	var off := int(cal.get("offset", START_HOUR * HOUR))
	var t := from + off
	var len_d := maxi(1, int(cal.get("season_days", SEASON_DAYS)))
	var k := int(floor(float(t) / float(DAY * len_d)))
	var tb := ((k + 1) * len_d - 1) * DAY + BOSS_HOUR * HOUR
	if tb - BOSS_WARN <= t:
		# Too late in the season to be warned properly: the next one.
		tb += len_d * DAY
	return tb - off

# ================================================================ reading the time

## Rounds since midnight of day 1.
static func abs_time(s: Dictionary) -> int:
	return int(s.get("clock", 0)) + int(cal_of(s).get("offset", START_HOUR * HOUR))

static func day_of(t: int) -> int:
	return int(floor(float(t) / DAY)) + 1

## Day of the run (1 = the first day).
static func day(s: Dictionary) -> int:
	return day_of(abs_time(s))

static func hour(s: Dictionary) -> int:
	return int(posmod(abs_time(s), DAY) / HOUR)

static func minute(s: Dictionary) -> int:
	return int(posmod(abs_time(s), HOUR) / MINUTE)

static func clock_text(t: int) -> String:
	return "%02d:%02d" % [int(posmod(t, DAY) / HOUR), int(posmod(t, HOUR) / MINUTE)]

static func time_text(s: Dictionary) -> String:
	return clock_text(abs_time(s))

static func season_days(s: Dictionary) -> int:
	return maxi(1, int(cal_of(s).get("season_days", SEASON_DAYS)))

## 0 Spring .. 3 Winter.
static func season(s: Dictionary) -> int:
	return int((day(s) - 1) / season_days(s)) % 4

static func day_of_season(s: Dictionary) -> int:
	return (day(s) - 1) % season_days(s) + 1

static func year(s: Dictionary) -> int:
	return int((day(s) - 1) / (season_days(s) * 4)) + 1

## The part of the day: [from hour, id, name, light, icon].
static func phase_at(h: int) -> Array:
	var out: Array = PHASES[0]
	for p in PHASES:
		if h >= int(p[0]):
			out = p
	return out

static func phase(s: Dictionary) -> Array:
	return phase_at(hour(s))

## The light the time of day gives (Lighting ambient name).
static func day_light(s: Dictionary) -> String:
	return str(phase(s)[3])

## Short label for the top bar: "☀️ Day 3 · 14:20 · 🌱 Spring".
static func short_label(s: Dictionary) -> String:
	var ph := phase(s)
	return "%s Day %d · %s · %s %s" % [str(ph[4]), day(s), time_text(s), SEASON_ICONS[season(s)], SEASONS[season(s)]]

## Long label: "Day 3 of the run · Spring, day 3 of 12 · Year 1 · 14:20 (Day)".
static func long_label(s: Dictionary) -> String:
	var ph := phase(s)
	return "Day %d of the run · %s, day %d of %d · Year %d · %s (%s)" % [day(s), SEASONS[season(s)], day_of_season(s), season_days(s), year(s),
		time_text(s), str(ph[2])]

## "3 h 20 min", "2 days 4 h", "45 min".
static func span_text(rounds: int) -> String:
	var r := maxi(0, rounds)
	var d := r / DAY
	var h := (r % DAY) / HOUR
	var m := (r % HOUR) / MINUTE
	if d > 0:
		return "%d day%s%s" % [d, "" if d == 1 else "s", (" %d h" % h) if h > 0 else ""]
	if h > 0:
		return "%d h%s" % [h, (" %d min" % m) if m > 0 else ""]
	return "%d min" % maxi(m, 0 if r == 0 else 1)

## Rounds from now until the next hh:00 (a full day when it's that hour now).
static func rounds_until_hour(s: Dictionary, h: int) -> int:
	var t := abs_time(s)
	var target := int(floor(float(t) / DAY)) * DAY + h * HOUR
	while target <= t:
		target += DAY
	return target - t

## Rounds until the season's last day starts (0 on it).
static func days_to_season_end(s: Dictionary) -> int:
	return season_days(s) - day_of_season(s)

# ================================================================ time passing

## Party creatures walked `feet` ({cid: feet}) outside a fight: the clock moves on by the time the furthest
## walker has taken since time last passed some other way. Returns the rounds added.
static func walk(eng: EngineBase, feet: Dictionary) -> int:
	var s: Dictionary = eng.s
	if feet.is_empty() or s.get("in_combat", false):
		return 0
	var cal: Dictionary = cal_of(s)
	if cal.is_empty():
		cal = ensure(s)
	var clock := int(s.get("clock", 0))
	if int(cal.get("walk_at", -1)) != clock:
		cal.walk = {}
		cal.walk_done = 0
	var w: Dictionary = cal.walk
	for cid in feet:
		var c: Dictionary = eng.C(str(cid))
		if c.is_empty() or str(c.get("team", "")) != "party" or float(feet[cid]) <= 0.0:
			continue
		var sp := maxi(5, eng.eff_speed(c))
		w[str(cid)] = float(w.get(str(cid), 0.0)) + float(feet[cid]) / float(sp)
	var most := 0.0
	for v in w.values():
		most = maxf(most, float(v))
	var add := int(floor(most)) - int(cal.get("walk_done", 0))
	if add > 0:
		s.clock = clock + add
		cal.walk_done = int(cal.get("walk_done", 0)) + add
	cal.walk_at = int(s.get("clock", 0))
	return maxi(add, 0)

## Rounds from now until the first timed challenge falls within the next `span` rounds, or -1.
static func due_within(s: Dictionary, span: int) -> int:
	var cal := cal_of(s)
	if cal.is_empty() or not cal.get("events", false):
		return -1
	var now := int(s.get("clock", 0))
	var best := -1
	for k in ["next_raid", "next_boss"]:
		if cal.has(k):
			var d := maxi(0, int(cal[k]) - now)
			if d <= span and (best < 0 or d < best):
				best = d
	return best

# ================================================================ choosing what comes

## The party's characters on the map, for EncounterBuilder ({"name", "level", "classes"}).
static func party_of(eng: EngineBase) -> Array:
	var out: Array = []
	for c in eng.all_combatants():
		if c.get("kind", "") == "pc" and c.get("team", "") == "party" and c.has("pos") and not c.get("dead", false):
			out.append({"name": str(c.name), "level": clampi(int(c.get("level", 1)), 1, 20), "classes": c.get("classes", {})})
	return out

static func party_level(eng: EngineBase) -> int:
	var p := party_of(eng)
	if p.is_empty():
		return 1
	var tot := 0
	for e in p:
		tot += int(e.level)
	return maxi(1, int(round(float(tot) / p.size())))

## Middle of the party on the map.
static func party_center(eng: EngineBase) -> Vector2i:
	var sum := Vector2.ZERO
	var n := 0
	for c in eng.all_combatants():
		if c.get("team", "") == "party" and c.get("kind", "") == "pc" and c.has("pos") and eng.alive(c):
			sum += Vector2(c.pos)
			n += 1
	if n == 0:
		return Vector2i(int(eng.s.get("w", 2)) / 2, int(eng.s.get("h", 2)) / 2)
	return Vector2i((sum / n).round())

## The monster habitat the party stands in: the region's land on an Adventure map, else the map's theme.
static func land(eng: EngineBase) -> String:
	var s: Dictionary = eng.s
	if Adventure.on(s):
		var st: Dictionary = s.stream
		var p := party_center(eng)
		var wp := Vector2(p.x + int(st.get("ox", 0)), p.y + int(st.get("oy", 0)))
		return Adventure.chunk_habitat(st, Adventure._chunk_of(wp))
	var theme := str(s.get("theme", ""))
	for tid in MapGenerator.TERRAINS:
		var t: Dictionary = MapGenerator.TERRAINS[tid]
		if str(t.get("theme", "")) == theme and theme != "":
			return str(t.get("habitat", tid))
	return "forest"

## Raiding bands that fit `where` and could make a hard fight for this party (not a swarm of weaklings).
static func raid_options(where: String, party: Array) -> Array:
	var hi := float(EncounterBuilder.thresholds(party)[3])
	var out: Array = []
	for r in RAIDS:
		if not where in r.lands:
			continue
		var top := 0
		var low := 1 << 30
		for mid in r.mids:
			var m := Data.monster(str(mid))
			if m.is_empty():
				continue
			top = maxi(top, EncounterBuilder.monster_xp(m))
			low = mini(low, EncounterBuilder.monster_xp(m))
		if top > 0 and low <= hi and float(top) * 14.0 >= hi:
			out.append(r)
	return out

static func raid_theme(id: String) -> Dictionary:
	for r in RAIDS:
		if str(r.id) == id:
			return r
	return {}

## Pick the band that will raid (at the warning).
static func pick_raid(eng: EngineBase, rng: RandomNumberGenerator) -> Dictionary:
	var where := land(eng)
	var party := party_of(eng)
	var opts := raid_options(where, party)
	if opts.is_empty():
		for r in RAIDS:
			if where in r.lands:
				opts.append(r)
	if opts.is_empty():
		return {"theme": "", "name": "Raiders", "land": where,
			"warn": "Tracks cross and recross your trail. Something out there has decided you're prey.", "arrive": "They attack!"}
	var r: Dictionary = opts[rng.randi() % opts.size()]
	return {"theme": str(r.id), "name": str(r.name), "land": where, "warn": str(r.warn), "arrive": str(r.arrive)}

## The monsters of a raid: a hard fight for the party from the band's members ([{mid, count}]).
static func build_raid(eng: EngineBase, ev: Dictionary, rng: RandomNumberGenerator) -> Array:
	var party := party_of(eng)
	if party.is_empty():
		party = [{"level": 1}]
	var theme := raid_theme(str(ev.get("theme", "")))
	var where := str(ev.get("land", land(eng)))
	# Raiders come for the party wherever it is: nothing that can't leave the water.
	var cfg := {"party": party, "difficulty": 2, "habitat": where, "allow_custom": false, "max_monsters": 8, "composition": "auto", "no_aquatic": true}
	if not theme.is_empty():
		var ex: Array = []
		for m in Data.monsters_sorted():
			if not str(m.id) in theme.mids:
				ex.append(str(m.id))
		cfg.exclude = ex
		cfg.match_habitat = false
	var res := EncounterBuilder.build(cfg, rng)
	return res.get("picks", [])

## Dragons of a colour by age, for a party whose deadly budget is `hi`: the oldest that fits.
static func dragon_for(color: String, lo: float, hi: float) -> String:
	var best := ""
	for age in ["wyrmling", "young", "adult"]:
		var mid := ("%s_dragon_wyrmling" % color) if age == "wyrmling" else ("%s_%s_dragon" % [age, color])
		var m := Data.monster(mid)
		if m.is_empty():
			continue
		var xp := float(EncounterBuilder.monster_xp(m))
		if xp <= hi * 1.25:
			best = mid
	return best

## Season boss candidates in `where` for season `sea`: [{mid, weight, minions, dragon}].
static func boss_options(where: String, sea: int, party: Array) -> Array:
	var t := EncounterBuilder.thresholds(party)
	var lo := float(t[3])
	var hi := float(t[3]) * 1.5
	var out: Array = []
	for color in DRAGONS:
		var d: Dictionary = DRAGONS[color]
		if not where in d.lands:
			continue
		var mid := dragon_for(color, lo, hi)
		if mid == "":
			continue
		var xp := float(EncounterBuilder.monster_xp(Data.monster(mid)))
		if xp < lo * 0.25:   # minions, or a mate, fill out the fight (build_boss)
			continue
		out.append({"mid": mid, "weight": 4.0 if int(d.season) == sea else 1.5, "minions": d.minions, "dragon": color})
	for b in BOSSES:
		var m := Data.monster(str(b[0]))
		if m.is_empty() or not where in b[1]:
			continue
		var xp := float(EncounterBuilder.monster_xp(m))
		if xp > hi * 1.25 or xp < lo * 0.25:
			continue
		out.append({"mid": str(b[0]), "weight": 3.0 if sea in b[2] else 1.0, "minions": b[3], "dragon": ""})
	return out

## Pick the season's boss (at the warning).
static func pick_boss(eng: EngineBase, rng: RandomNumberGenerator) -> Dictionary:
	var where := land(eng)
	var party := party_of(eng)
	if party.is_empty():
		party = [{"level": 1}]
	var sea := season(eng.s)
	var opts := boss_options(where, sea, party)
	if opts.is_empty():
		# Nothing of the right size lives here: the closest fit in this land, then anywhere.
		var target := float(EncounterBuilder.thresholds(party)[3]) * 1.2
		var best := {}
		var best_d := INF
		for b in BOSSES:
			var bm := Data.monster(str(b[0]))
			if bm.is_empty():
				continue
			var dd := absf(float(EncounterBuilder.monster_xp(bm)) - target) * (1.0 if where in b[1] else 3.0)
			if dd < best_d:
				best_d = dd
				best = {"mid": str(b[0]), "weight": 1.0, "minions": b[3], "dragon": ""}
		opts = [best]
	var total := 0.0
	for o in opts:
		total += float(o.weight)
	var roll := rng.randf() * total
	var pick: Dictionary = opts[0]
	for o in opts:
		roll -= float(o.weight)
		if roll <= 0.0:
			pick = o
			break
	var m := Data.monster(str(pick.mid))
	var named := ""
	var warn := ""
	if str(pick.dragon) != "":
		named = DRAGON_NAMES[rng.randi() % DRAGON_NAMES.size()]
		warn = "🐉 A vast shadow passes over the land, and the air turns %s. Something old and hungry will come at nightfall." % str(DRAGONS[pick.dragon].air)
	else:
		var titles: Array = BOSS_TITLES[sea]
		named = str(titles[rng.randi() % titles.size()])
		warn = BOSS_WARN_LINES[sea]
	return {"mid": str(pick.mid), "boss": named, "minions": pick.minions, "land": where, "warn": warn,
		"name": "%s, %s" % [named, _a(str(m.get("name", pick.mid)).to_lower())],
		"arrive": ("🐉 %s descends out of the sky, roaring!" % named) if str(pick.dragon) != "" else ("⚔ %s is here!" % named)}

static func _a(noun: String) -> String:
	return ("an " if noun.substr(0, 1) in ["a", "e", "i", "o", "u"] else "a ") + noun

## The monsters of a boss fight: the boss, then minions while the fight stays within deadly ([{mid, count}]).
static func build_boss(eng: EngineBase, ev: Dictionary) -> Array:
	var party := party_of(eng)
	if party.is_empty():
		party = [{"level": 1}]
	var psize := party.size()
	var t := EncounterBuilder.thresholds(party)
	var hi := float(t[3]) * 1.5
	var picks: Array = [{"mid": str(ev.get("mid", "")), "count": 1}]
	# Too small on its own for this party: it comes with its mate.
	var pair: Array = [{"mid": str(ev.get("mid", "")), "count": 2}]
	if float(EncounterBuilder.rate(picks, psize).adjusted) < float(t[3]) * 0.6 and float(EncounterBuilder.rate(pair, psize).adjusted) <= hi:
		picks = pair
	var mins: Array = ev.get("minions", [])
	if mins.is_empty():
		return picks
	var counts := {}
	for i in 6:
		var added := false
		for mid in mins:
			var trial: Array = picks.duplicate(true)
			var found := false
			for p in trial:
				if str(p.mid) == str(mid):
					p.count = int(p.count) + 1
					found = true
			if not found:
				trial.append({"mid": str(mid), "count": 1})
			if float(EncounterBuilder.rate(trial, psize).adjusted) <= hi:
				picks = trial
				counts[mid] = int(counts.get(mid, 0)) + 1
				added = true
				break
		if not added:
			break
	return picks

# ================================================================ the tick (server, after each request)

## What the calendar does now: {"lines": [log lines], "alerts": [banner texts], "light": ambient or "",
## "spawn": {kind, name, picks, boss_mid, boss, arrive, level} or {}, "beaten": [{kind, name, boss, pos}]}.
static func tick(eng: EngineBase) -> Dictionary:
	var s: Dictionary = eng.s
	var out := {"lines": [], "alerts": [], "light": "", "spawn": {}, "beaten": []}
	var cal := cal_of(s)
	if cal.is_empty():
		return out
	# Food and water: the days that have ended, fresh water to hand.
	FOOD.tick(eng, out.lines)
	# (No sun below the surface: a realm's light is its own, set when the party crosses; see Realms.)
	var below: bool = s.get("stream", null) is Dictionary and Adventure._below(s.stream)
	if cal.get("light", false) and not below:
		# (World generation 10: a twilight region of the Feywild keeps daylight dim; Feywild.adjust_light.)
		var base := day_light(s)
		var want := Feywild.adjust_light(eng, base)
		if want != str(cal.get("lit", "")):
			var first := str(cal.get("lit", "")) == ""
			var same_hour := base == str(cal.get("lit_base", base))
			cal.lit = want
			cal.lit_base = base
			out.light = want
			if not first and same_hour and want == "dim":
				out.lines.append("[color=#c9b8ff]🌒 The light thins to an endless violet dusk: this land of the Feywild never sees full day.[/color]")
			elif not first and same_hour:
				out.lines.append("[color=#c9b8ff]The twilight lifts, and the day comes back.[/color]")
			elif not first:
				out.lines.append("[color=#a59cb5]%s[/color]" % str(PHASE_LINES.get(str(phase(s)[1]), "")))
		else:
			cal.lit_base = base
	# Bands and bosses already on the map: beaten once none of them is left standing.
	var still: Array = []
	for a in cal.get("active", []):
		var up: Array = (a.get("ids", []) as Array).filter(func(id):
			var c: Dictionary = eng.C(str(id))
			return not c.is_empty() and eng.alive(c) and int(c.get("hp", 0)) > 0 and not c.get("dead", false))
		if up.is_empty():
			_record(cal, a.kind, str(a.name), "beaten", int(s.get("clock", 0)))
			out.lines.append("[color=#ffd166][b]%s[/b] %s[/color]" % ["🏆 The season's terror is slain!" if a.kind == "boss" else "⚔ The raid is beaten off.",
				str(a.name) + (": it leaves a hoard behind." if a.kind == "boss" else ".")])
			out.beaten.append(a)
		else:
			still.append(a)
	cal.active = still
	if not cal.get("events", false) or s.get("adv_over", false):
		return out
	schedule(s, cal)
	var now := int(s.get("clock", 0))
	for kind in ["boss", "raid"]:
		var due := int(cal["next_" + kind])
		var warn_at := due - (BOSS_WARN if kind == "boss" else RAID_WARN)
		var ev: Dictionary = cal.get(kind, {}) if cal.get(kind, null) is Dictionary else {}
		if now >= warn_at and not ev.get("warned", false):
			var rng := _rng(cal, [kind, due])
			ev = pick_boss(eng, rng) if kind == "boss" else pick_raid(eng, rng)
			# Armory chat 28 (poll): a raid may go for one of the party's strongholds instead, as for a town.
			if kind == "raid":
				MapObjects.HOLD.raid_aim(eng, ev, rng)
			ev.warned = true
			cal[kind] = ev
			var when := "" if now >= due else " (in about %s)" % span_text(due - now)
			out.lines.append("[color=#ff9c8f][b]%s[/b]%s[/color]" % [str(ev.warn), when])
			out.alerts.append(str(ev.warn))
		if now >= due and out.spawn.is_empty() and not s.get("in_combat", false) and not party_of(eng).is_empty():
			var rng2 := _rng(cal, [kind, due, "build"])
			var hold: Dictionary = MapObjects.HOLD.by_id(s, str(ev.get("hold", ""))) if kind == "raid" and str(ev.get("hold", "")) != "" else {}
			if not hold.is_empty() and not MapObjects.HOLD.party_near(eng, hold):
				# The party is away: the garrison holds or falls on its own.
				out.lines.append_array(MapObjects.HOLD.raid_away(eng, hold, build_raid(eng, ev, rng2), rng2))
				_record(cal, kind, "%s (at %s)" % [str(ev.get("name", "")), str(hold.name)], "held" if bool(hold.get("last_raid", {}).get("held", false)) else "broke in", now)
				cal.erase(kind)
				cal.next_raid = raid_due(cal, maxi(now, due))
				continue
			var picks: Array = build_boss(eng, ev) if kind == "boss" else build_raid(eng, ev, rng2)
			cal.seq = int(cal.get("seq", 0)) + 1
			out.spawn = {"kind": kind, "name": str(ev.get("name", "")), "picks": picks, "boss_mid": str(ev.get("mid", "")), "boss": str(ev.get("boss", "")),
				"arrive": str(ev.get("arrive", "They attack!")), "level": party_level(eng), "seq": int(cal.seq), "hold": str(hold.get("id", ""))}
			cal.erase(kind)
			if kind == "boss":
				cal.next_boss = boss_due(cal, maxi(now, due) + DAY)
			else:
				cal.next_raid = raid_due(cal, maxi(now, due))
	return out

## Note a challenge that came (or was beaten) in the history.
static func _record(cal: Dictionary, kind: String, name: String, result: String, at: int) -> void:
	var h: Array = cal.get("history", [])
	for e in h:
		if str(e.get("name", "")) == name and str(e.get("kind", "")) == kind and str(e.get("result", "")) == "came":
			e.result = result
			return
	h.append({"at": at, "kind": kind, "name": name, "result": result})
	while h.size() > HISTORY_MAX:
		h.pop_front()
	cal.history = h

## The monsters of a challenge are on the map: track them until they're beaten.
static func arrived(s: Dictionary, spawn: Dictionary, ids: Array) -> void:
	var cal := ensure(s)
	var act: Array = cal.get("active", [])
	act.append({"kind": str(spawn.kind), "name": str(spawn.name), "ids": ids, "boss": str(spawn.get("boss", "")), "level": int(spawn.get("level", 1))})
	cal.active = act
	_record(cal, str(spawn.kind), str(spawn.name), "came", int(s.get("clock", 0)))

## Players see the calendar without the schedule: only a challenge already warned of, and not when it lands.
static func for_players(cal: Dictionary) -> Dictionary:
	var out := cal.duplicate(true)
	for k in ["next_raid", "next_boss", "seed", "walk", "walk_done", "walk_at", "seq"]:
		out.erase(k)
	for kind in ["raid", "boss"]:
		var ev = out.get(kind, null)
		if ev is Dictionary:
			out[kind] = {"warned": true, "name": str(ev.get("name", "")), "warn": str(ev.get("warn", ""))} if ev.get("warned", false) else {}
	return out

## What the party knows is coming (warned challenges), for the calendar window: [[kind, name, warning]].
static func warnings(s: Dictionary) -> Array:
	var out: Array = []
	var cal := cal_of(s)
	for kind in ["boss", "raid"]:
		var ev = cal.get(kind, null)
		if ev is Dictionary and ev.get("warned", false):
			out.append([kind, str(ev.get("name", "")), str(ev.get("warn", ""))])
	return out
