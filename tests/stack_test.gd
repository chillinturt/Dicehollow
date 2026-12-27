extends Node
## Headless: who is drawn on top when tokens share a square (bodies under the unconscious, under the living, under
## riders), in either creation order, and which of them clicks and effects pick.

var errors := 0
var b

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

## Is a's token drawn over b's?
func over(a: String, bb: String) -> bool:
	return b.stage.tokens[a].get_index() > b.stage.tokens[bb].get_index() and b.stage.tokens[a].z_index >= b.stage.tokens[bb].z_index

## Rebuild every token, so creation order is the order of `ids`.
func rebuild(ids: Array) -> void:
	for id in b.stage.tokens.keys():
		b.stage.tokens[id].free()
	b.stage.tokens.clear()
	var all: Dictionary = Session.vstate.combatants
	var copy := {}
	for id in ids:
		copy[id] = all[id]
	for id in all:
		copy[id] = all[id]
	all.clear()
	all.merge(copy)
	b._sync_tokens([])

func _ready() -> void:
	Session.start_offline("Tester", 30, 20)
	var y := 2
	for ch0 in CharacterStore.premades().slice(0, 3):
		var ch: Dictionary = ch0.duplicate(true)
		Session.add_character(ch, 1, Vector2i(3, y))
		y += 2
	var ids: Array = Session.state.combatants.keys()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame

	var spot := Vector2i(10, 8)
	var one: String = str(ids[0])
	var two: String = str(ids[1])
	var third: String = str(ids[2])
	var eng: CombatEngine = Session.vengine

	print("== a body and a living creature")
	for pair in [[one, two], [two, one]]:
		var body: String = pair[0]
		var live: String = pair[1]
		var cb: Dictionary = eng.C(body)
		var cl: Dictionary = eng.C(live)
		cb.pos = spot
		cl.pos = spot
		cl.death.dead = false
		cl.hp = cl.max_hp
		cb.death.dead = true
		cb.hp = 0
		for order in [[body, live], [live, body]]:
			rebuild(order)
			var how: String = "body made first" if order[0] == body else "living made first"
			check(over(live, body), "%s: the living one is on top" % how)
			check(b._piece_at(spot) == live, "%s: an effect at the square goes to the living one" % how)
			check(str(b._creature_at_pointer(spot).get("id", "")) == live, "%s: a click picks the living one" % how)
		# Coming back up and going down again re-stacks tokens that already exist.
		cb.death.dead = false
		cb.hp = cb.max_hp
		cl.death.dead = true
		b._sync_tokens([])
		check(over(body, live), "after they swap places, the one now living is on top")
		cl.death.dead = false
		cl.hp = cl.max_hp

	print("== unconscious")
	var down: Dictionary = eng.C(one)
	var up: Dictionary = eng.C(two)
	down.pos = spot
	up.pos = spot
	down.hp = 0
	down.death.dead = false
	for order in [[one, two], [two, one]]:
		rebuild(order)
		check(over(two, one), "someone standing is drawn over someone unconscious")
		check(b._piece_at(spot) == two, "effects go to the one standing")
		check(str(b._creature_at_pointer(spot).get("id", "")) == two, "a click picks the one standing")
	var dead: Dictionary = eng.C(third)
	dead.pos = spot
	dead.hp = 0
	dead.death.dead = true
	rebuild([one, two, third])
	check(over(one, third) and over(two, one), "body, then unconscious, then standing")
	up.pos = Vector2i(14, 8)
	rebuild([one, third, two])
	check(b._piece_at(spot) == one, "with nobody standing, effects go to the unconscious one over the body")
	check(str(b._creature_at_pointer(spot).get("id", "")) == one, "and so does a click")

	print("== raising the dead picks the body")
	down.hp = down.max_hp
	down.pos = spot
	up.pos = Vector2i(10, 9)
	b.control_cid = two
	var revivify := {"id": "t_revivify", "name": "Revivify", "target": "ally_dead", "range": 5, "kind": "spell"}
	dead.death["died_round"] = int(Session.vstate.get("round", 0))
	eng.C(third).team = up.team
	check(str(b._target_at(spot, revivify).get("id", "")) == third, "Revivify picks the body, though someone stands on it")
	check(str(b._target_at(spot, {"target": "ally"}).get("id", "")) == one, "a healing spell picks the living one")
	down.pos = Vector2i(14, 9)
	check(str(b._target_at(spot, revivify).get("id", "")) == third, "Revivify can click a body lying alone")
	check(b._creature_at_pointer(spot).is_empty(), "an ordinary click there still finds no creature (the body is looted)")

	print("== a rider")
	var rider: Dictionary = eng.C(one)
	var mount: Dictionary = eng.C(two)
	mount.pos = Vector2i(20, 8)
	mount.sz = 2
	rider.pos = mount.pos
	rider["mount"] = two
	mount["rider"] = one
	for order in [[one, two], [two, one]]:
		rebuild(order)
		check(over(one, two), "the rider is drawn over its mount")
		check(b._piece_at(mount.pos) == two, "effects at the square go to the mount")

	print("STACK DONE errors=%d" % errors)
	get_tree().quit()
