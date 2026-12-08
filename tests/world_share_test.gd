extends Node
## World Painter VII (armory chat 24): sharing, phones & play-through. A painted world leaves as a .dhworld file or one
## line of text and comes back (version-checked, under a free name); the live spec reaches players once and then only its
## changed parts, never the DM's square edits; the painter in play (host, or players when the host shares it) repaints
## the ground ahead and keeps the world's shape and start; and a world painted with every kind of tool is played: the
## party walks to each painted place and finds it.
## Run: Godot --headless --path . res://tests/world_share_test.tscn [-- <seed>]

var errors := 0
var seed_n := 7

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 7
	WorldSpec.test_dir = "user://worlds_world_share_test"
	_clear_worlds()
	_files()
	_refusals()
	_delta()
	_live_merge()
	_session_edit()
	_session_wire()
	_play_through()
	_menu_and_cost()
	await _painter_screen()
	_clear_worlds()
	print("world_share_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _clear_worlds() -> void:
	for w in WorldSpec.list_worlds():
		WorldSpec.delete_world(str(w.name))

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _st(sp: Dictionary) -> Dictionary:
	return WorldSpec.probe_stream(sp, seed_n)

func _home_r(st: Dictionary) -> Vector2i:
	return Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))

func _rmid(r: Vector2i) -> Vector2:
	return Vector2(r * WorldSpec.REGION_SQ) + Vector2.ONE * (WorldSpec.REGION_SQ * 0.5)

func _dry(st: Dictionary, p: Vector2) -> bool:
	return Adventure.sea_value(st, p) > Adventure.BEACH_TOP + 0.12

## A region `d`+ regions from home whose middle and surroundings are dry, with no town or lair of its own.
func _region(st: Dictionary, d: int, skip: Array) -> Vector2i:
	var h := _home_r(st)
	for rr in range(d, d + 14):
		for k in 8 * rr:
			var off := Vector2i(rr, 0)
			var side := k / (2 * rr)
			var along := k % (2 * rr)
			match side:
				0: off = Vector2i(rr, -rr + along)
				1: off = Vector2i(rr - along, rr)
				2: off = Vector2i(-rr, rr - along)
				_: off = Vector2i(-rr + along, -rr)
			var r := h + off
			if r in skip:
				continue
			var m := _rmid(r)
			if _dry(st, m) and _dry(st, m + Vector2(25, 25)) and _dry(st, m - Vector2(25, 25)) and Adventure.region_town(st, r) == Adventure.NO_TOWN \
					and Lairs.in_region(st, r).is_empty() and Adventure.region_terrain(st, r) != "mountain":
				return r
	return Adventure.NO_TOWN

func _add(sp: Dictionary, rec: Dictionary) -> String:
	var res: Array = PlacePaint.with_added(sp, rec)
	sp.paint = res[0]
	return str(res[1])

## An endless world painted with every kind of tool: a land stroke, a stamped town, a lair, a landmark, a shrine, a
## building, a lamp, an NPC with a quest of the DM's own, and a monster group. Where they went is kept in `placed`.
var placed := {}
var painted_spec := {}

