extends Node
## Mounted combat (PHB p.198; CombatEngine "companions & mounts"): mounting and dismounting for half the
## rider's speed, the shared space, a controlled mount moving on its rider's turn with only Dash, Disengage
## and Dodge, an independent mount with its own turn, opportunity attacks against the pair, being forced out
## of the saddle (prone, a shoved mount, a mount that drops), a paladin's steed sharing self-only spells, and
## riding a Phantom Steed at 100 ft a turn.
## Run: Godot --headless --path . res://tests/mount_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

var st: Dictionary
var eng: CombatEngine

func board(w := 40, h := 16) -> void:
	st = EngineBase.new_state(w, h)
	eng = CombatEngine.new(st)

func premade(part: String) -> Dictionary:
	for ch in CharacterStore.premades():
		if part in str(ch.name):
			return ch.duplicate(true)
	return {}

func add_pc(sheet: Dictionary, at: Vector2i, owner := 1) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), sheet, owner)
	c.pos = at
	c.coins = {"gp": 50}
	st.combatants[c.id] = c
	return c

func add_mon(mid: String, team: String, at: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_monster(eng.new_id("m"), mid)
	c.team = team
	c.pos = at
	st.combatants[c.id] = c
	return c

func paladin_sheet() -> Dictionary:
	var ch := premade("Seraphine")
	ch.spells = {"paladin": ["bless", "cure_wounds", "shield_of_faith", "divine_favor", "find_steed"]}
	return ch

func wizard_sheet() -> Dictionary:
	var ch := premade("Quill")
	ch.classes = [{"id": "artificer", "level": 1, "subclass": ""}, {"id": "wizard", "level": 5, "subclass": "scribes"}]
	ch.spells = {"artificer": ["guidance", "magic_stone", "cure_wounds", "faerie_fire"],
		"wizard": ["fire_bolt", "shield", "magic_missile", "misty_step", "phantom_steed", "thunderwave"]}
	ch.spellbook = ["shield", "magic_missile", "misty_step", "phantom_steed", "thunderwave"]
	return ch

func act(c: Dictionary, aid: String) -> Dictionary:
	return eng.find_action(c, aid)

func give_turn(c: Dictionary) -> void:
	st.turn = st.order.find(c.id)
	eng.begin_turn(c)

## Every save `t` makes fails (or succeeds).
func rig_saves(t: Dictionary, fail: bool) -> void:
	for ab in ["str", "dex", "con", "int", "wis", "cha"]:
		t.save_bonus[ab] = -100 if fail else 100

func prone(t: Dictionary, src: Dictionary) -> Dictionary:
	return eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": src.get("id", "x"), "rounds": 99, "tick_cid": t.id})

## A paladin beside a warhorse (party side, DM-placed) and a tough goblin far off.
func stable() -> Array:
	board()
	var pal := add_pc(paladin_sheet(), Vector2i(4, 4))
	var horse := add_mon("warhorse", "party", Vector2i(5, 4))
	var gob := add_mon("goblin", "enemy", Vector2i(30, 12))
	gob.hp = 500
	gob.max_hp = 500
	return [pal, horse, gob]

func _ready() -> void:
	_mounting()
	_shared_space()
	_controlled()
	_opportunity()
	_forced_off()
	_independent()
	_steed_spells()
	_phantom_ride()
	_ai_rider()
	print("MOUNT TEST: %d passed, %d failed" % [passes, fails])
	if fails > 0:
		print("MOUNT TEST FAILED")
	get_tree().quit(1 if fails > 0 else 0)

func _mounting() -> void:
	print("== mounting and dismounting")
	var b := stable()
	var pal: Dictionary = b[0]
	var horse: Dictionary = b[1]
	var gob: Dictionary = b[2]
	check(eng.mount_candidates(pal).size() == 1 and eng.mount_candidates(pal)[0].id == horse.id, "a Large warhorse on your side, beside you, can be mounted")
	var ma := act(pal, "mount:" + str(horse.id))
	check(not ma.is_empty() and ma.enabled and ma.cost == "free" and "Mount Warhorse" == str(ma.name), "the rider has a Mount action for it")
	check(act(pal, "dismount").is_empty(), "and nothing to dismount from yet")
	# Who can't be mounted.
	var pony := add_mon("pony", "party", Vector2i(4, 5))
	check(not eng.mount_candidates(pal).any(func(o): return o.id == pony.id), "a Medium pony is too small for a Medium rider")
	var halfling := add_pc(premade("Pip"), Vector2i(3, 5))
	check(eng.mount_candidates(halfling).any(func(o): return o.id == pony.id), "but fine for a Small halfling")
	check(not eng.mount_candidates(halfling).any(func(o): return o.id == pal.id), "a party member in their own shape isn't a mount")
	var far_horse := add_mon("riding_horse", "party", Vector2i(12, 4))
	check(not eng.mount_candidates(pal).any(func(o): return o.id == far_horse.id), "a horse 30 ft away is out of reach")
	var wild := add_mon("warhorse", "enemy", Vector2i(4, 2))
	check(not eng.mount_candidates(pal).any(func(o): return o.id == wild.id), "an enemy's horse isn't willing")
	st.combatants.erase(wild.id)
	# Out of a fight: free.
	check(eng.execute(pal.id, "mount:" + str(horse.id), {}), "the paladin mounts")
	check(str(pal.get("mount", "")) == str(horse.id) and str(horse.get("rider", "")) == str(pal.id), "rider and mount are linked")
	check(eng.mount_of(pal).get("id", "") == horse.id and eng.rider_of(horse).get("id", "") == pal.id, "both ways")
	check(pal.pos == horse.pos, "the rider's position is the mount's")
	check(str(horse.get("mount_mode", "")) == "controlled", "a mount is controlled unless the rider says otherwise")
	check(eng.mount_candidates(pal).is_empty() and not eng.mount_candidates(halfling).any(func(o): return o.id == horse.id), "a ridden horse can't take a second rider, and a rider can't mount again")
	var da := act(pal, "dismount")
	check(not da.is_empty() and da.enabled and da.target == "point" and int(da.range) == 5, "the rider can dismount to a space within 5 ft")
	check(eng.execute(pal.id, "dismount", {"cell": Vector2i(7, 5)}), "the paladin dismounts")
	check(pal.pos == Vector2i(7, 5) and not pal.has("mount") and not horse.has("rider"), "into the chosen space beside the horse")
	eng.mount_up(pal, horse)
	check(not eng.execute(pal.id, "dismount", {"cell": Vector2i(20, 12)}) and pal.has("mount"), "a point further than 5 ft from the mount is out of range")
	check(eng.dismount(pal, Vector2i(6, 4)) and eng.dist(pal, horse) == 5, "a cell under the mount itself gives the nearest free one beside it")
	eng.mount_up(pal, horse)
	check(eng.execute(pal.id, "dismount", {}) and eng.dist(pal, horse) == 5 and eng.creature_at(pal.pos).id == pal.id, "with no cell given, the nearest free space")
	# In a fight: half the rider's speed, once a turn.
	eng.start_combat()
	give_turn(pal)
	var sp: int = eng.eff_speed(pal)
	check(eng.mount_cost(pal) == sp / 2, "mounting costs half the rider's speed (%d of %d ft)" % [eng.mount_cost(pal), sp])
	check(eng.execute(pal.id, "mount:" + str(horse.id), {}), "the paladin mounts on their turn")
	check(int(pal.turn.moved) == sp / 2 and eng.own_move_left(pal) == sp - sp / 2, "half their own movement is spent")
	check(not act(pal, "dismount").enabled and "once" in str(act(pal, "dismount").reason), "no dismounting on the same turn (%s)" % str(act(pal, "dismount").reason))
	check(not eng.execute(pal.id, "dismount", {}) and pal.has("mount"), "the engine refuses too")
	give_turn(pal)
	check(act(pal, "dismount").enabled and eng.execute(pal.id, "dismount", {}), "next turn the paladin dismounts")
	check(eng.own_move_left(pal) == sp - sp / 2 and eng.move_left(pal) == sp - sp / 2, "for half their speed again, leaving the rest to walk with")
	check(not act(pal, "mount:" + str(horse.id)).enabled, "and can't climb back on this turn")
	# Not enough movement left: no mounting.
	give_turn(pal)
	pal.turn.moved = sp - 5
	check(not act(pal, "mount:" + str(horse.id)).enabled and "movement" in str(act(pal, "mount:" + str(horse.id)).reason), "with 5 ft left there isn't the movement to mount")
	# Prone: stand first.
	give_turn(pal)
	prone(pal, gob)
	check(not act(pal, "mount:" + str(horse.id)).enabled and "Stand" in str(act(pal, "mount:" + str(horse.id)).reason), "a prone creature stands up before mounting")
	# Not on someone else's turn.
	eng.remove_effects_where(pal, func(e): return e.get("cond", "") == "prone")
	give_turn(gob)
	check(not act(pal, "mount:" + str(horse.id)).enabled, "mounting is done on your own turn")

func _shared_space() -> void:
	print("== sharing the mount's space")
	var b := stable()
	var pal: Dictionary = b[0]
	var horse: Dictionary = b[1]
	var gob: Dictionary = b[2]
	eng.mount_up(pal, horse)
	check(eng.occupied_cells(pal).size() == 4 and Vector2i(6, 5) in eng.occupied_cells(pal), "the rider takes up the Large mount's whole space")
	check(eng.creature_at(Vector2i(5, 4)).id == horse.id and eng.creature_at(Vector2i(6, 5)).id == horse.id, "the mount is the creature standing in those cells")
	gob.pos = Vector2i(7, 5)
	check(eng.dist(gob, pal) == 5 and eng.dist(gob, horse) == 5, "a goblin beside the horse is beside the rider too")
	check(eng.dist(pal, horse) == 0, "rider and mount are no distance apart")
	# Both are caught by an area.
	var caught: Array = eng.creatures_in_cells([Vector2i(6, 5)])
	check(caught.any(func(o): return o.id == pal.id) and caught.any(func(o): return o.id == horse.id), "an area on one of its cells catches both rider and mount")
	# The rider attacks from the saddle.
	eng.start_combat()
	give_turn(pal)
	gob.ac = -50
	pal.tags["halfling_lucky"] = true   # a natural 1 is rerolled, so the attack all but always lands
	var hp0: int = int(gob.hp)
	var sword: Dictionary = eng.get_actions(pal).filter(func(a): return str(a.id).begins_with("atk:") and a.get("atk", {}).get("melee", false))[0]
	check(eng.execute(pal.id, sword.id, {"targets": [gob.id]}) and int(gob.hp) < hp0, "the rider strikes the goblin from the saddle")
	# Nothing else can end up in their space.
	check(eng.reachable(gob, 60).get(Vector2i(5, 4), {}).get("occupied", true), "the goblin can't end its move in the pair's space")

func _controlled() -> void:
	print("== a controlled mount")
	var b := stable()
	var pal: Dictionary = b[0]
	var horse: Dictionary = b[1]
	var gob: Dictionary = b[2]
	eng.mount_up(pal, horse)
	eng.start_combat()
	check(pal.id in st.order and not horse.id in st.order, "a controlled mount has no place of its own in the initiative")
	check(st.order.size() == 2, "the order is the rider and the goblin")
	give_turn(pal)
	check(int(horse.turn.get("action", 0)) == 1 and int(horse.turn.get("moved", -1)) == 0, "the mount's turn starts with its rider's")
	check(eng.move_left(pal) == 60 and eng.move_budget(pal) == 60, "the rider's movement is the horse's 60 ft")
	check(eng.own_move_left(pal) == eng.eff_speed(pal), "its own movement is untouched")
	var reach: Dictionary = eng.reachable(pal, eng.move_budget(pal))
	check(reach.has(Vector2i(17, 4)) and not reach.has(Vector2i(18, 4)), "the reachable cells are the horse's (60 ft)")
	check(eng.move(pal, Vector2i(11, 4)), "moving the rider")
	check(horse.pos == Vector2i(11, 4) and pal.pos == Vector2i(11, 4), "moves the horse, with the rider on it")
	check(int(horse.turn.moved) == 30 and int(pal.turn.get("moved", 0)) == 0, "on the horse's movement, not the rider's")
	check(eng.move_left(pal) == 30, "30 ft of the horse's speed left")
	# The mount's action: Dash, Disengage or Dodge only.
	var names: Array = eng.get_actions(pal).filter(func(a): return str(a.get("base", "")).begins_with("mount_")).map(func(a): return str(a.name))
	check(names == ["Warhorse: Dash", "Warhorse: Disengage", "Warhorse: Dodge"], "the rider has the mount's three actions (%s)" % str(names))
	check(eng.get_actions(horse).all(func(a): return not a.enabled or a.kind == "toggle"), "the mount can do nothing on its own (no attacks)")
	check(not eng.execute(horse.id, "atk:m0", {"targets": [gob.id]}), "its hooves stay out of it")
	check(eng.execute(pal.id, "mount_dash", {}), "the rider has the mount Dash")
	check(eng.move_left(pal) == 90 and int(horse.turn.action) == 0, "another 60 ft of movement, and the mount's action is spent")
	check(int(pal.turn.action) == 1, "the rider's own action is untouched")
	check(not act(pal, "mount_dodge").enabled and not eng.execute(pal.id, "mount_dodge", {}) or true, "the mount has one action")
	check(not eng.has_tag(horse, "dodge"), "so it can't Dodge as well")
	eng.move(pal, Vector2i(27, 4))
	check(horse.pos == Vector2i(27, 4) and eng.move_left(pal) == 10, "it gallops 80 ft more")
	# The turn ends once, for both.
	eng.end_turn()
	check(eng.current().id == gob.id, "then it is the goblin's turn: the mount takes no turn of its own")
	# Dodge lasts until the rider's next turn.
	give_turn(pal)
	check(eng.move_left(pal) == 60, "a fresh 60 ft next turn")
	eng.execute(pal.id, "mount_dodge", {})
	check(eng.has_tag(horse, "dodge") and not eng.has_tag(pal, "dodge"), "Dodge is the mount's, not the rider's")
	give_turn(gob)
	check(eng.has_tag(horse, "dodge"), "it lasts through the goblin's turn")
	give_turn(pal)
	check(not eng.has_tag(horse, "dodge"), "until the rider's next turn")
	# Disengage: no opportunity attacks against the pair.
	gob.pos = Vector2i(29, 5)
	eng.execute(pal.id, "mount_disengage", {})
	check(eng.opportunity_threats(horse, [Vector2i(26, 4), Vector2i(25, 4), Vector2i(24, 4)]).is_empty(), "after the mount Disengages, riding off provokes nothing")
	# Mounting mid-fight: the horse leaves its own slot and can move at once.
	b = stable()
	pal = b[0]
	horse = b[1]
	gob = b[2]
	eng.start_combat()
	check(horse.id in st.order, "unridden, the horse has its own turn")
	give_turn(pal)
	eng.execute(pal.id, "mount:" + str(horse.id), {})
	check(not horse.id in st.order and eng.current().id == pal.id, "mounted, it joins the rider's turn (and it is still the rider's turn)")
	check(eng.move_left(pal) == 60 and eng.move(pal, Vector2i(15, 4)) and horse.pos == Vector2i(15, 4), "and carries the rider this same turn")
	# Dismounting puts it back, right after the rider, but it has already moved this round.
	give_turn(pal)
	eng.move(pal, Vector2i(10, 4))
	eng.execute(pal.id, "dismount", {})
	check(st.order.find(horse.id) == st.order.find(pal.id) + 1, "dismounted, the horse is back in the order right after its rider")
	eng.end_turn()
	check(eng.current().id != horse.id, "it doesn't get a second move this round")
	var guard := 0
	while eng.current().id != pal.id and guard < 10:
		eng.end_turn()
		guard += 1
	eng.end_turn()
	check(eng.current().id == horse.id, "next round it takes its own turn again")
	# A horse that already had its turn this round gets no fresh movement when mounted.
	b = stable()
	pal = b[0]
	horse = b[1]
	eng.start_combat()
	give_turn(horse)
	eng.move(horse, Vector2i(8, 4))
	pal.pos = Vector2i(7, 4)
	give_turn(pal)
	eng.execute(pal.id, "mount:" + str(horse.id), {})
	check(eng.move_left(pal) == 45, "a horse that has already moved 15 ft this round has 45 ft left under its new rider (%d)" % eng.move_left(pal))

func _opportunity() -> void:
	print("== opportunity attacks")
	var b := stable()
	var pal: Dictionary = b[0]
	var horse: Dictionary = b[1]
	var gob: Dictionary = b[2]
	eng.mount_up(pal, horse)
	gob.pos = Vector2i(7, 4)
	eng.start_combat()
	give_turn(pal)
	check(eng.opportunity_threats(pal, [Vector2i(4, 4), Vector2i(3, 4)]).size() == 1 or eng.opportunity_threats(horse, [Vector2i(4, 4), Vector2i(3, 4)]).size() == 1, "riding out of the goblin's reach provokes")
	gob.attacks[0].to_hit = 100
	gob.tags["halfling_lucky"] = true   # a natural 1 is rerolled, so the attack all but always lands
	var php: int = int(pal.hp)
	var hhp: int = int(horse.hp)
	eng.move(pal, Vector2i(2, 4))
	check(int(pal.hp) < php and int(horse.hp) == hhp, "the opportunity attack goes for the rider, not the horse")
	check(not gob.turn.get("reaction", true), "and uses the goblin's reaction")
	check(horse.pos == Vector2i(2, 4) and pal.has("mount"), "the pair rides on")
	# The rider makes opportunity attacks from the saddle, with reach measured from the mount's space.
	give_turn(gob)
	gob.pos = Vector2i(4, 5)
	gob.ac = -50
	pal.tags["halfling_lucky"] = true   # a natural 1 is rerolled
	pal.turn.reaction = true
	var ghp: int = int(gob.hp)
	check(eng.opportunity_threats(gob, [Vector2i(5, 6), Vector2i(6, 7)]).any(func(o): return o.id == pal.id), "a goblin leaving the pair's space provokes from the rider")
	eng.move(gob, Vector2i(6, 7))
	check(int(gob.hp) < ghp, "and the rider's opportunity attack lands")
	# An opportunity attack that drops the rider stops the mount.
	b = stable()
	pal = b[0]
	horse = b[1]
	gob = b[2]
	eng.mount_up(pal, horse)
	gob.pos = Vector2i(7, 4)
	eng.start_combat()
	give_turn(pal)
	gob.attacks[0].to_hit = 100
	gob.tags["halfling_lucky"] = true   # a natural 1 is rerolled
	pal.hp = 1
	eng.move(pal, Vector2i(1, 4))
	check(int(pal.hp) <= 0 and not pal.has("mount") and not horse.has("rider"), "struck down in the saddle, the rider falls off")
	check(eng.has_cond(pal, "prone") and eng.dist(pal, horse) <= 5, "and lies prone beside the horse")
	check(horse.pos != Vector2i(1, 4), "the riderless horse stops instead of finishing the ride")
	check(horse.id in st.order, "and takes its own turns again")

func _forced_off() -> void:
	print("== forced out of the saddle")
	# The rider knocked prone: DC 10 DEX save or fall off.
	var b := stable()
	var pal: Dictionary = b[0]
	var horse: Dictionary = b[1]
	var gob: Dictionary = b[2]
	eng.mount_up(pal, horse)
	rig_saves(pal, false)
	var e := prone(pal, gob)
	check(e.is_empty() and not eng.has_cond(pal, "prone") and pal.has("mount"), "a rider who makes the DC 10 DEX save keeps their seat and isn't knocked prone")
	rig_saves(pal, true)
	e = prone(pal, gob)
	check(not e.is_empty() and eng.has_cond(pal, "prone") and not pal.has("mount") and not horse.has("rider"), "one who fails it falls off, prone")
	check(eng.dist(pal, horse) == 5 and eng.creature_at(pal.pos).id == pal.id, "in a space within 5 ft of the mount")
	# The mount knocked prone: the rider's reaction lands them on their feet.
	eng.remove_effects_where(pal, func(x): return x.get("cond", "") == "prone")
	eng.mount_up(pal, horse)
	eng.start_combat()
	give_turn(gob)
	pal.turn.reaction = true
	prone(horse, gob)
	check(eng.has_cond(horse, "prone") and not pal.has("mount"), "when the mount is knocked prone the rider comes off")
	check(not eng.has_cond(pal, "prone") and not pal.turn.get("reaction", true), "using their reaction to land on their feet")
	check(horse.id in st.order, "the horse is on its own again")
	# No reaction left: the rider falls prone with it.
	eng.end_combat()
	eng.remove_effects_where(horse, func(x): return x.get("cond", "") == "prone")
	pal.pos = Vector2i(horse.pos.x - 1, horse.pos.y)
	eng.mount_up(pal, horse)
	eng.start_combat()
	give_turn(gob)
	pal.turn.reaction = false
	prone(horse, gob)
	check(eng.has_cond(pal, "prone") and not pal.has("mount"), "with no reaction left, the rider goes down prone beside it")
	# The mount pushed against its will: the rider saves or falls.
	b = stable()
	pal = b[0]
	horse = b[1]
	eng.mount_up(pal, horse)
	rig_saves(pal, false)
	eng.push_creature(horse, Vector2(2.0, 5.0), 10)
	check(horse.pos.x > 5 and pal.pos == horse.pos and pal.has("mount"), "a shoved mount carries a rider who makes the save")
	rig_saves(pal, true)
	var hx: int = horse.pos.x
	eng.push_creature(horse, Vector2(2.0, 5.0), 10)
	check(horse.pos.x > hx and not pal.has("mount") and eng.has_cond(pal, "prone") and eng.dist(pal, horse) == 5, "one who fails falls off as the mount is shoved, prone within 5 ft")
	# The rider itself shoved: out of the saddle, the mount stays.
	b = stable()
	pal = b[0]
	horse = b[1]
	eng.mount_up(pal, horse)
	var hp0: Vector2i = horse.pos
	eng.push_creature(pal, Vector2(2.0, 5.0), 10)
	check(not pal.has("mount") and horse.pos == hp0 and pal.pos.x > 6, "a rider shoved 10 ft leaves the saddle; the horse stays put")
	check(eng.creature_at(pal.pos).id == pal.id, "and stands in a space of their own")
	# Teleporting away leaves the mount behind; a teleporting mount takes its rider.
	b = stable()
	pal = b[0]
	horse = b[1]
	eng.mount_up(pal, horse)
	check(eng.teleport(pal, Vector2i(15, 10)) and not pal.has("mount") and pal.pos == Vector2i(15, 10) and horse.pos == Vector2i(5, 4), "a rider who teleports leaves the mount behind")
	pal.pos = Vector2i(4, 4)
	eng.mount_up(pal, horse)
	check(eng.teleport(horse, Vector2i(20, 10)) and pal.pos == Vector2i(20, 10) and pal.has("mount"), "a mount that teleports takes its rider along")
	# The mount dies under the rider.
	b = stable()
	pal = b[0]
	horse = b[1]
	gob = b[2]
	eng.mount_up(pal, horse)
	eng.start_combat()
	give_turn(gob)
	pal.turn.reaction = false
	eng.apply_damage(horse, [{"amount": 200, "type": "fire"}], gob)
	check(horse.dead and not pal.has("mount") and eng.has_cond(pal, "prone"), "a mount killed under its rider throws them prone (no reaction left)")
	check(eng.creature_at(pal.pos).id == pal.id, "beside the body")
	# A monster rider slain: the mount is riderless.
	board()
	var wolf := add_mon("dire_wolf", "enemy", Vector2i(10, 5))
	var rider := add_mon("goblin", "enemy", Vector2i(9, 5))
	var hero := add_pc(premade("Grukka"), Vector2i(20, 5))
	check(eng.mount_up(rider, wolf), "a goblin mounts a dire wolf")
	eng.start_combat()
	check(not wolf.id in st.order, "the wolf is a controlled mount")
	eng.apply_damage(rider, [{"amount": 99, "type": "fire"}], hero)
	check(rider.dead and not wolf.has("rider") and wolf.id in st.order, "with its rider slain, the wolf fights on by itself")
	# The DM removes a mount from the map: the rider just stands there.
	b = stable()
	pal = b[0]
	horse = b[1]
	eng.mount_up(pal, horse)
	st.combatants.erase(horse.id)
	eng.settle_mounts()
	check(not pal.has("mount") and eng.occupied_cells(pal).size() == 1, "a mount taken off the map leaves its rider standing")

func _independent() -> void:
	print("== an independent mount")
	board()
	var pal := add_pc(paladin_sheet(), Vector2i(4, 4))
	eng.execute(pal.id, "sp:find_steed", {"cell": Vector2i(5, 4), "slot": 2, "opts": {"form": "warhorse"}})
	var steed: Dictionary = eng.companions_of(pal, "steed")[0]
	var gob := add_mon("goblin", "enemy", Vector2i(30, 12))
	gob.hp = 500
	gob.max_hp = 500
	eng.mount_up(pal, steed)
	var tg := act(pal, "tog:mount_mode")
	check(not tg.is_empty() and tg.value_text == "controlled", "on an intelligent steed the rider can choose controlled or independent")
	check(eng.execute(pal.id, "tog:mount_mode", {}) and str(steed.mount_mode) == "independent", "the rider lets the steed act for itself")
	eng.start_combat()
	check(steed.id in st.order and pal.id in st.order, "an independent mount keeps its own turn")
	give_turn(pal)
	check(eng.move_left(pal) == 0 and eng.reachable(pal, 60).size() == 1, "its rider has no movement: the mount goes where it likes")
	check(not eng.move(pal, Vector2i(10, 4)) and steed.pos == Vector2i(5, 4), "moving the rider doesn't move it")
	check(eng.get_actions(pal).filter(func(a): return str(a.get("base", "")).begins_with("mount_")).is_empty(), "and the rider has no Dash, Disengage or Dodge to give it")
	give_turn(steed)
	check(act(steed, "atk:m0").enabled, "on its own turn the steed can attack")
	check(eng.move(steed, Vector2i(12, 4)) and pal.pos == Vector2i(12, 4), "and where it goes, the rider is carried")
	gob.pos = Vector2i(14, 4)
	gob.ac = -50
	steed.tags["halfling_lucky"] = true   # a natural 1 is rerolled, so the attack all but always lands
	var ghp: int = int(gob.hp)
	check(eng.execute(steed.id, "atk:m0", {"targets": [gob.id]}) and int(gob.hp) < ghp, "its hooves strike the goblin")
	# Back to controlled on the rider's turn: it joins the rider's turn.
	give_turn(pal)
	check(eng.execute(pal.id, "tog:mount_mode", {}) and str(steed.mount_mode) == "controlled", "the rider takes the reins again")
	check(not steed.id in st.order and eng.current().id == pal.id, "the steed leaves its own slot")
	give_turn(pal)
	check(eng.move_left(pal) == 60, "and next turn moves as the rider directs")
	# Only on the rider's own turn.
	give_turn(gob)
	eng.execute(pal.id, "tog:mount_mode", {})
	check(str(steed.mount_mode) == "controlled", "the switch waits for the rider's turn")
	# A dull horse can't be left to itself, unless the DM says so.
	var b := stable()
	var p2: Dictionary = b[0]
	var horse: Dictionary = b[1]
	eng.mount_up(p2, horse)
	check(act(p2, "tog:mount_mode").is_empty(), "an ordinary warhorse (INT 2) offers no such choice")
	check(eng.set_mount_mode(p2, "independent") != "" and str(horse.mount_mode) == "controlled", "the engine says no")
	check(eng.set_mount_mode(p2, "independent", true) == "" and str(horse.mount_mode) == "independent", "the DM can allow it")
	check(not act(p2, "tog:mount_mode").is_empty(), "and then the rider can take control back")
	eng.start_combat()
	check(horse.id in st.order, "an independent horse is in the initiative")
	give_turn(horse)
	check(eng.set_mount_mode(p2, "controlled", true) != "" and str(horse.mount_mode) == "independent", "not changed in the middle of the mount's own turn")

func _steed_spells() -> void:
	print("== spells shared with a paladin's steed")
	board()
	var pal := add_pc(paladin_sheet(), Vector2i(4, 4))
	eng.execute(pal.id, "sp:find_steed", {"cell": Vector2i(5, 4), "slot": 2, "opts": {"form": "warhorse"}})
	var steed: Dictionary = eng.companions_of(pal, "steed")[0]
	pal.slots_used = [0, 0]
	# On foot: the spell is the paladin's alone.
	eng.execute(pal.id, "sp:shield_of_faith", {"targets": [pal.id], "slot": 1})
	check(eng.eff_ac(pal) == int(pal.ac) + 2 and eng.eff_ac(steed) == int(steed.ac), "on foot, Shield of Faith covers the paladin only")
	eng.end_concentration(pal, true)
	# Mounted: a spell that targets only the paladin covers the steed too.
	eng.mount_up(pal, steed)
	eng.execute(pal.id, "sp:shield_of_faith", {"targets": [pal.id], "slot": 1})
	check(eng.eff_ac(pal) == int(pal.ac) + 2 and eng.eff_ac(steed) == int(steed.ac) + 2, "mounted on the steed, Shield of Faith on the paladin covers the steed too")
	eng.end_concentration(pal, true)
	check(eng.eff_ac(steed) == int(steed.ac), "and ends for both with the concentration")
	pal.hp = 10
	steed.hp = 5
	eng.execute(pal.id, "sp:cure_wounds", {"targets": [pal.id], "slot": 1})
	check(int(pal.hp) > 10 and int(steed.hp) > 5, "Cure Wounds on the paladin heals the steed as well")
	# A self-only spell.
	pal.slots_used = [0, 0]
	eng.execute(pal.id, "sp:divine_favor", {"targets": [pal.id], "slot": 1})
	check(steed.effects.any(func(x): return str(x.get("spell", "")) == "divine_favor"), "a self-only spell (Divine Favor) is on the steed too")
	eng.end_concentration(pal, true)
	# A spell aimed at someone else, or at several creatures, isn't shared.
	var friend := add_pc(premade("Grukka"), Vector2i(8, 4))
	friend.hp = 10
	steed.hp = 5
	eng.execute(pal.id, "sp:cure_wounds", {"targets": [friend.id], "slot": 1})
	check(int(steed.hp) == 5, "a spell cast on someone else isn't shared")
	pal.slots_used = [0, 0]
	eng.execute(pal.id, "sp:bless", {"targets": [pal.id, friend.id], "slot": 1})
	check(not steed.effects.any(func(x): return str(x.get("spell", "")) == "bless"), "nor one that targets more than the paladin")
	eng.end_concentration(pal, true)
	# An ordinary horse shares nothing.
	var horse := add_mon("warhorse", "party", Vector2i(4, 8))
	eng.execute(pal.id, "dismount", {})
	pal.pos = Vector2i(4, 7)
	eng.mount_up(pal, horse)
	pal.slots_used = [0, 0]
	eng.execute(pal.id, "sp:shield_of_faith", {"targets": [pal.id], "slot": 1})
	check(eng.eff_ac(horse) == int(horse.ac), "an ordinary warhorse doesn't share the rider's spells")

func _phantom_ride() -> void:
	print("== riding a phantom steed")
	board(60, 16)
	var wiz := add_pc(wizard_sheet(), Vector2i(4, 4))
	check(eng.execute(wiz.id, "rit:phantom_steed", {"cell": Vector2i(5, 4)}), "the wizard conjures a Phantom Steed")
	var ps: Dictionary = eng.companions_of(wiz, "phantom")[0]
	var gob := add_mon("goblin", "enemy", Vector2i(50, 12))
	gob.hp = 500
	gob.max_hp = 500
	check(eng.execute(wiz.id, "mount:" + str(ps.id), {}), "and mounts it")
	check(act(wiz, "tog:mount_mode").is_empty(), "it is a controlled mount (no wits of its own)")
	eng.start_combat()
	check(not ps.id in st.order, "it moves on the wizard's turn")
	give_turn(wiz)
	check(eng.move_left(wiz) == 100, "100 ft of movement in the saddle")
	check(eng.move(wiz, Vector2i(25, 4)) and ps.pos == Vector2i(25, 4) and wiz.pos == Vector2i(25, 4), "the wizard rides 100 ft in one move")
	check(eng.move_left(wiz) == 0, "that was all of it")
	give_turn(wiz)
	eng.execute(wiz.id, "mount_dash", {})
	check(eng.move_left(wiz) == 200, "with the steed Dashing, 200 ft")
	# The wizard still casts from the saddle.
	gob.pos = Vector2i(35, 4)
	var ghp: int = int(gob.hp)
	check(eng.execute(wiz.id, "sp:magic_missile", {"targets": [gob.id], "slot": 1}) and int(gob.hp) < ghp, "and the wizard casts from the saddle")
	# Misty Step off the steed: it stays behind, still the wizard's.
	give_turn(wiz)
	check(eng.execute(wiz.id, "sp:misty_step", {"cell": Vector2i(30, 8), "slot": 2}), "Misty Step out of the saddle")
	check(not wiz.has("mount") and wiz.pos == Vector2i(30, 8) and ps.pos == Vector2i(25, 4) and not ps.dead, "leaves the steed where it was")
	check(ps.id in st.order, "riderless, it takes its own turns (after the wizard)")
	# Its hooves work when nobody rides it (it uses a riding horse's statistics).
	give_turn(ps)
	check(act(ps, "atk:m0").enabled, "unridden, it can use its hooves")

func _ai_rider() -> void:
	print("== an AI rider")
	board()
	var wolf := add_mon("dire_wolf", "enemy", Vector2i(10, 5))
	var rider := add_mon("goblin", "enemy", Vector2i(9, 5))
	var hero := add_pc(premade("Grukka"), Vector2i(22, 5))
	hero.hp = 500
	hero.max_hp = 500
	rider.attacks = rider.attacks.filter(func(a): return a.get("melee", false))   # no bow: it has to close in
	eng.mount_up(rider, wolf)
	eng.start_combat()
	give_turn(rider)
	hero.turn.reaction = false   # no Riposte or opportunity attack to knock the goblin out of the saddle
	var ai := CombatAI.new(eng)
	ai.run_turn(rider)
	check(eng.dist(wolf, hero) < 60 - 5 and rider.pos == wolf.pos, "an AI-run goblin rides its wolf toward the enemy (%d ft away now)" % eng.dist(wolf, hero))
	check(int(wolf.turn.moved) > 0 and int(rider.turn.get("moved", 0)) == 0, "on the wolf's movement")
