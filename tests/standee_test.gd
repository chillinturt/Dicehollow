extends Node
## Headless: creatures in the 3D view (3D plan chat 7). Every state the 2D token shows has a look in 3D; bodies lie
## under the living; riders, flyers and those up a rope sit where they should; pieces walk over steps, not through
## them; people and spiritual weapons stand there too, but nothing the players can't see.

const Board := preload("res://tests/standee_shots.gd")
const Standee := preload("res://scripts/ui/standee_3d.gd")
const TokenScript := preload("res://scripts/ui/token.gd")

var errors := 0
var b
var st

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func p(c: Dictionary, what: String):
	return sd(c).mat.get_shader_parameter(what)

func sd(c: Dictionary) -> Standee:
	return st.standees[c.id]

func pose(tilt: float, yaw := 0.0) -> void:
	st.pitch = deg_to_rad(tilt)
	st.yaw = yaw
	st._aim_camera()
	st._pose_pieces(0.016)

func aim(card: Standee) -> Vector2:
	var q: Vector3 = st._project(card.middle())
	return Vector2(q.x, q.y)

func _ready() -> void:
	var who := Board.board()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	var flat = b.stage
	var flat_rider: Vector2 = flat.creature_center(who.rider.id)
	var flat_rope: Vector2 = flat.creature_spot(who.roped1.id)
	check(flat_rider.distance_to(flat.creature_center(who.mount.id)) < 1.0 and flat_rope == Vector2(3.5, 11) and flat.creature_spot(who.roped2.id) == Vector2(3, 10.5), "2D: a rider sits on its mount and those up a rope fan out, as before")
	flat.place_creature(who.mount.id, Vector2(12, 8))
	flat.step_walks(0.0)
	check(flat.creature_center(who.rider.id).is_equal_approx(flat_rider + Vector2(1, 1)), "2D: the rider goes where its mount goes")
	b._set_view_3d(true, false)
	st = b.stage
	st.set_process(false)
	# (The view keeps going from 2D: the mount was moved there.)
	check(st.creature_spot(who.mount.id) == Vector2(12, 8) and st.creature_spot(who.rider.id) == Vector2(12, 8), "changing views keeps the mount's place, its rider with it")
	b._sync_tokens([])
	st.world.refresh()
	pose(52)

	# ---- every state
	var pieces: Dictionary = st.standees
	check(pieces.size() == Session.vstate.combatants.size(), "every creature has a standee")
	check(sd(who.plain)._team == Standee.PARTY and sd(who.goblin)._team == Standee.FOE and sd(who.plain).base.visible, "a base and frame in its side's colour")
	check(p(who.plain, "mode") == Standee.PICTURE and p(who.goblin, "mode") == Standee.ICON and p(who.giant, "mode") == Standee.PLAIN and sd(who.giant).words.text == "HG", "a portrait, an icon, or initials")
	check(sd(who.goblin).size() == 1.0 and sd(who.ogre).size() == 2.0 and sd(who.giant).size() == 3.0 and sd(who.giant).base.scale.x == 3.0, "cards and bases grow with size")
	check(p(who.hurt, "hp") < 0.25 and p(who.hurt, "temp_hp") > 0.3 and p(who.goblin, "hp") == 1.0, "health and temporary hit points")
	check(p(who.badges, "badge_n") == 5 and p(who.plain, "badge_n") == 0 and st._badges.keys.size() >= 5, "concentration and conditions as badges")
	check(is_equal_approx(p(who.unseen, "alpha"), 0.55) and not (sd(who.unseen).ghost != null and sd(who.unseen).ghost.visible), "the invisible are see-through")
	check(sd(who.changed).cells() == 2 and p(who.changed, "mode") == Standee.ICON, "a changed form shows its own picture and size")
	check(p(who.dying, "grey") == 1.0 and p(who.dying, "cross_out") == 0.0 and p(who.alone, "cross_out") == 1.0 and is_equal_approx(p(who.alone, "alpha"), 0.45), "the dying are grey, the dead crossed out")
	st.mark_creature(who.plain.id, true, true)
	check(sd(who.plain).ring.visible and p(who.plain, "halo") == Standee.TURN and p(who.plain, "chosen") == 1.0, "the turn and selection rings")
	st.set_targetable(who.plain.id, true)
	check(p(who.plain, "halo") == Standee.TARGET, "the target glow, over them")
	st.mark_creature(who.plain.id, false, false)
	check(not sd(who.plain).ring.visible and p(who.plain, "halo").a == 0.0, "and all of it goes away")
	# The hidden monster only the DM sees.
	st.put_creature(who.goblin, Vector2(who.goblin.pos), {"ghost": true})
	check(is_equal_approx(p(who.goblin, "alpha"), 0.35), "a hidden monster is a faint ghost for the DM")
	st.put_creature(who.goblin, Vector2(who.goblin.pos), {"visible": false})
	check(not st.creature_shown(who.goblin.id) and not sd(who.goblin).visible and not st.on_creature(who.goblin.id, aim(sd(who.goblin))), "one that isn't shown isn't drawn, nor pointed at")
	st.put_creature(who.goblin, Vector2(who.goblin.pos), {})

	# ---- facing the camera
	var up_at := {}
	for tilt in [20.0, 52.0, 88.0]:
		for yaw in [0.0, 2.0]:
			pose(tilt, yaw)
			var card: MeshInstance3D = sd(who.ogre).card
			up_at[tilt] = card.transform.basis.y.normalized().y
			var mid: Vector3 = sd(who.ogre).middle()
			check(card.transform.basis.x.normalized().dot(st.cam.basis.x) > 0.999 and Vector2(mid.x, mid.z).distance_to(st.creature_center(who.ogre.id)) < 0.001, "the card faces the camera over its own middle (tilt %d, turned %d)" % [tilt, roundi(rad_to_deg(yaw))])
			check(st.on_creature(who.ogre.id, aim(sd(who.ogre))) and not st.on_creature(who.ogre.id, aim(sd(who.ogre)) + Vector2(400, 0)), "and is found under the pointer")
	check(up_at[20.0] > 0.999 and up_at[52.0] > 0.8 and up_at[88.0] < 0.01, "upright from low down, leaning back higher up, flat from above")
	pose(52)

	# ---- who is on top
	for c in [who.body, who.body2, who.alone, who.dying]:
		if absf(sd(c).card.transform.basis.y.normalized().y) > 0.01 or sd(c).base.visible:
			check(false, "%s lies flat" % c.name)
	check(sd(who.body).lying() and sd(who.dying).lying() and not sd(who.over).lying(), "the dead and the dying lie flat")
	var low: Array = [sd(who.body).position.y, sd(who.body2).position.y]
	low.sort()
	check(low[1] > low[0] + 0.02 and sd(who.over).position.y > low[1] + 0.02, "two bodies on a square lie one on the other, and the living stands over both")
	var saved: Array = st._order.duplicate()
	st._order.reverse()
	b._sync_tokens([])
	pose(52)
	check(sd(who.over).position.y > maxf(sd(who.body).position.y, sd(who.body2).position.y) + 0.02 and st._order != saved, "whichever was made first")
	who.dying.pos = who.body.pos
	b._sync_tokens([])
	pose(52)
	check(sd(who.over).position.y > sd(who.dying).position.y and sd(who.dying).position.y > maxf(sd(who.body).position.y, sd(who.body2).position.y), "body, then unconscious, then standing")

	# ---- riders, flyers, ropes
	for tilt in [20.0, 60.0, 88.0]:
		pose(tilt)
		var r := sd(who.rider)
		var m := sd(who.mount)
		var away: Vector3 = st.cam.position
		check(r.middle().distance_to(away) < m.middle().distance_to(away) and not r.base.visible and is_equal_approx(r.size(), 0.7) and aim(r).y < aim(m).y, "a rider sits high on its mount's card, before it (tilt %d)" % tilt)
	pose(52)
	check(st.on_creature(who.rider.id, aim(sd(who.rider))) and b._creature_at_pointer(who.mount.pos) != null, "and can be pointed at")
	# (3D plan chat 8: the nearest card under the pointer, and the ground its creature stands on.)
	for w in ["rider", "mount", "flyer", "ogre", "swimmer", "roped1"]:
		var at := aim(sd(who[w])) + (Vector2(0, 30) if w == "mount" else Vector2.ZERO)
		var on: Vector2 = st.point_at(at, true)
		var foot: Dictionary = who.mount if w == "rider" else who[w]
		check(st.creature_at(at) == who[w].id and Vector2i(on.floor()) in Session.vengine.occupied_cells(foot), "the %s's card stands for it and its square" % w)
	check(st.creature_at(aim(sd(who.alone))) == "" and Vector2i(st.point_at(aim(sd(who.alone)), true).floor()) == who.alone.pos, "a body is picked by its square")
	st.standees[who.ogre.id].visible = false
	check(st.creature_at(aim(sd(who.ogre))) != who.ogre.id, "one that isn't shown can't be found with the pointer")
	st.standees[who.ogre.id].visible = true
	st.walk(who.mount.id, [who.mount.pos + Vector2i(0, 1)], 0.2)
	st.step_walks(0.1)
	st._pose_pieces(0.1)
	check(sd(who.rider).position == sd(who.mount).position and absf(sd(who.rider).position.z - (who.mount.pos.y + 1.5)) < 0.01, "it goes along on a walk")
	st.step_walks(0.2)
	st.place_creature(who.mount.id, Vector2(who.mount.pos))
	var fly := sd(who.flyer)
	check(is_equal_approx(fly.air, 2.0) and fly.stalk.visible and fly.ring.visible and fly.ring.position.y < 0.05 and fly.tag.text.contains("10 ft"), "a flyer 10 ft up stands two squares up, on a stalk, over a ring on its square")
	var dragon := sd(who.dragon)
	dragon.data = dragon.data.duplicate()
	dragon.data.alt = 60
	check(dragon.air_goal() > 3.0 and dragon.air_goal() < 5.5, "higher up is drawn closer than it is")
	who.flyer.alt = 0
	b._sync_tokens([])
	for i in 200:
		st._pose_pieces(0.05)
	check(fly.air == 0.0 and not fly.stalk.visible and not fly.ring.visible and fly.tag.text == "", "and it lands")
	var up: Array = [sd(who.roped0), sd(who.roped1), sd(who.roped2)]
	check(up.all(func(q): return q.middle().y > 2.0 and q.size() == 0.5 and not q.base.visible) and aim(up[0]).x < aim(up[1]).x and aim(up[2]).y < aim(up[0]).y, "those up a rope hang over it, two abreast")
	check(sd(who.swimmer).position.y < 0.0 and sd(who.swimmer).position.y > -0.3, "a swimmer is at the water's surface")

	# ---- people and weapons
	check(st.extras.size() == 2, "the person and the spiritual weapon have standees (%d)" % st.extras.size())
	var kept: Array = st.extras.values()
	st.redraw_changed()
	check(st.extras.values() == kept, "which stay while nothing changes")
	var person: Standee = st.extras["person%s" % who.person.pos]
	check(person.tag.text == "Marta" and person._team == UIKit.GOLD, "with her name, in gold")
	check(Vector2i(st.point_at(aim(person), true).floor()) == who.person.pos and st.creature_at(aim(person)) == "", "her card stands for her square")
	who.person.hidden = true
	b.fog_preview = true
	Session._broadcast([])
	check(st.extras.size() == 1, "one the DM keeps secret isn't there for the players")
	who.person.erase("hidden")
	var n: int = Session.state.w * Session.state.h
	var nothing := PackedByteArray()
	nothing.resize(n)
	st.set_fog({"mode": "hard", "visible": nothing, "explored": nothing}, false, false, false)
	st.redraw_changed()
	check(st.extras.is_empty(), "nobody stands where the players have never been")
	var all := nothing.duplicate()
	all.fill(1)
	st.set_fog({"mode": "hard", "visible": nothing, "explored": all}, false, false, false)
	st.redraw_changed()
	check(st.extras.size() == 1 and st.extras.values()[0].mat.get_shader_parameter("shade") < 0.6, "out of sight: people are dim, as in 2D, and the weapon isn't shown")
	b.fog_preview = false
	Session._broadcast([])

	# ---- walking over steps
	var g = st.world
	g._levels.resize(n)
	g._levels.fill(0)
	for y in Session.state.h:
		for x in range(10, 22):
			g._levels[y * 22 + x] = 10
	st._ground_rev += 1
	st.place_creature(who.goblin.id, Vector2(8, 5))
	pose(52)
	check(sd(who.goblin).position.y == 0.0, "at the foot of a 10 ft step")
	st.walk(who.goblin.id, [Vector2i(9, 5), Vector2i(10, 5), Vector2i(11, 5)], 0.2)
	var bad := 0
	var peak := 0.0
	var before := 0.0
	while st.walking():
		st.step_walks(0.02)
		st._pose_pieces(0.02)
		var q := sd(who.goblin)
		if q.spot.x > 9.52 and q.position.y < 1.99:
			bad += 1
		if q.position.y - before > 0.8:
			bad += 1
		before = q.position.y
		peak = maxf(peak, q.position.y)
	st._pose_pieces(0.02)
	check(bad == 0 and absf(sd(who.goblin).position.y - 2.0) < 0.001 and peak < 2.2, "it climbs before it crosses the edge, without a jump, and stands on top")
	st.place_creature(who.ogre.id, Vector2(9, 8))
	st._pose_pieces(0.02)
	check(sd(who.ogre).position.y == 2.0, "a big creature across the edge stands on the higher side")

	# ---- reactions, and the map moving
	st.hit_react(who.goblin.id, Color.RED, 2.0)
	st._pose_pieces(0.05)
	check(p(who.goblin, "flash").a > 0.5, "a hit flashes")
	for i in 30:
		st._pose_pieces(0.05)
	check(p(who.goblin, "flash").a == 0.0 and not sd(who.goblin).lively(), "and is over soon")
	st.float_text(Vector2(9, 8), "-5", Color.WHITE, false)
	st._place_notes()
	var note: Dictionary = st.notes[-1]
	check(note.cid == who.ogre.id and absf(note.node.position.y - note.off.y - aim(sd(who.ogre)).y) < 1.0, "a number pops up over the creature's card")
	var was: Vector2 = st.creature_spot(who.goblin.id)
	st.shift(Vector2i(20, 0))
	check(st.creature_spot(who.goblin.id) == was + Vector2(20, 0), "a map that grows takes the pieces along")
	st.remove_creature(who.goblin.id)
	check(not st.has_creature(who.goblin.id) and not who.goblin.id in st._order, "a piece can be taken away")

	b.queue_free()
	Session.leave()
	await get_tree().process_frame
	print("STANDEE DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
