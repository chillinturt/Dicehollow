extends Node
## World Painter III (armory chat 20): land brushes. A biome stroke changes biome_at there and nowhere else; raising
## land makes mountains and lifts height_at; undo restores the tiles exactly, redo puts them back; paint survives
## save and load (a saved world, and an adventure set in it). Also: water (sea, lake, dry land), wetter / drier,
## warmer / colder, danger, smooth, flatten, back to generated (the world exactly as before), rivers re-traced
## downhill, big tiles on the whole planet with fine ones over them, paint staying with the planet when the start
## moves, the Feywild mirroring it and the realms below ignoring it, and (poll) towns staying where they stood with a
## warning, roads flagged too. The painter screen paints with the mouse and undoes with its buttons.
## Run: Godot --headless --path . res://tests/land_brush_test.tscn [-- <seed>]

const GAME := "zz land_brush_test (delete me)"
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
	WorldSpec.test_dir = "user://worlds_land_brush_test"
	_clear_worlds()
	_biome_stroke()
	_raise()
	_undo_redo()
	_water()
	_climate_and_danger()
	_smooth_flatten()
	_rivers()
	_erase()
	_towns_stay()
	_roads_flagged()
	_planet_levels()
	_realms()
	_speed()
	_save_load()
	await _painter_screen()
	_clear_worlds()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	print("land_brush_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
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

func _endless() -> Dictionary:
	return WorldSpec.make("endless")

## One stroke of `tool` at q (planet-local = world cells in an endless world), a single dab.
func _stroke(sp: Dictionary, tool: String, q: Vector2, radius: float, opts := {}, hist: LandPaint.History = null) -> Dictionary:
	var o: Dictionary = opts.duplicate()
	o.radius = radius
	if not o.has("level"):
		o.level = 0
	if not o.has("soft"):
		o.soft = 0.3
	var st := _st(sp)
	var s := LandPaint.begin(sp, tool, o)
	LandPaint.dab(s, sp, seed_n, st, q, o.get("known", []))
	var rec := LandPaint.finish(s, sp)
	if hist != null:
		hist.push(rec)
	return rec

## A point far from home whose land passes `pred` (a Callable of the stream and point).
func _find(st: Dictionary, pred: Callable, from := Vector2(1600, -1400)) -> Vector2:
	for i in 900:
		var p := Vector2(WorldSpec.ANCHOR) + from + Vector2(float(i % 30) * 173.0, float(i / 30) * 167.0)
		if pred.call(st, p):
			return p
	return Vector2(INF, INF)

func _dry(st: Dictionary, p: Vector2) -> bool:
	return Adventure.sea_value(st, p) > Adventure.BEACH_TOP + 0.15

# ================================================================ a biome stroke

func _biome_stroke() -> void:
	print("== a biome stroke changes the land there and nowhere else")
	var sp := _endless()
	var st0 := _st(sp)
	var p := _find(st0, func(st, q): return _dry(st, q) and Adventure.biome_at(st, q) == "forest")
	check(p.x != INF, "found a forest far from home at %s" % str(p))
	var paint := "badlands"
	var grid: Array = []
	for gy in 30:
		for gx in 30:
			grid.append(p + Vector2(-600 + gx * 41.0, -600 + gy * 41.0))
	var before: Array = grid.map(func(q): return Adventure.biome_at(st0, q))
	var rec := _stroke(sp, "biome", p, 150.0, {"biome": paint})
	check(not rec.is_empty() and LandPaint.has_paint(sp), "the stroke painted %d tiles" % LandPaint.tile_count(sp))
	var st1 := _st(sp)
	check(Adventure.biome_at(st1, p) == paint, "biome_at under the brush is %s (was forest)" % Adventure.biome_at(st1, p))
	check(Adventure.chunk_biome(st1, Adventure._chunk_of(p)) == paint, "…and so is its chunk")
	var inside_ok := 0
	var inside_n := 0
	var outside_changed: Array = []
	for i in grid.size():
		var q: Vector2 = grid[i]
		var d := q.distance_to(p)
		var now := Adventure.biome_at(st1, q)
		if d < 90.0:
			inside_n += 1
			if now == paint:
				inside_ok += 1
		elif d > 185.0 and now != before[i]:
			outside_changed.append(q)
	check(inside_n > 0 and inside_ok == inside_n, "every point well inside is painted (%d/%d)" % [inside_ok, inside_n])
	check(outside_changed.is_empty(), "no point outside the brush changed (%d did)" % outside_changed.size())
	# The rim wanders and dithers: some cells in the border strip are each kind.
	var rim := {}
	for k in 360:
		var q := p + Vector2.RIGHT.rotated(TAU * k / 360.0) * 150.0
		rim[Adventure.cell_biome(st1, int(q.x), int(q.y)) == paint] = true
	check(rim.size() == 2, "the brush's rim mixes both lands (a soft, dithered edge)")
	# Height and water are untouched by a biome stroke.
	check(is_equal_approx(Adventure.height_value(st1, p), Adventure.height_value(st0, p)), "a biome stroke leaves the height alone")

# ================================================================ raise

func _raise() -> void:
	print("== raising land makes mountains")
	var sp := _endless()
	var st0 := _st(sp)
	var p := _find(st0, func(st, q):
		var h := Adventure.height_value(st, q)
		return _dry(st, q) and h > 0.0 and h < 0.22 and Adventure.biome_at(st, q) == "forest", Vector2(-2600, 1800))
	check(p.x != INF, "found low forest at %s" % str(p))
	var h0 := Adventure.height_value(st0, p)
	var ft0 := Adventure.height_at(st0, Vector2i(p))
	var far := p + Vector2(420, 0)
	var hf := Adventure.height_value(st0, far)
	_stroke(sp, "raise", p, 200.0)
	var st1 := _st(sp)
	var h1 := Adventure.height_value(st1, p)
	check(absf(h1 - h0 - 0.2) < 0.01, "one stroke raises the ground by its step (%.3f → %.3f)" % [h0, h1])
	_stroke(sp, "raise", p, 200.0)
	var st2 := _st(sp)
	var h2 := Adventure.height_value(st2, p)
	check(h2 > Adventure.MOUNT_H, "two strokes make high ground (%.3f > %.2f)" % [h2, Adventure.MOUNT_H])
	check(Adventure.biome_at(st2, p) in ["mountain", "tarns", "cave"], "…and it is mountains now (%s)" % Adventure.biome_at(st2, p))
	var ft2 := Adventure.height_at(st2, Vector2i(p))
	check(ft2 - ft0 >= 30, "height_at rose %d ft (%d → %d)" % [ft2 - ft0, ft0, ft2])
	check(is_equal_approx(Adventure.height_value(st2, far), hf), "ground 420 squares off is as it was")
	# The slope stays walkable: no plain-ground jump over 10 ft between neighbouring squares inside the brush.
	var worst := 0
	for k in 40:
		var a := Vector2i(p) + Vector2i(-100 + k * 5, 0)
		if not Adventure.cliff_at(st2, a) and not Adventure.cliff_at(st2, a + Vector2i(1, 0)):
			worst = maxi(worst, absi(Adventure.height_at(st2, a + Vector2i(1, 0)) - Adventure.height_at(st2, a)))
	check(worst <= 5, "painted slopes step at most 5 ft a square off the cliffs (%d)" % worst)
	_stroke(sp, "lower", p, 200.0, {"strength": 1.0})
	check(absf(Adventure.height_value(_st(sp), p) - h0 - 0.2) < 0.01, "Lower takes a stroke's worth back off")

# ================================================================ undo and redo

func _undo_redo() -> void:
	print("== undo and redo for every stroke")
	var sp := _endless()
	var stamp0 := WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n)
	var hist := LandPaint.History.new()
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(2400, 900)
	var snaps: Array = [JSON.stringify(sp.get("paint", {}))]
	for s in [["biome", {"biome": "swamp"}], ["raise", {}], ["water", {"water": "lake"}], ["colder", {}], ["erase", {"strength": 0.6}], ["danger_up", {}]]:
		_stroke(sp, str(s[0]), p + Vector2(snaps.size() * 40.0, 0), 160.0, s[1], hist)
		snaps.append(JSON.stringify(sp.get("paint", {})))
	check(hist.done.size() == 6, "six strokes, six undo steps (%d)" % hist.done.size())
	var exact := true
	for i in range(6, 0, -1):
		hist.undo(sp)
		if JSON.stringify(sp.get("paint", {})) != snaps[i - 1]:
			exact = false
	check(exact, "each undo restores the tiles exactly as they were")
	check(not sp.has("paint") and WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n) == stamp0, "all undone: no paint, the very world it was (stamp)")
	check(not hist.undo(sp), "nothing more to undo")
	var exact2 := true
	for i in 6:
		hist.redo(sp)
		if JSON.stringify(sp.get("paint", {})) != snaps[i + 1]:
			exact2 = false
	check(exact2 and not hist.can_redo(), "redo puts every stroke back, in order")
	hist.undo(sp)
	_stroke(sp, "warmer", p, 100.0, {}, hist)
	check(not hist.can_redo(), "a new stroke after an undo clears the redo list")
	# A stroke that changes nothing leaves no step.
	var n := hist.done.size()
	_stroke(sp, "biome", p, 100.0, {"biome": "swamp"}, hist)
	_stroke(sp, "biome", p, 100.0, {"biome": "swamp"}, hist)
	check(hist.done.size() == n + 1, "painting the same land twice is one step, not two")

