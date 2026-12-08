extends Node
## Screenshots of the World Painter's realm layers (armory chat 22): the Upper Underdark with its dials, a painted lava
## chasm, a drow city and the crossings; the Lower Underdark; the Feywild with twilight painted, a court seat, a
## unicorn's glade and its dials. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/realm_paint_shots.tscn -- <folder> [seed]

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
	out = args[0] if args.size() > 0 else "user://realm_paint_shots"
	seed_n = int(args[1]) if args.size() > 1 else 7
	DirAccess.make_dir_recursive_absolute(out)
	WorldSpec.test_dir = "user://worlds_realm_paint_shots"
	get_window().size = Vector2i(1600, 900)
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("endless")}
	get_tree().root.add_child.call_deferred(wp)
	await get_tree().process_frame
	await get_tree().process_frame
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await get_tree().create_timer(0.5).timeout
	var h := Adventure._region_of(Adventure._chunk_of(Adventure._home(wp.st)))
	var r := h + Vector2i(4, -2)
	var c := _rmid(r)
	# The Upper Underdark: the whole layer, then a painted chasm, a drow city and a way down at the Land zoom.
	wp.set_realm("underdark")
	await _snap("realm_underdark", 2.5)
	wp.centre = c + Vector2(60, 40)
	wp.spp = 1.6
	wp._view_changed()
	wp.set_tool("biome")
	wp.brush.biome = "lava"
	wp.paint_stroke_at([c + Vector2(180, 90)], 70.0)
	wp.set_tool("glow_up")
	wp.paint_stroke_at([c + Vector2(-150, -60)], 80.0)
	wp.set_tool("pl:town")
	wp.popt.people = "drow"
	wp.popt.size = "city"
	wp.popt.name = "Zirithar"
	wp.place_at(c)
	wp.set_tool("pl:gate")
	wp.popt.gate = "down"
	wp._place_options()
	wp.place_at(c + Vector2(-110, 90))
	await _snap("realm_underdark_land", 2.5)
	# The Lower Underdark.
	wp.set_realm("deep")
	await _snap("realm_deep", 5.0)
	# The Feywild: a court seat, a unicorn's glade and painted twilight.
	wp.set_realm("feywild")
	wp.set_tool("dusk")
	wp.paint_stroke_at([c + Vector2(-260, 0)], 90.0)
	wp.set_tool("pl:court")
	wp.popt.court = "winter"
	wp.popt.name = "the Frost Court"
	wp.place_at(c + Vector2(320, -200))
	wp.set_tool("pl:site")
	wp.popt.fsite = "unicorn"
	wp.popt.name = ""
	wp._place_options()
	wp.place_at(c + Vector2(200, 160))
	await _snap("realm_feywild_land", 12.0)
	wp.spp = 30.0
	wp._view_changed()
	await _snap("realm_feywild", 10.0)
	print("done: ", ProjectSettings.globalize_path(out))
	get_tree().quit()
