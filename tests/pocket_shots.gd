extends Node
## Screenshots of an Underdark pocket (Adventure, world generation 8): the open ground before its mouth with the
## gnome, the gnome's 💬 window with the delve, and the caves inside. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/pocket_shots.tscn -- <folder>

var out := ""
var b = null

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _settings(seed: int, terrain := "forest") -> Dictionary:
	return {"terrain": terrain, "seed": seed, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic",
		"include_monsters": false, "light": "bright", "fog": "off", "endless_max": 140,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]}

## A fresh game on world `seed`, with the battle screen up.
func _start(seed: int, terrain := "forest") -> void:
	if b != null and is_instance_valid(b):
		b.queue_free()
		await get_tree().create_timer(0.2).timeout
	Session.start_offline("Tester", 20, 12)
	for i in 4:
		Session.add_character(CharacterStore.premades()[i], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate(_settings(seed, terrain))})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.3).timeout

## The party moves to world cell `wp` (the map is made anew round it), quiet ground, the camera on world cell `look`.
func _jump(wp: Vector2i, look: Vector2i, zoom := 1.0) -> void:
	var eng: CombatEngine = Session.engine
	var res: Dictionary = MapStream.relocate(eng, wp)
	Session._stream_apply(res, eng.events, true)
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)
	if Session.state.in_combat:
		eng.end_combat()
	Session._broadcast([])
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	b.control_cid = pcs[0].id
	b.selected_cid = pcs[0].id
	b._refresh_ui()
	var st: Dictionary = Session.state.stream
	var local := look - Vector2i(int(st.ox), int(st.oy))
	b.stage.cam.zoom = Vector2(zoom, zoom)
	b.stage.cam.position = (Vector2(local) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var pk := {}
	var seed := 0
	for sd in range(1, 80):
		var st: Dictionary = MapGenerator.generate(_settings(sd, "mountain")).stream
		var near: Array = Adventure.pockets_near(st, Adventure._chunk_of(Adventure._home(st)), 3)
		if not near.is_empty():
			pk = near[0]
			seed = sd
			break
	if pk.is_empty():
		print("no pocket found")
		get_tree().quit()
		return
	await _start(seed, "mountain")
	print("%s (seed %d)" % [str(pk.name), seed])
	var m := Adventure._vec(pk.mouth)
	await _jump(m + Vector2i(-8, 0), m + Vector2i(-4, 0))
	await _snap("pocket_mouth", 1.0)
	var o := Quests.npc_by_nid(Session.state, "p:" + str(pk.key))
	if not o.is_empty():
		var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
		b._open_talk(pcs[0].id, str(o.nid))
		await _snap("pocket_gnome_talk", 0.6)
		if is_instance_valid(b.talk_win):
			b.talk_win.close()
	var r: Rect2i = pk.rect
	await _jump(r.get_center(), r.get_center(), 0.6)
	await _snap("pocket_caves", 1.0)
	get_tree().quit()