# ================================================================ water

func _water() -> void:
	print("== water: sea, lake, dry land")
	var sp := _endless()
	var st0 := _st(sp)
	var p := _find(st0, func(st, q): return _dry(st, q) and Adventure.water_kind(st, int(q.x), int(q.y), []) == Adventure.W_LAND, Vector2(2200, 2600))
	_stroke(sp, "water", p, 180.0, {"water": "sea"})
	var st1 := _st(sp)
	check(Adventure.water_kind(st1, int(p.x), int(p.y), []) in [Adventure.W_SEA, Adventure.W_SHALLOW], "a sea stroke floods the land (%d)" % Adventure.water_kind(st1, int(p.x), int(p.y), []))
	check(Adventure.water_terrain(st1, Adventure._chunk_of(p)) in ["ocean", "coast", "islands"], "…and its chunk is sea (%s)" % Adventure.water_terrain(st1, Adventure._chunk_of(p)))
	check(Adventure.height_value(st1, p) < Adventure.height_value(st0, p), "the sea floor lies lower than the land did")
	# Dry land out at sea.
	var sea := _find(st0, func(st, q): return Adventure.sea_value(st, q) < Adventure.SEA_LEVEL - 0.15, Vector2(-4000, -3000))
	check(sea.x != INF, "found open sea at %s" % str(sea))
	if sea.x != INF:
		var sp2 := _endless()
		_stroke(sp2, "water", sea, 200.0, {"water": "land"})
		var st2 := _st(sp2)
		check(not Adventure.water_kind(st2, int(sea.x), int(sea.y), []) in [Adventure.W_SEA, Adventure.W_SHALLOW], "a dry-land stroke raises an island from the sea")
		check(Adventure.biome_at(st2, sea) != "", "…with a land of its own (%s)" % Adventure.biome_at(st2, sea))
	# A lake.
	var sp3 := _endless()
	var lp := _find(st0, func(st, q): return Adventure.sea_value(st, q) > Adventure.BEACH_TOP + 0.3 and Adventure.water_kind(st, int(q.x), int(q.y), []) == Adventure.W_LAND, Vector2(1800, 3000))
	_stroke(sp3, "water", lp, 90.0, {"water": "lake"})
	check(Adventure.water_kind(_st(sp3), int(lp.x), int(lp.y), []) == Adventure.W_LAKE, "a lake stroke fills a lake")
	check(Adventure.water_kind(_st(sp3), int(lp.x) + 200, int(lp.y), []) == Adventure.water_kind(st0, int(lp.x) + 200, int(lp.y), []), "…and only there")