func _painted() -> Dictionary:
	if not painted_spec.is_empty():
		return painted_spec.duplicate(true)
	var sp := WorldSpec.make("endless")
	var st0 := _st(sp)
	var used: Array = []
	for kind in ["town", "lair", "landmark", "site"]:
		var r := _region(st0, 3, used)
		used.append(r)
		placed[kind] = r
	var q := _rmid(placed.town)
	_add(sp, {"k": "town", "q": [q.x, q.y], "people": "dwarf", "size": "town", "name": "Zz Anvilhold", "walls": "off"})
	var ql := _rmid(placed.lair)
	_add(sp, {"k": "lair", "q": [ql.x, ql.y], "kind": "dragon", "lvl": 8, "name": "Zz Emberhall"})
	var qm := _rmid(placed.landmark)
	_add(sp, {"k": "landmark", "q": [qm.x, qm.y], "kind": "broken_tower", "name": "Zz Spire"})
	var qs := _rmid(placed.site)
	_add(sp, {"k": "site", "q": [qs.x, qs.y], "kind": "shrine", "deity": PlacePaint.deities()[0]})
	# A land stroke: desert east of the town.
	var qd := _rmid(placed.town) + Vector2(WorldSpec.REGION_SQ * 1.6, 0)
	var s := LandPaint.begin(sp, "biome", {"radius": 200.0, "soft": 0.2, "strength": 1.0, "biome": "swamp"})
	LandPaint.dab(s, sp, seed_n, st0, qd, [])
	LandPaint.finish(s, sp)
	placed.desert_q = qd
	# Squares, in the world's first map around home: a lamp, a house, an NPC with a quest, a monster group.
	var home := Vector2i(Adventure._home(st0))
	placed.home = home
	placed.lamp = _open_world(st0, home + Vector2i(6, 4))
	DetailPaint.put_object(sp, "", placed.lamp, {"k": "lamp", "bright": 30, "dim": 30, "name": "Zz Lantern"})
	placed.house = _open_world(st0, home + Vector2i(14, 6))
	DetailPaint.add_building(sp, st0, "", placed.house, "house", "human", "medium", "south", 777)
	placed.npc = _open_world(st0, home + Vector2i(6, -6))
	DetailPaint.add_npc(sp, "", placed.npc, {"name": "Zz Hermit", "title": "Hermit", "role": "custom", "cq": {"title": "The Hermit's Errand", "intro": "Bring me news.", "kind": "manual", "gp": 25, "xp": 50}})
	placed.group = _open_world(st0, home + Vector2i(-8, 6))
	DetailPaint.add_group(sp, "", placed.group, [["goblin", 2]], "Zz Raiders", false)
	painted_spec = sp
	return sp.duplicate(true)

func _open_world(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 14:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				var ok := true
				for e in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5)]:
					if DetailPaint.base_at(st, q + e) != EngineBase.FLOOR:
						ok = false
				if ok:
					return q
	return p

# ================================================================ files and text

func _files() -> void:
	print("== export and import: a file, one line of text, a free name, JSON that survives")
	var sp := _painted()
	var plain := WorldShare.pack("Zz Painted", 4242, sp)
	var back := WorldShare.unpack(plain)
	check(back.ok and str(back.name) == "Zz Painted" and int(back.seed) == 4242, "a file reads back: its name and seed")
	check(WorldSpec.stamp_of(back.spec, 4242) == WorldSpec.stamp_of(WorldSpec.clean(sp), 4242), "…with the same world (same stamp)")
	check(back.spec.get("paint", {}).get("places", {}).size() == sp.paint.places.size() and LandPaint.tile_count(back.spec) == LandPaint.tile_count(sp) and LandPaint.tile_count(sp) > 0, "…its places and land paint (%d places, %d tiles; back %d, %d)" % [sp.paint.places.size(), LandPaint.tile_count(sp), back.spec.get("paint", {}).get("places", {}).size(), LandPaint.tile_count(back.spec)])
	check(back.spec.get("detail", {}).get("surface", {}).get("o", {}).size() == sp.detail.surface.o.size(), "…and the DM's square edits (%d objects)" % sp.detail.surface.o.size())
	check(JSON.parse_string(plain).get("format", "") == WorldShare.FORMAT and int(JSON.parse_string(plain).get("v", 0)) == WorldShare.VERSION, "the file says what it is and which version")
	var line := WorldShare.pack_text("Zz Painted", 4242, sp)
	check(line.begins_with(WorldShare.PREFIX) and not line.contains("\n") and line.length() < plain.length(), "one line of text, smaller than the file (%d vs %d chars)" % [line.length(), plain.length()])
	var lb := WorldShare.unpack(line)
	check(lb.ok and str(lb.name) == "Zz Painted" and WorldSpec.stamp_of(lb.spec, 4242) == WorldSpec.stamp_of(WorldSpec.clean(sp), 4242), "the line reads back to the same world")
	check(WorldShare.unpack("  " + line + "\n").ok, "…even with spaces round it")
	var r1 := WorldShare.import_text(plain)
	check(r1.ok and str(r1.name) == "Zz Painted" and not WorldSpec.load_world("Zz Painted").is_empty(), "importing saves it in the library as Zz Painted")
	var r2 := WorldShare.import_text(line)
	check(r2.ok and str(r2.name) == "Zz Painted 2", "a second copy gets a free name (%s)" % str(r2.get("name", "")))
	var r3 := WorldShare.import_text(plain, "My: bad/name?")
	check(r3.ok and str(r3.name) == "My badname", "a name with file-name characters is cleaned (%s)" % str(r3.get("name", "")))
	check(WorldSpec.list_worlds().size() == 3, "three worlds in the library")
	var path := "user://zz_world_share_test.%s" % WorldShare.EXT
	check(WorldShare.export_file({"name": "Zz File", "seed": 99, "spec": sp}, path) == "", "exported to a file")
	var fr := WorldShare.import_file(path)
	check(fr.ok and str(fr.name) == "Zz File" and int(fr.world.seed) == 99, "…and imported back under its own name")
	DirAccess.remove_absolute(path)
	check(not WorldShare.import_file(path).ok, "a file that is gone is refused")
	var lib := JSON.stringify({"name": "Zz Lib", "seed": 5, "spec": sp})
	check(WorldShare.unpack(lib).ok, "a library file without the wrapper still reads")

