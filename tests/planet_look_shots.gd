extends Node
## Screenshots of the World Painter's map from the whole planet down to the Land zoom (how the land looks at every
## zoom: relief, coasts, texture). Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/planet_look_shots.tscn -- <folder> [seed] [prefix] [realm] [layer]
## (realm: "" the surface, or a Realms.INFO id such as underdark, deep or feywild; layer: biome, height, temp, moist, danger)

var out := ""
var seed_n := 7
var prefix := ""

func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + prefix + name + ".png")
	print("shot ", prefix + name)

## Wait until every picture of the view is drawn (the base, then any detail passes).
func _settle(wp: WorldPainter, limit := 40.0) -> void:
	var t := Time.get_ticks_msec()
	await get_tree().create_timer(0.4).timeout
	while Time.get_ticks_msec() - t < limit * 1000.0:
		var busy: bool = not wp.base_job.done() or wp._detail_at > 0 or (wp.detail_job != null and not wp.detail_job.done())
		busy = busy or (wp.feats != null and wp.spp <= PlanetView.FEATURE_SPP and wp.feats.busy())
		if not busy:
			break
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	print("  settled in %d ms" % (Time.get_ticks_msec() - t))

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://planet_look_shots"
	seed_n = int(args[1]) if args.size() > 1 else 7
	prefix = str(args[2]) if args.size() > 2 else ""
	var realm := str(args[3]) if args.size() > 3 else ""
	var layer := str(args[4]) if args.size() > 4 else "biome"
	DirAccess.make_dir_recursive_absolute(out)
	WorldSpec.test_dir = "user://worlds_planet_look_shots"
	get_window().size = Vector2i(1600, 900)
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("finite", "planet")}
	get_tree().root.add_child.call_deferred(wp)
	await get_tree().process_frame
	await get_tree().process_frame
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await get_tree().process_frame
	wp._show_side(false)
	await get_tree().process_frame
	if realm != "":
		wp.set_realm(realm)
	wp.layer = layer
	await get_tree().process_frame
	wp.fit_view()
	await _settle(wp)
	await _snap("1_planet")
	var mid: Vector2 = Vector2(WorldSpec.ANCHOR) - wp.origin()
	var steps := [["2_continent", 4.0], ["3_coast", 4.0], ["4_country", 4.0], ["5_land", 3.0]]
	for s in steps:
		wp.centre = mid
		wp.spp = wp.spp / float(s[1])
		wp._view_changed()
		await _settle(wp)
		await _snap(str(s[0]))
	get_tree().quit()
