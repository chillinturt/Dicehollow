extends Node
## Screenshots of Adventure lairs (Lairs): each kind seen from above once the party has walked up to it, the
## innkeeper's rumours, and the world map marking a lair. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/lair_shots.tscn -- <folder> [kind ...]

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

const TERRAINS := ["forest", "mountain", "graveyard", "swamp", "arctic", "cave"]

func _settings(seed: int) -> Dictionary:
	return {"terrain": TERRAINS[seed % TERRAINS.size()], "seed": seed, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic",
		"include_monsters": false, "light": "bright", "fog": "off", "endless_max": 140,
		"party": [{"level": 4}, {"level": 4}, {"level": 4}, {"level": 4}]}

## A world seed with a lair of `kind` near home (and its lair).
func _find(kind: String) -> Array:
	for seed in range(1, 200):
		var m := MapGenerator.generate(_settings(seed))
		var st: Dictionary = m.stream
		st.psize = 4
		var home := Adventure._home(st)
		for l in Lairs.near(st, home, 3):
			if str(l.kind) == kind and int(l.danger) <= 8:
				return [seed, l]
	return []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var kinds: Array = args.slice(1) if args.size() > 1 else ["fortress", "catacomb", "dungeon", "spider_nest", "hollow", "dragon", "orc_camp", "aerie", "wreck"]
	get_window().size = Vector2i(1600, 900)
	var first := true
	for kind in kinds:
		var found := _find(kind)
		if found.is_empty():
			print("no %s found" % kind)
			continue
		var seed: int = found[0]
		Session.start_offline("Tester", 20, 12)
		for i in 4:
			Session.add_character(CharacterStore.premades()[i], 1)
		Session.auto_monsters = false
		Session.request({"type": "dm_load_map", "map": MapGenerator.generate(_settings(seed))})
		var st: Dictionary = Session.state
		var eng: CombatEngine = Session.engine
		var l: Dictionary = Lairs.in_region(st.stream, Adventure._region_of(Vector2i(found[1].ck)))
		var b = load("res://scenes/battle.tscn").instantiate()
		add_child(b)
		await get_tree().create_timer(0.3).timeout
		var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
		var hero: Dictionary = pcs[0]
		# Walk up to the way in (wandering monsters on the way are sent off).
		var gate: Array = Lairs._gate(str(l.side), Rect2i(l.rect).size.x)
		var goal_w: Vector2i = Rect2i(l.rect).position + gate[0] - gate[1] * 5
		var stuck := 0
		var last_here := Vector2i(1 << 20, 0)
		for step in 120:
			for c in eng.all_combatants().duplicate():
				if c.kind == "monster" and str(c.get("group", "")).find(str(l.key)) < 0:
					Session._remove_creature(c)
			if st.in_combat:
				eng.end_combat()
			var here: Vector2i = hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
			var d: Vector2i = goal_w - here
			if maxi(absi(d.x), absi(d.y)) <= 1:
				break
			stuck = stuck + 1 if here == last_here else 0
			last_here = here
			# Stuck (water, rock): try a step to one side.
			var side_step := Vector2i(d.y, -d.x).clamp(Vector2i(-8, -8), Vector2i(8, 8)) * (1 if stuck % 2 == 1 else -1) if stuck > 0 else Vector2i.ZERO
			for c in pcs:
				var to := _open_near(st, c.pos + Vector2i(clampi(d.x, -10, 10), clampi(d.y, -10, 10)) + side_step)
				Session.request({"type": "move", "cid": c.id, "to": to, "free": true})
		if st.in_combat:
			eng.end_combat()
		var left: Vector2i = goal_w - (hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy)))
		print("%s: %s (danger %d, side %s) seed %d; %s squares left to walk; map %dx%d" % [kind, str(l.name), int(l.danger), str(l.side), seed, str(left), int(st.w), int(st.h)])
		b.control_cid = hero.id
		b.selected_cid = hero.id
		b._refresh_ui()
		# Look at the middle of the lair, zoomed out to take it all in.
		var mid: Vector2i = Rect2i(l.rect).get_center() - Vector2i(int(st.stream.ox), int(st.stream.oy))
		b.stage.cam.zoom = Vector2(0.42, 0.42) if int(l.n) >= 3 else (Vector2(0.6, 0.6) if int(l.n) == 2 else Vector2(0.9, 0.9))
		b.stage.cam.position = (Vector2(mid) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom
		await _snap("lair_%s" % kind, 1.0)
		if kind == "fortress":
			# Close up on the gate and the slits beside it.
			b.stage.cam.zoom = Vector2(1.0, 1.0)
			var gw: Vector2i = Rect2i(l.rect).position + gate[0] + gate[1] * 5 - Vector2i(int(st.stream.ox), int(st.stream.oy))
			b.stage.cam.position = (Vector2(gw) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom
			await _snap("lair_fortress_gate", 0.8)
		if first:
			first = false
			# The world map, with the lair marked.
			Lairs.record(st.stream, str(l.key)).seen = true
			b._open_world_map()
			await get_tree().create_timer(0.6).timeout
			await _snap("lair_world_map", 0.4)
			if b.get("world_win") != null and is_instance_valid(b.world_win):
				b.world_win.close()
			# The first town's innkeeper's rumours.
			var t0 := Adventure.first_town(st.stream)
			var inn := Quests.town_npc(st.stream, t0, "innkeeper")
			var o := Quests.npc_by_nid(st, str(inn.get("nid", "")))
			if o.is_empty():
				# Not on the map now: stand one in for the window.
				inn.k = "npc"
				inn.pos = hero.pos + Vector2i(1, 0)
				MapObjects.list(st).append(inn)
				o = inn
			hero.pos = _open_near(st, o.pos + Vector2i(0, 1))
			b._refresh_ui()
			b._open_talk(hero.id, str(o.nid))
			await _snap("lair_rumours", 0.6)
		b.queue_free()
		await get_tree().create_timer(0.2).timeout
	get_tree().quit()

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, int(st.w) - 1), clampi(p.y, 0, int(st.h) - 1))
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p