func _refusals() -> void:
	print("== import turns away what it can't read, with a reason")
	var sp := _painted()
	var good: Dictionary = JSON.parse_string(WorldShare.pack("Zz", 1, sp))
	var cases := {
		"nothing": "",
		"gibberish": "hello there",
		"a list": "[1, 2, 3]",
		"another format": JSON.stringify({"format": "other-game", "v": 1, "spec": sp}),
		"a newer file version": JSON.stringify(good.merged({"v": WorldShare.VERSION + 1}, true)),
		"a newer world builder": JSON.stringify(good.merged({"gen": WorldSpec.GEN + 1}, true)),
		"no map": JSON.stringify({"format": WorldShare.FORMAT, "v": 1, "name": "x"}),
		"an empty map": JSON.stringify({"format": WorldShare.FORMAT, "v": 1, "spec": {}}),
		"a cut-short line": WorldShare.PREFIX + "AAAA",
		"a damaged line": WorldShare.PREFIX + "AAAAAAAAAAAAAAAA:5000",
	}
	for k in cases:
		var r := WorldShare.unpack(str(cases[k]))
		check(not r.ok and str(r.get("why", "")) != "", "%s: refused (%s)" % [k, str(r.get("why", "")).left(60)])
	var n_before := WorldSpec.list_worlds().size()
	WorldShare.import_text(str(cases["a newer file version"]))
	check(WorldSpec.list_worlds().size() == n_before, "a refused import leaves the library as it was")
	var junk := WorldShare.unpack(JSON.stringify(good.merged({"spec": {"mode": "endless", "dials": {"water": 99.0, "nope": 1}, "paint": {"t": {"junk": 5}}}}, true)))
	check(junk.ok and float(junk.spec.dials.water) <= 1.0 and not junk.spec.dials.has("nope"), "a hand-edited spec is cleaned, not trusted")

# ================================================================ the live world to the players

func _delta() -> void:
	print("== the spec reaches players once, then only what changed, and never the DM's squares")
	var sp := _painted()
	var pub := WorldShare.for_players(sp)
	check(sp.has("detail") and not pub.has("detail"), "players' copy has no square edits")
	check(pub.has("paint") and pub.has("dials") and pub.paint == sp.paint, "…but every other part")
	check(WorldShare.for_players(WorldSpec.make("endless")).has("dials"), "a spec without edits is passed through")
	var d1 := WorldShare.delta(pub, {})
	check(d1.set.size() == pub.size() and d1.drop.is_empty(), "the first delta holds every part (%d)" % d1.set.size())
	var held := WorldShare.merge({}, d1)
	check(held == pub, "…and builds the whole spec")
	var d2 := WorldShare.delta(pub, d1.keys)
	check(d2.set.is_empty() and d2.drop.is_empty(), "nothing changed, nothing sent")
	var sp2 := sp.duplicate(true)
	var st := _st(sp2)
	var s := LandPaint.begin(sp2, "biome", {"radius": 100.0, "biome": "snow"})
	LandPaint.dab(s, sp2, seed_n, st, _rmid(placed.lair), [])
	LandPaint.finish(s, sp2)
	var pub2 := WorldShare.for_players(sp2)
	var d3 := WorldShare.delta(pub2, d1.keys)
	check(d3.set.keys() == ["paint"], "a land stroke sends only the paint (%s)" % str(d3.set.keys()))
	check(WorldShare.cost(d3) < WorldShare.cost(WorldShare.delta(pub2, {})), "…which is less than sending the whole spec again (%d vs %d bytes)" % [WorldShare.cost(d3), WorldShare.cost(WorldShare.delta(pub2, {}))])
	check(WorldShare.merge(held, d3) == pub2, "and the player's copy is the new spec")
	var sp3 := pub2.duplicate(false)
	sp3.erase("peoples")
	var d4 := WorldShare.delta(sp3, d3.keys)
	check(d4.drop == ["peoples"] and not WorldShare.merge(held, d4).has("peoples"), "a part taken away is dropped")
	var sp4 := sp.duplicate(true)
	DetailPaint.put_object(sp4, "", Vector2i(placed.lamp) + Vector2i(1, 0), {"k": "lamp", "bright": 20, "dim": 20})
	check(WorldShare.delta(WorldShare.for_players(sp4), d1.keys).set.is_empty(), "a square edit changes nothing players hold")

