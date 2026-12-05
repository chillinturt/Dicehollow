class_name Opening
extends RefCounted
## Polish chat 4: the opening, a short hand-built start for a player's first adventure (Adventure start kind
## "intro"). The world around it is a fresh random one; only these pieces are fixed, each teaching one thing:
##   move  - a glowing ring on the road a few squares ahead ("tap where you want to go");
##   talk  - a villager beside the ring, with a ! over their head, who gives the first job;
##   fight - goblins in the old shed south of the road (a kill quest, so they appear only once the job is taken,
##           2 for a lone hero, up to 4 for a party of four);
##   loot  - their bodies, and a locked chest in the shed (the Pick the lock / Force it choice);
##   home  - back to the villager, who pays enough XP for level 2;
##   level - the level-up wizard.
## Underneath it is a normal set-piece start (like the ambush): the road runs west to east into the first town
## (TOWN), the shed has its own chunk (SHED_CK, site "shed"), and nothing wanders near (quiet_chunk). Progress is
## st.start.step, saved with the map; Opening.tick moves it on after every request, and the client draws the goal
## (goal_cell) and the step's one line (step_text). The rules are the game's own: no new ones.

const KIND := "intro"
const STEPS := ["move", "talk", "fight", "loot", "home", "level", "done"]
## The first town's north-west chunk, and the road's chunk west of it (the ambush's "road" painter).
const TOWN := Vector2i(1, 0)
const ROAD_CK := Vector2i(0, 0)
## Where the party sets out, the ring, and the villager (cells in ROAD_CK; the road is rows 9-10).
const HOME := Vector2i(4, 10)
const RING := Vector2i(10, 10)
const VILLAGER := Vector2i(12, 8)
## The old shed: its chunk, its walls (chunk cells), its door in the north wall, and the chest inside.
const SHED_CK := Vector2i(0, 1)
const SHED := Rect2i(5, 2, 9, 7)
const DOOR := Vector2i(9, 2)
const CHEST := Vector2i(12, 7)
const NID := "s:villager"
const TALK := {
	"greet": ["Oh, thank goodness, travellers! Have you got a moment? Just a small one. With swords in it.",
		"You there! Yes, you, with the sword. Could I trouble you? It won't take long. Probably.",
		"Well met, friends! You look like you can handle yourselves. I hope so, anyway."],
	"story": ["I'm {name}. I keep the goats on this side of town, and the tools in the old shed by the road. Kept them, I should say.",
		"Name's {name}. I mend the fences out here, when the fences are the trouble. Today the trouble is worse than fences."]}

static func on(st: Dictionary) -> bool:
	return Adventure.start_kind(st) == KIND

## The step the opening is on ("" when this isn't one).
static func step(st: Dictionary) -> String:
	if not on(st):
		return ""
	var sp := str(st.start.get("step", "move"))
	return sp if sp in STEPS else "move"

## Whether the opening is still under way.
static func active(st: Dictionary) -> bool:
	return on(st) and step(st) != "done"

## 1-based number of the step, for "Intro 2 of 6".
static func step_no(st: Dictionary) -> int:
	return STEPS.find(step(st)) + 1

# ---------------------------------------------------------------- the ground

## Where an opening sets out (Adventure.plan_start): the road chunk west of the first town.
static func plan() -> Dictionary:
	return {"kind": KIND, "town": [TOWN.x, TOWN.y], "home": [HOME.x, HOME.y], "site": [SHED_CK.x, SHED_CK.y]}

## The set piece chunk `ck` belongs to: "road" (the road into town) or "shed".
static func site(ck: Vector2i) -> String:
	if ck == SHED_CK:
		return "shed"
	if ck.y == TOWN.y and ck.x >= -2 and ck.x < TOWN.x:
		return "road"
	return ""

## Chunks around the start and the first town where nothing wanders: the first fight is the shed's.
static func quiet_chunk(st: Dictionary, ck: Vector2i) -> bool:
	return on(st) and ck.x >= -2 and ck.x <= TOWN.x + 2 and ck.y >= TOWN.y - 2 and ck.y <= TOWN.y + 2

