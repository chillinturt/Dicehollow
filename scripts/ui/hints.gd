class_name Hints
extends RefCounted
## Polish chat 4: one-line hints the first time something happens (first fight, first turn, first trap, first
## night, first level-up...), shown one at a time in a small card on the battle screen with Got it and Turn hints
## off. Each fires once per player, ever: the ones seen are kept in settings.cfg ([hints] seen) beside the
## Beginner tips switch ([ui] tips), which turns them all on and off. Also the roll toast's text (roll_text).
##
## detect() is pure: it compares the view state with what it saw last time (`memo`, kept by the caller) and
## returns the ids of hints that are due now, so the headless hint_test can drive it without a screen.

const SETTINGS := "user://settings.cfg"
## id -> the hint's one line ({name}: the character it is about, {cond}: a condition's name).
const TEXT := {
	"talk": "Someone with a [color=#ffd166]![/color] over their head has work for you. Click them to talk.",
	"fight": "A fight! Everyone takes turns, in the order along the top. On a turn you can move, then act.",
	"your_turn": "Your turn: click an enemy to attack it (the % is your chance to hit), then press End Turn.",
	"no_move": "{name} has no movement left this turn, but can still act. Dash on the bar doubles your speed.",
	"slot": "That spell used a spell slot. Slots come back when you rest (🏕 Rest under the portrait).",
	"condition": "{name} is {cond}. Hover the icon on their portrait to see what that does.",
	"trap": "A trap! Click it to try to disarm it, or walk around it.",
	"down": "{name} is down! They roll a death save each turn: heal them, or stand by them and stabilise them.",
	"loot": "The fight is won. Click a body or a chest to see what they had.",
	"hurt": "Hurt? 🏕 Rest under a portrait heals the party when no enemy is near.",
	"quest_ready": "Job done! Go back to whoever gave it for your reward. 🧭 Quests shows the way.",
	"level": "{name} can level up! Press ⬆ Level up under their portrait.",
	"night": "Night is falling. It is darker and more dangerous: rest at an inn, or make camp.",
}
## On a phone (the battle screen's touch layout sets touch_ui): lines that name a mouse gesture, said for a finger.
## Every other line has its "click" swapped for "tap".
const TOUCH_TEXT := {
	"your_turn": "Your turn: tap an enemy to see your chance to hit and attack it, then press End Turn.",
	"condition": "{name} is {cond}. Tap their portrait in the sheet to see what that does.",
}
static var touch_ui := false

## The order hints come in when several are due at once.
const ORDER := ["fight", "your_turn", "down", "condition", "no_move", "slot", "trap", "loot", "quest_ready", "level", "hurt", "talk", "night"]

# ---------------------------------------------------------------- settings

static var _seen_cache = null

## Whether hints show: the Beginner tips switch.
static func enabled() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(SETTINGS) != OK or bool(cfg.get_value("ui", "tips", true))

## Hint ids this player has already seen.
static func seen() -> Dictionary:
	if _seen_cache == null:
		var cfg := ConfigFile.new()
		var out := {}
		if cfg.load(SETTINGS) == OK:
			for id in cfg.get_value("hints", "seen", PackedStringArray()):
				out[str(id)] = true
		_seen_cache = out
	return _seen_cache

static func was_seen(id: String) -> bool:
	return seen().has(id)

## Mark hint `id` seen (`save` false: only for this run, as tests do).
static func mark(id: String, save := true) -> void:
	seen()[id] = true
	if not save:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("hints", "seen", PackedStringArray(seen().keys()))
	cfg.save(SETTINGS)

## Forget which hints were seen (Options: Show the hints again), and offer the intro again.
static func reset(save := true) -> void:
	_seen_cache = {}
	if not save:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("hints", "seen", PackedStringArray())
	cfg.set_value("ui", "intro_done", false)
	cfg.save(SETTINGS)

