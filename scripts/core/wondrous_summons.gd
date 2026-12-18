extends RefCounted
## Armory chat 13: the DMG's wondrous items that call creatures or cast spells (data/items_wondrous3.json).
##   Summons: Figurines of Wondrous Power (all ten), the Horns of Valhalla, the Bags of Tricks, the bowl, brazier,
##   censer and stone that command elementals, the Elemental Gems, the Efreeti Bottle, the Iron Flask and the
##   Candles of Invocation (alignment-matched, Rules alignment codes from armory chat 1).
##   Spellwork: the Bag of Beans, the Crystal Balls, the Cubic Gate, the Deck of Illusions, the Horn of Blasting, the
##   Necklace of Prayer Beads, the Robes of Scintillating Colors, Stars, Useful Items and the Archmagi, the Mirror of
##   Life Trapping, the Amulet of the Planes and the Well of Many Worlds.
## Summoned creatures go through CombatEngine.summon_creature (the companion and summon code); creatures that turn
## on their summoner keep their summoner (so their time still runs out) and move to the enemy side with the DM as
## owner, so the monster automation plays them.
## Actions are ids "inv:wm:<uid>:<kind>" (and "inv:wm:-:<kind>" for those not tied to one carried item).
## Poll answers (armory chat 13): planar travel reaches the surface, the Feywild and the Underdark; every other plane
## is "sealed" for now. Every Bag of Beans result is automated; in a game run by a DM, the DM is asked to pick the
## result or roll it (Session "dm_bean"); in Adventure mode it is rolled. A Crystal Ball's sensor follows its
## target, and the scryer sees from it with their own senses (Fog.view_for); a creature that sees invisible things
## sees it as a luminous orb.

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

const MINUTE := 10
const HOUR := 600
const DAY := 14400
const FIG_RANGE := 60
const CANDLE_ROUNDS := 2400     # four hours of burning
const SCRY_DC := 17
const SCRY_ROUNDS := 100        # concentration, up to 10 minutes
const MIRROR_CELLS := 12
const MIRROR_DC := 15
const FLASK_DC := 17
const BLAST_DC := 15

## The planes a planar item can name: [name, open]. Open ones are realms of the world (Realms); the rest are sealed.
const PLANES := {
	"": ["the Material Plane (the surface)", true],
	"feywild": ["the Feywild", true],
	"underdark": ["the Underdark", true],
	"shadowfell": ["the Shadowfell", false],
	"ethereal": ["the Ethereal Plane", false],
	"astral": ["the Astral Plane", false],
	"fire": ["the Elemental Plane of Fire", false],
	"water": ["the Elemental Plane of Water", false],
	"air": ["the Elemental Plane of Air", false],
	"earth": ["the Elemental Plane of Earth", false],
	"hells": ["the Nine Hells", false],
	"abyss": ["the Abyss", false],
	"celestia": ["Mount Celestia", false],
	"hades": ["Hades", false],
}
const OPEN_PLANES := ["", "feywild", "underdark"]
## A Cubic Gate's six faces (DMG: one is the Material Plane, the DM keys the rest).
const CUBE_FACES := ["", "feywild", "underdark", "shadowfell", "fire", "astral"]

## Necklace of Prayer Beads (DMG d20): kind -> [name, [[spell, level], ...]].
const BEADS := {
	"blessing": ["Bead of Blessing", [["bless", 1]]],
	"curing": ["Bead of Curing", [["cure_wounds", 2], ["lesser_restoration", 2]]],
	"favor": ["Bead of Favor", [["greater_restoration", 5]]],
	"smiting": ["Bead of Smiting", [["branding_smite", 2]]],
	"summons": ["Bead of Summons", [["planar_ally", 6]]],
	"wind_walking": ["Bead of Wind Walking", [["wind_walk", 6]]],
}
const BEAD_ROLL := [[6, "blessing"], [12, "curing"], [16, "favor"], [18, "smiting"], [19, "summons"], [20, "wind_walking"]]

## Robe of Useful Items: the patches every robe has, and the DMG's d100 table for the 4d4 others.
const PATCH_BASE := ["dagger", "lantern", "mirror", "pole", "rope", "sack"]
const PATCH_ROLL := [[8, "gold"], [15, "coffer"], [22, "door"], [30, "gems"], [44, "ladder"], [51, "horse"], [59, "pit"], [68, "potions"],
	[75, "rowboat"], [83, "scroll"], [90, "mastiffs"], [96, "window"], [100, "ram"]]
## patch -> [label, placed on the map (needs a square)].
const PATCHES := {
	"dagger": ["Dagger", false], "lantern": ["Bullseye lantern (filled and lit)", false], "mirror": ["Steel mirror", false],
	"pole": ["10-foot pole", false], "rope": ["Hempen rope (50 feet)", false], "sack": ["Sack", false],
	"gold": ["Bag of 100 gp", false], "coffer": ["Silver coffer (500 gp)", false], "door": ["Iron door", true], "gems": ["Ten 100 gp gems", false],
	"ladder": ["Wooden ladder (24 feet)", false], "horse": ["Riding horse with saddlebags", true], "pit": ["Pit (10-foot cube)", true],
	"potions": ["Four potions of healing", false], "rowboat": ["Rowboat (12 feet)", true], "scroll": ["Spell scroll (1st to 3rd level)", false],
	"mastiffs": ["Two mastiffs", true], "window": ["Window (2 by 4 feet)", true], "ram": ["Portable ram", false],
}

## Deck of Illusions (DMG): card -> [what appears, [[bestiary id, count], ...], name to show]. Creatures the bestiary
## lacks are shown by a stand-in of about the right size (an illusion can do no harm, so only its look matters).
const CARDS := [
	["Ace of Hearts", "a red dragon", [["adult_red_dragon", 1]], ""],
	["King of Hearts", "a knight and four guards", [["knight", 1], ["guard", 4]], ""],
	["Queen of Hearts", "a succubus", [["veteran", 1]], "Succubus"],
	["Jack of Hearts", "a druid", [["acolyte", 1]], "Druid"],
	["Ten of Hearts", "a cloud giant", [["hill_giant", 1]], "Cloud Giant"],
	["Nine of Hearts", "an ettin", [["ettin", 1]], ""],
	["Eight of Hearts", "a bugbear", [["bugbear", 1]], ""],
	["Two of Hearts", "a goblin", [["goblin", 1]], ""],
	["Ace of Diamonds", "a beholder", [["ogre", 1]], "Beholder"],
	["King of Diamonds", "an archmage and a mage apprentice", [["mage", 2]], "Archmage"],
	["Queen of Diamonds", "a night hag", [["night_hag", 1]], ""],
	["Jack of Diamonds", "an assassin", [["assassin", 1]], ""],
	["Ten of Diamonds", "a fire giant", [["hill_giant", 1]], "Fire Giant"],
	["Nine of Diamonds", "an ogre mage", [["oni", 1]], "Ogre Mage"],
	["Eight of Diamonds", "a gnoll", [["gnoll", 1]], ""],
	["Two of Diamonds", "a kobold", [["kobold", 1]], ""],
	["Ace of Spades", "a lich", [["mage", 1]], "Lich"],
	["King of Spades", "a priest and two acolytes", [["priest", 1], ["acolyte", 2]], ""],
	["Queen of Spades", "a medusa", [["veteran", 1]], "Medusa"],
	["Jack of Spades", "a veteran", [["veteran", 1]], ""],
	["Ten of Spades", "a frost giant", [["hill_giant", 1]], "Frost Giant"],
	["Nine of Spades", "a troll", [["troll", 1]], ""],
	["Eight of Spades", "a hobgoblin", [["hobgoblin", 1]], ""],
	["Two of Spades", "a goblin", [["goblin", 1]], ""],
	["Ace of Clubs", "an iron golem", [["ogre", 1]], "Iron Golem"],
	["King of Clubs", "a bandit captain and three bandits", [["bandit_captain", 1], ["bandit", 3]], ""],
	["Queen of Clubs", "an erinyes", [["veteran", 1]], "Erinyes"],
	["Jack of Clubs", "a berserker", [["berserker", 1]], ""],
	["Ten of Clubs", "a hill giant", [["hill_giant", 1]], ""],
	["Nine of Clubs", "an ogre", [["ogre", 1]], ""],
	["Eight of Clubs", "an orc", [["orc", 1]], ""],
	["Two of Clubs", "a kobold", [["kobold", 1]], ""],
	["Joker", "you, the deck's owner", [["commoner", 1]], "@owner"],
	["Joker", "you, the deck's owner", [["commoner", 1]], "@owner"],
]

## Bag of Beans (DMG d100): [top of the range, key, label].
const BEANS := [
	[1, "toadstools", "5d4 toadstools sprout"],
	[10, "geyser", "a geyser erupts for 1d12 rounds"],
	[20, "treant", "a treant sprouts (half the time it is evil and attacks)"],
	[30, "statue", "a jeering stone statue in your likeness rises"],
	[40, "campfire", "a campfire with blue flames burns for 24 hours"],
	[50, "shriekers", "1d6 + 6 shriekers sprout"],
	[60, "toads", "1d4 + 8 bright pink toads crawl forth"],
	[70, "bulette", "a hungry bulette burrows up and attacks"],
	[80, "tree", "a fruit tree grows, some of its fruit magic"],
	[90, "eggs", "a nest of 1d4 + 3 strange eggs springs up"],
	[99, "pyramid", "a pyramid bursts upward, a mummy lord within"],
	[100, "beanstalk", "a giant beanstalk sprouts"],
]
const GEYSER := ["water", "beer", "berry juice", "tea", "vinegar", "wine", "oil"]

## Iron Flask: what a flask found in a hoard may already hold (DMG d100: half are empty; these are the bestiary's
## creatures from beyond the world).
const FLASK_FOUND := ["imp", "quasit", "dretch", "hell_hound", "salamander", "air_elemental", "earth_elemental", "fire_elemental",
	"water_elemental", "night_hag", "djinni", "efreeti", "nightmare"]

# ================================================================ small helpers

