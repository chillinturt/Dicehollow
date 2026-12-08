extends Node
## Screenshots for Building IV (armory chat 28): inside a finished stronghold (a keep, or a tower where no keep fits
## on the loaded map: walls, iron gate, steward, storehouse, buildings), the steward's talk window, and the 🌍 Map
## with its stronghold marker.
## Needs a real window: Godot --path . res://tests/stronghold_shots.tscn -- <folder> [<seed>]

const HOLD := preload("res://scripts/core/strongholds.gd")
var out := ""
var seed_n := 7

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _site_for(kind: String) -> Array:
	var e := Session.engine
	var W := int(Session.state.w)
	var H := int(Session.state.h)
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var g := Vector2i(W / 2 + dx, H / 2 + 8 + dy)
				var b := g + Vector2i(0, 1)
				if not e.in_bounds(b) or not e.in_bounds(g) or e.cell(b) != EngineBase.FLOOR or e.cell(g) != EngineBase.FLOOR or not MapObjects.at(Session.state, b).is_empty():
					continue
				var lay := HOLD.layout_from(kind, b, g)
				if not e.in_bounds(lay.nw) or not e.in_bounds(lay.nw + Vector2i(int(lay.plan.w) - 1, int(lay.plan.h) - 1)):
					continue
				if HOLD.site_problem(e, kind, lay.plan, lay.nw, Vector2i(-99999, -99999)) == "":
					return [g, b]
	return []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	seed_n = int(args[1]) if args.size() > 1 else 7
	WorldSpec.test_dir = "user://worlds_stronghold_shots"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": WorldSpec.make("endless"), "adventure_start": "wilds"})
	Session.request({"type": "dm_load_map", "map": m})
	var eng: CombatEngine = Session.engine
	GameCalendar.ensure(Session.state).events = false
	Session.state.party_follow = false
	for c in eng.all_combatants().duplicate():
		if str(c.get("team", "")) != "party":
			Session.state.combatants.erase(c.id)
	if Session.state.get("in_combat", false):
		eng.end_combat()
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var kind := "keep"
	var site := _site_for(kind)
	if site.is_empty():
		kind = "tower"
		site = _site_for(kind)
	if site.is_empty():
		print("no room for a keep on this seed")
		get_tree().quit(1)
		return
	var lay := HOLD.layout_from(kind, site[1], site[0])
	var h := HOLD.make(eng, kind, lay.nw, lay.plan, lay.side, hero)
	h.cp = 500000
	HOLD.advance(eng, h, 3)
	hero.pos = site[1] + Vector2i(1, 3)
	Session.request({"type": "move", "cid": hero.id, "to": site[1] + Vector2i(1, 2), "free": true})
	Fog.settings(Session.state).mode = "off"
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b._refresh_ui()
	await get_tree().create_timer(0.3).timeout
	b._center_on(hero.id)
	# Inside, by the steward.
	var stw := {}
	for o in MapObjects.list(Session.state):
		if str(o.get("k", "")) == "hold_steward":
			stw = o
	if not stw.is_empty():
		var near: Vector2i = stw.pos + Vector2i(-1, 0)
		hero.pos = near + Vector2i(0, 1)
		Session.request({"type": "move", "cid": hero.id, "to": near, "free": true})
		b._refresh_ui()
		b._center_on(hero.id)
		await _snap("stronghold_inside", 0.6)
		b._open_talk(hero.id, str(stw.nid))
		await _snap("stronghold_steward", 0.6)
	b._open_world_map()
	await _snap("stronghold_world_map", 0.8)
	get_tree().quit()
