extends Node
## Pictures of spell effects in 3D (3D plan chat 12): lasting zones of every kind, auras, doubles, a rope, a sensor and
## a manifested mind, in 2D and 3D; then attacks and spells as they fly and land, caught mid-way.
## board() is also what spells3d_test uses.
## Needs a real window: Godot --path . res://tests/spells3d_shots.tscn -- <folder>

const W := 32
const H := 20

var out := ""
var b

static func zone(id: String, name: String, spell: String, at: Rect2i, col: String, data: Dictionary, shape := "sphere") -> Dictionary:
	var cells: Array = []
	for y in range(at.position.y, at.end.y):
		for x in range(at.position.x, at.end.x):
			cells.append(Vector2i(x, y))
	return {"zid": id, "src": "", "spell": spell, "name": name, "cells": cells, "data": data, "dc": 13, "upl": 0, "conc": false,
		"rounds": 99, "color": col, "center": cells[0], "area": {"shape": shape, "size": 20}, "self_area": false}

## A lit stone floor with a party, two foes and one of everything a spell can leave standing. Returns who is who.
static func board() -> Dictionary:
	Session.start_offline("Tester", W, H)
	var s: Dictionary = Session.state
	var eng: CombatEngine = Session.engine
	for x in W:
		s.cells[x] = EngineBase.WALL
	var pcs := CharacterStore.premades()
	for i in 4:
		Session.add_character(pcs[i].duplicate(true), 1, Vector2i(4 + i * 3, 15))
	var all: Array = eng.all_combatants()
	for i in 4:
		all[i].pos = Vector2i(4 + i * 3, 15)
	Session.add_monster("goblin", Vector2i(7, 11))
	Session.add_monster("ogre", Vector2i(14, 10))
	var who := {"a": all[0], "b": all[1], "c": all[2], "d": all[3], "goblin": eng.all_combatants()[-2], "ogre": eng.all_combatants()[-1]}
	s.zones = [
		zone("z1", "Fog Cloud", "fog_cloud", Rect2i(1, 2, 5, 5), "#c8a0ff", {"trigger": "none", "obscure": "fog"}),
		zone("z2", "Darkness", "darkness", Rect2i(8, 2, 4, 4), "#c8a0ff", {"trigger": "none", "obscure": "darkness"}),
		zone("z3", "Wall of Fire", "wall_of_fire", Rect2i(14, 3, 6, 1), "#ff7a2a", {"trigger": "end_turn", "damage": [{"dice": "5d8", "type": "fire"}]}, "wall"),
		zone("z4", "Spike Growth", "spike_growth", Rect2i(22, 2, 4, 4), "#c8c8c8", {"trigger": "move", "difficult": true}),
		zone("z5", "Moonbeam", "moonbeam", Rect2i(28, 3, 2, 2), "#fff2a8", {"trigger": "start_turn", "damage": [{"dice": "2d10", "type": "radiant"}]}),
		zone("z6", "Stinking Cloud", "stinking_cloud", Rect2i(22, 8, 4, 4), "#6ad04a", {"trigger": "start_turn", "obscure": "gas"}),
		zone("z7", "Grease", "grease", Rect2i(28, 8, 2, 2), "#c8a0ff", {"trigger": "start_turn", "difficult": true}),
		zone("z8", "Storm Sphere", "storm_sphere", Rect2i(17, 7, 4, 4), "#7aa8ff", {"trigger": "end_turn"}),
		zone("z9", "Secret", "", Rect2i(2, 9, 2, 2), "#ff0000", {"trigger": "none"})]
	s.zones[-1].hidden = true
	var put := func(c: Dictionary, e: Dictionary) -> void:
		e.merge({"id": "t%d" % c.effects.size(), "name": "test", "src": c.id, "rounds": 99, "tick_cid": "none"})
		c.effects.append(e)
	put.call(who.d, {"name": "Spirit Guardians", "aura": {"radius": 10, "enemies_only": true, "trigger": "none"}})
	put.call(who.b, {"tag": "duplicity", "dups": [Vector2i(6, 13), Vector2i(8, 13)]})
	put.call(who.c, {"tag": "manifest_mind", "pos": Vector2i(11, 12)})
	put.call(who.c, {"tag": "wm_scry", "target": who.goblin.id})
	s.ropes = [{"id": "r1", "src": who.a.id, "team": "party", "pos": Vector2i(2, 13), "name": "Rope Trick", "rounds": 600}]
	return who