## Paint the old shed into chunk generator `g`: plank walls round a straw floor, a door (a real one, closed) in
## the north wall, a crate and hay inside, and the way to the door cleared. Returns {"hoard": the chest's cell}.
static func paint_shed(g) -> Dictionary:
	for y in range(SHED.position.y - 2, SHED.end.y + 2):
		for x in range(SHED.position.x - 2, SHED.end.x + 2):
			var p := Vector2i(x, y)
			if g._in(p):
				g._put(p, EngineBase.FLOOR)
	g.props = g.props.filter(func(pr): return not SHED.grow(2).has_point(Vector2i(int(pr.x), int(pr.y))))
	for y in range(SHED.position.y, SHED.end.y):
		for x in range(SHED.position.x, SHED.end.x):
			var p := Vector2i(x, y)
			var edge := x == SHED.position.x or y == SHED.position.y or x == SHED.end.x - 1 or y == SHED.end.y - 1
			g._put(p, EngineBase.WALL if edge else EngineBase.FLOOR)
			g.gset(p, MapGenerator.G_PLANK if edge else MapGenerator.G_STRAW)
			if not edge:
				g.keep_clear[p] = true
	StructureBuilder.door_at(g, DOOR, MapGenerator.G_STRAW)
	# The path from the road down to the door.
	for y in range(0, DOOR.y):
		for x in [DOOR.x, DOOR.x + 1]:
			var p := Vector2i(x, y)
			g._put(p, EngineBase.FLOOR)
			g.gset(p, MapGenerator.G_DIRT)
			g.keep_clear[p] = true
	g.prop("hay", SHED.position.x + 1, SHED.end.y - 2)
	g.prop("crate", SHED.position.x + 1, SHED.position.y + 1)
	g.keep_clear[CHEST] = true
	g.label("Old shed", SHED.position.x + SHED.size.x / 2.0, SHED.end.y + 0.5, "place", "")
	return {"hoard": CHEST}

## The shed's chest (MapStream.chunk_group): locked, an easy lock, a little coin and a healing potion each.
static func chest(st: Dictionary) -> Dictionary:
	var psize := clampi(int(st.get("psize", 4)), 1, 6)
	return {"pos": CHEST, "loot": {"gp": 10 + 5 * psize, "gear": [{"id": "potion_healing", "qty": psize}]}, "locked": true, "dc": 10}

## The villager by the ring (an NPC object, chunk cells in ROAD_CK), the same for the world's seed.
static func villager(st: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), "villager"])
	var nm := "%s %s" % [NameGen.first_name(rng, "human"), NameGen.pick(rng, ["Barley", "Thatcher", "Hollins", "Fenwick", "Mossbrook", "Tanner"])]
	return {"k": "npc", "x": VILLAGER.x, "y": VILLAGER.y, "nid": NID, "role": "villager", "town": "", "icon": "pitchfork", "color": "#6b8e23",
		"name": nm, "title": "Villager", "greet": str(NameGen.pick(rng, TALK.greet)), "story": str(NameGen.pick(rng, TALK.story)).format({"name": nm})}

## How many goblins wait in the shed: 2 for one or two heroes, then one more per hero, at most 4.
static func goblins(psize: int) -> int:
	return clampi(psize, 2, 4)

## The villager's job (Quests.generate, role "villager"): the goblins in the old shed. The bonus XP is enough to
## take every hero to level 2 (300 XP each, shared).
static func quest(s: Dictionary, o: Dictionary) -> Dictionary:
	var st: Dictionary = s.stream
	var psize := clampi(int(st.get("psize", 4)), 1, 6)
	var n := goblins(psize)
	var wp := SHED_CK * MapStream.CHUNK + SHED.position + SHED.size / 2
	var first := str(o.get("name", "")).split(" ")[0]
	return {"id": Quests.next_id(s), "kind": "intro", "status": "offered", "giver": NID, "giver_name": Quests.npc_name(o), "town": "", "auto": true, "danger": 1,
		"title": "Goblins in the old shed",
		"target": {"kind": "kill", "wpos": [wp.x, wp.y], "mids": [["goblin", n]]},
		"reward": {"gp": 20, "xp": 300 * psize, "items": []},
		"intro": "\"%s goblins got into the old shed last night, just down there off the road. They've eaten two of my goats, and they've got my tools. Please, run them off, or worse.\n\nCome back to me after, and I'll pay you 20 gp. You'll have earned it.\"" % ["Two" if n == 2 else ("Three" if n == 3 else "Four")],
		"goal": "Clear the goblins out of the old shed, then go back to %s." % Quests.npc_name(o),
		"done_text": "%s lets out a long breath. \"Gone? Truly? You're heroes, all of you. Here, as promised. And the inn in town will give you a bed.\"" % first}

## The opening's quest ({} until it is offered).
static func quest_of(s: Dictionary) -> Dictionary:
	for q in Quests.list(s):
		if str(q.get("kind", "")) == "intro":
			return q
	return {}

## Whether villager `o` has finished with the party (one job, ever).
static func done_with(s: Dictionary) -> bool:
	return Quests.status_of(quest_of(s)) == "done"

# ---------------------------------------------------------------- the steps

## Map cell (local) of a world cell.
static func _local(st: Dictionary, wc: Vector2i) -> Vector2i:
	return wc - Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))

static func ring_cell(st: Dictionary) -> Vector2i:
	return _local(st, ROAD_CK * MapStream.CHUNK + RING)