# ================================================================ climate and danger

func _climate_and_danger() -> void:
	print("== wetter, drier, warmer, colder, danger")
	var sp := _endless()
	var st0 := _st(sp)
	var p := _find(st0, func(st, q): return _dry(st, q) and Adventure.biome_at(st, q) == "forest", Vector2(-1800, -2600))
	var m0 := WorldSpec.moisture(st0, p)
	var t0 := WorldSpec.temperature(st0, p)
	_stroke(sp, "wetter", p, 160.0)
	check(absf(WorldSpec.moisture(_st(sp), p) - m0 - 0.18) < 0.01, "wetter: moisture %.2f → %.2f" % [m0, WorldSpec.moisture(_st(sp), p)])
	_stroke(sp, "drier", p, 160.0)
	_stroke(sp, "drier", p, 160.0)
	check(WorldSpec.moisture(_st(sp), p) < m0 - 0.15, "drier twice: drier than it began")
	for i in 5:
		_stroke(sp, "colder", p, 160.0)
	var st1 := _st(sp)
	check(WorldSpec.temperature(st1, p) < t0 - 0.6, "colder: temperature %.2f → %.2f" % [t0, WorldSpec.temperature(st1, p)])
	check(Adventure.biome_at(st1, p) in ["tundra", "taiga", "frozen_marsh"], "five cold strokes bring the snow (%s)" % Adventure.biome_at(st1, p))
	_stroke(sp, "warmer", p, 160.0)
	check(WorldSpec.temperature(_st(sp), p) > WorldSpec.temperature(st1, p) + 0.1, "warmer warms it again")
	# Danger.
	var sp2 := _endless()
	var d0 := Adventure.danger_world(st0, p)
	var far := p + Vector2(500, 0)
	var df := Adventure.danger_world(st0, far)
	var pv0 := int(PlanetView.sample(st0, p)[4])
	_stroke(sp2, "danger_up", p, 160.0)
	_stroke(sp2, "danger_up", p, 160.0)
	var st2 := _st(sp2)
	check(Adventure.danger_world(st2, p) == mini(d0 + 2, Adventure.MAX_DANGER), "danger up twice: %d → %d" % [d0, Adventure.danger_world(st2, p)])
	check(Adventure.danger_world(st2, far) == df, "danger 500 squares off unchanged")
	check(int(PlanetView.sample(st2, p)[4]) == mini(pv0 + 2, Adventure.MAX_DANGER), "the planet view's danger layer shows it (%d → %d)" % [pv0, int(PlanetView.sample(st2, p)[4])])
	for i in 4:
		_stroke(sp2, "danger_down", p, 160.0)
	check(Adventure.danger_world(_st(sp2), p) == maxi(d0 - 2, 1), "danger down four times: %d (never below 1)" % Adventure.danger_world(_st(sp2), p))

# ================================================================ smooth and flatten

