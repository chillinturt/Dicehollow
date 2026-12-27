extends Node
## Screenshots of Adventure minor sites (Sites): each kind seen from above once the party has walked up to it,
## the 💬 window at a shrine and at a bandit toll, an innkeeper's rumours of sites, and the world map marking a
## shrine and a watchtower. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/sites_shots.tscn -- <folder> [kind ...]

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

const TERRAINS := ["forest", "mountain", "forest", "arctic", "forest", "swamp"]

func _settings(seed: int) -> Dictionary:
	return {"terrain": TERRAINS[seed % TERRAINS.size()], "seed": seed, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic",
		"include_monsters": false, "light": "bright", "fog": "off", "endless_max": 140,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]}

## A world seed with a site of `kind` near home (and the site).
func _find(kind: String) -> Array:
	for seed in range(1, 120):
		var m := MapGenerator.generate(_settings(seed))
		var st: Dictionary = m.stream
		st.psize = 4
		for s in Sites.near(st, Adventure._home(st), 9):
			if str(s.kind) == kind:
				return [seed, s]
	return []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var kinds: Array = args.slice(1) if args.size() > 1 else Sites.KINDS.keys()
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
		var site: Dictionary = Sites.at_chunk(st.stream, found[1].ck)
		var b = load("res://scenes/battle.tscn").instantiate()
		add_child(b)
		await get_tree().create_timer(0.3).timeout
		var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
		var hero: Dictionary = pcs[0]
		# Walk up to it, stopping a little way off (a toll's bandits want an answer; wanderers are sent off).
		var off := Vector2i(0, 9 if kind == "toll" else 7)
		var goal_w: Vector2i = Vector2i(Sites.center(site)) + off
		var stuck := 0
		var last_here := Vector2i(1 << 20, 0)
		for step in 140:
			for c in eng.all_combatants().duplicate():
				if c.kind == "monster" and str(c.get("site", "")) != str(site.key):
					Session._remove_creature(c)
			if st.in_combat:
				eng.end_combat()
			var here: Vector2i = hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
			var d: Vector2i = goal_w - here
			if maxi(absi(d.x), absi(d.y)) <= 1:
				break
			stuck = stuck + 1 if here == last_here else 0
			last_here = here
			var side_step := Vector2i(d.y, -d.x).clamp(Vector2i(-8, -8), Vector2i(8, 8)) * (1 if stuck % 2 == 1 else -1) if stuck > 0 else Vector2i.ZERO
			for c in pcs:
				var to := _open_near(st, c.pos + Vector2i(clampi(d.x, -10, 10), clampi(d.y, -10, 10)) + side_step)
				Session.request({"type": "move", "cid": c.id, "to": to, "free": true})
		if st.in_combat and kind != "toll":
			eng.end_combat()
		var keepers: Array = Sites.keepers(eng, str(site.key))
		print("%s: %s (danger %d) seed %d; keepers: %s" % [kind, str(site.name), int(site.danger), seed, str(keepers.map(func(c): return c.name))])
		b.control_cid = hero.id
		b.selected_cid = hero.id
		b._refresh_ui()
		var mid: Vector2i = Vector2i(Sites.center(site)) - Vector2i(int(st.stream.ox), int(st.stream.oy))
		b.stage.cam.zoom = Vector2(1.0, 1.0)
		b.stage.cam.position = (Vector2(mid) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom
		await _snap("site_%s" % kind, 1.0)
		var thing := str(Sites.KINDS[kind].get("obj", ""))
		if thing in ["shrine", "toll_post"]:
			var o := Quests.npc_by_nid(st, Sites.nid_of(site, thing))
			if not o.is_empty():
				if thing == "shrine":
					hero.pos = _open_near(st, o.pos + Vector2i(0, 1))
				else:
					# (The walk here is the DM's, in leaps: it can land on top of the bandits. Stand the party off
					# where players would be hailed, with the toll still open.)
					if st.in_combat:
						eng.end_combat()
					Sites.record(st.stream, str(site.key)).erase("state")
					for k in Sites.keepers(eng, str(site.key)):
						k.parley = true
					var best: Vector2i = hero.pos
					for d in [Vector2i(0, -6), Vector2i(0, 6), Vector2i(-6, 0), Vector2i(6, 0), Vector2i(5, 5), Vector2i(-5, -5), Vector2i(5, -5), Vector2i(-5, 5)]:
						var q: Vector2i = o.pos + d
						if eng.in_bounds(q) and eng.cell(q) == EngineBase.FLOOR and eng.los_cells(q, o.pos) and Sites.keepers(eng, str(site.key)).all(func(k): return maxi(absi(k.pos.x - q.x), absi(k.pos.y - q.y)) > 3):
							best = q
							break
					for i in pcs.size():
						pcs[i].pos = _open_near(st, best + Vector2i(i % 2, i / 2)) if i > 0 else best
					Session._broadcast([])
					b.stage.cam.position = (Vector2(o.pos) + Vector2(0.5, 3.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom
					await _snap("site_toll_hailed", 0.6)
				b._refresh_ui()
				b._open_talk(hero.id, str(o.nid))
				await _snap("site_%s_talk" % kind, 0.6)
				if is_instance_valid(b.talk_win):
					b.talk_win.close()
		if first:
			first = false
			# The world map with what a watchtower and standing stones have shown, and an innkeeper's rumours.
			for s in Sites.near(st.stream, Adventure._home(st.stream), 9):
				if str(s.kind) in ["shrine", "watchtower"]:
					Sites.record(st.stream, str(s.key)).seen = true
				elif str(s.kind) in ["den", "farmstead", "stones"]:
					Sites.record(st.stream, str(s.key)).marked = true
			b._open_world_map()
			await get_tree().create_timer(0.6).timeout
			await _snap("site_world_map", 0.4)
			if b.get("world_win") != null and is_instance_valid(b.world_win):
				b.world_win.close()
			st.stream.erase("minor")
			var t0 := Adventure.first_town(st.stream)
			var inn := Quests.town_npc(st.stream, t0, "innkeeper")
			var io := Quests.npc_by_nid(st, str(inn.get("nid", "")))
			if io.is_empty():
				inn.k = "npc"
				inn.pos = hero.pos + Vector2i(1, 0)
				MapObjects.list(st).append(inn)
				io = inn
			hero.pos = _open_near(st, io.pos + Vector2i(0, 1))
			b._refresh_ui()
			b._open_talk(hero.id, str(io.nid))
			await _snap("site_rumours", 0.6)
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