func _snap(name: String, wait := 0.5) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _look(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b.stage.center_on(at)
	b.stage.set_zoom(zoom)
	b.stage.turn(deg_to_rad(yaw) - b.stage.yaw)
	b.stage.tilt(deg_to_rad(tilt) - b.stage.pitch)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var who := board()
	Session.state.fog = {"mode": "off"}
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b.hud.visible = false
	b.stage.center_on(Vector2(16, 9))
	b.stage.set_zoom(0.75)
	await _snap("1_flat")
	b._set_view_3d(true, false)
	_look(Vector2(16, 9), 0, 50, 0.75)
	await _snap("2_all", 1.0)
	_look(Vector2(15, 5), 0, 30, 1.5)
	await _snap("3_zones_near")
	_look(Vector2(25, 7), 40, 32, 1.4)
	await _snap("4_zones_east")
	_look(Vector2(8, 13), -25, 38, 1.7)
	await _snap("5_doubles_rope")
	_look(Vector2(16, 9), 0, 88, 0.8)
	await _snap("6_from_above")
	# Attacks and spells, each caught part way. (The pictures are taken a few frames after they start.)
	_look(Vector2(10, 12), 25, 40, 1.8)
	var mid := func(c: Dictionary) -> Vector2: return Vector2(c.pos) + Vector2.ONE * int(c.sz) * 0.5
	var st = b.stage
	var shots := {
		"7_arrow": [func(): st.fx_projectile(mid.call(who.a), mid.call(who.ogre), "bow", Color.WHITE), 0.15],
		"8_bolt": [func(): st.fx_projectile(mid.call(who.d), mid.call(who.goblin), "fire", Color("#ff7a2a")), 0.2],
		"9_lightning": [func(): st.fx_projectile(mid.call(who.b), mid.call(who.ogre), "lightning", Color("#fff07a")), 0.05],
		"10_hit": [func(): b._spawn_float({"cid": who.ogre.id, "text": "-12", "color": "#ffd166"}); st.fx_melee(mid.call(who.c), mid.call(who.ogre), "sword", Color.WHITE); st.fx_melee(mid.call(who.a), mid.call(who.goblin), "claw", Color.WHITE), 0.09],
		"11_heal": [func(): b._spawn_float({"cid": who.b.id, "text": "+7", "color": "#7fdc7f"}); st.fx_cast_circle(mid.call(who.c), Color("#c8a0ff")); st.fx_death(mid.call(who.goblin)), 0.2],
	}
	for n in shots:
		shots[n][0].call()
		await _snap(n, shots[n][1])
		await get_tree().create_timer(1.3).timeout
	var ball: Array = zone("", "", "", Rect2i(9, 7, 8, 8), "", {}).cells
	for e in [["fire", "#ff7a2a", 0.12], ["fire", "#ff7a2a", 0.3], ["cold", "#9fe6ff", 0.25], ["thunder", "#7aa8ff", 0.2]]:
		st.fx_area(Vector2(13, 11), ball, Color(e[1]), e[0])
		await _snap("12_%s_%d" % [e[0], int(e[2] * 100)], e[2])
		await get_tree().create_timer(1.2).timeout
	b.queue_free()
	Session.leave()
	await get_tree().process_frame
	# On stepped ground, where a fight is played.
	var on := await preload("res://tests/play3d_shots.gd").board(self)
	b = on.b
	b._map_only(true)
	b.hud.visible = false
	var at: Vector2i = on.at
	Session.state.zones = [zone("h1", "Cloudkill", "cloudkill", Rect2i(at + Vector2i(1, -4), Vector2i(5, 5)), "#6ad04a", {"trigger": "start_turn"}),
		zone("h2", "Web", "web", Rect2i(at + Vector2i(-6, 0), Vector2i(4, 4)), "#c8a0ff", {"trigger": "start_turn", "difficult": true})]
	Session._broadcast([])
	_look(Vector2(at), 30, 35, 1.3)
	await _snap("13_slope", 1.0)
	st = b.stage
	st.fx_area(Vector2(at) + Vector2(2, 0), zone("", "", "", Rect2i(at - Vector2i(2, 4), Vector2i(8, 8)), "", {}).cells, Color("#ff7a2a"), "fire")
	await _snap("14_slope_fire", 0.22)
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign("zz play3d_test (delete me)")
	get_tree().quit()