func _live_merge() -> void:
	print("== a live repaint keeps the world's shape, start and seed")
	var cur := WorldSpec.clean(WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n))
	var inc := cur.duplicate(true)
	inc.size = "kingdom"
	inc.edge = "wrap"
	inc.mode = "patch"
	inc.origin = [1, 2]
	inc.dials.water = 0.9
	inc.peoples = {"dwarf": 3.0}
	var m := WorldShare.live_merge(cur, inc, false)
	check(str(m.mode) == "finite" and str(m.size) == "isle" and str(m.edge) == str(cur.edge), "mode, size and edge stay")
	check(m.origin == cur.origin and m.start == cur.start, "origin and start stay")
	check(is_equal_approx(float(m.dials.water), 0.9) and m.peoples.has("dwarf"), "dials and peoples change")
	var cur2 := WorldSpec.clean(_painted())
	var inc2 := cur2.duplicate(true)
	inc2.erase("detail")
	var keep := WorldShare.live_merge(cur2, inc2, false)
	check(keep.get("detail", {}) == cur2.detail, "a player's repaint keeps the host's square edits")
	var take := WorldShare.live_merge(cur2, inc2, true)
	check(not take.has("detail"), "the host's own repaint decides the square edits")
	check(WorldShare.live_merge(cur2, {}, true).is_empty(), "nothing readable: nothing applied")

# ================================================================ Session: the painter in play

func _start(sp: Dictionary, w := 60, h := 40) -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": w, "h": h, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": sp, "adventure_start": "town"})
	Session.request({"type": "dm_load_map", "map": m})

func _session_edit() -> void:
	print("== the World Painter in play: the host's, and the players' when the host shares it")
	var sp := _painted()
	_start(sp)
	var strm: Dictionary = Session.state.stream
	check(Session.can_paint(1), "the host can paint an Adventure in a world with a spec")
	check(not Session.can_paint(2), "a player can't, until it is shared")
	var stamp0 := int(strm.spec_stamp)
	var edit := WorldSpec.clean(strm.spec)
	edit.dials.water = 0.8
	edit.mode = "finite"   # (a try at changing the world's shape)
	edit.size = "planet"
	Session.request({"type": "world_edit", "spec": edit})
	strm = Session.state.stream
	check(int(strm.spec_stamp) != stamp0 and is_equal_approx(float(strm.spec.dials.water), 0.8), "the host's repaint is applied (new stamp, new dial)")
	check(str(strm.spec.mode) == "endless" and str(strm.spec.size) == "isle", "…and the shape stays what it was (%s %s)" % [str(strm.spec.mode), str(strm.spec.size)])
	check(strm.spec.get("detail", {}) == WorldSpec.clean(sp).detail, "…without losing the square edits (the host sent none: kept)")
	check(int(strm.spec_stamp) == WorldSpec.stamp_of(strm.spec, int(strm.set.seed)), "the stamp matches the new spec")
	var places0: int = strm.spec.paint.places.size()
	Session._handle(2, {"type": "world_edit", "spec": WorldSpec.make("endless")})
	check(Session.state.stream.spec.get("paint", {}).get("places", {}).size() == places0, "a player's repaint is refused while it is not shared")
	check(not bool(Session.state.get("paint_share", false)), "not shared by default")
	Session.request({"type": "dm_paint_share", "on": true})
	check(Session.can_paint(2), "shared: a player can paint")
	var pe := WorldSpec.clean(Session.state.stream.spec)
	pe.dials.water = 0.3
	pe.erase("detail")
	Session._handle(2, {"type": "world_edit", "spec": pe, "detail": true})
	check(is_equal_approx(float(Session.state.stream.spec.dials.water), 0.3), "a shared player's repaint is applied")
	check(Session.state.stream.spec.get("detail", {}) == WorldSpec.clean(sp).detail, "…and never touches the DM's square edits, even if it asks to")
	check("paint_share" in Session.SAVED_STATE, "the sharing switch is saved with the game")
	Session._handle(2, {"type": "dm_paint_share", "on": false})
	check(Session.can_paint(2), "a player can't switch it off (DM only)")
	Session.request({"type": "dm_paint_share", "on": false})
	check(not Session.can_paint(2), "the host takes it back")
	Session.leave()
	_start({})
	check(not Session.can_paint(1), "an adventure without a spec has no painter")
	Session.leave()