func _smooth_flatten() -> void:
	print("== smooth and flatten")
	var sp := _endless()
	var st0 := _st(sp)
	# Rough ground: where the height changes a lot over a short way.
	var p := _find(st0, func(st, q):
		return _dry(st, q) and absf(Adventure.height_value(st, q + Vector2(60, 0)) - Adventure.height_value(st, q - Vector2(60, 0))) > 0.08, Vector2(-3000, -1000))
	check(p.x != INF, "found a slope at %s" % str(p))
	var pts: Array = []
	for k in 60:
		pts.append(p + Vector2.RIGHT.rotated(k * 2.4) * sqrt(float(k) / 60.0) * 100.0)
	# Roughness: how far each point stands from the mean of the ground 30 squares round it (a slope has none).
	var rough := func(st: Dictionary) -> float:
		var tot := 0.0
		for q in pts:
			var m := 0.0
			for d in [Vector2(30, 0), Vector2(-30, 0), Vector2(0, 30), Vector2(0, -30)]:
				m += Adventure.height_value(st, q + d)
			tot += absf(Adventure.height_value(st, q) - m / 4.0)
		return tot / pts.size()
	var spread := func(st: Dictionary, target := INF) -> float:
		var hs: Array = pts.map(func(q): return Adventure.height_value(st, q))
		var mean: float = hs.reduce(func(a, b): return a + b, 0.0) / hs.size()
		if target != INF:
			mean = target
		return hs.reduce(func(a, b): return a + absf(b - mean), 0.0) / hs.size()
	var v0: float = rough.call(st0)
	_stroke(sp, "smooth", p, 160.0, {"soft": 0.2})
	var v1: float = rough.call(_st(sp))
	check(v1 < v0 * 0.75, "smooth evens the bumps (roughness %.4f → %.4f)" % [v0, v1])
	var sp2 := _endless()
	var target := Adventure.height_value(st0, p)
	var f0: float = spread.call(st0, target)
	_stroke(sp2, "flatten", p, 160.0, {"soft": 0.2})
	var f1: float = spread.call(_st(sp2), target)
	check(f1 < f0 * 0.5, "flatten brings the ground to the height where the stroke began (%.4f → %.4f)" % [f0, f1])

# ================================================================ rivers

func _rivers() -> void:
	print("== rivers re-trace downhill after height edits")
	var sp := _endless()
	var st0 := _st(sp)
	var river := {}
	var ck0 := Vector2i.ZERO
	for i in 400:
		var ck := Adventure._chunk_of(Vector2(WorldSpec.ANCHOR)) + Vector2i(60 + (i % 20) * 7, -70 + (i / 20) * 7)
		var rs := Adventure.rivers_near(st0, ck)
		for r in rs:
			if (r.pts as PackedVector2Array).size() >= 22:
				river = r
				ck0 = ck
				break
		if not river.is_empty():
			break
	check(not river.is_empty(), "found a river (%d steps)" % (river.get("pts", PackedVector2Array()) as PackedVector2Array).size())
	if river.is_empty():
		return
	var pts0: PackedVector2Array = river.pts
	# A hill across its lower course, well clear of its spring (raising the spring too would lift the whole
	# course evenly, and a river runs the same way down an evenly lifted hillside).
	var mid := pts0[pts0.size() * 2 / 3]
	var rad := clampf(mid.distance_to(pts0[0]) - 50.0, 30.0, 90.0)
	for i in 3:
		_stroke(sp, "raise", mid, rad, {"soft": 0.6})
	var st1 := _st(sp)
	check(is_equal_approx(Adventure.height_value(st1, pts0[0]), Adventure.height_value(st0, pts0[0])), "a hill raised across the river (%.3f → %.3f), its spring untouched" % [Adventure.height_value(st0, mid), Adventure.height_value(st1, mid)])
	var after: Array = []
	var seen := {}
	for q in pts0:
		for r in Adventure.rivers_near(st1, Adventure._chunk_of(q)):
			var k := str(r.pts[0])
			if not seen.has(k):
				seen[k] = true
				after.append(r)
	var downhill := true
	for r in after:
		var pp: PackedVector2Array = r.pts
		for j in pp.size() - 1:
			if Adventure.height_value(st1, pp[j + 1]) >= Adventure.height_value(st1, pp[j]):
				downhill = false
	check(downhill and after.size() > 0, "every river near the old course runs downhill over the painted ground (%d rivers)" % after.size())
	var same := after.any(func(r): return r.pts == pts0)
	check(not same, "the river's course changed where the land rose")
	var through := after.filter(func(r):
		var pp: PackedVector2Array = r.pts
		if pp[0].distance_to(mid) < rad + 20.0:
			return false   # (springs on the new high ground run off it)
		for j in range(1, pp.size()):
			if pp[j].distance_to(mid) < rad * 0.4:
				return true
		return false)
	check(through.is_empty(), "no river flows into the raised ground's middle (%d)" % through.size())

# ================================================================ back to generated

