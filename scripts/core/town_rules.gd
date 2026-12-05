class_name TownRules
extends RefCounted
## The rules of the newer peoples' towns (world generation 6) that need more than a shop setting:
##   the orc fighting pit - a 1-on-1 bout against one of the stronghold's fighters, chosen for the character's level
##                          (the strongest whose XP fits a medium encounter for one character, DMG p.82; past
##                          what the pit's fighters can match, its champion is toughened). Nobody dies: whoever
##                          drops to 0 hit points is knocked out (PHB p.198), whatever hit them. The stake is
##                          capped at 10 gp a character level, one bout a day each in each pit; a win pays the
##                          stake back doubled. (Session "pit_bout" starts it, Session._bout_check settles it.)
##   gnome tool training  - a master tinker teaches a tool for 25 gp and ten days (PHB p.187 training, a cheaper
##                          teacher). The days pass on the calendar; a raid or season boss falling due stops the
##                          training early, and the days done are kept on the sheet ("training": {"tool", "days"})
##                          for the next visit. One tool at a time: starting another pays again and starts over.
## The night market's hours, a dragonborn clan's colour and the lizardfolk shaman's hut live in Adventure.

## The pit's fighters, weakest first: [monster id, title].
const PIT_FIGHTERS := [["bandit", "pit brawler"], ["orc", "orc pit fighter"], ["bugbear", "pit bruiser"], ["orog", "orog champion"],
	["veteran", "scarred veteran"], ["orc_war_chief", "pit warlord"], ["gladiator", "pit champion"]]
const STAKE_PER_LEVEL := 10
const TRAIN_GP := 25
const TRAIN_DAYS := 10

## The fighter who meets a character of level `lvl` in the pit: {"mid", "title", "hp_mult", "ac_up", "hit_up"}.
static func pit_opponent(lvl: int) -> Dictionary:
	lvl = clampi(lvl, 1, 20)
	var medium := int(EncounterBuilder.THRESHOLDS[lvl][1])
	var pick: Array = PIT_FIGHTERS[0]
	for f in PIT_FIGHTERS:
		var m := Data.monster(str(f[0]))
		if m.is_empty():
			continue
		if int(EncounterBuilder.XP_BY_CR.get(float(m.get("cr", 0)), 0)) <= medium:
			pick = f
	var out := {"mid": str(pick[0]), "title": str(pick[1]), "hp_mult": 1.0, "ac_up": 0, "hit_up": 0}
	# Beyond what the champion can match: more of him to beat, harder to hit, and he hits more often.
	var top := int(EncounterBuilder.XP_BY_CR.get(float(Data.monster(str(pick[0])).get("cr", 0)), 1))
	if str(pick[0]) == str(PIT_FIGHTERS[-1][0]) and medium > top:
		var over := float(medium) / float(maxi(1, top))
		out.hp_mult = snappedf(minf(over, 4.0), 0.05)
		out.ac_up = mini(4, int(over))
		out.hit_up = mini(4, int(over))
	return out

## The most a character of level `lvl` may stake in one bout.
static func stake_cap(lvl: int) -> int:
	return STAKE_PER_LEVEL * maxi(1, lvl)

## The key a pit's bouts are counted under ("<town x>,<town y>").
static func pit_key(o: Dictionary) -> String:
	var t := Quests._town_of_npc(o)
	return "%d,%d" % [t.x, t.y]

## Whether character `c` has fought in pit boss `o`'s pit today.
static func fought_today(s: Dictionary, o: Dictionary, c: Dictionary) -> bool:
	var bl: Dictionary = s.get("stream", {}).get("bouts", {}) if s.get("stream", {}).get("bouts", null) is Dictionary else {}
	return int(bl.get(pit_key(o), {}).get(str(c.get("id", "")), -1)) == GameCalendar.day(s)

## Why character `c` can't fight a bout in pit boss `o`'s pit for `stake` gp now ("" when it can).
static func bout_problem(eng: EngineBase, o: Dictionary, c: Dictionary, stake: int) -> String:
	var s: Dictionary = eng.s
	if not Adventure.on(s) or str(o.get("role", "")) != "pitmaster" or not o.get("pit", null) is Array:
		return "There's no pit here."
	if c.is_empty() or str(c.get("kind", "")) != "pc":
		return "Pick one of your characters first."
	if s.get("in_combat", false):
		return "Not in the middle of a fight."
	if not s.get("bout", {}).is_empty():
		return "A bout is already on."
	if int(c.get("hp", 0)) <= 0 or eng.is_incapacitated(c):
		return "%s is in no state to fight." % str(c.get("name", "They"))
	if fought_today(s, o, c):
		return "\"You've had your bout today. Come back tomorrow.\""
	var cap := stake_cap(int(c.get("level", 1)))
	if stake < 1:
		return "Put down a stake of at least 1 gp."
	if stake > cap:
		return "\"%d gp is the most I'll take from you: win me some fights and we'll talk.\" (10 gp a level)" % cap
	if Inventory.wealth_cp(Inventory.coins(c)) < stake * 100:
		return "%s hasn't got %d gp." % [str(c.get("name", "They")), stake]
	return ""

## Two squares in pit `rect` ([x, y, w, h], local cells) facing each other across it: [the character's, the foe's].
static func pit_spots(rect: Rect2i) -> Array:
	var mid := rect.get_center()
	return [Vector2i(rect.position.x + 1, mid.y), Vector2i(rect.end.x - 2, mid.y)]

## The tools a master tinker can teach character sheet / combatant `c`: every artisan's tool and kit it isn't
## already proficient with.
static func trainable(c: Dictionary) -> Array:
	var have: Array = c.get("tools", [])
	var out: Array = []
	for id in Crafting.all_tools(["artisan", "kit"]):
		if not str(id) in have:
			out.append(str(id))
	return out

## The days character `c` has already trained with `tool` (0 when none, or another tool).
static func trained_days(c: Dictionary, tool: String) -> int:
	var tr = c.get("training", {})
	return int(tr.get("days", 0)) if tr is Dictionary and str(tr.get("tool", "")) == tool else 0

## Why trainer `o` can't teach `tool` to `c` now ("" when it can).
static func train_problem(eng: EngineBase, o: Dictionary, c: Dictionary, tool: String) -> String:
	var s: Dictionary = eng.s
	if not Adventure.on(s) or str(o.get("role", "")) != "trainer":
		return "Nobody here teaches tools."
	if c.is_empty() or str(c.get("kind", "")) != "pc":
		return "Pick one of your characters first."
	if not tool in trainable(c):
		return "%s can't be taught that here." % str(c.get("name", "They")) if not tool in Crafting.all_tools(["artisan", "kit"]) else "%s already knows it." % str(c.get("name", "They"))
	if s.get("in_combat", false):
		return "Not in the middle of a fight."
	var why := Adventure.rest_problem(eng, false)
	if why != "":
		return why
	var cut := GameCalendar.due_within(s, (TRAIN_DAYS - trained_days(c, tool)) * GameCalendar.DAY)
	if cut >= 0 and cut < GameCalendar.DAY:
		return "Something is coming before the day is out: no time to train now."
	if trained_days(c, tool) == 0 and Inventory.wealth_cp(Inventory.coins(c)) < TRAIN_GP * 100:
		return "Training costs %d gp." % TRAIN_GP
	return ""