func _session_wire() -> void:
	print("== what a player's state holds: a pointer to the spec, no square edits")
	var sp := _painted()
	_start(sp)
	var ps: Dictionary = Session._player_state()
	var pst: Dictionary = ps.stream
	check(not pst.has("spec") and bool(pst.get("spec_ref", false)), "the player's state points at the spec instead of holding it")
	check(Session.state.stream.has("spec") and not Session.state.stream.has("spec_ref"), "the host's own state is untouched")
	check(var_to_bytes(ps).size() < var_to_bytes(Session.state).size(), "…and is smaller (%d vs %d bytes)" % [var_to_bytes(ps).size(), var_to_bytes(Session.state).size()])
	var pub := WorldShare.for_players(Session.state.stream.spec)
	Session._wspec = {}
	Session._rpc_world_spec(WorldShare.delta(pub, {}))
	Session._restore_spec(ps)
	check(WorldSpec.on(ps.stream) and ps.stream.spec == pub, "the player gets the spec back, working (WorldSpec.on)")
	check(not ps.stream.spec.has("detail") and not var_to_str(ps.stream).contains("Zz Hermit") and not var_to_str(ps.stream).contains("Zz Raiders"), "…without the DM's NPCs and monster groups")
	check(int(ps.stream.spec_stamp) == WorldSpec.stamp_of(ps.stream.spec, int(ps.stream.set.seed)), "…and the stamp checks out (the same world)")
	Session._wspec = {}
	Session.leave()

# ================================================================ play-through

## Carry the party to world cell wc (as road travel does): the map is made afresh round it.
func _jump(wc: Vector2i) -> void:
	Session._stream_apply(MapStream.relocate(Session.engine, wc), [], true)