func _erase() -> void:
	print("== back to generated")
	var sp := _endless()
	var st0 := _st(sp)
	var stamp0 := WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n)
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(3000, -2000)
	var probes: Array = []
	for k in 80:
		probes.append(p + Vector2.RIGHT.rotated(k * 2.4) * sqrt(float(k) / 80.0) * 300.0)
	var look := func(st: Dictionary) -> Array:
		return probes.map(func(q): return [Adventure.biome_at(st, q), snappedf(Adventure.height_value(st, q), 0.0001), Adventure.danger_world(st, q), Adventure.water_kind(st, int(q.x), int(q.y), [])])
	var base: Array = look.call(st0)
	_stroke(sp, "biome", p, 200.0, {"biome": "graveyard"})
	_stroke(sp, "raise", p + Vector2(60, 0), 150.0)
	_stroke(sp, "water", p - Vector2(80, 0), 120.0, {"water": "lake"})
	_stroke(sp, "danger_up", p, 250.0)
	check(look.call(_st(sp)) != base, "four strokes changed the land")
	# A half-strength rub fades the paint; a full one takes it all.
	_stroke(sp, "erase", p, 400.0, {"strength": 0.5, "soft": 0.0})
	check(LandPaint.has_paint(sp), "a half-strength rub fades the paint without taking it all")
	_stroke(sp, "erase", p, 600.0, {"strength": 1.0, "soft": 0.0})
	check(not sp.has("paint"), "a full rub takes every tile")
	check(look.call(_st(sp)) == base, "the land is exactly what the generator made")
	check(WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n) == stamp0, "…the very same world (stamp)")

# ================================================================ towns stay (poll) and roads

func _town_near(st: Dictionary, far_from := 600.0) -> Vector2i:
	var hr := Adventure._region_of(Adventure._chunk_of(Vector2(WorldSpec.ANCHOR)))
	for t in Adventure.towns_in(st, hr - Vector2i(12, 12), hr + Vector2i(12, 12)):
		var c := Vector2(t * MapStream.CHUNK) + Vector2.ONE * MapStream.CHUNK
		if t != Adventure.first_town(st) and c.distance_to(Vector2(WorldSpec.ANCHOR)) > far_from and _dry(st, c):
			return t
	return Adventure.NO_TOWN

func _towns_stay() -> void:
	print("== towns stay where they stood, with a warning (poll)")
	var sp := _endless()
	var st0 := _st(sp)
	var t := _town_near(st0)
	check(t != Adventure.NO_TOWN, "found a town at %s" % str(t))
	if t == Adventure.NO_TOWN:
		return
	var r := Adventure._region_of(t)
	var nm := Adventure.town_name(st0, t)
	var people := Adventure.town_people(st0, t)
	var size := Adventure.town_size(st0, t)
	var c := Vector2(t * MapStream.CHUNK) + Vector2.ONE * MapStream.CHUNK
	_stroke(sp, "water", c, 260.0, {"water": "sea"})
	var st1 := _st(sp)
	check(Adventure.region_town(st1, r) == t, "the sea came, the town of %s stayed put" % nm)
	check(Adventure.town_people(st1, t) == people and Adventure.town_size(st1, t) == size, "…the same people (%s) and size (%s)" % [people, size])
	check(Adventure.town_of(st1, t) == t and Adventure.chunk_terrain(st1, t) == "town", "…and its ground is still a town")
	var fl := LandPaint.flags(st1)
	var mine := fl.filter(func(f): return str(f.kind) == "town" and f.t == t)
	check(mine.size() == 1 and bool(mine[0].serious) and str(mine[0].why).contains("sea"), "a warning: %s" % (str(mine[0].why) if not mine.is_empty() else "none"))
	# Without its pin the generator would have done something else with it.
	var bare := sp.duplicate(true)
	bare.paint.erase("towns")
	var moved := Adventure.region_town(_st(bare), r)
	check(moved != t, "(unpinned, the generator would have moved or dropped it: %s)" % str(moved))
	# Waving the warning away keeps the town and hides the badge.
	var hist := LandPaint.History.new()
	var after := (sp.paint as Dictionary).duplicate(true)
	var probe := sp.duplicate(true)
	LandPaint.wave(probe, t)
	after = probe.paint
	hist.push(LandPaint.whole(sp, after))
	LandPaint.put(hist.done[0], sp, "new")
	check(LandPaint.flags(_st(sp)).filter(func(f): return str(f.kind) == "town" and f.t == t).is_empty(), "waved away: no badge, the town still there")
	hist.undo(sp)
	check(LandPaint.flags(_st(sp)).filter(func(f): return str(f.kind) == "town" and f.t == t).size() == 1, "undo brings the badge back")
	# A mountain raised on another town.
	var sp2 := _endless()
	var t2 := Adventure.NO_TOWN
	var hr := Adventure._region_of(Adventure._chunk_of(Vector2(WorldSpec.ANCHOR)))
	for o in Adventure.towns_in(st0, hr - Vector2i(12, 12), hr + Vector2i(12, 12)):
		if o != t and o != Adventure.first_town(st0) and not Adventure.land_terrain(st0, o) in ["mountain", "cave"]:
			t2 = o
			break
	if t2 != Adventure.NO_TOWN:
		var c2 := Vector2(t2 * MapStream.CHUNK) + Vector2.ONE * MapStream.CHUNK
		for i in 3:
			_stroke(sp2, "raise", c2, 240.0)
		var st2 := _st(sp2)
		var f2 := LandPaint.flags(st2).filter(func(f): return str(f.kind) == "town" and f.t == t2)
		check(Adventure.region_town(st2, Adventure._region_of(t2)) == t2 and f2.size() == 1 and str(f2[0].why).contains("mountains"),
			"a new mountain range: %s stays, warned: %s" % [Adventure.town_name(st2, t2), str(f2[0].why) if not f2.is_empty() else "none"])
	# Back to generated round the town: the pin goes, the generator's town is back.
	_stroke(sp, "erase", c, 500.0, {"soft": 0.0})
	check(not sp.has("paint") and Adventure.region_town(_st(sp), r) == t, "rubbed out: no pin left, the generator's own town")
	# Pins belong to their world: a new seed ignores them.
	var sp3 := _endless()
	_stroke(sp3, "water", c, 260.0, {"water": "sea"})
	var other := WorldSpec.probe_stream(sp3, seed_n + 1)
	check((WorldSpec.k(other).paint.towns as Dictionary).is_empty(), "another seed's world ignores the pins")