static func _mk(eng: CombatEngine, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:wm:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _gk(eng: CombatEngine, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:wm:-:%s" % kind, name, "object", cost, tgt, rng, desc, {"cat": "basic"})

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _cur_fx(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

static func _clock(eng: EngineBase) -> int:
	return int(eng.s.get("clock", 0))

static func _combat(eng: EngineBase) -> bool:
	return bool(eng.s.get("in_combat", false))

static func _chg(e: Dictionary) -> int:
	return int(e.get("charges", 0))

static func _span(rounds: int) -> String:
	if rounds >= DAY:
		var d := int(ceil(float(rounds) / DAY))
		return "%d day%s" % [d, "" if d == 1 else "s"]
	if rounds >= HOUR:
		var h := int(ceil(float(rounds) / HOUR))
		return "%d hour%s" % [h, "" if h == 1 else "s"]
	var m := maxi(1, int(ceil(float(rounds) / MINUTE)))
	return "%d minute%s" % [m, "" if m == 1 else "s"]

static func _roll(expr: String, rng: RandomNumberGenerator = null) -> int:
	return Inventory._rng_dice(rng, expr) if rng != null else int(Dice.roll(expr).total)

static func _d(n: int, rng: RandomNumberGenerator = null) -> int:
	return rng.randi_range(1, n) if rng != null else Dice.d(n)

static func _pick_row(table: Array, r: int) -> String:
	for row in table:
		if r <= int(row[0]):
			return str(row[1])
	return str(table[table.size() - 1][1])

## A free square for something `sz` squares across near `at` (-1, -1 when there is none).
static func _spot(eng: CombatEngine, at: Vector2i, sz := 1) -> Vector2i:
	return eng._free_spot_near(at, sz, false)

## Put a hostile bestiary creature on the map near `at` (it joins a fight under way). {} when there's no room.
static func foe(eng: CombatEngine, mid: String, at: Vector2i, name := "") -> Dictionary:
	if Data.monster(mid).is_empty():
		return {}
	var o: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), mid)
	var spot: Vector2i = eng._free_spot_near(at, int(o.sz), eng.water_only(o))
	if spot.x < 0:
		return {}
	o.pos = spot
	if name != "":
		o.name = name
	_unique_name(eng, o)
	eng.s.combatants[o.id] = o
	if _combat(eng):
		eng.join_initiative(o)
	return o

static func _unique_name(eng: EngineBase, o: Dictionary) -> void:
	var taken := {}
	for x in eng.all_combatants():
		if x.id != o.id:
			taken[str(x.name)] = true
	if not taken.has(str(o.name)):
		return
	var n := 2
	while taken.has("%s %d" % [str(o.name), n]):
		n += 1
	o.name = "%s %d" % [str(o.name), n]

## A summoned creature turns on whoever called it: the enemy side, played by the DM (or the monster automation).
## Its summoner stays, so a timer on it still runs out.
static func turn_hostile(eng: EngineBase, o: Dictionary) -> void:
	o.team = "enemy"
	o.owner = 1
	o.ai = false
	o.no_attack = false
	o.erase("conc_summon")
	eng.refresh_teams()

## Give `o` a timer of its own (the "summon_timer" marker) that ends it after `rounds`.
static func own_timer(eng: EngineBase, o: Dictionary, rounds: int, name: String) -> void:
	var g: String = eng.new_id("g")
	o.summon_group = g
	eng.add_effect(o, {"name": name, "tag": "summon_timer", "src": o.id, "summon_group": g, "rounds": maxi(1, rounds), "tick_cid": o.id, "tick_on": "start"})

## A timer on the summoner for creatures `made` (they all go when it runs out).
static func _timer(eng: EngineBase, c: Dictionary, made: Array, rounds: int, name: String) -> void:
	var g: String = eng.new_id("g")
	for o in made:
		o.summon_group = g
	eng.add_effect(c, {"name": name, "tag": "summon_timer", "src": c.id, "summon_group": g, "rounds": maxi(1, rounds), "tick_cid": c.id, "tick_on": "start"})

## Rounds until the next dawn (06:00 on the calendar).
static func until_dawn(eng: EngineBase) -> int:
	return maxi(1, GameCalendar.rounds_until_hour(eng.s, 6))

## Whether the DM decides what a Bag of Beans grows (a game run by a DM; not Adventure mode's own rules).
static func dm_picks(eng: EngineBase) -> bool:
	return bool(eng.get("dm_choose"))

# ================================================================ new entries

## A new entry's own numbers. `rng` given: found in a hoard (a deck is missing cards, a flask may hold something).
static func init_entry(e: Dictionary, d: Dictionary, rng: RandomNumberGenerator = null) -> void:
	var fx: Dictionary = d.get("effects", {})
	var id := str(d.get("id", ""))
	var fig: Dictionary = fx.get("fig", {})
	if int(fig.get("count", 1)) > 1 and not e.has("fcools"):
		var cl: Array = []
		for i in int(fig.count):
			cl.append(0)
		e.fcools = cl
	if id == "deck_of_illusions" and not e.has("cards"):
		var cards: Array = []
		for i in CARDS.size():
			cards.append(i)
		if rng != null:
			for i in maxi(0, _d(20, rng) - 1):
				cards.remove_at(rng.randi() % cards.size())
		e.cards = cards
	if id == "necklace_of_prayer_beads" and not e.has("beads"):
		var beads: Array = []
		for i in _roll("1d4", rng) + 2:
			beads.append({"k": _pick_row(BEAD_ROLL, _d(20, rng)), "used": false})
		e.beads = beads
	if id == "robe_of_useful_items" and not e.has("patches"):
		var p := {}
		for k in PATCH_BASE:
			p[k] = 2
		for i in _roll("4d4", rng):
			var pk := _pick_row(PATCH_ROLL, _d(100, rng))
			p[pk] = int(p.get(pk, 0)) + 1
		e.patches = p
	if fx.has("align") and not e.has("burn"):
		e.burn = CANDLE_ROUNDS
	if id == "iron_flask" and rng != null and not e.has("held") and rng.randf() >= 0.5:
		var mid: String = FLASK_FOUND[rng.randi() % FLASK_FOUND.size()]
		if not Data.monster(mid).is_empty():
			e.held = {"mid": mid, "name": str(Data.monster(mid).get("name", mid))}

# ================================================================ what an item gives its wearer

## Whether a lit Candle of Invocation within 30 feet matches `c`'s alignment (advantage on attack rolls, saving
## throws and ability checks).
static func candle_adv(eng: EngineBase, c: Dictionary) -> bool:
	if not c.has("pos"):
		return false
	var mine := Rules.alignment_of(c)
	if mine == "":
		return false
	for h in eng.all_combatants():
		if not h.has("pos") or h.get("dead", false):
			continue
		for x in h.get("effects", []):
			if str(x.get("tag", "")) == "wm_candle" and str(x.get("align", "")) == mine and eng.dist(c, h) <= 30:
				return true
	return false

## A cleric or druid in matching candlelight casts 1st-level spells without a slot.
static func candle_free(eng: EngineBase, c: Dictionary, cls: String) -> bool:
	return cls in ["cleric", "druid"] and candle_adv(eng, c)

## The places a scryer sees from: [[cell, the scryer as they look from there]] (Fog.view_for, Fog.update_seen).
static func scry_views(eng: EngineBase, c: Dictionary) -> Array:
	var out: Array = []
	for x in c.get("effects", []):
		if str(x.get("tag", "")) != "wm_scry":
			continue
		var t: Dictionary = eng.C(str(x.get("target", "")))
		if t.is_empty() or not t.has("pos") or not eng.alive(t):
			continue
		var eye: Dictionary = c
		if str(x.get("ball", "")) == "true":
			eye = c.duplicate()
			eye.senses = (str(c.get("senses", "")) + ", truesight 120 ft").lstrip(", ")
		out.append([t.pos, eye])
	return out

## Sensors on the map: [{"pos", "by" (scryer id), "owner" (peer), "target"}] (MapView draws them for whoever may see them).
static func sensors(s: Dictionary) -> Array:
	var out: Array = []
	for c in s.get("combatants", {}).values():
		for x in c.get("effects", []):
			if str(x.get("tag", "")) != "wm_scry":
				continue
			var t = s.combatants.get(str(x.get("target", "")), null)
			if t is Dictionary and t.get("pos", null) is Vector2i:
				out.append({"pos": t.pos, "by": str(c.id), "owner": int(c.get("owner", 1)), "target": str(t.id)})
	return out

# ================================================================ actions

static func actions(eng: CombatEngine, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var nm := Inventory.display_name(e)
	var desc := str(d.get("desc", ""))
	var chg := _chg(e)
	var now := _clock(eng)
	var combat := _combat(eng)
	for act in fx.get("wm", []):
		var k := str(act.get("kind", ""))
		var label := str(act.get("name", nm))
		var a: Dictionary = {}
		match k:
			"figurine":
				var fig: Dictionary = fx.get("fig", {})
				_settle_goat(eng, c, e)
				var free := _fig_free(eng, e, fig)
				a = _mk(eng, e, k, label, "action", "point", FIG_RANGE, desc)
				if fig.get("hourly", false):
					a.name = "%s (%d charge%s)" % [label, chg, "" if chg == 1 else "s"]
				if free < 0:
					var outs := figurines_out(eng, e)
					if not outs.is_empty() and (int(fig.get("count", 1)) <= 1 or outs.size() >= int(fig.get("count", 1))):
						_off(a, "Already a creature")
					else:
						_off(a, "Not for another %s" % _span(_fig_wait(eng, e, fig)))
			"figurine_back":
				var outs2 := figurines_out(eng, e)
				if outs2.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var near := outs2.filter(func(o): return eng.dist(c, o) <= 5 or str(o.get("rider", "")) == str(c.id))
				if near.is_empty():
					_off(a, "Touch it first (within 5 feet)")
				elif near.all(func(o): return o.get("unruly", false)):
					_off(a, "It ignores you")
			"goat_horn":
				var goat := _goat(eng, e)
				if goat.is_empty() or int(goat.get("horns", 2)) <= 0:
					continue
				a = _mk(eng, e, k, "%s (%d left)" % [label, int(goat.get("horns", 2))], "action", "self", 0, desc)
				if eng.dist(c, goat) > 5 and str(goat.get("rider", "")) != str(c.id):
					_off(a, "Stand next to the goat (or ride it)")
			"raven_message":
				if figurines_out(eng, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
			"valhalla":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				if int(e.get("hcool", 0)) > now:
					_off(a, "Not for another %s" % _span(int(e.hcool) - now))
			"tricks":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "point", 20, desc)
				if chg <= 0:
					_off(a, "No balls left until dawn")
			"tricks_order":
				var pets := _tricks_out(eng, c, e)
				if pets.is_empty():
					continue
				a = _mk(eng, e, k, label, "bonus", "self", 0, "Tell the creature from the bag where to move and what to do on its next turn (it acts on your turn). Told nothing, it takes the Dodge action.")
				if combat and c.get("turn", {}).get("bonus_used", false):
					_off(a, "Your bonus action is spent")
			"elemental":
				var el: Dictionary = fx.get("elem", {})
				a = _mk(eng, e, k, label, "action", "point", 90, desc)
				if not el.get("gem", false) and chg <= 0:
					_off(a, "Used today: again at dawn")
			"efreeti":
				a = _mk(eng, e, k, label, "action", "point", 30, desc)
				if not _efreeti_of(eng, c, e).is_empty():
					_off(a, "The efreeti is already out")
				elif int(e.get("ef_lock", 0)) > now:
					_off(a, "The stopper won't budge for another %s" % _span(int(e.ef_lock) - now))
			"efreeti_wish":
				if str(e.get("ef_mode", "")) != "wish" or int(e.get("wishes", 0)) <= 0 or _efreeti_of(eng, c, e).is_empty():
					continue
				a = _mk(eng, e, k, "%s (%d left)" % [label, int(e.wishes)], "free", "self", 0, "The efreeti grants a wish: it copies a spell of 8th level or lower, cast next with its own action, no slot and no components. (Anything grander is the DM's to rule.)")
				a.choices = eng.wish_choices(8)
				a.choice_key = "spell"
				a.choice_title = "Efreeti Bottle: which spell does the wish copy?"
				if str(c.get("wish_spell", "")) != "":
					_off(a, "A wish is already spoken: cast the spell")
			"flask_trap":
				a = _mk(eng, e, k, label, "action", "creature", 60, desc)
				if e.get("held", null) is Dictionary:
					_off(a, "It already holds %s" % str(e.held.get("name", "a creature")))
			"flask_free":
				if not e.get("held", null) is Dictionary:
					continue
				a = _mk(eng, e, k, "Iron Flask: release %s" % str(e.held.get("name", "the prisoner")), "action", "point", 30, desc)
			"candle":
				var lit := _candle_fx(c, e)
				a = _mk(eng, e, k, ("Snuff the Candle (%s left)" % _span(_burn_left(eng, e))) if not lit.is_empty() else "%s (%s left)" % [label, _span(int(e.get("burn", CANDLE_ROUNDS)))],
					"action" if lit.is_empty() else "free", "self", 0, desc)
			"candle_gate":
				a = _plane_action(eng, e, k, label, desc, OPEN_PLANES + ["shadowfell", "astral", "hells", "abyss", "celestia"], "Candle of Invocation: where does the gate open?")
				a.target = "point"
				a.range = 60
			"bean_plant":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "point", 5, desc)
				if chg <= 0:
					_off(a, "The bag is empty")
				elif not eng.s.get("bean_wait", []).is_empty() and dm_picks(eng):
					_off(a, "The DM is still choosing what the last bean grows")
			"bean_dump":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				if chg <= 0:
					_off(a, "The bag is empty")
			"scry":
				var on := _scry_of(c, e)
				if not on.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var ch: Array = []
				for t in scry_targets(eng, c):
					ch.append([str(t.id), "%s (%s)" % [eng.nm(t), ["known well: hard to resist", "met: no bonus", "known by hearsay: easier to resist"][_knows(eng, c, t)]]])
				a.choices = ch
				a.choice_key = "target"
				a.choice_title = "Crystal Ball: whom do you scry? (10 minutes of casting)"
				if combat:
					_off(a, "Scrying takes 10 minutes to cast: not in a fight")
				elif ch.is_empty():
					_off(a, "No one you know of to look for")
			"scry_end":
				if _scry_of(c, e).is_empty():
					continue
				a = _mk(eng, e, k, label, "free", "self", 0, "Let the scrying go: the sensor vanishes.")
			"scry_thoughts", "scry_suggest":
				var sc := _scry_of(c, e)
				if sc.is_empty():
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var near: Array = []
				for t in _near_sensor(eng, c, sc):
					near.append([str(t.id), eng.nm(t)])
				a.choices = near
				a.choice_key = "target"
				a.choice_title = "Through the sensor: on whom?"
				if near.is_empty():
					_off(a, "No one within 30 feet of the sensor")
				elif k == "scry_suggest" and e.get("sug_used", false):
					_off(a, "Used today: again at dawn")
			"cube_gate", "cube_shift":
				a = _plane_action(eng, e, k, "%s (%d)" % [label, chg], desc, CUBE_FACES, "Cubic Gate: which face?")
				if k == "cube_gate":
					a.target = "point"
					a.range = 60
				if chg <= 0:
					_off(a, "No charges left")
			"cube_banish":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "creature", 5, "Press a face twice and touch a creature: it makes a DC 17 Charisma save or is sent to the plane keyed to that face. 1 charge.")
				var cf: Array = []
				for p in CUBE_FACES:
					cf.append([p, plane_label(p)])
				a.choices = cf
				a.choice_key = "plane"
				a.choice_title = "Cubic Gate: send it where?"
				if chg <= 0:
					_off(a, "No charges left")
			"illusion_card":
				var left: int = (e.get("cards", []) as Array).size()
				a = _mk(eng, e, k, "%s (%d card%s)" % [label, left, "" if left == 1 else "s"], "action", "point", 30, desc)
				if left <= 0:
					_off(a, "No cards left")
			"blast":
				a = _mk(eng, e, k, label, "action", "point", 30, desc)
				a.area = {"shape": "cone", "size": 30}
			"bead":
				_bead_actions(eng, c, e, desc, out)
				continue
			"scintillate":
				a = _mk(eng, e, k, "%s (%d)" % [label, chg], "action", "self", 0, desc)
				if chg <= 0:
					_off(a, "No charges left")
				elif not _cur_fx(c, "wm_scint").is_empty():
					_off(a, "The robe is already shimmering")
			"astral":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				_off(a, "The Astral Plane is sealed for now")
			"patch", "patch_place":
				_patch_actions(eng, c, e, out)
				continue
			"mirror_hang":
				a = _mk(eng, e, k, label, "action", "point", 5, desc)
				if combat:
					_off(a, "Hanging a 50-pound mirror takes more than a moment: not in a fight")
			"planes":
				a = _plane_action(eng, e, k, label, desc, PLANES.keys(), "Amulet of the Planes: which plane? (DC 15 Intelligence check)")
			"well":
				a = _mk(eng, e, k, label, "action", "point", 5, desc)
				if int(e.get("wcool", 0)) > now:
					_off(a, "Not for another %s" % _span(int(e.wcool) - now))
				elif combat:
					_off(a, "Not in the middle of a fight")
			"eat_toadstool", "eat_egg":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
		if not a.is_empty():
			out.append(a)

static func plane_label(p: String) -> String:
	var row: Array = PLANES.get(p, ["somewhere", false])
	return "%s%s" % [str(row[0]).substr(0, 1).to_upper() + str(row[0]).substr(1), "" if bool(row[1]) else " (sealed for now)"]

static func _plane_action(eng: CombatEngine, e: Dictionary, k: String, label: String, desc: String, planes: Array, title: String) -> Dictionary:
	var a := _mk(eng, e, k, label, "action", "self", 0, desc)
	var ch: Array = []
	for p in planes:
		ch.append([str(p), plane_label(str(p))])
	a.choices = ch
	a.choice_key = "plane"
	a.choice_title = title
	return a

