extends Node
## Screenshots of the World Painter's 📍 Places & routes (armory chat 21): the Places section with the Town tool's
## options, the map at the Land zoom with a stamped town, a lair, a drawn river and road, a gate and a new name, the
## Pick menu, and the ⚠ list with a place's warning. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/place_paint_shots.tscn -- <folder> [seed]

var out := ""
var seed_n := 7

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _rmid(r: Vector2i) -> Vector2:
	return Vector2(r * WorldSpec.REGION_SQ) + Vector2.ONE * (WorldSpec.REGION_SQ * 0.5)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://place_paint_shots"
	seed_n = int(args[1]) if args.size() > 1 else 7
	DirAccess.make_dir_recursive_absolute(out)
	WorldSpec.test_dir = "user://worlds_place_paint_shots"
	get_window().size = Vector2i(1600, 900)
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("endless")}
	get_tree().root.add_child.call_deferred(wp)
	await get_tree().process_frame
	await get_tree().process_frame
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await get_tree().create_timer(0.5).timeout
	# A dry region a few regions east of the start.
	var st: Dictionary = wp.st
	var h := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	var r := h + Vector2i(5, -2)
	for k in 40:
		var rr := h + Vector2i(4 + k % 6, -3 + k / 6)
		if Adventure.sea_value(st, _rmid(rr)) > Adventure.BEACH_TOP + 0.15:
			r = rr
			break
	var c := _rmid(r)
	wp.centre = c + Vector2(60, 40)
	wp.spp = 1.6
	wp._view_changed()
	# The Town tool and its options.
	wp.set_tool("pl:town")
	wp.popt.people = "dwarf"
	wp.popt.size = "city"
	wp.popt.name = "Anvilhold"
	wp._place_options()
	await _snap("places_town_tool", 1.0)
	wp.place_at(c)
	wp.set_tool("pl:lair")
	wp.popt.lair = "dragon"
	wp.popt.lvl = 14
	wp.popt.name = "Emberhall"
	wp.place_at(c + Vector2(150, 70))
	wp.set_tool("pl:river")
	wp.popt.river = "path"
	wp.place_at(c, [c + Vector2(-200, -120), c + Vector2(-60, -40), c + Vector2(80, 30), c + Vector2(260, 160)])
	wp.set_tool("pl:road")
	wp.place_at(c, [c + Vector2(30, 0), c + Vector2(120, -60), c + Vector2(240, -80)])
	wp.set_tool("pl:gate")
	wp.popt.gate = "ring"
	wp.place_at(c + Vector2(-110, 90))
	wp.set_tool("pl:name")
	wp.popt.name = "the Emberwold"
	wp.place_at(c + Vector2(40, 120))
	wp.set_tool("pl:site")
	wp.popt.site = "shrine"
	wp._place_options()
	await _snap("places_map", 2.5)
	# Pick: what is at the town.
	wp.set_tool("pl:pick")
	wp.popt.name = "Hammerfast"
	wp.pick_at(Adventure._town_centre(wp.st, Adventure.region_town(wp.st, r)) - wp.origin())
	await _snap("places_pick_menu", 0.6)
	for n in get_tree().root.find_children("*", "Window", true, false):
		if n is Window and n != get_window():
			n.queue_free()
	for n in get_tree().root.find_children("*", "PopupPanel", true, false):
		n.queue_free()
	await get_tree().create_timer(0.2).timeout
	# The ⚠ list: the level-14 dragon in gentler land.
	wp._warn_menu()
	await _snap("places_warnings", 0.6)
	print("done: ", ProjectSettings.globalize_path(out))
	get_tree().quit()