func _roads_flagged() -> void:
	print("== roads paint no longer suits are flagged")
	var sp := _endless()
	var st0 := _st(sp)
	var t := _town_near(st0, 900.0)
	if t == Adventure.NO_TOWN:
		check(false, "no town for the road check")
		return
	var links := Adventure.town_links(st0, t)
	check(links.size() > 0, "%s has roads (%d)" % [Adventure.town_name(st0, t), links.size()])
	var c := Vector2(t * MapStream.CHUNK) + Vector2.ONE * MapStream.CHUNK
	_stroke(sp, "water", c, 520.0, {"water": "sea", "soft": 0.1})
	var fl := LandPaint.flags(_st(sp))
	var roads := fl.filter(func(f): return str(f.kind) == "road" and (f.t == t or f.b == t))
	check(roads.size() > 0, "a sea round the town flags its roads: %s" % (str(roads[0].why) if not roads.is_empty() else "none"))
	check(fl.size() > 0 and bool(fl[0].serious), "serious warnings come first")

# ================================================================ the whole planet: big tiles, fine tiles

func _planet_levels() -> void:
	print("== big strokes on the whole planet, fine ones over them")
	var sp := WorldSpec.prepare(WorldSpec.make("finite", "planet"), seed_n)
	var s0: Array = sp.start
	var q := Vector2(float(s0[0]) + 30000.0, float(s0[1]))
	var o := Vector2(sp.origin[0], sp.origin[1])
	var st0 := _st(sp)
	var land0 := Adventure.biome_at(st0, q + o)
	var lv := LandPaint.level_for(15000.0, 1500.0)
	check(lv >= 5, "a brush 3 miles wide on the planet paints big tiles (level %d, %d squares)" % [lv, LandPaint.tile_size(lv)])
	var job0 := _render(sp)
	_stroke(sp, "biome", q, 15000.0, {"biome": "badlands", "level": lv, "soft": 0.2})
	check(LandPaint.tile_count(sp) < 1500, "…in few tiles (%d)" % LandPaint.tile_count(sp))
	var st1 := _st(sp)
	var dry_pts := 0
	var painted := 0
	for k in 40:
		var pq := q + Vector2.RIGHT.rotated(k * 2.4) * sqrt(float(k) / 40.0) * 9000.0
		if Adventure.sea_value(st1, pq + o) < Adventure.BEACH_TOP or WorldSpec.climate(st1, pq + o)[4] > 0.0:
			continue
		dry_pts += 1
		if Adventure.biome_at(st1, pq + o) == "badlands":
			painted += 1
	check(dry_pts > 0 and painted == dry_pts, "the land under it is badlands (%d/%d dry points; was %s at the middle)" % [painted, dry_pts, land0])
	var sh0 := PlanetView.shares(job0)
	var sh1 := PlanetView.shares(_render(sp))
	check(float(sh1.desert) > float(sh0.desert), "the planet view shows more desert (%.3f → %.3f)" % [float(sh0.desert), float(sh1.desert)])
	_stroke(sp, "biome", q, 150.0, {"biome": "swamp", "level": 0})
	var st2 := _st(sp)
	check(Adventure.biome_at(st2, q + o) == "swamp", "a fine stroke paints a swamp in the desert (finest tiles win)")
	check(Adventure.biome_at(st2, q + o + Vector2(1500, 0)) == "badlands", "…and the desert round it stays")
	# The paint stays with the planet when the DM moves the start.
	var res := WorldSpec.move_start(sp, seed_n, Vector2i(int(s0[0]) + 2000, int(s0[1]) + 1500))
	if res.ok:
		var sp2: Dictionary = res.spec
		var o2 := Vector2(sp2.origin[0], sp2.origin[1])
		check(o2 != o and Adventure.biome_at(_st(sp2), q + o2) == "swamp", "the start moved; the painted swamp is still at its place on the planet")
	else:
		check(false, "couldn't move the start for the frame check: %s" % str(res.why))