## Actions that don't belong to one carried item: touching a pink toad, moving an illusion, working a hung mirror,
## folding a Well of Many Worlds back up.
static func global_actions(eng: CombatEngine, c: Dictionary, out: Array) -> void:
	if not c.has("pos"):
		return
	for o in eng.all_combatants():
		if o.get("pink_toad", false) and eng.alive(o) and o.has("pos") and eng.dist(c, o) <= 5:
			out.append(_gk(eng, "toad", "Touch a Pink Toad", "action", "creature", 5, "Touch one of the bright pink toads a magic bean brought forth: it turns into a monster for 1 minute, then vanishes in a puff of pink smoke."))
			break
	var mine := eng.all_combatants().filter(func(o): return o.get("illusion", false) and str(o.get("summoner", "")) == str(c.id) and eng.alive(o))
	if not mine.is_empty():
		var ma := _gk(eng, "illusion_move", "Move an Illusion", "action", "point", 120, "Move one of your Deck of Illusions creatures to a point within 30 feet of its card (you must be within 120 feet and see it).")
		var ch: Array = []
		for o in mine:
			ch.append([str(o.id), eng.nm(o)])
		ma.choices = ch
		ma.choice_key = "who"
		ma.choice_title = "Which illusion?"
		out.append(ma)
	for o in MapObjects.list(eng.s):
		var k := str(o.get("k", ""))
		if k == "life_mirror" and str(o.get("owner_cid", "")) == str(c.id):
			var d := eng.dist_to_cell(c, o.pos)
			var sw := _gk(eng, "mirror_switch", "Mirror: switch it %s" % ("off" if o.get("on", false) else "on"), "action", "self", 0,
				"Speak the mirror's command word: switched on, any creature within 30 feet that sees its reflection makes a DC 15 Charisma save or is trapped in one of its twelve cells.")
			if d > 30:
				_off(sw, "Within 30 feet of the mirror")
			out.append(sw)
			var cells: Array = o.get("cells", [])
			if not cells.is_empty():
				var fr := _gk(eng, "mirror_free", "Mirror: free a prisoner (%d held)" % cells.size(), "action", "self", 0, "Speak a prisoner's name and the second command word: it steps out of the mirror.")
				var fc: Array = []
				for i in cells.size():
					fc.append([str(i), "Cell %d: %s" % [i + 1, str(cells[i].get("name", "someone"))]])
				fr.choices = fc
				fr.choice_key = "cell"
				fr.choice_title = "Mirror of Life Trapping: free whom?"
				if d > 30:
					_off(fr, "Within 30 feet of the mirror")
				out.append(fr)
			var td := _gk(eng, "mirror_down", "Take Down the Mirror", "action", "self", 0, "Lift the mirror off the wall and carry it (50 lb). Its prisoners stay in their cells.")
			if d > 5:
				_off(td, "Stand next to it")
			elif _combat(eng):
				_off(td, "Not in a fight")
			out.append(td)
		elif k == "planar_gate" and str(o.get("well_cid", "")) == str(c.id) and eng.dist_to_cell(c, o.pos) <= 5:
			out.append(_gk(eng, "well_fold", "Fold Up the Well of Many Worlds", "action", "self", 0, "Take hold of the cloth's edges and fold it up: the portal closes."))

# ================================================================ running them