static func chest_cell(st: Dictionary) -> Vector2i:
	return _local(st, SHED_CK * MapStream.CHUNK + CHEST)

static func door_cell(st: Dictionary) -> Vector2i:
	return _local(st, SHED_CK * MapStream.CHUNK + DOOR)

static func villager_cell(s: Dictionary) -> Vector2i:
	var o := Quests.npc_by_nid(s, NID)
	if not o.is_empty() and o.get("pos", null) is Vector2i:
		return o.pos
	return _local(s.stream, ROAD_CK * MapStream.CHUNK + VILLAGER)

## The cell the step points at, drawn as a glowing ring (-1, -1: none): the ring, the villager, the shed door,
## the chest. Off the map, or nothing to point at: none.
static func goal_cell(s: Dictionary) -> Vector2i:
	var st: Dictionary = s.get("stream", {})
	if not active(st):
		return Vector2i(-1, -1)
	var p := Vector2i(-1, -1)
	match step(st):
		"move": p = ring_cell(st)
		"talk", "home": p = villager_cell(s)
		"fight": p = door_cell(st)
		"loot": p = chest_cell(st)
	if p.x < 0 or p.y < 0 or p.x >= int(s.get("w", 0)) or p.y >= int(s.get("h", 0)):
		return Vector2i(-1, -1)
	return p

## The step's one line, for the hint card.
static func step_text(s: Dictionary) -> String:
	var st: Dictionary = s.get("stream", {})
	var who := Quests.npc_name(Quests.npc_by_nid(s, NID))
	if who == "Someone":
		who = "the villager"
	match step(st):
		"move": return "Tap or click the glowing ring on the road to walk there."
		"talk": return "%s is waving at you. Click them to talk, and take the job." % who
		"fight": return "Goblins are in the old shed. Walk to its door and open it, then fight!"
		"loot": return "You won! Click a goblin's body to search it, then open the chest in the shed."
		"home": return "Go back to %s for your pay." % who
		"level": return "Your heroes can reach level 2! Press ⬆ Level up under a hero's portrait."
	return ""

## The step's line in the log when the opening moves on to it.
const LOG := {
	"talk": "[color=#ffd166]💡 Someone by the road wants a word: click them to talk.[/color]",
	"fight": "[color=#ffd166]💡 The old shed is just south of the road. Open its door to face the goblins.[/color]",
	"loot": "[color=#ffd166]💡 The goblins are beaten. Search their bodies, and see what's in that chest.[/color]",
	"home": "[color=#ffd166]💡 Time to collect your pay.[/color]",
	"level": "[color=#ffd166]💡 Enough experience for level 2: press ⬆ Level up under each hero's portrait.[/color]",
	"done": "[color=#ffd166][b]🗺 The intro is over: the land is yours.[/b] The town to the east has shops, an inn and more work. Hints will pop up as new things happen.[/color]"}

## Server, after every request: move the opening on when its step is done. Returns log lines.
static func tick(eng: EngineBase) -> Array:
	var s: Dictionary = eng.s
	var st: Dictionary = s.get("stream", {})
	if not active(st):
		return []
	var out: Array = []
	var guard := 0
	while guard < 6:
		guard += 1
		var nxt := _next(eng, step(st))
		if nxt == "":
			break
		st.start.step = nxt
		if LOG.has(nxt):
			out.append(LOG[nxt])
		if nxt == "done":
			break
	return out

## The step after `sp`, if `sp` is done ("" while it isn't).
static func _next(eng: EngineBase, sp: String) -> String:
	var s: Dictionary = eng.s
	var q := quest_of(s)
	var qs := Quests.status_of(q) if not q.is_empty() else ""
	var party: Array = eng.all_combatants().filter(func(c): return c.kind == "pc" and str(c.get("team", "")) == "party" and not c.get("dead", false))
	match sp:
		"move":
			if qs != "":
				return "talk"
			var r := ring_cell(s.stream)
			if party.any(func(c): return c.pos is Vector2i and maxi(absi(c.pos.x - r.x), absi(c.pos.y - r.y)) <= 1):
				return "talk"
		"talk":
			if qs in ["active", "ready", "done"]:
				return "fight"
		"fight":
			if qs in ["ready", "done"]:
				return "loot"
		"loot":
			if qs == "done":
				return "level"
			var ch := MapObjects.at(s, chest_cell(s.stream)).filter(func(o): return str(o.get("k", "")) == "chest")
			if ch.is_empty() or ch[0].get("opened", false):
				return "home"
		"home":
			if qs == "done":
				return "level"
		"level":
			if party.any(func(c): return int(c.get("level", 1)) >= 2):
				return "done"
	return ""

## End the opening early (the hint card's Skip the intro): the world carries on as it is.
static func skip(st: Dictionary) -> bool:
	if not active(st):
		return false
	st.start.step = "done"
	return true