func _render(sp: Dictionary, px := 120) -> PlanetView.Job:
	var st := _st(sp)
	var area := PlanetView.world_area(st)
	var sz := PlanetView.fit_size(area, px)
	return PlanetView.render(st, area, sz.x, sz.y)

# ================================================================ the realms

func _realms() -> void:
	print("== the Feywild mirrors the paint; the realms below ignore it")
	var sp := _endless()
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(2600, 1400)
	var under0 := _st(sp)
	under0.realm = "underdark"
	var uh := Adventure.height_value(under0, p)
	var ub := Adventure.biome_at(under0, p)
	_stroke(sp, "biome", p, 150.0, {"biome": "frozen_marsh"})
	_stroke(sp, "raise", p, 150.0)
	var fey := _st(sp)
	fey.realm = "feywild"
	check(Adventure.biome_at(fey, p) == "frozen_marsh", "the Feywild's land at the same spot is the painted one")
	var under := _st(sp)
	under.realm = "underdark"
	check(Adventure.biome_at(under, p) == ub and is_equal_approx(Adventure.height_value(under, p), uh), "the Underdark below is untouched")

# ================================================================ speed

func _speed() -> void:
	print("== speed")
	var sp := _endless()
	var st0 := _st(sp)
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(2000, 0)
	var pts: Array = []
	for k in 6000:
		pts.append(p + Vector2(float(k % 80) * 7.3, float(k / 80) * 6.1))
	var t := Time.get_ticks_usec()
	for q in pts:
		Adventure.height_value(st0, q)
		Adventure.biome_at(st0, q)
	var plain := Time.get_ticks_usec() - t
	# Paint lots: strokes all over, at two levels.
	for k in 30:
		_stroke(sp, ["raise", "wetter", "biome", "colder"][k % 4], p + Vector2(float(k % 6) * 120.0, float(k / 6) * 110.0), 140.0, {"biome": "swamp"})
	_stroke(sp, "warmer", p + Vector2(300, 300), 2000.0, {"level": 3})
	var st1 := _st(sp)
	t = Time.get_ticks_usec()
	for q in pts:
		Adventure.height_value(st1, q)
		Adventure.biome_at(st1, q)
	var painted := Time.get_ticks_usec() - t
	check(painted < plain * 3, "reading painted land costs %.1f× plain (%d tiles; %d → %d µs for 6000 points)" % [float(painted) / maxf(1.0, plain), LandPaint.tile_count(sp), plain, painted])
	var pl := WorldSpec.prepare(WorldSpec.make("finite", "planet"), seed_n)
	for k in 6:
		_stroke(pl, "raise", Vector2(pl.start[0], pl.start[1]) + Vector2(k * 20000.0, 5000.0), 12000.0, {"level": 5})
	var stp := _st(pl)
	var area := PlanetView.world_area(stp)
	var sz := PlanetView.fit_size(area, WorldPainter.MAX_PX)
	t = Time.get_ticks_msec()
	PlanetView.render(stp, area, sz.x, sz.y)
	var ms := Time.get_ticks_msec() - t
	check(ms < 2500, "a painted planet's preview still draws in %d ms" % ms)

# ================================================================ save and load

func _save_load() -> void:
	print("== paint survives save and load")
	var sp := WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n)
	sp.fixed = true
	var s0: Array = sp.start
	var q := Vector2(float(s0[0]) + 700.0, float(s0[1]) - 300.0)
	var o := Vector2(sp.origin[0], sp.origin[1])
	_stroke(sp, "biome", q, 160.0, {"biome": "graveyard"})
	_stroke(sp, "raise", q + Vector2(400, 0), 160.0)
	_stroke(sp, "danger_up", q, 200.0)
	var st0 := _st(sp)
	st0.pace = Adventure.PACE   # (an adventure started in it is a new one: pace 2)
	var want := [Adventure.biome_at(st0, q + o), Adventure.height_value(st0, q + o + Vector2(400, 0)), Adventure.danger_world(st0, q + o)]
	check(str(want[0]) == "graveyard", "painted a barrow-land by the start")
	# JSON (the world file's form): ints in thousandths come back exactly.
	var back := WorldSpec.clean(JSON.parse_string(JSON.stringify(sp)))
	check(JSON.stringify(back.get("paint", {})) == JSON.stringify(WorldSpec.clean(sp).get("paint", {})), "through JSON the paint comes back tile for tile")
	check(WorldSpec.stamp_of(back, seed_n) == WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n), "…the same world (stamp)")
	check(WorldSpec.save_world("zz Painted Land", seed_n, sp), "saved the world")
	var w := WorldSpec.load_world("zz Painted Land")
	check(not w.is_empty() and JSON.stringify(w.spec.get("paint", {})) == JSON.stringify(WorldSpec.clean(sp).paint), "opened again, the paint is all there (%d tiles)" % LandPaint.tile_count(w.get("spec", {})))
	# An adventure in it, saved and continued.
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 2), "town", "safe", w)
	var st: Dictionary = Session.state.stream
	var o2 := Vector2(st.spec.origin[0], st.spec.origin[1])
	check(o2 == o and Adventure.biome_at(st, q + o) == "graveyard", "the adventure's land is the painted land")
	Session.leave()
	Session.start_offline("You", 20, 12)
	Session.game_name = GAME
	Session.open_campaign(GAME)
	var st2: Dictionary = Session.state.stream
	var got := [Adventure.biome_at(st2, q + o), Adventure.height_value(st2, q + o + Vector2(400, 0)), Adventure.danger_world(st2, q + o)]
	check(got[0] == want[0] and is_equal_approx(float(got[1]), float(want[1])) and got[2] == want[2], "continued from the save: the same land, height and danger %s" % str(got))
	check(JSON.stringify(st2.spec.get("paint", {})) == JSON.stringify(WorldSpec.clean(sp).paint), "…and the same tiles")
	Session.leave()
	CharacterStore.delete_campaign(GAME)