## Whether this player has finished (or skipped) the opening, so a new adventure starts normally.
static func intro_done() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(SETTINGS) == OK and bool(cfg.get_value("ui", "intro_done", false))

static func set_intro_done(on := true) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("ui", "intro_done", on)
	cfg.save(SETTINGS)

## The roll toast (the d20 and its maths by the token): [ui] roll_toast, on unless switched off.
static func toast_on() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(SETTINGS) != OK or bool(cfg.get_value("ui", "roll_toast", true))

static func set_toast(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("ui", "roll_toast", on)
	cfg.save(SETTINGS)

## A hint's line, with the names filled in.
static func text(id: String, fill := {}) -> String:
	if touch_ui:
		return str(TOUCH_TEXT.get(id, str(TEXT.get(id, "")).replace("Click", "Tap").replace("click", "tap"))).format(fill)
	return str(TEXT.get(id, "")).format(fill)

# ---------------------------------------------------------------- what is due

## Conditions creature `c` has (names, from its effects).
static func _conds(c: Dictionary) -> Array:
	var out: Array = []
	for e in c.get("effects", []):
		var cd := str(e.get("cond", "")) if e is Dictionary else ""
		if cd != "" and not cd in out:
			out.append(cd)
	return out

static func _slots_used(c: Dictionary) -> int:
	var n := 0
	for v in c.get("slots_used", []):
		n += int(v)
	return n

## The hints that are due now, as [[id, fill]], in ORDER. `s`: the view state, `eng` an engine over it, `mine`:
## a Callable(c) -> bool for this player's own characters, `memo`: what was seen last time (filled in here; pass
## the same Dictionary every time), `events`: the events that came with this state. Hints already seen (or
## already queued: `skip`) are left out.
static func detect(s: Dictionary, eng: CombatEngine, mine: Callable, memo: Dictionary, events: Array, skip := {}) -> Array:
	var due := {}
	var first := memo.is_empty()
	var fighting := bool(s.get("in_combat", false))
	var pcs: Array = eng.all_combatants().filter(func(c): return str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and mine.call(c))
	var add := func(id: String, fill := {}):
		if not due.has(id) and not was_seen(id) and not skip.has(id):
			due[id] = fill
	# A fight starts, and this player's first turn in one.
	if fighting and not bool(memo.get("fighting", false)):
		add.call("fight")
	if fighting:
		var cur: Dictionary = eng.current()
		if not cur.is_empty() and pcs.any(func(c): return str(c.id) == str(cur.id)):
			add.call("your_turn")
			if cur.hp > 0 and eng.move_left(cur) <= 0 and int(cur.get("turn", {}).get("moved", 0)) > 0:
				add.call("no_move", {"name": str(cur.name)})
	# The fight is over: bodies to search, and maybe wounds to see to.
	if not fighting and bool(memo.get("fighting", false)):
		if eng.all_combatants().any(func(c): return str(c.get("team", "")) == "enemy" and (c.get("dead", false) or int(c.get("hp", 1)) <= 0)):
			add.call("loot")
		if pcs.any(func(c): return int(c.get("hp", 0)) > 0 and int(c.hp) * 2 < int(c.get("max_hp", 1))):
			add.call("hurt")
	var hp: Dictionary = memo.get("hp", {})
	var conds: Dictionary = memo.get("conds", {})
	var slots: Dictionary = memo.get("slots", {})
	for c in pcs:
		var id := str(c.id)
		var h := int(c.get("hp", 0))
		if not first and hp.has(id) and int(hp[id]) > 0 and h <= 0 and not c.get("dead", false):
			add.call("down", {"name": str(c.name)})
		var now := _conds(c)
		if not first and conds.has(id):
			for cd in now:
				if not cd in conds[id]:
					add.call("condition", {"name": str(c.name), "cond": cd})
					break
		var su := _slots_used(c)
		if not first and slots.has(id) and su > int(slots[id]):
			add.call("slot")
		hp[id] = h
		conds[id] = now
		slots[id] = su
	memo.hp = hp
	memo.conds = conds
	memo.slots = slots
	memo.fighting = fighting
	# A trap comes to light (found, or sprung).
	var traps := 0
	for o in MapObjects.list(s):
		if MapObjects.is_trap(o) and not MapObjects.hidden(o):
			traps += 1
	if traps > int(memo.get("traps", 0)) and not first:
		add.call("trap")
	memo.traps = traps
	# Someone with work, near one of this player's characters (outside a fight; the opening has its own line).
	if not fighting and Adventure.on(s) and not Opening.active(s.get("stream", {})):
		for o in MapObjects.list(s):
			if Quests.is_npc(o) and not Quests.secret_npc(o) and o.get("pos", null) is Vector2i and Quests.npc_mark(s, o) == "!" \
					and pcs.any(func(c): return c.pos is Vector2i and maxi(absi(c.pos.x - o.pos.x), absi(c.pos.y - o.pos.y)) <= 8):
				add.call("talk")
				break
	# A job done.
	var ready := Quests.list(s).filter(func(q): return Quests.status_of(q) == "ready").size()
	if ready > int(memo.get("ready", 0)) and not first:
		add.call("quest_ready")
	memo.ready = ready
	# Night falls (Adventure's calendar).
	if s.get("cal", null) is Dictionary and not (s.cal as Dictionary).is_empty():
		var night := str(GameCalendar.phase(s)[1]) in ["dusk", "night"]
		if night and not bool(memo.get("night", true)):
			add.call("night")
		memo.night = night
	# A level ready (the server's log line says so).
	for e in events:
		if e is Dictionary and str(e.get("t", "")) == "log" and str(e.get("text", "")).contains("can level up!"):
			var m := RegEx.create_from_string("⬆ (.+?) can level up!").search(str(e.text))
			add.call("level", {"name": m.get_string(1) if m != null else "A hero"})
	var out: Array = []
	for id in ORDER:
		if due.has(id):
			out.append([id, due[id]])
	return out

# ---------------------------------------------------------------- the roll toast

const RESULTS := {"HIT": "Hit", "MISS": "Miss", "CRIT": "Critical hit!", "SUCCESS": "Success", "FAIL": "Fail", "SURGE": "Surge!"}

## A d20 roll as one line for the toast by the token: "Longsword: d20 14 + 5 = 19 vs AC 15: Hit". "" for rolls
## the toast leaves out (damage, initiative, anything that isn't a d20).
static func roll_text(e: Dictionary) -> String:
	if str(e.get("kind", "d20")) != "d20":
		return ""
	var kept := -1
	for d in e.get("dice", []):
		if d is Dictionary and int(d.get("s", 0)) == 20 and not d.get("off", false):
			kept = int(d.get("v", 0))
			break
	if kept < 0:
		return ""
	var label := str(e.get("label", ""))
	var nm := label
	var vs := ""
	var dot := label.find(" · ")
	if dot >= 0:
		nm = label.substr(0, dot)
		vs = label.substr(dot + 3)
	var mod := int(e.get("mod", 0))
	var sum := "d20 %d" % kept
	if mod != 0:
		sum += " %s %d = %d" % ["+" if mod > 0 else "-", absi(mod), int(e.get("total", kept + mod))]
	var line := "%s: %s" % [nm, sum] if nm != "" else sum
	if vs != "":
		line += " vs " + vs
	var res := str(RESULTS.get(str(e.get("result", "")), ""))
	if res != "":
		line += ": " + res
	return line

## Whether the roll is a natural 20 (a big moment: a gold toast and a short pause).
static func nat20(e: Dictionary) -> bool:
	for d in e.get("dice", []):
		if d is Dictionary and int(d.get("s", 0)) == 20 and not d.get("off", false):
			return int(d.get("v", 0)) == 20
	return false