static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	if parts[2] == "-":
		return _global(eng, c, parts[3], picked, targets, cell)
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var k := parts[3]
	var d := Inventory.def(e)
	var fx := Inventory.effects(e)
	var nmx := Inventory.display_name(e)
	var chg := _chg(e)
	var now := _clock(eng)
	match k:
		"figurine":
			return _throw_figurine(eng, c, e, fx.get("fig", {}), cell)
		"figurine_back":
			var near := figurines_out(eng, e).filter(func(o): return (eng.dist(c, o) <= 5 or str(o.get("rider", "")) == str(c.id)) and not o.get("unruly", false))
			if near.is_empty():
				return false
			eng.pay(c, "action")
			var o: Dictionary = near[0]
			_settle_goat(eng, c, e, o)
			eng._vanish(o, "%s touches %s and speaks the word: it shrinks back into a figurine." % [eng.nm(c), eng.nm(o)])
			eng.purge_gone()
			return true
		"goat_horn":
			var goat := _goat(eng, e)
			if goat.is_empty() or int(goat.get("horns", 2)) <= 0:
				return false
			eng.pay(c, "action")
			var left := int(goat.get("horns", 2))
			goat.horns = left - 1
			var horn: Dictionary
			if left == 2:
				horn = Inventory.add(c, "weapon_plus_1", 1, {"base": "lance", "label": "Goat's horn lance (+1)"})
			else:
				horn = Inventory.add(c, "weapon_plus_2", 1, {"base": "longsword", "label": "Goat's horn sword (+2)"})
			if not horn.is_empty():
				horn.horn_of = str(e.uid)
			c.gear_dirty = true
			eng.log_line("%s twists a horn from the ivory goat: it becomes %s." % [eng.nm(c), "a +1 lance" if left == 2 else "a +2 longsword"])
			return true
		"raven_message":
			eng.pay(c, "action")
			eng.log_line("%s casts [b][color=#c8a0ff]Animal Messenger[/color][/b] on the silver raven. [color=#999](The DM carries the message.)[/color]" % eng.nm(c))
			return true
		"valhalla":
			return _valhalla(eng, c, e, fx.get("horn", {}))
		"tricks":
			return _tricks(eng, c, e, fx.get("tricks", []), cell)
		"tricks_order":
			eng.pay(c, "bonus")
			for o in _tricks_out(eng, c, e):
				o.tricks_told = int(eng.s.get("round", 0))
			eng.log_line("%s tells the creature from the bag what to do." % eng.nm(c))
			return true
		"elemental":
			return _elemental(eng, c, e, fx.get("elem", {}), cell)
		"efreeti":
			return _efreeti(eng, c, e, cell)
		"efreeti_wish":
			var wsp := str(picked.get("spell", ""))
			if wsp == "" or Data.spell(wsp).is_empty() or str(c.get("wish_spell", "")) != "" or int(e.get("wishes", 0)) <= 0:
				return false
			c.wish_spell = wsp
			c.wish_src = str(e.uid)
			eng.log_line("%s speaks a wish; the efreeti bows. %s is theirs to cast once, with its action, no slot and no components." % [eng.nm(c), str(Data.spell(wsp).get("name", wsp))])
			return true
		"flask_trap":
			if targets.is_empty() or e.get("held", null) is Dictionary:
				return false
			return _flask_trap(eng, c, e, targets[0])
		"flask_free":
			return _flask_free(eng, c, e, cell)
		"candle":
			return _candle(eng, c, e, str(fx.get("align", "")))
		"candle_gate":
			var to := str(picked.get("plane", ""))
			if not _plane_ok(eng, c, to):
				return false
			eng.pay(c, "action")
			_candle_out(eng, c, e)
			Inventory.take(c, str(e.uid), 1)
			c.gear_dirty = true
			eng.log_line("%s speaks the candle's word: it flares and burns away as a shimmering gate opens onto %s." % [eng.nm(c), PLANES[to][0]])
			open_gate(eng, c, cell if cell.x >= 0 else c.pos, to, 10, "")
			return true
		"bean_plant":
			return _plant(eng, c, e, cell)
		"bean_dump":
			return _dump_beans(eng, c, e)
		"scry":
			return _scry(eng, c, e, str(picked.get("target", "")))
		"scry_end":
			var sx := _scry_of(c, e)
			if sx.is_empty():
				return false
			end_scry(eng, c, sx, "%s lets the scrying go." % eng.nm(c))
			return true
		"scry_thoughts", "scry_suggest":
			var sc := _scry_of(c, e)
			var t: Dictionary = eng.C(str(picked.get("target", "")))
			if sc.is_empty() or t.is_empty() or not t in _near_sensor(eng, c, sc):
				return false
			if k == "scry_suggest" and e.get("sug_used", false):
				return false
			eng.pay(c, "action")
			if k == "scry_thoughts":
				eng.log_line("%s reaches through the crystal ball into the mind of %s (detect thoughts, DC %d)." % [eng.nm(c), eng.nm(t), SCRY_DC])
				if eng.saving_throw(t, "wis", SCRY_DC, c, {"spell": true}):
					eng.log_line("  %s's thoughts stay closed: it feels something brush its mind." % eng.nm(t))
				else:
					eng.log_line("  %s reads %s's surface thoughts. [color=#999](The DM tells what they are.)[/color]" % [eng.nm(c), eng.nm(t)])
			else:
				e.sug_used = true
				eng.log_line("%s whispers a suggestion through the crystal ball to %s (DC %d)." % [eng.nm(c), eng.nm(t), SCRY_DC])
				if eng.saving_throw(t, "wis", SCRY_DC, c, {"spell": true, "cond": "charmed"}):
					eng.log_line("  %s shrugs the urge off." % eng.nm(t))
				else:
					eng.add_effect(t, {"name": "Suggestion (crystal ball)", "cond": "charmed", "src": c.id, "rounds": 8 * HOUR, "tick_cid": "none", "spell": "suggestion"})
					eng.log_line("  %s will follow the suggestion for up to 8 hours. [color=#999](The DM plays out what it does.)[/color]" % eng.nm(t))
			return true
		"cube_gate", "cube_shift":
			var to2 := str(picked.get("plane", ""))
			if chg <= 0 or not _plane_ok(eng, c, to2):
				return false
			eng.pay(c, "action")
			e.charges = chg - 1
			if k == "cube_gate":
				eng.log_line("%s presses a face of the cubic gate (%d charge%s left): a shimmering portal opens onto %s." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s", PLANES[to2][0]])
				open_gate(eng, c, cell if cell.x >= 0 else c.pos, to2, 10, "")
			else:
				eng.log_line("%s presses a face of the cubic gate twice (%d charge%s left); the party joins hands..." % [eng.nm(c), int(e.charges), "" if int(e.charges) == 1 else "s"])
				plane_trip(eng, c, to2, "the Cubic Gate's plane shift", false)
			return true
		"cube_banish":
			var to3 := str(picked.get("plane", ""))
			if chg <= 0 or targets.is_empty() or not PLANES.has(to3):
				return false
			var t3: Dictionary = targets[0]
			eng.pay(c, "action")
			e.charges = chg - 1
			eng.log_line("%s presses a face of the cubic gate twice and touches %s (plane shift, DC %d)." % [eng.nm(c), eng.nm(t3), SCRY_DC])
			if eng.saving_throw(t3, "cha", SCRY_DC, c, {"spell": true}):
				eng.log_line("  %s resists." % eng.nm(t3))
			elif not PLANES[to3][1] or to3 != Realms.realm_of(eng.s.get("stream", {})):
				_send_away(eng, t3, to3)
			else:
				eng.log_line("  %s is already on that plane: it reels, but stays." % eng.nm(t3))
			return true
		"illusion_card":
			return _illusion(eng, c, e, cell)
		"blast":
			return _blast(eng, c, e, cell)
		"bead_n":
			var bk := parts[4] if parts.size() > 4 else ""
			var bi := _bead_free(e, bk)
			if bi < 0:
				return false
			eng.pay(c, "bonus")
			e.beads[bi].used = true
			var sp := Data.spell(str(BEADS[bk][1][0][0]))
			eng.log_line("%s touches the %s and casts [b][color=#c8a0ff]%s[/color][/b]. [color=#999](The DM resolves it.)[/color]" % [eng.nm(c), str(BEADS[bk][0]).to_lower(), str(sp.get("name", ""))])
			return true
		"scintillate":
			if chg <= 0 or not _cur_fx(c, "wm_scint").is_empty():
				return false
			return _scintillate(eng, c, e)
		"patch", "patch_place":
			return _patch(eng, c, e, str(picked.get("patch", "")), cell)
		"mirror_hang":
			return _hang_mirror(eng, c, e, cell)
		"planes":
			return _amulet(eng, c, e, str(picked.get("plane", "")))
		"well":
			return _unfold_well(eng, c, e, cell)
		"eat_toadstool":
			eng.pay(c, "action")
			Inventory.take(c, str(e.uid), 1)
			c.gear_dirty = true
			var r := Dice.d(6)
			eng.log_line("%s eats a bean-sprung toadstool (a %d: %s)." % [eng.nm(c), r, "odd" if r % 2 == 1 else "even"])
			if r % 2 == 1:
				if not eng.saving_throw(c, "con", 15, {}, {"cond": "poisoned", "dmg_type": "poison", "magic": true}):
					eng.apply_damage(c, [{"amount": _roll("5d6"), "type": "poison"}], {}, {"magic": true})
					eng.add_effect(c, {"name": "Poisoned (toadstool)", "cond": "poisoned", "src": c.id, "rounds": HOUR, "tick_cid": "none"})
				else:
					eng.log_line("  It tastes foul, but %s keeps it down." % eng.nm(c))
			else:
				var th := _roll("5d6")
				c.temp_hp = maxi(int(c.get("temp_hp", 0)), th)
				eng.log_line("  Warmth floods through %s: %d temporary hit points for an hour." % [eng.nm(c), th])
			return true
		"eat_egg":
			eng.pay(c, "action")
			Inventory.take(c, str(e.uid), 1)
			c.gear_dirty = true
			eng.log_line("%s eats one of the strange eggs (DC 20 Constitution)." % eng.nm(c))
			if eng.saving_throw(c, "con", 20, {}, {"magic": true}):
				var ab := lowest_ability(c)
				var bonus: Dictionary = Inventory.WW.manual_bonus(c).duplicate()
				bonus[ab] = int(bonus.get(ab, 0)) + 1
				c.manual_bonus = bonus
				if c.get("scores", null) is Dictionary:
					c.scores[ab] = int(c.scores.get(ab, 10)) + 1
					if c.get("mods", null) is Dictionary:
						c.mods[ab] = Rules.mod(int(c.scores[ab]))
				eng.log_line("[color=#ffd166]  %s's %s rises by 1, for good.[/color]" % [eng.nm(c), ab.to_upper()])
			else:
				eng.log_line("  [color=#ff9c8f]The egg's magic bursts inside %s![/color]" % eng.nm(c))
				eng.apply_damage(c, [{"amount": _roll("10d6"), "type": "force"}], {}, {"magic": true})
			return true
	return false

## The lowest of `c`'s ability scores (a random one of those that tie).
static func lowest_ability(c: Dictionary) -> String:
	var sc: Dictionary = c.get("scores", {}) if c.get("scores", null) is Dictionary else {}
	var low := 99
	var keys: Array = []
	for ab in ["str", "dex", "con", "int", "wis", "cha"]:
		var v := int(sc.get(ab, 10))
		if v < low:
			low = v
			keys = [ab]
		elif v == low:
			keys.append(ab)
	return str(keys[Dice.d(keys.size()) - 1]) if not keys.is_empty() else "str"

static func _global(eng: CombatEngine, c: Dictionary, k: String, picked: Dictionary, targets: Array, cell: Vector2i) -> bool:
	match k:
		"toad":
			var t: Dictionary = targets[0] if not targets.is_empty() else {}
			if t.is_empty() or not t.get("pink_toad", false) or eng.dist(c, t) > 5:
				return false
			eng.pay(c, "action")
			return _toad_turns(eng, c, t)
		"illusion_move":
			var o: Dictionary = eng.C(str(picked.get("who", "")))
			if o.is_empty() or not o.get("illusion", false) or str(o.get("summoner", "")) != str(c.id) or cell.x < 0:
				return false
			var card: Vector2i = o.get("card", o.pos)
			if Vector2(cell).distance_to(Vector2(card)) * 5.0 > 30.5 or eng.dist(c, o) > 120 or eng.creature_at(cell, str(o.id)).size() > 0:
				eng.log_line("[color=#888]The illusion can only go within 30 feet of its card, to an empty square.[/color]")
				return false
			eng.pay(c, "action")
			o.pos = cell
			eng.log_line("%s's illusory %s moves." % [eng.nm(c), str(o.name).to_lower()])
			return true
		"mirror_switch", "mirror_free", "mirror_down":
			var m := _mirror_near(eng, c)
			if m.is_empty():
				return false
			match k:
				"mirror_switch":
					if eng.dist_to_cell(c, m.pos) > 30:
						return false
					eng.pay(c, "action")
					m.on = not m.get("on", false)
					m.saved = {}
					eng.log_line("%s speaks the command word: the Mirror of Life Trapping is %s." % [eng.nm(c), "awake, its surface dark and deep" if m.on else "still again"])
					if m.on:
						watch(eng)
				"mirror_free":
					var i := int(picked.get("cell", -1))
					var cells: Array = m.get("cells", [])
					if i < 0 or i >= cells.size() or eng.dist_to_cell(c, m.pos) > 30:
						return false
					eng.pay(c, "action")
					_mirror_release(eng, m, i)
				"mirror_down":
					if eng.dist_to_cell(c, m.pos) > 5 or _combat(eng):
						return false
					eng.pay(c, "action")
					var it: Dictionary = m.get("item", {}).duplicate(true)
					it.cells = m.get("cells", [])
					var back := Inventory.add(c, "mirror_of_life_trapping", 1)
					if not back.is_empty():
						back.cells = it.cells
					MapObjects.remove(eng, m)
					c.gear_dirty = true
					eng.log_line("%s takes the Mirror of Life Trapping down (%d prisoner%s inside)." % [eng.nm(c), (it.cells as Array).size(), "" if (it.cells as Array).size() == 1 else "s"])
			return true
		"well_fold":
			for o in MapObjects.list(eng.s):
				if str(o.get("k", "")) == "planar_gate" and str(o.get("well_cid", "")) == str(c.id) and eng.dist_to_cell(c, o.pos) <= 5:
					eng.pay(c, "action")
					_well_back(eng, o, c)
					MapObjects.remove(eng, o)
					eng.log_line("%s folds the Well of Many Worlds back into a handkerchief of black cloth." % eng.nm(c))
					return true
			return false
	return false

# ================================================================ figurines of wondrous power

## The creatures figurine `e` has become that are on the map now.
static func figurines_out(eng: EngineBase, e: Dictionary) -> Array:
	return eng.all_combatants().filter(func(o): return str(o.get("fig_uid", "")) == str(e.uid) and not o.get("dead", false) and not o.get("gone", false))

## Which of the figurine's creatures (a slot, for the golden lions' pair) can be used now; -1 for none.
static func _fig_free(eng: EngineBase, e: Dictionary, fig: Dictionary) -> int:
	var now := _clock(eng)
	if fig.get("hourly", false):
		if _chg(e) <= 0 or int(e.get("fcool", 0)) > now or not figurines_out(eng, e).is_empty():
			return -1
		return 0
	var n := int(fig.get("count", 1))
	var outs := figurines_out(eng, e)
	if n <= 1:
		return 0 if int(e.get("fcool", 0)) <= now and outs.is_empty() else -1
	var cools: Array = e.get("fcools", [])
	for i in n:
		var busy := outs.any(func(o): return int(o.get("fig_slot", -1)) == i)
		if not busy and (i >= cools.size() or int(cools[i]) <= now):
			return i
	return -1

static func _fig_wait(eng: EngineBase, e: Dictionary, fig: Dictionary) -> int:
	var now := _clock(eng)
	if int(fig.get("count", 1)) > 1:
		var best := 1 << 30
		for t in e.get("fcools", []):
			best = mini(best, int(t) - now)
		return maxi(1, best)
	return maxi(1, int(e.get("fcool", 0)) - now)

static func _throw_figurine(eng: CombatEngine, c: Dictionary, e: Dictionary, fig: Dictionary, cell: Vector2i) -> bool:
	var slot := _fig_free(eng, e, fig)
	if slot < 0 or cell.x < 0 or eng.dist_to_cell(c, cell) > FIG_RANGE:
		return false
	var mid := str(fig.get("mid", ""))
	var no_attack: bool = mid in ["giant_fly", "ivory_goat_terror"] or fig.get("steed", false)
	var o: Dictionary = eng.summon_creature(c, mid, cell, {"own_init": true, "dismissable": false, "name": str(fig.get("name", "")), "no_attack": no_attack})
	if o.is_empty():
		eng.log_line("[color=#888]%s throws the figurine, but there's no room there: it lands as a figurine.[/color]" % eng.nm(c))
		return false
	# DMG: if the space is taken it doesn't change. (summon_creature found the nearest free square; it must be close.)
	eng.pay(c, "action")
	var now := _clock(eng)
	o.fig_uid = str(e.uid)
	o.fig_slot = slot
	o.fig_t0 = now
	var hours := int(fig.get("hours", 1))
	if fig.get("hourly", false):
		e.goat_c0 = _chg(e)
		hours = _chg(e)
	elif int(fig.get("count", 1)) > 1:
		var cools: Array = e.get("fcools", [])
		while cools.size() <= slot:
			cools.append(0)
		cools[slot] = now + int(fig.get("cool_days", 1)) * DAY
		e.fcools = cools
	else:
		e.fcool = now + int(fig.get("cool_days", 1)) * DAY
	if fig.get("dog", false):
		o.scores = o.scores.duplicate()
		o.scores["int"] = 8
		o.mods = o.mods.duplicate()
		o.mods["int"] = Rules.mod(8)
		o.senses = "darkvision 60 ft., sees invisible creatures and objects within 60 ft., passive Perception 13"
		o.languages = "Common"
		if not o.get("tags", null) is Dictionary:
			o.tags = {}
		o.tags["see_invisible_60"] = true
		o.effects.append({"name": "Onyx sight", "tag": "onyx_sight", "src": o.id, "rounds": 99999, "tick_cid": "none", "mods": {"see_invisible_ft": 60}})
	if fig.get("terror", false):
		o.horns = 2
	if fig.get("telepathy", false):
		o.summary = "%s; it speaks with %s telepathically at any range on the same plane" % [str(o.summary), str(c.name)]
	if fig.get("steed", false):
		o.defends_only = true
		if Rules.is_good(c) and Dice.d(100) <= 10:
			o.unruly = true
			o.ai = true
			eng.log_line("  [color=#ff9c8f]The nightmare's eyes flash: it ignores %s's orders (a good soul has a 1 in 10 chance of this). Mount it now and it would bolt for Hades, a plane sealed for now, so it would throw its rider instead.[/color]" % eng.nm(c))
	_timer(eng, c, [o], hours * HOUR, "%s (figurine)" % str(fig.get("name", "Figurine")))
	eng.enter_initiative(c, [o])
	eng.fx("burst", o.pos, o.pos, "#e8d8a8", [], "buff")
	eng.log_line("%s speaks the command word and throws the figurine: it becomes %s, friendly and ready to obey (up to %s)." % [eng.nm(c), _a_an(str(Data.monster(mid).get("name", mid)).to_lower()), _span(hours * HOUR)])
	return true

static func _a_an(s: String) -> String:
	return ("an " if s.substr(0, 1) in ["a", "e", "i", "o", "u"] else "a ") + s

## The Ivory Goat of Traveling spends a charge for each hour (or part of one) it was a goat. `gone`: the goat being
## turned back now; otherwise only a goat that has already gone (time up, or 0 hit points) is settled.
static func _settle_goat(eng: EngineBase, _c: Dictionary, e: Dictionary, gone: Dictionary = {}) -> void:
	var fig: Dictionary = Inventory.effects(e).get("fig", {})
	if not fig.get("hourly", false):
		return
	var now := _clock(eng)
	if int(e.get("fcool", 0)) > 0 and int(e.fcool) <= now and _chg(e) <= 0:
		e.charges = 24   # a week has passed: all 24 charges are back
		e.erase("fcool")
	if not e.has("goat_t0") and gone.is_empty() and not figurines_out(eng, e).is_empty():
		for o in figurines_out(eng, e):
			e.goat_t0 = int(o.get("fig_t0", now))
	var outs := figurines_out(eng, e)
	if not gone.is_empty():
		e.goat_t0 = int(gone.get("fig_t0", now))
	elif not outs.is_empty() or not e.has("goat_c0"):
		return
	var t0 := int(e.get("goat_t0", now))
	var spent := maxi(1, int(ceil(float(now - t0) / HOUR)))
	e.charges = maxi(0, int(e.get("goat_c0", _chg(e))) - spent)
	e.erase("goat_c0")
	e.erase("goat_t0")
	if _chg(e) <= 0:
		e.fcool = now + int(fig.get("cool_days", 7)) * DAY

## The Ivory Goat of Terror on the map, if it is out.
static func _goat(eng: EngineBase, e: Dictionary) -> Dictionary:
	for o in figurines_out(eng, e):
		if o.has("horns"):
			return o
	return {}

# ================================================================ horns of valhalla

static func proficient_with(c: Dictionary, what: String) -> bool:
	if what == "":
		return true
	if what in ["simple", "martial"]:
		return what in c.get("weapon_prof", [])
	var ap = c.get("armor_prof", null)
	if ap is Array:
		return what in ap
	# Combatants don't carry their armor training: the classes that give medium armor.
	var cl: Dictionary = c.get("class_levels", {})
	for k in ["barbarian", "cleric", "druid", "fighter", "paladin", "ranger", "artificer"]:
		if int(cl.get(k, 0)) > 0:
			return true
	return false

static func _valhalla(eng: CombatEngine, c: Dictionary, e: Dictionary, horn: Dictionary) -> bool:
	var now := _clock(eng)
	if int(e.get("hcool", 0)) > now:
		return false
	eng.pay(c, "action")
	e.hcool = now + 7 * DAY
	var n := _roll(str(horn.get("dice", "2d4")))
	var ok := proficient_with(c, str(horn.get("req", "")))
	var made: Array = []
	for i in n:
		var o: Dictionary = eng.summon_creature(c, "berserker", c.pos, {"own_init": false, "dismissable": true, "name": "Einherjar"})
		if o.is_empty():
			break
		if eng.dist(c, o) > 60:
			o.dead = true
			o.gone = true
			break
		made.append(o)
	eng.purge_gone()
	if made.is_empty():
		eng.log_line("%s blows the horn, but there is no room for anyone to answer." % eng.nm(c))
		return true
	_timer(eng, c, made, HOUR, "Horn of Valhalla")
	if ok:
		eng.enter_initiative(c, made)
		eng.log_line("%s blows the %s: %d warrior spirits from Ysgard rise round them, axes ready, to fight at their command for an hour." % [eng.nm(c), Inventory.display_name(e), made.size()])
	else:
		for o in made:
			turn_hostile(eng, o)
		eng.log_line("[color=#ff9c8f]%s blows the %s: %d warrior spirits rise, see someone unworthy of the horn, and turn their axes on them![/color]" % [eng.nm(c), Inventory.display_name(e), made.size()])
		if not _combat(eng):
			eng.start_combat()
		else:
			for o in made:
				eng.join_initiative(o)
	eng.fx("burst", c.pos, c.pos, "#e8c070", [], "buff")
	return true

# ================================================================ bag of tricks

static func _tricks_out(eng: EngineBase, c: Dictionary, e: Dictionary) -> Array:
	return eng.all_combatants().filter(func(o): return str(o.get("tricks_uid", "")) == str(e.uid) and str(o.get("summoner", "")) == str(c.id) and eng.alive(o))

static func _tricks(eng: CombatEngine, c: Dictionary, e: Dictionary, table: Array, cell: Vector2i) -> bool:
	if _chg(e) <= 0 or table.is_empty() or cell.x < 0 or eng.dist_to_cell(c, cell) > 20:
		return false
	var r := Dice.d(table.size())
	var mid := str(table[r - 1])
	var o: Dictionary = eng.summon_creature(c, mid, cell, {"own_init": false, "dismissable": true})
	if o.is_empty():
		eng.log_line("[color=#888]There's no room for anything to come out of the ball there.[/color]")
		return false
	eng.pay(c, "action")
	e.charges = _chg(e) - 1
	o.tricks_uid = str(e.uid)
	_timer(eng, c, [o], until_dawn(eng), "Bag of Tricks (%s)" % str(o.name))
	eng.enter_initiative(c, [o])
	eng.fx("burst", o.pos, o.pos, "#d8b890", [], "buff")
	eng.log_line("%s pulls a fuzzy ball from the bag and throws it (%d): it becomes %s, which stays until the next dawn. (%d ball%s left today.)" % [eng.nm(c), r, _a_an(str(o.name).to_lower()), _chg(e), "" if _chg(e) == 1 else "s"])
	return true

# ================================================================ elementals

static func _elemental(eng: CombatEngine, c: Dictionary, e: Dictionary, el: Dictionary, cell: Vector2i) -> bool:
	var gem: bool = el.get("gem", false)
	if (not gem and _chg(e) <= 0) or cell.x < 0 or eng.dist_to_cell(c, cell) > 90:
		return false
	var mid := str(el.get("mid", ""))
	var o: Dictionary = eng.summon_creature(c, mid, cell, {"own_init": true, "dismissable": true})
	if o.is_empty():
		eng.log_line("[color=#888]There's no room for the elemental there.[/color]")
		return false
	eng.pay(c, "action")
	var what := "%s's %s" % [eng.nm(c), str(el.get("noun", "item"))]
	eng.start_concentration(c, "conjure_elemental", "Conjure Elemental (%s)" % str(el.get("noun", "item")))
	o.conc_summon = c.id + ":conjure_elemental"
	o.breaks_free = true
	o.wm_t0 = _clock(eng)
	eng.add_effect(c, {"name": "Conjure Elemental (%s)" % str(o.name), "tag": "summon_conc", "src": c.id, "spell": "conjure_elemental", "conc": true, "rounds": HOUR, "tick_cid": c.id})
	eng.enter_initiative(c, [o])
	eng.fx("burst", o.pos, o.pos, "#8fd07a", [], "buff")
	if gem:
		Inventory.take(c, str(e.uid), 1)
		c.gear_dirty = true
		eng.log_line("%s breaks the %s: %s pours out of it and waits for orders (while %s concentrates, up to an hour)." % [eng.nm(c), Inventory.display_name(e).to_lower(), _a_an(str(o.name).to_lower()), eng.nm(c)])
	else:
		e.charges = 0
		eng.log_line("%s speaks the command word over %s: %s rises and waits for orders (while they concentrate, up to an hour)." % [eng.nm(c), what, _a_an(str(o.name).to_lower())])
	return true

## Called when the concentration holding item elemental `o` ends (EngineBase._end_conc_summons): it breaks free and
## turns on its summoner for the rest of its hour. False when it should simply go (its hour is up anyway).
static func break_free(eng: EngineBase, o: Dictionary) -> bool:
	if not o.get("breaks_free", false) or o.get("dead", false) or int(o.get("hp", 0)) <= 0:
		return false
	var left := HOUR - (_clock(eng) - int(o.get("wm_t0", 0)))
	if left <= 0:
		return false
	o.erase("breaks_free")
	turn_hostile(eng, o)
	own_timer(eng, o, left, "Broke free")
	eng.log_line("  [color=#ff9c8f]%s is no longer bound: it breaks free and turns on whoever called it![/color]" % eng.nm(o))
	return true

# ================================================================ efreeti bottle

static func _efreeti_of(eng: EngineBase, c: Dictionary, e: Dictionary) -> Dictionary:
	for o in eng.all_combatants():
		if str(o.get("ef_uid", "")) == str(e.uid) and not o.get("dead", false) and not o.get("gone", false):
			return o
	return {}

static func _bottle_spent(eng: EngineBase, c: Dictionary, e: Dictionary, why: String) -> void:
	eng.log_line("  [color=#a59cb5]%s The Efreeti Bottle is only brass now.[/color]" % why)
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true

static func _efreeti(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	var now := _clock(eng)
	if not _efreeti_of(eng, c, e).is_empty() or int(e.get("ef_lock", 0)) > now:
		return false
	var at: Vector2i = cell if cell.x >= 0 and eng.dist_to_cell(c, cell) <= 30 else c.pos
	var mode := str(e.get("ef_mode", ""))
	var r := 0
	if mode == "":
		r = Dice.d(100)
		mode = "attack" if r <= 10 else ("serve" if r <= 90 else "wish")
		e.ef_mode = mode
	elif mode == "serve":
		e.ef_n = int(e.get("ef_n", 1)) + 1
		if int(e.ef_n) >= 4:
			eng.pay(c, "action")
			eng.log_line("%s pulls the stopper a fourth time: the efreeti bursts out in a roar of smoke and flame and is gone, free at last." % eng.nm(c))
			_bottle_spent(eng, c, e, "Its prisoner has escaped.")
			return true
	var o: Dictionary = eng.summon_creature(c, "efreeti", at, {"own_init": true, "dismissable": false, "name": "Efreeti"})
	if o.is_empty():
		eng.log_line("[color=#888]There's no room for the efreeti there.[/color]")
		return false
	eng.pay(c, "action")
	o.ef_uid = str(e.uid)
	eng.fx("burst", o.pos, o.pos, "#ff7a30", [], "fire")
	match mode:
		"attack":
			eng.log_line("%s pulls the stopper: thick smoke pours out and becomes an efreeti (%d), who attacks in fury!" % [eng.nm(c), r])
			turn_hostile(eng, o)
			o.ef_rounds = 5
			own_timer(eng, o, 5, "Five rounds of fury")
			e.ef_spent = true
			if not _combat(eng):
				eng.start_combat()
			else:
				eng.join_initiative(o)
		"serve":
			if int(e.get("ef_n", 0)) <= 0:
				e.ef_n = 1
			e.ef_lock = now + HOUR + DAY
			_timer(eng, c, [o], HOUR, "Efreeti's service")
			eng.enter_initiative(c, [o])
			eng.log_line("%s pulls the stopper%s: an efreeti billows out and bows. It serves for one hour, then returns to the bottle (opening %d of 3)." % [eng.nm(c), (" (%d)" % r) if r > 0 else "", int(e.ef_n)])
		"wish":
			e.wishes = 3
			_timer(eng, c, [o], HOUR, "The efreeti's wishes")
			o.no_attack = true
			eng.enter_initiative(c, [o])
			eng.log_line("%s pulls the stopper (%d): the efreeti, grateful to be free, offers three wishes (within the hour)." % [eng.nm(c), r])
	return true

## A Luck Blade-style wish from the efreeti was cast (Inventory.spend_wish).
static func wish_spent(eng: CombatEngine, c: Dictionary, e: Dictionary) -> void:
	e.wishes = maxi(0, int(e.get("wishes", 0)) - 1)
	eng.log_line("  The wish is granted (%d left)." % int(e.wishes))
	if int(e.wishes) <= 0:
		var o := _efreeti_of(eng, c, e)
		if not o.is_empty():
			eng._vanish(o, "  The efreeti laughs and is gone in a gust of hot smoke.")
		_bottle_spent(eng, c, e, "The last wish is spent.")

# ================================================================ iron flask

## Whether `t` is native to the plane the party is on (the Iron Flask only takes creatures from elsewhere).
static func native(eng: EngineBase, t: Dictionary) -> bool:
	var ty := str(t.get("type", Data.monster(str(t.get("monster_id", ""))).get("type", "")))
	if Realms.fey(eng.s.get("stream", {})):
		return ty in ["fey", "beast", "plant"]
	return not ty in ["fiend", "celestial", "elemental", "fey"]

static func _flask_trap(eng: CombatEngine, c: Dictionary, e: Dictionary, t: Dictionary) -> bool:
	if t.is_empty() or t.id == c.id or eng.dist(c, t) > 60 or not eng.can_see(c, t):
		return false
	eng.pay(c, "action")
	eng.log_line("%s speaks the Iron Flask's command word at %s." % [eng.nm(c), eng.nm(t)])
	if native(eng, t) or str(t.get("kind", "")) == "pc":
		eng.log_line("  Nothing happens: %s belongs to this plane." % eng.nm(t))
		return true
	var adv: bool = t.get("flask_known", false)
	var ok: bool = eng.saving_throw(t, "wis", FLASK_DC, c, {"magic": true, "adv": adv})
	if ok:
		eng.log_line("  %s resists the pull of the flask." % eng.nm(t))
		return true
	e.held = {"mid": str(t.get("monster_id", "")), "name": str(t.name), "hp": int(t.hp), "max_hp": int(t.max_hp)}
	eng.fx("burst", t.pos, c.pos, "#a0a0b0", [], "buff")
	eng._vanish(t, "  [color=#ffd166]%s is drawn into the Iron Flask, and the stopper seals it in.[/color]" % eng.nm(t))
	eng.purge_gone()
	c.gear_dirty = true
	return true

static func _flask_free(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if not e.get("held", null) is Dictionary:
		return false
	var h: Dictionary = e.held
	var at: Vector2i = cell if cell.x >= 0 and eng.dist_to_cell(c, cell) <= 30 else c.pos
	var o: Dictionary = eng.summon_creature(c, str(h.get("mid", "")), at, {"own_init": true, "dismissable": false, "name": str(h.get("name", ""))})
	if o.is_empty():
		eng.log_line("[color=#888]There's no room for it to come out there.[/color]")
		return false
	eng.pay(c, "action")
	if int(h.get("max_hp", 0)) > 0:
		o.hp = clampi(int(h.get("hp", o.max_hp)), 1, int(o.max_hp))
	o.flask_known = true
	o.flask_until = _clock(eng) + HOUR
	o.vanishes = false
	e.erase("held")
	c.gear_dirty = true
	eng.enter_initiative(c, [o])
	eng.fx("burst", o.pos, o.pos, "#a0a0b0", [], "buff")
	eng.log_line("%s speaks the command word and unstoppers the Iron Flask: %s spills out. For one hour it is friendly and obeys (it defends itself, and won't throw its life away)." % [eng.nm(c), eng.nm(o)])
	return true

## A creature let out of the Iron Flask whose hour is up acts as it likes: the evil and the wild turn on the party;
## the rest go their way.
static func _flask_hour_up(eng: EngineBase, o: Dictionary) -> void:
	o.erase("flask_until")
	var m: Dictionary = Data.monster(str(o.get("monster_id", "")))
	var al := Rules.monster_alignment(m) if not m.is_empty() else ""
	if Rules.moral_axis(al) == "e" or al in ["", "u"] and str(o.get("type", "")) in ["fiend", "elemental"]:
		turn_hostile(eng, o)
		o.erase("summoner")
		o.kind = "monster"
		eng.log_line("[color=#ff9c8f]%s's hour of service is over, and it turns on the party.[/color]" % eng.nm(o))
	else:
		if eng.has_method("_vanish"):
			eng.call("_vanish", o, "%s's hour of service is over: it goes its own way." % eng.nm(o))

# ================================================================ candles of invocation

## The lit-candle effect candle `e` has on `c` ({} when it isn't lit).
static func _candle_fx(c: Dictionary, e: Dictionary) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == "wm_candle" and str(x.get("uid", "")) == str(e.uid):
			return x
	return {}

## Rounds of burning the candle has left.
static func _burn_left(eng: EngineBase, e: Dictionary) -> int:
	var burn := int(e.get("burn", CANDLE_ROUNDS))
	if e.has("lit_at"):
		burn -= _clock(eng) - int(e.lit_at)
	return maxi(0, burn)

static func _candle(eng: CombatEngine, c: Dictionary, e: Dictionary, align: String) -> bool:
	if not _candle_fx(c, e).is_empty():
		_candle_out(eng, c, e)
		eng.log_line("%s snuffs the Candle of Invocation (%s of burning left)." % [eng.nm(c), _span(int(e.burn))])
		return true
	if _burn_left(eng, e) <= 0:
		return false
	eng.pay(c, "action")
	e.lit_at = _clock(eng)
	eng.add_effect(c, {"name": "Candle of Invocation (%s)" % Rules.alignment_name(align),
		"tag": "wm_candle", "align": align, "uid": str(e.uid), "src": c.id, "rounds": 99999, "tick_cid": "none",
		"light_ft": 30, "light_bright": 0, "light_level": 0})
	c.gear_dirty = true
	eng.log_line("%s lights the Candle of Invocation: within 30 feet of its dim light, creatures of its alignment have advantage on attack rolls, saving throws and ability checks, and its clerics and druids cast 1st-level spells without a slot (%s of burning left)." % [eng.nm(c), _span(_burn_left(eng, e))])
	return true

static func _candle_out(eng: EngineBase, c: Dictionary, e: Dictionary) -> void:
	e.burn = _burn_left(eng, e)
	e.erase("lit_at")
	var x := _candle_fx(c, e)
	if not x.is_empty():
		c.effects.erase(x)

# ================================================================ planes, gates and plane shift

## Whether the party can go to plane `to` now (logs why not). `trip`: the party itself goes (not in a fight).
static func _plane_ok(eng: EngineBase, c: Dictionary, to: String, trip := false) -> bool:
	if not PLANES.has(to):
		return false
	if not bool(PLANES[to][1]):
		eng.log_line("[color=#a59cb5]%s is sealed for now: the magic finds no way through.[/color]" % str(PLANES[to][0]).capitalize())
		return false
	var st: Dictionary = eng.s.get("stream", {})
	if trip and _combat(eng):
		eng.log_line("[color=#888]Not in the middle of a fight.[/color]")
		return false
	if Realms.on(st):
		if to == Realms.realm_of(st):
			eng.log_line("[color=#888]You're already in %s.[/color]" % str(PLANES[to][0]))
			return false
		if to == "feywild" and Adventure.gen(st) < 10:
			eng.log_line("[color=#a59cb5]This world has no Feywild.[/color]")
			return false
	return true

## A shimmering portal onto plane `to` near `at` for `rounds` (0: until folded up). `well_cid`: the Well of Many
## Worlds' owner. Crossing it is Session's (Realms.is_crossing).
static func open_gate(eng: CombatEngine, c: Dictionary, at: Vector2i, to: String, rounds: int, well_cid: String) -> Dictionary:
	var spot: Vector2i = at
	if not MapObjects.at(eng.s, spot).is_empty() or not eng.creature_at(spot, "").is_empty() or eng.cell(spot) != FLOOR:
		spot = _spot(eng, at)
	if spot.x < 0:
		eng.log_line("[color=#888]There's no room for the portal.[/color]")
		return {}
	var gid: String = eng.new_id("g")
	var o := MapObjects.make("planar_gate", spot, FLOOR, {"name": "Portal to %s" % str(PLANES[to][0]).trim_prefix("the "), "to": to, "cross": "wm:" + gid,
		"nid": "wm_gate:" + gid, "role": "planar_gate", "icon": "scroll", "color": "#9a7aff", "by": str(c.id),
		"greet": "A shimmering circle hangs in the air. Through it you glimpse %s." % str(PLANES[to][0])})
	if rounds > 0:
		o.wm_until = _clock(eng) + rounds
	if well_cid != "":
		o.well_cid = well_cid
		o.name = "Well of Many Worlds (to %s)" % str(PLANES[to][0]).trim_prefix("the ")
	MapObjects.place(eng, o)
	eng.fx("burst", spot, spot, "#9a7aff", [], "buff")
	return o

## The party goes to plane `to` (Session moves everyone: Adventure maps are made afresh there). `random`: somewhere
## random on it, not the spot that matches this one.
static func plane_trip(eng: EngineBase, c: Dictionary, to: String, how: String, random: bool) -> void:
	eng.s.plane_trip = {"to": to, "by": str(c.id), "how": how, "random": random}

## An unwilling creature plane-shifted away: a monster is gone; a party member is lost there for the DM to bring back.
static func _send_away(eng: CombatEngine, t: Dictionary, to: String) -> void:
	if str(t.get("team", "")) == "party" and str(t.get("kind", "")) == "pc":
		eng.add_effect(t, {"name": "Sent to %s" % str(PLANES[to][0]), "tag": "wm_away", "cond": "banished", "src": t.id, "rounds": 99999, "tick_cid": "none"})
		eng.log_line("  [color=#ff9c8f]%s vanishes to %s. (The DM decides how they find their way back.)[/color]" % [eng.nm(t), PLANES[to][0]])
		return
	eng._vanish(t, "  [color=#ffd166]%s vanishes, sent to %s.[/color]" % [eng.nm(t), PLANES[to][0]])
	eng.purge_gone()

## A portal was used to cross (Session). The Well of Many Worlds comes back to its owner, folded, usable again
## after 1d8 hours.
static func gate_used(eng: EngineBase, o: Dictionary) -> void:
	var cid := str(o.get("well_cid", ""))
	if cid == "":
		return
	var w: Dictionary = eng.C(cid)
	if w.is_empty():
		return
	_well_back(eng, o, w)

# ================================================================ bag of beans

static func _plant(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if _chg(e) <= 0 or cell.x < 0 or eng.dist_to_cell(c, cell) > 5:
		return false
	if not eng.cell(cell) in [FLOOR, DIFFICULT]:
		eng.log_line("[color=#888]Plant it in open ground.[/color]")
		return false
	if dm_picks(eng) and not eng.s.get("bean_wait", []).is_empty():
		return false
	eng.pay(c, "action")
	e.charges = _chg(e) - 1
	c.gear_dirty = true
	eng.log_line("%s presses a bean into the earth and waters it. (%d left in the bag.)" % [eng.nm(c), _chg(e)])
	if dm_picks(eng):
		var w: Array = eng.s.get("bean_wait", [])
		w.append({"id": eng.new_id("b"), "cid": str(c.id), "cell": cell, "item": "bag_of_beans"})
		eng.s.bean_wait = w
		eng.log_line("  [color=#c8b0ff]The DM decides what grows from it.[/color]")
		return true
	var key := _pick_bean(Dice.d(100))
	_bean_soon(eng, str(c.id), cell, key)
	return true

## The BEANS key for d100 roll `r`.
static func _pick_bean(r: int) -> String:
	for row in BEANS:
		if r <= int(row[0]):
			return str(row[1])
	return "beanstalk"

## The bean does its work a minute after it was planted: at once out of a fight (a minute passes), after 10 rounds
## in one.
static func _bean_soon(eng: CombatEngine, cid: String, cell: Vector2i, key: String) -> void:
	if _combat(eng):
		var due: Array = eng.s.get("bean_due", [])
		due.append({"cid": cid, "cell": cell, "key": key, "at": _clock(eng) + MINUTE})
		eng.s.bean_due = due
		eng.log_line("  [color=#999]Something stirs in the soil...[/color]")
		return
	eng.pass_time(MINUTE)
	resolve_bean(eng, cid, cell, key)

## The DM's answer to a waiting bean (Session "dm_bean"): `pick` a BEANS index, or -1 to roll.
static func dm_bean(eng: CombatEngine, id: String, pick: int) -> bool:
	var w: Array = eng.s.get("bean_wait", [])
	for i in w.size():
		if str(w[i].get("id", "")) != id:
			continue
		var b: Dictionary = w[i]
		w.remove_at(i)
		var key := ""
		if pick >= 0 and pick < BEANS.size():
			key = str(BEANS[pick][1])
			eng.log_line("[color=#c8b0ff]The DM chooses what the bean grows.[/color]")
		else:
			var r := Dice.d(100)
			key = _pick_bean(r)
			eng.log_line("[color=#c8b0ff]The DM rolls for the bean: %d.[/color]" % r)
		var cell: Vector2i = b.cell if b.get("cell", null) is Vector2i else Vector2i(-1, -1)
		_bean_soon(eng, str(b.get("cid", "")), cell, key)
		return true
	return false

static func _bean_label(key: String) -> String:
	for row in BEANS:
		if str(row[1]) == key:
			return str(row[2])
	return key

## What a planted bean grows (DMG table), at `cell`. `cid`: who planted it.
static func resolve_bean(eng: CombatEngine, cid: String, cell: Vector2i, key: String) -> void:
	var c: Dictionary = eng.C(cid)
	var who := eng.nm(c) if not c.is_empty() else "someone"
	var near: Vector2i = cell if cell.x >= 0 else (c.pos if not c.is_empty() else Vector2i.ZERO)
	eng.log_line("[color=#b8e08a]🌱 The bean sprouts: %s.[/color]" % _bean_label(key))
	match key:
		"toadstools":
			var n := _roll("5d4")
			var spot := _spot(eng, near)
			if spot.x >= 0:
				MapObjects.place(eng, MapObjects.make("pile", spot, FLOOR, {"loot": {"gear": [{"id": "bean_toadstool", "qty": n}]}}))
			eng.log_line("  %d toadstools: eaten, each is either poison or a warm rush of strength (odd or even, 1d6)." % n)
		"geyser":
			var what: String = GEYSER[Dice.d(GEYSER.size()) - 1]
			eng.log_line("  A geyser of %s shoots 30 feet into the air for %d rounds, then dies away." % [what, Dice.d(12)])
			eng.fx("burst", near, near, "#80c0ff", [], "buff")
		"treant":
			if Dice.d(2) == 1:
				var t := foe(eng, "treant", near)
				if not t.is_empty():
					eng.log_line("  [color=#ff9c8f]The treant is chaotic evil: it attacks![/color]")
					if not _combat(eng):
						eng.start_combat()
			else:
				_bean_object(eng, near, "Treant", "A treant, good-natured, stretches its limbs and greets %s." % who, "tree", "#5a8a3a")
		"statue":
			_bean_object(eng, near, "Statue of %s" % who, "A stone statue in %s's likeness, which hurls verbal threats at %s and never stops (24 hours)." % [who, who], "statue", "#9a9a9a", DAY)
			eng.log_line("  The statue rises in %s's likeness and hurls threats at them. It crumbles in 24 hours." % who)
		"campfire":
			var spot2 := _spot(eng, near)
			if spot2.x >= 0:
				var lamp := MapObjects.make_lamp(spot2, 20, 20, {"name": "Blue campfire"})
				lamp.wm_until = _clock(eng) + DAY
				lamp.color = "#6aa0ff"
				MapObjects.place(eng, lamp)
			eng.log_line("  A campfire with blue flames that give no heat springs up, and burns for 24 hours.")
		"shriekers":
			var n2 := Dice.d(6) + 6
			var made := 0
			for i in n2:
				if not foe(eng, "shrieker", near).is_empty():
					made += 1
			eng.log_line("  %d shriekers sprout; they shriek when anything comes near." % made)
		"toads":
			var n3 := Dice.d(4) + 8
			var made2: Array = []
			for i in n3:
				var o: Dictionary = eng.summon_creature(c if not c.is_empty() else {"id": "", "pos": near, "team": "party", "owner": 1}, "pink_toad", near, {"own_init": false, "no_attack": true, "dismissable": false, "name": "Pink Toad"})
				if o.is_empty():
					break
				o.pink_toad = true
				o.ai = true
				made2.append(o)
			eng.log_line("  %d bright pink toads crawl forth. Touch one and it turns into a monster for a minute." % made2.size())
		"bulette":
			var b := foe(eng, "bulette", near)
			if not b.is_empty():
				eng.log_line("  [color=#ff9c8f]The ground heaves: a hungry bulette bursts out of it![/color]")
				if not _combat(eng):
					eng.start_combat()
		"tree":
			var total := Dice.d(10) + 20
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			var gear: Array = []
			var magic := Dice.d(8)
			var pool := ["potion_healing", "potion_greater_healing", "potion_climbing", "potion_water_breathing", "potion_heroism", "potion_resistance", "potion_animal_friendship", "potion_growth"]
			for i in magic:
				var pid: String = pool[rng.randi() % pool.size()]
				if Data.item(pid).is_empty():
					pid = "potion_healing"
				var m: Dictionary = Inventory.make_magic(rng, pid)
				if m.is_empty():
					m = {"id": pid, "qty": 1}
				m.label = "Glowing fruit"
				gear.append(m)
			gear.append({"id": "potion_poison", "qty": 1, "label": "Glowing fruit"})
			gear.append({"id": "bean_fruit", "qty": maxi(1, total - magic - 1)})
			var spot3 := _spot(eng, near)
			if spot3.x >= 0:
				MapObjects.place(eng, MapObjects.make("pile", spot3, FLOOR, {"loot": {"gear": gear}}))
			eng.log_line("  A fruit tree shoots up and drops %d fruit: %d glow faintly (potions, one of them poison); the rest are only fruit." % [total, magic + 1])
		"eggs":
			var n4 := Dice.d(4) + 3
			var spot4 := _spot(eng, near)
			if spot4.x >= 0:
				MapObjects.place(eng, MapObjects.make("pile", spot4, FLOOR, {"loot": {"gear": [{"id": "bean_egg", "qty": n4}]}}))
			eng.log_line("  A nest of %d speckled eggs. Whoever eats one makes a DC 20 Constitution save: a lasting boost to their weakest ability, or a burst of force." % n4)
		"pyramid":
			_pyramid(eng, near)
		"beanstalk":
			_bean_object(eng, near, "Giant beanstalk", "A beanstalk thick as a tower, climbing out of sight into the clouds. (Where it leads is the DM's to say.)", "tree", "#4a9a3a")
			eng.log_line("  A beanstalk erupts upward, growing as high as the DM likes: climb it to see where it goes.")

## A friendly thing a bean grew: a map object to look at and talk to.
static func _bean_object(eng: CombatEngine, at: Vector2i, name: String, greet: String, icon: String, color: String, rounds := 0) -> void:
	var spot := _spot(eng, at)
	if spot.x < 0:
		return
	var o := MapObjects.make("npc", spot, FLOOR, {"name": name, "greet": greet, "icon": icon, "color": color, "nid": "wm_bean:" + str(spot), "role": "bean"})
	if rounds > 0:
		o.wm_until = _clock(eng) + rounds
	MapObjects.place(eng, o)

## A pyramid bursts from the ground: walls in a ring 12 squares across (a doorway on the south side), a mummy lord in
## the middle, its treasure in a chest beside it.
static func _pyramid(eng: CombatEngine, at: Vector2i) -> void:
	var half := 6
	for dy in range(-half, half + 1):
		for dx in range(-half, half + 1):
			if absi(dx) != half and absi(dy) != half:
				continue
			if dy == half and absi(dx) <= 1:
				continue
			var p := at + Vector2i(dx, dy)
			if eng.in_bounds(p) and eng.creature_at(p, "").is_empty() and MapObjects.at(eng.s, p).is_empty():
				eng.set_cell(p, WALL)
	var ml := foe(eng, "mummy_lord", at)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var spot := _spot(eng, at + Vector2i(1, 0))
	if spot.x >= 0:
		MapObjects.place(eng, MapObjects.make("chest", spot, FLOOR, {"loot": {"gp": 500 + Dice.d(10) * 100, "gear": [{"id": "gem_100", "qty": Dice.d(6)}, {"id": "art_250", "qty": Dice.d(3)}]}}))
	eng.log_line("  A pyramid of sandstone heaves up out of the earth: a doorway on its south face. Inside, a sarcophagus opens%s..." % ("" if ml.is_empty() else ": a mummy lord wakes"))
	if not ml.is_empty() and not _combat(eng):
		ml.sleeping = false

static func _dump_beans(eng: CombatEngine, c: Dictionary, e: Dictionary) -> bool:
	if _chg(e) <= 0:
		return false
	eng.pay(c, "action")
	eng.log_line("[color=#ff9c8f]%s tips out the Bag of Beans: the beans burst in a 10-foot sphere of flame (DC 15 Dexterity)![/color]" % eng.nm(c))
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true
	var hit: Array = [c]
	for o in eng.all_combatants():
		if o.id != c.id and o.has("pos") and eng.alive(o) and eng.dist(c, o) <= 10:
			hit.append(o)
	var dmg := _roll("5d4")
	eng.fx("burst", c.pos, c.pos, "#ff7a30", [], "fire")
	for t in hit:
		var ok: bool = eng.saving_throw(t, "dex", 15, {}, {"magic": true})
		eng.apply_damage(t, [{"amount": eng.save_dmg(t, "dex", ok, dmg), "type": "fire"}], {}, {"magic": true})
	return true

# ================================================================ crystal balls

## The scrying effect crystal ball `e` keeps on `c` ({} when none).
static func _scry_of(c: Dictionary, e: Dictionary) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == "wm_scry" and str(x.get("uid", "")) == str(e.uid):
			return x
	return {}

## Whom `c` could scry: every other creature on the map (or beyond sight on it).
static func scry_targets(eng: EngineBase, c: Dictionary) -> Array:
	return eng.all_combatants().filter(func(t): return t.id != c.id and t.has("pos") and eng.alive(t) and str(t.get("summoner", "")) != str(c.id) and not t.get("illusion", false))

## How well `c` knows `t` (DMG scrying): 0 familiar (the party), 1 met (in sight now), 2 only heard of.
static func _knows(eng: EngineBase, c: Dictionary, t: Dictionary) -> int:
	if str(t.get("team", "")) == str(c.get("team", "")):
		return 0
	if eng.can_see(c, t):
		return 1
	return 2

## Creatures within 30 feet of the sensor (the scrying target included).
static func _near_sensor(eng: EngineBase, c: Dictionary, sc: Dictionary) -> Array:
	var t: Dictionary = eng.C(str(sc.get("target", "")))
	if t.is_empty() or not t.has("pos"):
		return []
	return eng.all_combatants().filter(func(o): return o.id != c.id and o.has("pos") and eng.alive(o) and eng.dist(t, o) <= 30)

static func _scry(eng: CombatEngine, c: Dictionary, e: Dictionary, tid: String) -> bool:
	var t: Dictionary = eng.C(tid)
	if t.is_empty() or _combat(eng) or not _scry_of(c, e).is_empty() or not t in scry_targets(eng, c):
		return false
	var now := _clock(eng)
	if int(t.get("scry_immune", {}).get(str(c.id), 0)) > now:
		eng.log_line("[color=#888]%s resisted your scrying today: it can't be scried by you again until tomorrow.[/color]" % eng.nm(t))
		return false
	var ball := str(Inventory.effects(e).get("ball", ""))
	eng.pay(c, "action")
	eng.log_line("%s gazes into the crystal ball for ten minutes, seeking %s..." % [eng.nm(c), eng.nm(t)])
	eng.pass_time(MINUTE)
	var k := _knows(eng, c, t)
	var dc: int = SCRY_DC + [5, 0, -5][k]
	var willing := str(t.get("team", "")) == str(c.get("team", ""))
	if not willing and eng.saving_throw(t, "wis", dc, c, {"spell": true}):
		var imm: Dictionary = t.get("scry_immune", {}).duplicate()
		imm[str(c.id)] = now + DAY
		t.scry_immune = imm
		eng.log_line("  The mists in the ball won't clear: %s resists (DC %d). No scrying it again for 24 hours." % [eng.nm(t), dc])
		return true
	eng.start_concentration(c, "scrying", "Scrying (%s)" % eng.nm(t))
	eng.add_effect(c, {"name": "Scrying: %s" % eng.nm(t), "tag": "wm_scry", "target": str(t.id), "ball": ball, "uid": str(e.uid), "src": c.id,
		"conc": true, "spell": "scrying", "rounds": SCRY_ROUNDS, "tick_cid": c.id})
	eng.log_line("  [color=#c8b0ff]The ball clears: an invisible sensor appears beside %s and follows it. %s sees through it (up to 10 minutes, concentration).[/color]" % [eng.nm(t), eng.nm(c)])
	if ball == "true":
		eng.log_line("  [color=#999]The ball's truesight goes with the sensor.[/color]")
	if ball == "telepathy":
		eng.log_line("  [color=#999]%s can speak telepathically with creatures within 30 feet of the sensor.[/color]" % eng.nm(c))
	for o in _near_sensor(eng, c, {"target": t.id}):
		if sees_invisible(o):
			eng.log_line("  [color=#999]%s sees a luminous orb the size of a fist hanging in the air nearby.[/color]" % eng.nm(o))
	return true

## Whether creature `o` sees invisible things (it would see a scrying sensor as a glowing orb).
static func sees_invisible(o: Dictionary) -> bool:
	var sn := str(o.get("senses", "")).to_lower()
	if "truesight" in sn or "see invisible" in sn or "sees invisible" in sn:
		return true
	var tg = o.get("tags", {})
	if tg is Dictionary and (tg.has("see_invisible") or tg.has("see_invisible_60")):
		return true
	for x in o.get("effects", []):
		if x.get("spell", "") in ["see_invisibility", "true_seeing"] or x.get("mods", {}).has("see_invisible_ft"):
			return true
	return false

static func end_scry(eng: EngineBase, c: Dictionary, sx: Dictionary, line: String) -> void:
	c.effects.erase(sx)
	if str(c.get("conc", {}).get("spell", "")) == "scrying":
		c.conc = {}
	if line != "":
		eng.log_line(line)

# ================================================================ deck of illusions

static func _illusion(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	var cards: Array = e.get("cards", [])
	if cards.is_empty() or cell.x < 0 or eng.dist_to_cell(c, cell) > 30:
		return false
	eng.pay(c, "action")
	var pick := randi() % cards.size()
	var card: Array = CARDS[int(cards[pick])]
	cards.remove_at(pick)
	e.cards = cards
	c.gear_dirty = true
	var made := 0
	for row in card[2]:
		for i in int(row[1]):
			var nm := str(card[3])
			if nm == "@owner":
				nm = str(c.name)
			var o: Dictionary = eng.summon_creature(c, str(row[0]), cell, {"own_init": false, "no_attack": true, "dismissable": true, "name": nm})
			if o.is_empty():
				break
			o.illusion = true
			o.card = cell
			o.speed = {"walk": 0} if o.get("speed", null) is Dictionary else 0
			if str(card[3]) == "@owner":
				for key in ["token", "portrait", "color"]:
					if c.has(key):
						o[key] = c[key]
			made += 1
	eng.fx("burst", cell, cell, "#e0c0ff", [], "buff")
	eng.log_line("%s draws the %s and throws it: the illusion of %s appears and stays until it is dispelled. %s" % [eng.nm(c), str(card[0]), str(card[1]),
		"(It can do no harm; a weapon or spell that touches it shows it for what it is.)" if made > 0 else "There's no room for it, and it flickers out."])
	return true

## A real creature touched an illusion from the deck (an attack or spell hit it): it fades. True when `t` was one.
static func pop_illusion(eng: EngineBase, t: Dictionary) -> bool:
	if not t.get("illusion", false) or t.get("gone", false):
		return false
	eng._vanish(t, "  [color=#c8b0ff]It passes straight through: the %s was only an illusion, and it fades.[/color]" % str(t.name).to_lower())
	eng.purge_gone()
	return true

# ================================================================ horn of blasting

static func _blast(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if cell.x < 0:
		return false
	eng.pay(c, "action")
	var cells: Array = eng.area_cells(c, {"shape": "cone", "size": 30}, cell, true)
	var hit: Array = eng.creatures_in_cells(cells, str(c.id))
	eng.log_line("%s blows the Horn of Blasting: a deafening blast rolls out in a 30-foot cone (DC %d Constitution)." % [eng.nm(c), BLAST_DC])
	eng.fx("cone", c.pos, cell, "#d0d0ff", cells, "thunder")
	for t in hit:
		var crystal := "crystal" in str(t.get("name", "")).to_lower() or "glass" in str(t.get("name", "")).to_lower()
		var ok: bool = eng.saving_throw(t, "con", BLAST_DC, c, {"magic": true, "dis": crystal})
		var dmg := _roll("10d6" if crystal else "5d6")
		eng.apply_damage(t, [{"amount": dmg / 2 if ok else dmg, "type": "thunder"}], c, {"magic": true})
		if not ok and eng.alive(t):
			eng.add_effect(t, {"name": "Deafened (Horn of Blasting)", "cond": "deafened", "src": c.id, "rounds": 10, "tick_cid": t.id, "tick_on": "end"})
	if Dice.d(100) <= 20:
		eng.log_line("[color=#ff9c8f]The horn splits with a crack and explodes in %s's hands![/color]" % eng.nm(c))
		Inventory.take(c, str(e.uid), 1)
		c.gear_dirty = true
		eng.apply_damage(c, [{"amount": _roll("10d6"), "type": "fire"}], {}, {"magic": true})
	return true

# ================================================================ necklace of prayer beads

## One action for each kind of bead still unused today (cast as a bonus action, no slot).
static func _bead_actions(eng: CombatEngine, c: Dictionary, e: Dictionary, desc: String, out: Array) -> void:
	var seen := {}
	for b in e.get("beads", []):
		var k := str(b.get("k", ""))
		if seen.has(k) or not BEADS.has(k):
			continue
		seen[k] = true
		var free := _bead_free(e, k) >= 0
		for sl in BEADS[k][1]:
			var sid := str(sl[0])
			var lvl := int(sl[1])
			var sp := Data.spell(sid)
			if sp.is_empty():
				continue
			var a: Dictionary = {}
			if sp.get("combat", null) is Dictionary:
				a = Inventory._cast_action(eng, c, e, sid, lvl, {"multi": true, "level": lvl})
				if a.is_empty():
					continue
				a.id = "inv:cast:%s:%s" % [str(e.uid), sid]
				a.cost = "bonus"
				a.wm_bead = k
				a.slots = [lvl]
				a.free_at = 0
				a.innate = false
				a.name = "%s: %s" % [str(BEADS[k][0]), str(sp.name)]
				a.enabled = true
				a.reason = ""
			else:
				a = _mk(eng, e, "bead_n:" + k, "%s: %s" % [str(BEADS[k][0]), str(sp.name)], "bonus", "self", 0, "%s %s" % [str(sp.get("desc", "")).left(200), desc.left(120)])
			if not free:
				_off(a, "This bead is spent until dawn")
			elif _combat(eng) and c.get("turn", {}).get("bonus_used", false):
				_off(a, "Your bonus action is spent")
			out.append(a)

## The index of an unused bead of kind `kind` (-1 for none).
static func _bead_free(e: Dictionary, kind: String) -> int:
	var beads: Array = e.get("beads", [])
	for i in beads.size():
		if str(beads[i].get("k", "")) == kind and not beads[i].get("used", false):
			return i
	return -1

## A bead's spell was cast (Inventory's item-cast spending): that bead is spent until dawn.
static func spend_bead(_eng: EngineBase, _c: Dictionary, e: Dictionary, a: Dictionary) -> bool:
	var i := _bead_free(e, str(a.get("wm_bead", "")))
	if i < 0:
		return false
	e.beads[i].used = true
	return true

# ================================================================ robe of scintillating colors

static func _scintillate(eng: CombatEngine, c: Dictionary, e: Dictionary) -> bool:
	eng.pay(c, "action")
	e.charges = _chg(e) - 1
	c.gear_dirty = true
	eng.add_effect(c, {"name": "Scintillating colors", "tag": "wm_scint", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end",
		"mods": {"grants_disadvantage": true}, "light_ft": 60, "light_bright": 30, "light_level": 99})
	eng.log_line("%s's robe bursts into a shifting pattern of dazzling hues (DC 15 Wisdom for all who see it within 30 feet). Attacks against them have disadvantage until the end of their next turn." % eng.nm(c))
	eng.fx("burst", c.pos, c.pos, "#ff80ff", [], "buff")
	for t in eng.all_combatants():
		if t.id == c.id or not t.has("pos") or not eng.alive(t) or eng.dist(c, t) > 30 or not eng.can_see(t, c):
			continue
		if not eng.saving_throw(t, "wis", 15, c, {"magic": true, "cond": "stunned"}):
			eng.add_effect(t, {"name": "Stunned (scintillating colors)", "cond": "stunned", "src": c.id, "rounds": 2, "tick_cid": c.id, "tick_on": "end"})
			eng.log_line("  %s is stunned by the colors." % eng.nm(t))
	return true

# ================================================================ robe of useful items

static func _patch_actions(eng: CombatEngine, c: Dictionary, e: Dictionary, out: Array) -> void:
	var p: Dictionary = e.get("patches", {})
	var held: Array = []
	var placed: Array = []
	for k in p:
		if int(p[k]) <= 0 or not PATCHES.has(k):
			continue
		var row := [str(k), "%s (%d)" % [str(PATCHES[k][0]), int(p[k])]]
		if bool(PATCHES[k][1]):
			placed.append(row)
		else:
			held.append(row)
	var a := _mk(eng, e, "patch", "Robe of Useful Items: pull off a patch", "action", "self", 0, "Detach a patch: it becomes the real thing in your hand.")
	a.choices = held
	a.choice_key = "patch"
	a.choice_title = "Which patch?"
	if held.is_empty():
		_off(a, "No such patches left")
	out.append(a)
	var b := _mk(eng, e, "patch_place", "Robe of Useful Items: place a patch", "action", "point", 10, "Detach a patch and toss it down: it becomes the real thing there (a door, a pit, a horse, a rowboat, a pair of mastiffs or a window).")
	b.choices = placed
	b.choice_key = "patch"
	b.choice_title = "Which patch?"
	if placed.is_empty():
		_off(b, "No such patches left")
	out.append(b)

static func _patch(eng: CombatEngine, c: Dictionary, e: Dictionary, key: String, cell: Vector2i) -> bool:
	var p: Dictionary = e.get("patches", {})
	if int(p.get(key, 0)) <= 0 or not PATCHES.has(key):
		return false
	var at: Vector2i = cell if cell.x >= 0 else c.pos
	if bool(PATCHES[key][1]) and (cell.x < 0 or eng.dist_to_cell(c, cell) > 10):
		return false
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var got := ""
	match key:
		"dagger": Inventory.add(c, "dagger", 1)
		"lantern": Inventory.add(c, "lantern_bullseye", 1)
		"mirror": Inventory.add(c, "mirror_steel", 1)
		"pole": Inventory.add(c, "pole", 1)
		"rope": Inventory.add(c, "rope_hempen", 1)
		"sack": Inventory.add(c, "sack", 1)
		"gold": Inventory.give_coins(c, {"gp": 100})
		"coffer": Inventory.add(c, "art_250", 1, {"label": "Silver coffer", "price": 500})
		"gems":
			Inventory.add(c, "gem_100", 10)
		"ladder": Inventory.add(c, "ladder", 1)
		"potions": Inventory.add(c, "potion_healing", 4)
		"ram": Inventory.add(c, "ram_portable", 1)
		"scroll":
			var lvl := rng.randi_range(1, 3)
			var sid := Inventory.random_scroll_spell(rng, lvl)
			Inventory.add(c, "spell_scroll_%d" % lvl, 1, {"spell": sid})
			got = " (%s)" % str(Data.spell(sid).get("name", sid))
		"door":
			if eng.cell(at) == WALL or not eng.creature_at(at, "").is_empty() or not MapObjects.at(eng.s, at).is_empty():
				eng.log_line("[color=#888]The door needs an open square.[/color]")
				return false
			MapObjects.place(eng, MapObjects.make("iron_door", at, FLOOR, {"open": false}))
		"pit":
			var n := 0
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var q: Vector2i = at + d
				if eng.in_bounds(q) and eng.cell(q) in [FLOOR, DIFFICULT] and MapObjects.at(eng.s, q).is_empty():
					eng.set_cell(q, PIT)
					n += 1
			if n == 0:
				return false
		"horse":
			var hz := Hauling.buy_animal(eng, c, "riding_horse")
			if hz.is_empty():
				return false
		"rowboat":
			if Hauling.place_vehicle(eng, c, "rowboat", at).is_empty():
				return false
		"mastiffs":
			for i in 2:
				var m: Dictionary = eng.summon_creature(c, "mastiff", at, {"own_init": false, "dismissable": false, "name": "Mastiff"})
				if not m.is_empty():
					m.vanishes = false
					eng.enter_initiative(c, [m])
		"window":
			pass
	if true:
		eng.pay(c, "action")
	p[key] = int(p[key]) - 1
	e.patches = p
	c.gear_dirty = true
	eng.log_line("%s pulls a patch off the Robe of Useful Items: it becomes %s%s." % [eng.nm(c), str(PATCHES[key][0]).to_lower(), got])
	if key == "window":
		eng.log_line("  [color=#999]A window opens in the nearest wall, 2 by 4 feet; it lasts until the patch is put back. (Looking through is the DM's to describe.)[/color]")
	return true

# ================================================================ mirror of life trapping

static func _hang_mirror(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if cell.x < 0 or eng.dist_to_cell(c, cell) > 5 or _combat(eng):
		return false
	if not MapObjects.at(eng.s, cell).is_empty() or eng.cell(cell) == WALL or not eng.creature_at(cell, "").is_empty():
		eng.log_line("[color=#888]Hang it on an open square (against a wall, if you like).[/color]")
		return false
	eng.pay(c, "action")
	var o := MapObjects.make("life_mirror", cell, FLOOR, {"ac": 11, "hp": 10, "max_hp": 10, "owner_cid": str(c.id), "on": false, "saved": {}, "cells": e.get("cells", []).duplicate(true)})
	MapObjects.place(eng, o)
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true
	eng.log_line("%s hangs the Mirror of Life Trapping. It is still; speak its command word to wake it." % eng.nm(c))
	return true

static func _mirror_near(eng: EngineBase, c: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var bd := 1 << 30
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) == "life_mirror" and str(o.get("owner_cid", "")) == str(c.id):
			var d: int = eng.dist_to_cell(c, o.pos)
			if d < bd:
				bd = d
				best = o
	return best

## Let the prisoner in cell `i` of mirror `m` out, beside the mirror.
static func _mirror_release(eng: CombatEngine, m: Dictionary, i: int) -> void:
	var cells: Array = m.get("cells", [])
	if i < 0 or i >= cells.size():
		return
	var rec: Dictionary = cells[i]
	cells.remove_at(i)
	m.cells = cells
	if str(rec.get("cid", "")) != "":
		var t: Dictionary = eng.C(str(rec.cid))
		if not t.is_empty():
			eng.remove_effects_where(t, func(x): return str(x.get("tag", "")) == "wm_mirror")
			var spot := _spot(eng, m.pos)
			if spot.x >= 0:
				t.pos = spot
			eng.log_line("  [color=#c8b0ff]%s steps out of the mirror.[/color]" % eng.nm(t))
		return
	var o := foe(eng, str(rec.get("mid", "")), m.pos, str(rec.get("name", "")))
	if o.is_empty():
		eng.log_line("  %s steps out of the mirror and is gone." % str(rec.get("name", "Someone")))
		return
	if int(rec.get("max_hp", 0)) > 0:
		o.hp = clampi(int(rec.get("hp", o.max_hp)), 1, int(o.max_hp))
	if str(rec.get("team", "enemy")) != "enemy":
		o.team = str(rec.team)
		eng.refresh_teams()
	eng.log_line("  [color=#c8b0ff]%s steps out of the mirror.[/color]" % eng.nm(o))

## Awake mirrors trap whoever sees their reflection within 30 feet (DC 15 Charisma; once each while it stays awake;
## those who know the mirror save with advantage; constructs aren't affected; the mirror's owner knows where not to look).
static func watch(eng: CombatEngine) -> void:
	for m in MapObjects.list(eng.s).duplicate():
		if str(m.get("k", "")) != "life_mirror" or not m.get("on", false):
			continue
		var saved: Dictionary = m.get("saved", {})
		var owner: Dictionary = eng.C(str(m.get("owner_cid", "")))
		for t in eng.all_combatants():
			if not t.has("pos") or not eng.alive(t) or saved.has(str(t.id)) or t.id == str(m.get("owner_cid", "")):
				continue
			if eng.dist_to_cell(t, m.pos) > 30 or str(t.get("type", "")) == "construct" or t.get("illusion", false):
				continue
			if not eng.los_cells(t.pos, m.pos) or eng.has_cond(t, "blinded"):
				continue
			saved[str(t.id)] = true
			var knows: bool = not owner.is_empty() and str(t.get("team", "")) == str(owner.get("team", ""))
			if eng.saving_throw(t, "cha", MIRROR_DC, {}, {"magic": true, "adv": 1 if knows else 0}):
				continue
			var cells: Array = m.get("cells", [])
			if cells.size() >= MIRROR_CELLS:
				eng.log_line("  The mirror is full: it lets a prisoner go to make room.")
				_mirror_release(eng, m, randi() % cells.size())
				cells = m.get("cells", [])
			eng.fx("burst", t.pos, m.pos, "#c0e0ff", [], "buff")
			if str(t.get("kind", "")) == "pc" or str(t.get("team", "")) == "party":
				cells.append({"name": str(t.name), "cid": str(t.id)})
				eng.add_effect(t, {"name": "Trapped in the mirror", "tag": "wm_mirror", "cond": "banished", "src": str(m.id), "rounds": 99999, "tick_cid": "none"})
				eng.log_line("[color=#ff9c8f]%s meets their own eyes in the mirror and is drawn into it, trapped in one of its cells![/color]" % eng.nm(t))
			else:
				cells.append({"name": str(t.name), "mid": str(t.get("monster_id", "")), "hp": int(t.hp), "max_hp": int(t.max_hp), "team": str(t.get("team", "enemy"))})
				eng._vanish(t, "[color=#ffd166]%s sees its reflection and is drawn into the Mirror of Life Trapping.[/color]" % eng.nm(t))
			m.cells = cells
		m.saved = saved
	eng.purge_gone()

## The mirror broke (MapObjects.destroy): everyone in it comes out.
static func mirror_broken(eng: CombatEngine, o: Dictionary) -> void:
	var n: int = (o.get("cells", []) as Array).size()
	if n == 0:
		return
	eng.log_line("  [color=#c8b0ff]The Mirror of Life Trapping shatters: its %d prisoner%s spill out.[/color]" % [n, "" if n == 1 else "s"])
	while not (o.get("cells", []) as Array).is_empty():
		_mirror_release(eng, o, 0)

# ================================================================ amulet of the planes, well of many worlds

static func _amulet(eng: CombatEngine, c: Dictionary, e: Dictionary, plane: String) -> bool:
	if not _plane_ok(eng, c, plane, true):
		return false
	eng.pay(c, "action")
	var r: Dictionary = eng.ability_check(c, {"ability": "int", "dc": 15, "label": "Amulet of the Planes"})
	if r.get("ok", false):
		eng.log_line("%s names %s and the amulet answers (Intelligence %d)." % [eng.nm(c), PLANES[plane][0], int(r.get("total", 0))])
		plane_trip(eng, c, plane, "the Amulet of the Planes", false)
		return true
	if Dice.d(100) <= 60:
		eng.log_line("[color=#ffb347]%s names %s, but their focus slips (Intelligence %d): the amulet takes everyone there, but to somewhere random.[/color]" % [eng.nm(c), PLANES[plane][0], int(r.get("total", 0))])
		plane_trip(eng, c, plane, "the Amulet of the Planes", true)
		return true
	var here := Realms.realm_of(eng.s.get("stream", {}))
	var pool: Array = OPEN_PLANES.filter(func(p): return p != here and (p != "feywild" or Adventure.gen(eng.s.get("stream", {})) >= 10 or not Realms.on(eng.s.get("stream", {}))))
	if pool.is_empty():
		eng.log_line("[color=#ffb347]The amulet's magic sputters out (Intelligence %d): nothing happens.[/color]" % int(r.get("total", 0)))
		return true
	var to: String = pool[randi() % pool.size()]
	eng.log_line("[color=#ff9c8f]The amulet's magic goes wild (Intelligence %d): it hurls everyone toward %s instead![/color]" % [int(r.get("total", 0)), PLANES[to][0]])
	plane_trip(eng, c, to, "the Amulet of the Planes", true)
	return true

static func _unfold_well(eng: CombatEngine, c: Dictionary, e: Dictionary, cell: Vector2i) -> bool:
	if cell.x < 0 or eng.dist_to_cell(c, cell) > 5 or _combat(eng) or int(e.get("wcool", 0)) > _clock(eng):
		return false
	var st: Dictionary = eng.s.get("stream", {})
	var here := Realms.realm_of(st)
	var pool: Array = OPEN_PLANES.filter(func(p): return p != here and (p != "feywild" or Adventure.gen(st) >= 10 or not Realms.on(st)))
	if pool.is_empty():
		return false
	var to: String = pool[randi() % pool.size()]
	eng.pay(c, "action")
	var g := open_gate(eng, c, cell, to, 0, str(c.id))
	if g.is_empty():
		return false
	Inventory.take(c, str(e.uid), 1)
	c.gear_dirty = true
	eng.log_line("%s spreads the black cloth on the ground: it becomes a two-way portal, a well whose bottom is %s." % [eng.nm(c), PLANES[to][0]])
	return true

## The Well of Many Worlds goes back into `c`'s pack, folded: usable again after 1d8 hours.
static func _well_back(eng: EngineBase, _o: Dictionary, c: Dictionary) -> void:
	var w := Inventory.add(c, "well_of_many_worlds", 1)
	if not w.is_empty():
		w.wcool = _clock(eng) + Dice.d(8) * HOUR
	c.gear_dirty = true

# ================================================================ pink toads

static func _toad_turns(eng: CombatEngine, c: Dictionary, t: Dictionary) -> bool:
	var lvl := maxi(1, int(c.get("level", 1)))
	var cap := maxf(0.5, lvl / 2.0)
	var pool: Array = []
	for m in Data.monsters.values():
		if str(m.get("size", "medium")) in ["tiny", "small", "medium", "large"] and float(m.get("cr", 0)) <= cap and float(m.get("cr", 0)) >= 0.25 \
				and not str(m.get("id", "")) in ["pink_toad", "ivory_goat_terror", "ivory_goat_traveling", "giant_fly", "mummy_lord"] and not m.has("water_only"):
			pool.append(str(m.id))
	var at: Vector2i = t.pos
	eng._vanish(t, "%s touches a pink toad: it swells and twists..." % eng.nm(c))
	eng.purge_gone()
	if pool.is_empty():
		return true
	var o := foe(eng, str(pool[randi() % pool.size()]), at)
	if o.is_empty():
		return true
	o.pink_puff = true
	own_timer(eng, o, 10, "Pink toad's minute")
	eng.log_line("  [color=#ff9c8f]...into %s, which attacks! (It vanishes in a puff of pink smoke after a minute.)[/color]" % _a_an(str(o.name).to_lower()))
	if not _combat(eng):
		eng.start_combat()
	return true

# ================================================================ time passing

## At the start of creature `c`'s turn: the Ivory Goat of Terror's aura (while someone rides it) frightens the
## rider's foes within 30 feet (DC 15 Wisdom; one who saves is immune for 24 hours).
static func turn_start(eng: CombatEngine, c: Dictionary) -> void:
	if not c.has("pos") or not eng.alive(c):
		return
	for g in eng.all_combatants():
		if not g.has("horns") or str(g.get("rider", "")) == "" or not eng.alive(g) or not g.has("pos"):
			continue
		if str(c.get("team", "")) == str(g.get("team", "")) or eng.dist(c, g) > 30:
			continue
		var imm: Dictionary = c.get("terror_immune", {})
		if int(imm.get(str(g.id), 0)) > _clock(eng) or eng.has_cond(c, "frightened"):
			continue
		if eng.saving_throw(c, "wis", 15, g, {"magic": true, "cond": "frightened"}):
			imm = imm.duplicate()
			imm[str(g.id)] = _clock(eng) + DAY
			c.terror_immune = imm
			eng.log_line("  %s shakes off the goat's aura of terror (immune for a day)." % eng.nm(c))
		else:
			eng.add_effect(c, {"name": "Frightened (Goat of Terror)", "cond": "frightened", "src": g.id, "rounds": 10, "tick_cid": c.id, "tick_on": "end",
				"save_ends": {"ability": "wis", "dc": 15}})
			eng.log_line("  [color=#ff9c8f]%s is frightened by the Goat of Terror's aura.[/color]" % eng.nm(c))

## Clock-driven upkeep (each round and whenever time passes): candles burn down, portals and bean-grown things
## fade, the Iron Flask's hour of service ends, an efreeti's time runs out, scrying targets go, beans come up.
static func tick(eng: CombatEngine) -> void:
	var now := _clock(eng)
	for c in eng.all_combatants():
		for x in c.get("effects", []).duplicate():
			var tag := str(x.get("tag", ""))
			if tag == "wm_candle":
				var e := Inventory.find(c, str(x.get("uid", "")))
				if e.is_empty():
					c.effects.erase(x)
				elif _burn_left(eng, e) <= 0:
					c.effects.erase(x)
					Inventory.take(c, str(e.uid), 1)
					c.gear_dirty = true
					eng.log_line("[color=#a59cb5]%s's Candle of Invocation gutters and burns away.[/color]" % eng.nm(c))
			elif tag == "wm_scry":
				var t: Dictionary = eng.C(str(x.get("target", "")))
				if t.is_empty() or not eng.alive(t) or not t.has("pos"):
					end_scry(eng, c, x, "[color=#a59cb5]%s's crystal ball clouds over: the one it watched is gone.[/color]" % eng.nm(c))
		if c.has("flask_until") and int(c.flask_until) <= now and eng.alive(c):
			_flask_hour_up(eng, c)
		for e in (c.get("inventory", []) as Array).duplicate():   # never create an inventory here (no-inventory creatures skip component checks)
			if str(e.get("id", "")) != "efreeti_bottle":
				continue
			var mode := str(e.get("ef_mode", ""))
			if (mode == "wish" and int(e.get("wishes", 0)) > 0 or e.get("ef_spent", false)) and _efreeti_of(eng, c, e).is_empty():
				_bottle_spent(eng, c, e, "The efreeti is gone." if mode == "wish" else "The efreeti's fury is spent, and it has gone.")
	for o in MapObjects.list(eng.s).duplicate():
		if o.has("wm_until") and int(o.wm_until) <= now:
			eng.log_line("[color=#a59cb5]The %s fades away.[/color]" % MapObjects.name_of(o).to_lower())
			MapObjects.remove(eng, o)
	var due: Array = eng.s.get("bean_due", [])
	if not due.is_empty():
		var later: Array = []
		var ready: Array = []
		for b in due:
			(ready if int(b.get("at", 0)) <= now else later).append(b)
		eng.s.bean_due = later
		for b in ready:
			resolve_bean(eng, str(b.get("cid", "")), b.cell if b.get("cell", null) is Vector2i else Vector2i(-1, -1), str(b.get("key", "")))

## At dawn, for item entry `e` (Inventory's dawn upkeep): spent prayer beads come back; the telepathy ball's
## suggestion is ready again.
static func dawn(e: Dictionary) -> void:
	for b in e.get("beads", []):
		b.used = false
	e.erase("sug_used")