# ================================================================ the painter screen

func _painter_screen() -> void:
	print("== the World Painter's brushes")
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("endless")}
	add_child(wp)
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	for t in LandPaint.TOOLS:
		check(wp.find_child("Tool_" + str(t[0]), true, false) != null, "a %s brush button" % str(t[1]))
	check(wp.find_child("BrushSize", true, false) is HSlider and wp.find_child("BrushSoft", true, false) is HSlider and wp.find_child("BrushStrength", true, false) is HSlider,
		"size, softness and strength sliders")
	# Land zoom over open country, the Raise brush, a drag across the map.
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(2400, -900)
	wp.centre = p
	wp.spp = 8.0
	wp._view_changed()
	(wp.find_child("Tool_raise", true, false) as Button).pressed.emit()
	check(wp.tool == "raise", "the Raise brush is picked")
	var mid: Vector2 = wp.map.size * 0.5
	var ev := func(e: InputEvent): wp._map_input(e)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = mid
	ev.call(down)
	for k in 5:
		var mv := InputEventMouseMotion.new()
		mv.position = mid + Vector2(8.0 * (k + 1), 0)
		mv.relative = Vector2(8, 0)
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev.call(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = mid + Vector2(40, 0)
	ev.call(up)
	check(LandPaint.has_paint(wp.spec) and wp.history.done.size() == 1, "a drag paints one stroke (%d tiles)" % LandPaint.tile_count(wp.spec))
	check(absf(wp.centre.x - p.x) < 1.0, "painting doesn't pan the map")
	var h1 := Adventure.height_value(wp.st, p)
	check(h1 > Adventure.height_value(_st(WorldSpec.make("endless")), p) + 0.1, "the painter's world is raised there")
	(wp.find_child("UndoButton", true, false) as Button).pressed.emit()
	check(not LandPaint.has_paint(wp.spec) and wp.history.can_redo(), "↶ Undo takes it back")
	(wp.find_child("RedoButton", true, false) as Button).pressed.emit()
	check(LandPaint.has_paint(wp.spec), "↷ Redo puts it back")
	# Look mode: a drag pans again.
	(wp.find_child("Tool_none", true, false) as Button).pressed.emit()
	ev.call(down)
	var mv2 := InputEventMouseMotion.new()
	mv2.position = mid + Vector2(30, 0)
	mv2.relative = Vector2(30, 0)
	mv2.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.call(mv2)
	ev.call(up)
	check(absf(wp.centre.x - p.x) > 10.0 and wp.history.done.size() == 1, "with no brush a drag pans the map")
	# A town under painted sea: the badge and its choices.
	var t := _town_near(wp.st)
	if t != Adventure.NO_TOWN:
		var c := Vector2(t * MapStream.CHUNK) + Vector2.ONE * MapStream.CHUNK
		wp.set_tool("water")
		wp.brush.water = "sea"
		wp.paint_stroke_at([c], 260.0)
		check(wp.flags.any(func(f): return str(f.kind) == "town" and f.t == t), "the painter warns about %s" % Adventure.town_name(wp.st, t))

		var wb: Button = wp.find_child("WarnButton", true, false)
		check(wb != null and wb.visible and wb.text.contains(str(wp.flags.size())), "a ⚠ button counts the warnings (%s)" % (wb.text if wb != null else ""))
		wp.wave_flag(wp.flags.filter(func(f): return str(f.kind) == "town" and f.t == t)[0])
		check(not wp.flags.any(func(f): return str(f.kind) == "town" and f.t == t), "Leave it as it is: the badge goes")
		wp.undo_paint()
		check(wp.flags.any(func(f): return str(f.kind) == "town" and f.t == t), "…and undo brings it back")
		wp.fix_flag(wp.flags.filter(func(f): return str(f.kind) == "town" and f.t == t)[0])
		check(not wp.flags.any(func(f): return str(f.kind) == "town" and f.t == t), "Give it its land back: the paint round it is rubbed out")
	wp.clear_paint()
	check(not LandPaint.has_paint(wp.spec) and wp.history.can_undo(), "Clear all paint (and it can be undone)")
	wp.queue_free()
	await _frames(2)