func _local(wc: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return wc - Vector2i(int(st.ox), int(st.oy))

func _play_through() -> void:
	print("== a world painted with every tool, played: the party goes to each place and finds it")
	var sp := _painted()
	_start(sp)
	var stp: Dictionary = Session.state.stream
	var lamp := MapObjects.at(Session.state, _local(placed.lamp))
	check(lamp.size() == 1 and MapObjects.is_lamp(lamp[0]) and str(lamp[0].get("name", "")) == "Zz Lantern", "the painted lamp is on the first map")
	var npcs: Array = MapObjects.list(Session.state).filter(func(o): return str(o.get("name", "")) == "Zz Hermit")
	check(npcs.size() == 1, "…the Hermit with his errand")
	var doors: Array = MapObjects.list(Session.state).filter(func(o): return MapObjects.is_door(o) and Rect2i(_local(placed.house), Vector2i(12, 12)).has_point(o.pos))
	check(not doors.is_empty(), "…and the house with its door")
	check(not Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")).begins_with("surface|g")).is_empty(), "…and the raiders")
	var town_t := Adventure.region_town(stp, placed.town)
	check(town_t != Adventure.NO_TOWN and Adventure.town_name(stp, town_t) == "Zz Anvilhold" and Adventure.town_people(stp, town_t) == "dwarf", "the stamped town is in its region: Zz Anvilhold, dwarf")
	_jump(Vector2i(Adventure._town_centre(stp, town_t)))
	stp = Session.state.stream
	var paved := 0
	for g in Session.state.get("ground", PackedByteArray()):
		if int(g) in [MapGenerator.G_COBBLE, MapGenerator.G_FLAG]:
			paved += 1
	check(Adventure.town_of(stp, Adventure._chunk_of(Adventure._town_centre(stp, town_t))) != Adventure.NO_TOWN and paved > 20, "walking in: the town is built round the party (%d paved squares)" % paved)
	check(stp.get("sites", []).any(func(s): return str(s.get("town", "")) == "Zz Anvilhold"), "…its shops and inn are on the stream, for the 🌍 Map to list once seen")
	var lair := Lairs.in_region(stp, placed.lair)
	check(not lair.is_empty() and str(lair.kind) == "dragon" and str(lair.name) == "Zz Emberhall", "the lair is in its region: Zz Emberhall, a dragon's")
	_jump(Vector2i(Rect2i(lair.rect).get_center()))
	stp = Session.state.stream
	check(not Session.engine.all_combatants().filter(func(c): return c.kind == "monster").is_empty(), "walking in: the lair has its garrison")
	var lm := Landmarks.in_cell(stp, Landmarks.cell_of_region(placed.landmark))
	check(str(lm.get("kind", "")) == "broken_tower" and str(lm.get("name", "")) == "Zz Spire", "the landmark is there: Zz Spire")
	_jump(Vector2i(_rmid(placed.landmark)))
	stp = Session.state.stream
	check(not Landmarks.at_chunk(stp, Adventure._chunk_of(_rmid(placed.landmark))).is_empty(), "walking in: the broken tower stands")
	var sh := Sites.at_chunk(stp, Adventure._chunk_of(_rmid(placed.site)))
	check(str(sh.get("kind", "")) == "shrine", "the shrine is in its chunk")
	_jump(Vector2i(_rmid(placed.site)))
	check(Session.engine.in_bounds(_local(Vector2i(_rmid(placed.site)))), "walking in: the shrine's ground is on the map")
	check(LandPaint.biome(Session.state.stream, placed.desert_q) == "swamp", "the painted swamp is swamp")
	_jump(Vector2i(placed.desert_q))
	check(Adventure.chunk_terrain(Session.state.stream, Adventure._chunk_of(placed.desert_q)) == "swamp", "walking in: the ground is swamp")
	_jump(Vector2i(placed.home))
	var again := MapObjects.at(Session.state, _local(placed.lamp))
	check(again.size() == 1 and str(again[0].get("name", "")) == "Zz Lantern", "back home the lamp is where it was")
	var clean := MapStream.clean(Session.map_snapshot().stream)
	check(WorldSpec.stamp_of(clean.spec, seed_n) == int(clean.spec_stamp) and clean.spec.detail == WorldSpec.clean(sp).detail, "a saved game keeps the painted world and its squares")
	Session.leave()

# ================================================================ the painter screen

func _painter_screen() -> void:
	print("== the painter: sharing, and the painter in play")
	var sp := _painted()
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "Zz Screen", "seed": 4242, "spec": sp}
	add_child(wp)
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	check(wp.find_child("ShareButton", true, false) != null, "a 📤 Share button")
	check(wp.find_child("OpenButton", true, false) != null, "…beside 📂 Open")
	var n0 := WorldSpec.list_worlds().size()
	var line := WorldShare.pack_text("Zz From Friend", 31337, sp)
	check(wp.import_text(line, ""), "pasted text imports")
	check(WorldSpec.list_worlds().size() == n0 + 1 and wp.world_name == "Zz From Friend" and wp.seed_n == 31337, "…it joins the library and opens (%s)" % wp.world_name)
	check(not wp.import_text("not a world", "") and wp.status_lbl.text != "", "a bad paste says why (%s)" % wp.status_lbl.text.left(50))
	var path := "user://zz_painter_export.%s" % WorldShare.EXT
	check(wp.export_to(path) and FileAccess.file_exists(path), "the painter exports the open world to a file")
	check(WorldShare.import_file(path).ok, "…which imports again")
	DirAccess.remove_absolute(path)
	wp.queue_free()
	await _frames(2)
	for host in [true, false]:
		var lp := WorldPainter.new()
		lp.pick_mode = true
		lp.live = true
		lp.live_host = host
		lp.pending_world = {"name": "Zz Live", "seed": seed_n, "spec": sp}
		add_child(lp)
		lp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await _frames(3)
		var who := "host's" if host else "player's"
		var got := []
		lp.use_world.connect(func(w): got.append(w))
		var ub := lp.find_child("UseButton", true, false) as Button
		check(ub != null and ub.text.begins_with("✓ Apply"), "the %s painter has ✓ Apply to the game" % who)
		check(lp.find_child("OpenButton", true, false) == null, "…and no 📂 Open")
		var mp := lp.find_child("ModePick", true, false) as Control
		check(mp != null and not mp.visible, "…the world's shape is fixed (no kind picker)")
		var ns := lp.find_child("NewSeed", true, false) as Control
		check(ns == null or not ns.visible, "…and no new seed")
		check((lp.find_child("ZoomSquares", true, false) != null) == host, "…%s Squares tools" % ("with" if host else "without"))
		lp._use()
		check(got.size() == 1 and got[0].spec.has("paint") and WorldSpec.list_worlds().filter(func(w): return str(w.name) == "Zz Live").is_empty(), "Apply hands the world back (nothing saved to the library)")
		lp.queue_free()
		await _frames(2)

# ================================================================ map settings and the cost on a big world

func _menu_and_cost() -> void:
	print("== new adventure map settings, and what a planet-size painted world costs")
	var mm = load("res://scripts/ui/main_menu.gd")
	check(mm._world_for("").is_empty(), "the plain endless world has no spec")
	var paint: Dictionary = mm._world_for("@paint")
	check(str(paint.spec.mode) == "endless" and paint.has("seed"), "a paintable endless world is an endless spec with a seed of its own")
	for kind in ["isle", "kingdom", "continent"]:
		var w: Dictionary = mm._world_for("@" + kind)
		check(str(w.spec.mode) == "finite" and str(w.spec.size) == kind, "a new %s is a finite %s" % [kind, kind])
	check(mm._world_for("zz no such world").is_empty(), "a name that isn't a saved world gives nothing")
	# A planet with a lot of paint: how long sharing it takes.
	var sp := WorldSpec.prepare(WorldSpec.make("finite", "planet"), seed_n)
	var st := _st(sp)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var o := Vector2(sp.origin[0], sp.origin[1])
	var strokes := 0
	for i in 240:
		var q := Vector2(rng.randf_range(2000.0, 150000.0), rng.randf_range(2000.0, 70000.0))
		var s := LandPaint.begin(sp, "biome", {"radius": 400.0, "soft": 0.3, "biome": ["forest", "swamp", "badlands"][i % 3], "level": 2})
		LandPaint.dab(s, sp, seed_n, st, q, [])
		if not LandPaint.finish(s, sp).is_empty():
			strokes += 1
	var t0 := Time.get_ticks_msec()
	var keys := WorldShare.keys(WorldShare.for_players(sp))
	var t_keys := Time.get_ticks_msec() - t0
	var t1 := Time.get_ticks_msec()
	var line := WorldShare.pack_text("Zz Big", seed_n, sp)
	var t_pack := Time.get_ticks_msec() - t1
	var t2 := Time.get_ticks_msec()
	var back := WorldShare.unpack(line)
	var t_unpack := Time.get_ticks_msec() - t2
	print("    (%d strokes, %d tiles: keys %d ms, pack %d ms to %d KB, unpack %d ms)" % [strokes, LandPaint.tile_count(sp), t_keys, t_pack, line.length() / 1024, t_unpack])
	check(back.ok and LandPaint.tile_count(back.spec) == LandPaint.tile_count(sp), "a heavily painted planet packs and unpacks whole")
	check(t_keys < 60, "fingerprinting it for each broadcast takes %d ms (under 60)" % t_keys)
	check(t_pack < 1500 and t_unpack < 1500, "packing and unpacking take %d and %d ms (under 1.5 s)" % [t_pack, t_unpack])
	check(keys.has("paint"), "its paint is one part of the spec")
