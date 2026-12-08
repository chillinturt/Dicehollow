extends Node
## World Painter V (armory chat 22): realms below & beyond. The same painting tools for the Upper and Lower Underdark
## and the Feywild: each layer's own dials (danger bands, glow, cities, lava / lakes / crystal / fungus, ways down and
## deep stairs; the Feywild's danger over the world's, twilight, fairy rings, unicorns, hags and the courts' seasons),
## brushes (the deep's own lands, glow and danger; the Feywild painted over its mirror, twilight and daylight) and
## places (drow, duergar and deep gnome cities; fey towns, unicorn glades and hag markets; lairs; court seats, poll: an
## elf town on the surface with its moon-gate). Every dial at its default leaves the realms as they were. Painted realm
## lands appear on arrival; a moved crossing keeps both ends in step (poll: both ends move together) and its far end is
## warned about; the Feywild's mirror follows a surface edit unless painted over; undo, save and load; the painter's
## layer switch.
## Run: Godot --headless --path . res://tests/realm_paint_test.tscn [-- <seed>]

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
	WorldSpec.test_dir = "user://worlds_realm_paint_test"
	_clear_worlds()
	_defaults()
	_under_dials()
	_fey_dials()
	_under_brushes()
	_fey_mirror()
	_realm_places()
	_courts()
	_crossings()
	_undo_save_load()
	_planet_view()
	await _painter_screen()
	_clear_worlds()
	print("realm_paint_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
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

func _view(sp: Dictionary, layer: String) -> Dictionary:
	return Realms.view(_st(sp), layer)

func _rmid(r: Vector2i) -> Vector2:
	return Vector2(r * WorldSpec.REGION_SQ) + Vector2.ONE * (WorldSpec.REGION_SQ * 0.5)

func _home_r(st: Dictionary) -> Vector2i:
	return Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))

func _dry(st: Dictionary, p: Vector2) -> bool:
	return Adventure.sea_value(st, p) > Adventure.BEACH_TOP + 0.12

## A region about `d` regions from home (searching outwards) that passes pred(st, r).
func _region(st: Dictionary, pred: Callable, d := 5) -> Vector2i:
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
			if pred.call(st, r):
				return r
	return Adventure.NO_TOWN

## One brush stroke (a single dab) of `tool` on layer `layer` of spec sp at planet-local q; the undo record.
func _stroke(sp: Dictionary, layer: String, tool: String, q: Vector2, radius := 60.0, opts := {}) -> Dictionary:
	var h := LandPaint.layer_sp(sp, layer)
	var o := {"radius": radius, "soft": 0.0, "strength": 1.0, "layer": layer}
	o.merge(opts, true)
	var s := LandPaint.begin(h, tool, o)
	LandPaint.dab(s, h, seed_n, _view(sp, layer) if layer != "" else _st(sp), q)
	var rec := LandPaint.finish(s, h)
	LandPaint.layer_back(sp, layer, h)
	return rec

## Add place rec to layer `layer` of spec sp; its id.
func _add(sp: Dictionary, layer: String, rec: Dictionary) -> String:
	var h := LandPaint.layer_sp(sp, layer)
	var res: Array = PlacePaint.with_added(h, rec)
	h.paint = res[0]
	LandPaint.layer_back(sp, layer, h)
	return str(res[1])

func _with_rdials(layer: String, d: Dictionary) -> Dictionary:
	var sp := _endless()
	sp.realm = WorldSpec.clean_realms({layer: {"dials": d}})
	return sp

## The share of points in an n × n grid (step squares apart, about c) whose Underdark land is b.
func _share(st: Dictionary, b: String, c := Vector2(2000, 1500), n := 40, step := 45.0) -> float:
	var hit := 0
	for y in n:
		for x in n:
			if Realms.biome_at(st, c + Vector2(x - n / 2, y - n / 2) * step) == b:
				hit += 1
	return float(hit) / float(n * n)

# ================================================================ dials at their defaults

func _defaults() -> void:
	print("== every realm dial at its default leaves the realms as they were")
	var bare := {"set": {"seed": seed_n, "terrain": "forest"}, "adv": true, "gen": WorldSpec.GEN, "home": [WorldSpec.ANCHOR.x, WorldSpec.ANCHOR.y], "first": [40, 30],
		"ox": 0, "oy": 0}
	var sp := _endless()
	var sp2 := _endless()
	sp2.realm = {"underdark": {"dials": {"lo": 3, "hi": 5, "glow": 0.5, "lava": 0.5}}, "feywild": {"dials": {"up": 1, "winter": 0.5}}}
	var c2 := WorldSpec.clean(sp2)
	check(not c2.has("realm") and WorldSpec.stamp_of(c2, seed_n) == WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n), "realm dials set to their defaults are left out (the same world stamp)")
	var a := Realms.view(bare, "underdark")
	var b := _view(sp, "underdark")
	var same := true
	for i in 300:
		var p := Vector2(float((i * 7919) % 6000) - 3000.0, float((i * 104729) % 6000) - 3000.0)
		if Realms.biome_at(a, p) != Realms.biome_at(b, p) or Realms.danger(a, p) != Realms.danger(b, p):
			same = false
			break
	check(same, "Upper Underdark lands and danger: the same with a default spec as with none (300 points)")
	var ad := Realms.view(bare, "deep")
	var bd := _view(sp, "deep")
	var cities_same := true
	var stairs_same := true
	for ry in range(-4, 5):
		for rx in range(-4, 5):
			var r := Vector2i(rx, ry)
			if Realms.place_city(a, r) != Realms.place_city(b, r) or Realms.place_city(ad, r) != Realms.place_city(bd, r):
				cities_same = false
			if Realms.crossings_from(a, "underdark", r).size() != Realms.crossings_from(b, "underdark", r).size():
				stairs_same = false
	check(cities_same, "cities below stand where they did (81 regions, both realms)")
	check(stairs_same, "deep stairs open where they did")
	var fa := Realms.view(bare, "feywild")
	var fb := _view(sp, "feywild")
	var fey_same := true
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var r := Vector2i(rx, ry)
			if Feywild.twilight_region(fa, r) != Feywild.twilight_region(fb, r) or Feywild.court_season(fa, r * 4) != Feywild.court_season(fb, r * 4):
				fey_same = false
	check(fey_same, "Feywild twilight and court seasons: as they were (169 regions)")
	check(Feywild.up(fb) == Feywild.DANGER_UP and Realms.band(b, "underdark") == [3, 5] and Realms.band(bd, "deep") == [6, 8], "the Feywild is the world's danger + 1; bands 3-5 and 6-8")
	check(Realms.glow_max(b, Vector2i(30, 30)) == Realms.MAX_GLOW, "glow as before (%d lights a chunk at most)" % Realms.MAX_GLOW)

# ================================================================ the Underdark's dials

func _under_dials() -> void:
	print("== the Underdark's dials")
	var ud0 := _view(_endless(), "underdark")
	var base_lava := _share(ud0, "lava")
	var lava := _share(_view(_with_rdials("underdark", {"lava": 1.0}), "underdark"), "lava")
	check(lava > base_lava + 0.05, "Lava chasms up: lava %d%% → %d%%" % [roundi(base_lava * 100), roundi(lava * 100)])
	var no_lava := _share(_view(_with_rdials("underdark", {"lava": 0.0}), "underdark"), "lava")
	check(no_lava < base_lava, "Lava chasms down: %d%%" % roundi(no_lava * 100))
	var base_f := _share(ud0, "fungus")
	var fung := _share(_view(_with_rdials("underdark", {"fungus": 1.0}), "underdark"), "fungus")
	check(fung > base_f + 0.05, "Fungus forests up: %d%% → %d%%" % [roundi(base_f * 100), roundi(fung * 100)])
	var base_l := _share(ud0, "dark_lake")
	var lk := _share(_view(_with_rdials("underdark", {"lakes": 1.0}), "underdark"), "dark_lake")
	check(lk > base_l + 0.03, "Dark lakes up: %d%% → %d%%" % [roundi(base_l * 100), roundi(lk * 100)])
	var base_c := _share(ud0, "crystal")
	var cr := _share(_view(_with_rdials("underdark", {"crystal": 1.0}), "underdark"), "crystal")
	check(cr > base_c + 0.03, "Crystal caves up: %d%% → %d%%" % [roundi(base_c * 100), roundi(cr * 100)])
	var dp0 := _view(_endless(), "deep")
	var dl := _share(_view(_with_rdials("deep", {"lava": 1.0}), "deep"), "lava")
	check(dl > _share(dp0, "lava") + 0.05, "the Lower Underdark's own lava dial")
	check(is_equal_approx(_share(_view(_with_rdials("deep", {"lava": 1.0}), "underdark"), "lava"), base_lava), "…which leaves the Upper Underdark alone")
	# Danger bands (poll: free, with a warning).
	var bsp := _with_rdials("underdark", {"lo": 10, "hi": 12})
	var ub := _view(bsp, "underdark")
	var inside := true
	var seen := {}
	for i in 200:
		var p := Vector2(float((i * 7919) % 8000) - 4000.0, float((i * 104729) % 8000) - 4000.0)
		var d := Realms.danger(ub, p)
		seen[d] = true
		if d < 10 or d > 12 or Adventure.ring_danger(ub, p) != d:
			inside = false
	check(inside and seen.size() >= 2, "Danger 10 to 12 below: every point inside it (%s)" % str(seen.keys()))
	check(Realms.band(_view(_with_rdials("underdark", {"lo": 9, "hi": 4}), "underdark"), "underdark") == [4, 9], "a band set the wrong way round reads the right way")
	check(PlacePaint.cross_flags(_st(bsp)).any(func(f): return str(f.kind) == "band"), "the Upper band reaching the Lower's brings a warning")
	check(not PlacePaint.cross_flags(_st(_endless())).any(func(f): return str(f.kind) == "band"), "…and the default bands none")
	var dsp := _with_rdials("deep", {"lo": 15, "hi": 15})
	check(Realms.danger(_view(dsp, "deep"), Vector2(500, 500)) == 15, "the Lower Underdark's band on its own")
	# Stair greetings read the band.
	var x := {"key": "d:1,1", "cell": Vector2i(30, 30), "upper": "", "lower": "underdark", "name": "A way down", "here": "upper", "band": [10, 12]}
	check(str(Realms.crossing_object(x, Vector2i(10, 10)).greet).contains("danger 10 to 12"), "a way down tells of the dials' danger below")
	# Cities.
	var none := true
	var more := 0
	var base_n := 0
	var csp0 := _view(_with_rdials("underdark", {"cities": 0.0}), "underdark")
	var csp1 := _view(_with_rdials("underdark", {"cities": 1.0}), "underdark")
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var r := Vector2i(rx, ry)
			if Adventure.region_town(csp0, r) != Adventure.NO_TOWN:
				none = false
			if Adventure.region_town(csp1, r) != Adventure.NO_TOWN:
				more += 1
			if Adventure.region_town(ud0, r) != Adventure.NO_TOWN:
				base_n += 1
	check(none, "Cities at nothing: no city below in 169 regions")
	check(more > base_n, "Cities at the most: %d cities against %d" % [more, base_n])
	# Glow.
	var g0 := _view(_with_rdials("underdark", {"glow": 0.0}), "underdark")
	var g1 := _view(_with_rdials("underdark", {"glow": 1.0}), "underdark")
	check(Realms.glow_max(g0, Vector2i(40, 40)) == 0 and Realms.glow_max(g1, Vector2i(40, 40)) == Realms.MAX_GLOW * 2, "Glow: no lights at nothing, twice as many at the most")
	var fc := Vector2i(1 << 29, 0)
	for i in 400:
		var ck := Vector2i(i % 20 + 30, i / 20 + 10)
		if Adventure.chunk_biome(g0, ck) in ["fungus", "crystal"] and Adventure.town_of(g0, ck) == Adventure.NO_TOWN and Realms.crossings_at(g0, ck).is_empty():
			fc = ck
			break
	if fc.x != 1 << 29:
		var ch := MapStream.chunk(g0, fc.x, fc.y)
		check(not (ch.objects as Array).any(func(o): return str(o.get("name", "")).begins_with("Glowing")), "a fungus or crystal chunk with Glow at nothing has no glowing lights")
	# Ways down and deep stairs.
	var st0 := _st(_endless())
	var w0 := _st(_with_rdials("underdark", {"ways": 0.0}))
	var s1 := Realms.view(_st(_with_rdials("underdark", {"stairs": 1.0})), "underdark")
	var downs := 0
	var downs0 := 0
	var st_n := 0
	var st_n0 := 0
	for ry in range(-5, 6):
		for rx in range(-5, 6):
			var r := Vector2i(rx, ry)
			downs += Realms.crossings_from(st0, "", r).filter(func(c): return str(c.key).begins_with("d:")).size()
			downs0 += Realms.crossings_from(w0, "", r).filter(func(c): return str(c.key).begins_with("d:")).size()
			st_n += Realms.crossings_from(ud0, "underdark", r).size()
			st_n0 += Realms.crossings_from(s1, "underdark", r).size()
	check(downs0 == 0, "Ways down at nothing: no way down from the surface's caves (%d by default)" % downs)
	check(st_n0 > st_n, "Deep stairs at the most: %d against %d" % [st_n0, st_n])

# ================================================================ the Feywild's dials

func _fey_dials() -> void:
	print("== the Feywild's dials")
	var sp := _with_rdials("feywild", {"up": 4})
	var fv := _view(sp, "feywild")
	var sv := _st(sp)
	var ok := true
	for i in 60:
		var p := Vector2(float((i * 7919) % 4000) - 2000.0, float((i * 104729) % 4000) - 2000.0)
		if Adventure.danger_world(fv, p) != clampi(Adventure.danger_world(sv, p) + 4, 1, Adventure.MAX_DANGER):
			ok = false
	check(ok, "Danger above the world's at 4: the Feywild is the world's danger + 4")
	check(Feywild.up(fv) == 4, "…Feywild.up reads it")
	var count := func(st: Dictionary) -> int:
		var n := 0
		for ry in range(-10, 11):
			for rx in range(-10, 11):
				if Feywild.twilight_region(st, Vector2i(rx, ry)):
					n += 1
		return n
	var t0: int = count.call(_view(_endless(), "feywild"))
	var t1: int = count.call(_view(_with_rdials("feywild", {"twilight": 1.0}), "feywild"))
	var tz: int = count.call(_view(_with_rdials("feywild", {"twilight": 0.0}), "feywild"))
	check(t1 > t0 and tz < t0, "Twilight: %d → %d (most) and %d (least) of 441 regions" % [t0, t1, tz])
	var rings0 := 0
	var rings := 0
	var r0 := _st(_with_rdials("feywild", {"rings": 0.0}))
	var rd := _st(_endless())
	for ry in range(-5, 6):
		for rx in range(-5, 6):
			rings += Feywild.crossings_from(rd, Vector2i(rx, ry)).filter(func(c): return str(c.key).begins_with("f:")).size()
			rings0 += Feywild.crossings_from(r0, Vector2i(rx, ry)).filter(func(c): return str(c.key).begins_with("f:")).size()
	check(rings0 == 0 and rings > 0, "Fairy rings at nothing: none (%d by default)" % rings)
	var wsp := _with_rdials("feywild", {"spring": 0.0, "summer": 0.0, "autumn": 0.0, "winter": 1.0})
	var wv := _view(wsp, "feywild")
	var all_w := true
	var dv := _view(_endless(), "feywild")
	var mix := {}
	for i in 24:
		var t := Vector2i(i * 5 - 40, i * 3 - 20)
		if Feywild.court_season(wv, t) != "winter":
			all_w = false
		mix[Feywild.court_season(dv, t)] = true
	check(all_w, "only the Court of Winter dial up: every court keeps winter")
	check(mix.size() >= 3, "…by default the courts keep every season (%s)" % str(mix.keys()))
	# Unicorn glades and hag markets.
	var counts := func(st: Dictionary) -> Dictionary:
		var c := {"unicorn": 0, "hag_market": 0}
		for i in 500:
			var ck := Vector2i(i % 25 + 40, i / 25 - 10)
			var s := Sites.at_chunk(st, ck)
			if not s.is_empty() and c.has(str(s.kind)):
				c[str(s.kind)] += 1
		return c
	var cd: Dictionary = counts.call(dv)
	var cz: Dictionary = counts.call(_view(_with_rdials("feywild", {"unicorns": 0.0, "hags": 0.0}), "feywild"))
	check(int(cz.unicorn) == 0 and int(cz.hag_market) == 0, "Unicorn glades and hag markets at nothing: none in 500 chunks (by default %d glades, %d markets)" % [cd.unicorn, cd.hag_market])

# ================================================================ painting the realms below

func _under_brushes() -> void:
	print("== brushes below")
	var sp := _endless()
	var q := Vector2(1830, 1210)
	var far := q + Vector2(700, 0)
	var ud := _view(sp, "underdark")
	var was_far := Realms.biome_at(ud, far)
	var surf := Adventure.biome_at(_st(sp), q)
	var deep_was := Realms.biome_at(_view(sp, "deep"), q)
	var rec := _stroke(sp, "underdark", "biome", q, 70.0, {"biome": "lava"})
	check(not rec.is_empty() and str(rec.get("layer", "")) == "underdark", "a Land stroke in the Upper Underdark (its undo record knows its layer)")
	check(sp.realm.underdark.paint.t.size() > 0 and not sp.has("paint"), "it is kept in the realm's own paint, not the surface's")
	ud = _view(sp, "underdark")
	check(Realms.biome_at(ud, q) == "lava", "the painted land is lava there")
	check(Realms.biome_at(ud, far) == was_far, "…and nowhere far away")
	check(Adventure.biome_at(_st(sp), q) == surf, "the surface above is untouched")
	check(Realms.biome_at(_view(sp, "deep"), q) == deep_was, "the Lower Underdark below is untouched")
	# On arrival: the chunk the party comes into is built as that land.
	var ck := Adventure._chunk_of(q)
	check(Adventure.chunk_biome(ud, ck) == "lava", "the chunk's land is lava")
	var ch := MapStream.chunk(ud, ck.x, ck.y)
	var lava_sq := 0
	for i in (ch.ground as PackedByteArray).size() if ch.ground is PackedByteArray else (ch.ground as Array).size():
		if int(ch.ground[i]) in [MapGenerator.G_LAVA, MapGenerator.G_ASH]:
			lava_sq += 1
	check(str(ch.terrain) == "underdark" and lava_sq > 0, "arriving there, the ground is lava and ash (%d squares)" % lava_sq)
	# Glow and danger.
	var gq := Vector2(-1500, 2300)
	var gck := Adventure._chunk_of(gq)
	var g_before := Realms.glow_max(ud, gck)
	_stroke(sp, "underdark", "glow_up", gq, 60.0)
	check(Realms.glow_max(_view(sp, "underdark"), gck) > g_before, "✨ Glow: more lights there (%d → %d)" % [g_before, Realms.glow_max(_view(sp, "underdark"), gck)])
	_stroke(sp, "underdark", "glow_down", gq, 60.0)
	_stroke(sp, "underdark", "glow_down", gq, 60.0)
	check(Realms.glow_max(_view(sp, "underdark"), gck) < g_before, "🌑 Dark: fewer")
	var dq := Vector2(2500, -1800)
	var d0 := Realms.danger(_view(sp, "underdark"), dq)
	_stroke(sp, "underdark", "danger_up", dq, 60.0)
	_stroke(sp, "underdark", "danger_up", dq, 60.0)
	check(Realms.danger(_view(sp, "underdark"), dq) == d0 + 2, "☠ Danger + twice: %d → %d" % [d0, Realms.danger(_view(sp, "underdark"), dq)])
	check(Realms.danger(_view(sp, "deep"), dq) == Realms.danger(_view(_endless(), "deep"), dq), "…only in the realm painted")
	# The deep's own lands only: a surface biome is refused below.
	var h := LandPaint.layer_sp(sp, "deep")
	var s := LandPaint.begin(h, "biome", {"radius": 40.0, "soft": 0.0, "biome": "swamp", "layer": "deep"})
	LandPaint.dab(s, h, seed_n, _view(sp, "deep"), q)
	LandPaint.layer_back(sp, "deep", h)
	check(not WorldSpec.clean(sp).get("realm", {}).has("deep"), "a surface land painted below is thrown out when the spec is checked")
	check(LandPaint.tools_for("underdark").map(func(t): return t[0]).has("glow_up") and not LandPaint.tools_for("underdark").map(func(t): return t[0]).has("water"),
		"the brushes below: the deep's lands, glow and danger (no water or height)")
	check(LandPaint.biomes_for("deep") == Realms.BIOMES.keys(), "the Land brush below paints the deep's five lands")

# ================================================================ the Feywild's mirror

func _fey_mirror() -> void:
	print("== the Feywild mirrors the surface unless painted over")
	var sp := _endless()
	var q := Vector2(-1650, 1420)
	var q2 := Vector2(1900, -1300)
	_stroke(sp, "", "biome", q, 60.0, {"biome": "swamp"})
	var st := _st(sp)
	var fv := Realms.view(st, "feywild")
	check(Adventure.biome_at(st, q) == "swamp" and Adventure.biome_at(fv, q) == "swamp", "a surface edit: the Feywild follows it (swamp in both)")
	_stroke(sp, "feywild", "biome", q, 60.0, {"biome": "badlands"})
	st = _st(sp)
	fv = Realms.view(st, "feywild")
	check(Adventure.biome_at(fv, q) == "badlands", "painted over in the Feywild: singing red badlands there")
	check(Adventure.biome_at(st, q) == "swamp", "…while the world keeps its swamp")
	_stroke(sp, "", "biome", q2, 60.0, {"biome": "tundra"})
	st = _st(sp)
	check(Adventure.biome_at(Realms.view(st, "feywild"), q2) == "tundra", "another surface edit elsewhere: still followed")
	# The surface painted again under the Feywild's paint: the Feywild keeps its own.
	_stroke(sp, "", "biome", q, 60.0, {"biome": "forest"})
	st = _st(sp)
	check(Adventure.biome_at(Realms.view(st, "feywild"), q) == "badlands" and Adventure.biome_at(st, q) == "forest", "the surface repainted under it: the Feywild keeps its own paint")
	# Water: a Feywild lake brush shows only in the Feywild.
	var wq := Vector2(2400, 2200)
	_stroke(sp, "feywild", "water", wq, 60.0, {"water": "sea"})
	st = _st(sp)
	check(Adventure.sea_value(Realms.view(st, "feywild"), wq) < Adventure.SEA_LEVEL and Adventure.sea_value(st, wq) >= Adventure.SEA_LEVEL - 0.6, "a sea painted in the Feywild")
	# Twilight and daylight.
	var r := Vector2i(9, -7)
	var day := Feywild.twilight_region(Realms.view(st, "feywild"), r)
	_stroke(sp, "feywild", "dusk" if not day else "dawn", _rmid(r), 50.0)
	check(Feywild.twilight_region(_view(sp, "feywild"), r) != day, "🌙 Twilight / ☀ Daylight turn a region's endless dusk on or off")
	# Danger painted in the Feywild.
	var dq := Vector2(-2600, -900)
	var d0 := Adventure.danger_world(_view(sp, "feywild"), dq)
	var s0 := Adventure.danger_world(_st(sp), dq)
	_stroke(sp, "feywild", "danger_up", dq, 60.0)
	check(Adventure.danger_world(_view(sp, "feywild"), dq) == mini(d0 + 1, Adventure.MAX_DANGER) and Adventure.danger_world(_st(sp), dq) == s0, "☠ Danger + in the Feywild only")
	check(LandPaint.tools_for("feywild").map(func(t): return t[0]).has("dusk") and LandPaint.tools_for("feywild").map(func(t): return t[0]).has("raise"),
		"the Feywild's brushes: the surface's, plus twilight and daylight")

# ================================================================ places in the realms

func _realm_places() -> void:
	print("== places in the realms")
	var sp := _endless()
	var r := Vector2i(6, -4)
	var q := _rmid(r)
	var id := _add(sp, "underdark", {"k": "town", "q": [q.x, q.y], "people": "drow", "size": "city", "name": "Zz Menzoth"})
	check(id != "" and PlacePaint.places_of(LandPaint.layer_sp(sp, "underdark")).size() == 1 and not sp.has("paint"), "a city stamped in the Upper Underdark's own places")
	var ud := _view(sp, "underdark")
	var t := Adventure.region_town(ud, r)
	check(t != Adventure.NO_TOWN and Adventure.town_name(ud, t) == "Zz Menzoth" and Adventure.town_people(ud, t) == "drow" and Adventure.town_size(ud, t) == "city",
		"Zz Menzoth stands there: a drow city")
	check(Adventure.region_town(_st(sp), r) == Adventure.region_town(_st(_endless()), r), "…the surface above keeps its own towns")
	check(Adventure.region_town(_view(sp, "deep"), r) == Adventure.region_town(_view(_endless(), "deep"), r), "…and the Lower Underdark its own")
	var ch := MapStream.chunk(ud, t.x, t.y)
	check(str(ch.terrain) == "town", "arriving there, the party walks into the city")
	var bad := _add(sp, "underdark", {"k": "town", "q": [q.x + 900, q.y], "people": "orc"})
	check(str(PlacePaint.places_of(LandPaint.layer_sp(sp, "underdark"))[bad].people) == "", "an orc city below is thrown out (the land's peoples pick)")
	# A region kept free of cities.
	var gen_r := Adventure.NO_TOWN
	var u0 := _view(_endless(), "underdark")
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			if Adventure.region_town(u0, Vector2i(rx, ry)) != Adventure.NO_TOWN and gen_r == Adventure.NO_TOWN:
				gen_r = Vector2i(rx, ry)
	if gen_r != Adventure.NO_TOWN:
		var sp2 := _endless()
		_add(sp2, "underdark", {"k": "notown", "q": [_rmid(gen_r).x, _rmid(gen_r).y]})
		check(Adventure.region_town(_view(sp2, "underdark"), gen_r) == Adventure.NO_TOWN, "🚫 No city: the generator's city at %s is gone" % str(gen_r))
	# A lair in the Lower Underdark.
	var lr := Vector2i(-7, 5)
	var lid := _add(sp, "deep", {"k": "lair", "q": [_rmid(lr).x, _rmid(lr).y], "kind": "", "lvl": 0})
	var dv := _view(sp, "deep")
	var l := Lairs.in_region(dv, lr)
	check(not l.is_empty() and str(l.get("painted", "")) == lid, "a lair placed in the Lower Underdark (%s)" % str(l.get("name", "")))
	check(not l.is_empty() and int(l.danger) >= 6, "…at the deep's danger (%d)" % int(l.get("danger", 0)))
	check(Lairs.in_region(_st(sp), lr).get("painted", "") != lid, "…not on the surface")
	# The Feywild's own places: a fey town, a unicorn's glade, a hag's market.
	var fr := _region(_st(sp), func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(25, 25)) and _dry(st, _rmid(rr) - Vector2(25, 25)) \
		and Feywild.court_under(Realms.view(st, "feywild"), rr) == Adventure.NO_TOWN, 6)
	var fq := _rmid(fr)
	_add(sp, "feywild", {"k": "town", "q": [fq.x, fq.y], "people": "satyr", "name": "Zz Revelglen"})
	var fv := _view(sp, "feywild")
	var ft := Adventure.region_town(fv, fr)
	check(ft != Adventure.NO_TOWN and Adventure.town_people(fv, ft) == "satyr" and Adventure.town_name(fv, ft) == "Zz Revelglen", "a satyr town stamped in the Feywild")
	check(PlacePaint.town(_st(sp), fr).is_empty(), "…not in the world")
	var ur := _region(_st(sp), func(st, rr): return rr != fr and _dry(st, _rmid(rr)) and Adventure.region_town(Realms.view(st, "feywild"), rr) == Adventure.NO_TOWN \
		and Lairs.in_region(Realms.view(st, "feywild"), rr).is_empty(), 4)
	var uq := _rmid(ur) + Vector2(2, 3)
	var sid := _add(sp, "feywild", {"k": "site", "q": [uq.x, uq.y], "kind": "unicorn"})
	var site := Sites.at_chunk(_view(sp, "feywild"), Adventure._chunk_of(uq))
	check(not site.is_empty() and str(site.kind) == "unicorn" and str(site.get("painted", "")) == sid and str(site.name).ends_with("glade") and str(site.get("unicorn", "")) != "",
		"a unicorn's glade placed in the Feywild (%s)" % str(site.get("name", "")))
	var hq := uq + Vector2(40, 0)
	_add(sp, "feywild", {"k": "site", "q": [hq.x, hq.y], "kind": "hag_market"})
	var hs := Sites.at_chunk(_view(sp, "feywild"), Adventure._chunk_of(hq))
	check(not hs.is_empty() and str(hs.kind) == "hag_market" and str(hs.get("hag", "")) != "", "a hag's market (%s)" % str(hs.get("name", "")))
	check(PlacePaint.clean_rec({"k": "site", "q": [0, 0], "kind": "toll"}, "feywild").kind == "campsite", "a bandit toll in the Feywild becomes a campsite")
	check(PlacePaint.clean_rec({"k": "cave", "q": [0, 0]}, "underdark").is_empty() and PlacePaint.clean_rec({"k": "road", "q": [0, 0], "mode": "path", "pts": [[0, 0], [9, 9]]}, "feywild").is_empty(),
		"mines and roads aren't realm places")
	# Names.
	var nq := Vector2(-900, 2600)
	_add(sp, "underdark", {"k": "name", "q": [nq.x, nq.y], "name": "Zz the Weeping Deep"})
	check(Adventure.name_at(_view(sp, "underdark"), nq) == "Zz the Weeping Deep" and Adventure.name_at(_st(sp), nq) != "Zz the Weeping Deep", "a name given to caves below (not to the land above)")
	# Warnings: a city over lava.
	var sp3 := _endless()
	_stroke(sp3, "underdark", "biome", q, 90.0, {"biome": "lava"})
	_add(sp3, "underdark", {"k": "town", "q": [q.x, q.y], "people": "duergar"})
	var fl := PlacePaint.flags(_view(sp3, "underdark"))
	check(fl.any(func(f): return str(f.why).contains("lava") and str(f.layer) == "underdark"), "a city over a lava chasm: a warning on its layer")

# ================================================================ court seats (poll)

func _courts() -> void:
	print("== court seats")
	var sp := _endless()
	var r := _region(_st(sp), func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(25, 25)) and _dry(st, _rmid(rr) - Vector2(25, 25)) \
		and Adventure.region_town(st, rr) == Adventure.NO_TOWN, 5)
	var q := _rmid(r)
	var cid := _add(sp, "", {"k": "town", "q": [q.x, q.y], "people": "dwarf", "court": "winter", "cname": "Zz the Frost Court"})
	var rec: Dictionary = PlacePaint.places_of(sp)[cid]
	check(str(rec.court) == "winter" and str(rec.people) == "elf", "a court seat is kept with the surface's places, as an elf town (the people forced to elf)")
	var st := _st(sp)
	var t := Adventure.region_town(st, r)
	var fv := Realms.view(st, "feywild")
	check(t != Adventure.NO_TOWN and Adventure.town_people(st, t) == "elf", "an elf town stands in the world")
	check(Feywild.court_under(fv, r) == t and Adventure.town_people(fv, t) == "eladrin", "…and the eladrin court over it in the Feywild")
	check(Feywild.court_season(fv, t) == "winter", "the court keeps the season it was given (winter)")
	check(Adventure.town_name(fv, t) == "Zz the Frost Court", "…and the name it was given")
	var m: Array = Feywild.crossings_from(st, r).filter(func(x): return str(x.key).begins_with("m:"))
	check(not m.is_empty(), "a moon-gate between them")
	check(PlacePaint.shared(fv).any(func(x): return str(x.id) == cid), "the Feywild layer sees the court seat (to draw, pick and move it)")
	# Moving the court moves the town and its gate.
	var r2 := _region(st, func(s2, rr): return rr != r and _dry(s2, _rmid(rr)) and _dry(s2, _rmid(rr) + Vector2(25, 25)) and _dry(s2, _rmid(rr) - Vector2(25, 25)) \
		and Adventure.region_town(s2, rr) == Adventure.NO_TOWN and Feywild.court_under(Realms.view(s2, "feywild"), rr) == Adventure.NO_TOWN, 7)
	sp.paint = PlacePaint.with_field(sp, cid, "q", [roundi(_rmid(r2).x), roundi(_rmid(r2).y)])
	st = _st(sp)
	fv = Realms.view(st, "feywild")
	var t2 := Adventure.region_town(st, r2)
	check(t2 != Adventure.NO_TOWN and Feywild.court_under(fv, r2) == t2 and Feywild.court_season(fv, t2) == "winter", "moved: the town, its court and its season go together")
	check(Feywild.court_under(fv, r) == Adventure.NO_TOWN, "…none is left behind")
	check(PlacePaint.tools_for("feywild").map(func(x): return x[0]).has("court"), "the Feywild's 🌙 Court tool")

# ================================================================ crossings: one thing on both layers (poll)

func _crossings() -> void:
	print("== crossings keep both ends in step")
	var sp := _endless()
	var st0 := _st(sp)
	var free := func(st, rr): return _dry(st, _rmid(rr)) and Adventure.region_town(st, rr) == Adventure.NO_TOWN and Lairs.in_region(st, rr).is_empty() \
		and Landmarks.at_chunk(st, Adventure._chunk_of(_rmid(rr))).is_empty()
	var r := _region(st0, free, 4)
	var r2 := _region(st0, func(st, rr): return rr != r and free.call(st, rr), 6)
	var q := _rmid(r) + Vector2(3, 2)
	var gid := _add(sp, "", {"k": "gate", "q": [q.x, q.y], "kind": "down"})
	var st := _st(sp)
	var cell := PlacePaint.gate_cell(PlacePaint.gate(st, r, "down"))
	var ud := Realms.view(st, "underdark")
	var up_end: Array = Realms.crossings_from(st, "", r).filter(func(x): return str(x.get("painted", "")) == gid)
	var low_end: Array = Realms.crossings_at(ud, Adventure._chunk_of(Vector2(cell))).filter(func(x): return str(x.here) == "lower" and str(x.get("painted", "")) == gid)
	check(not up_end.is_empty() and not low_end.is_empty() and Vector2i(up_end[0].cell) == Vector2i(low_end[0].cell), "a way down: both ends on one square %s" % str(cell))
	# Seen from the Underdark's layer.
	check(PlacePaint.shared(ud).any(func(x): return str(x.id) == gid), "the Underdark's layer sees it")
	var p := PlacePaint.pick(ud, Vector2(cell), 30.0)
	check(str(p.get("painted", "")) == gid and str(p.get("layer", "x")) == "", "Pick from the Underdark finds it, kept with the surface's places")
	# Move it.
	var q2 := _rmid(r2) + Vector2(-4, 5)
	sp.paint = PlacePaint.with_field(sp, gid, "q", [roundi(q2.x), roundi(q2.y)])
	st = _st(sp)
	ud = Realms.view(st, "underdark")
	var cell2 := PlacePaint.gate_cell(PlacePaint.gate(st, r2, "down"))
	var up2: Array = Realms.crossings_from(st, "", r2).filter(func(x): return str(x.get("painted", "")) == gid)
	var low2: Array = Realms.crossings_at(ud, Adventure._chunk_of(Vector2(cell2))).filter(func(x): return str(x.here) == "lower" and str(x.get("painted", "")) == gid)
	check(not up2.is_empty() and not low2.is_empty() and Vector2i(up2[0].cell) == cell2 and Vector2i(low2[0].cell) == cell2, "moved: both ends at the new square %s" % str(cell2))
	check(not Realms.crossings_from(st, "", r).any(func(x): return str(x.get("painted", "")) == gid), "…none left at the old one (above)")
	check(not Realms.crossings_at(ud, Adventure._chunk_of(Vector2(cell))).any(func(x): return str(x.get("painted", "")) == gid), "…nor below")
	# Deep stairs: both ends below.
	var sid := _add(sp, "", {"k": "gate", "q": [q.x, q.y], "kind": "stairs"})
	st = _st(sp)
	var sc := PlacePaint.gate_cell(PlacePaint.gate(st, r, "stairs"))
	var a: Array = Realms.crossings_at(Realms.view(st, "underdark"), Adventure._chunk_of(Vector2(sc))).filter(func(x): return str(x.get("painted", "")) == sid)
	var b: Array = Realms.crossings_at(Realms.view(st, "deep"), Adventure._chunk_of(Vector2(sc))).filter(func(x): return str(x.get("painted", "")) == sid)
	check(not a.is_empty() and not b.is_empty() and str(a[0].here) == "upper" and str(b[0].here) == "lower", "deep stairs: the Upper Underdark's end and the Lower's, one square")
	check(PlacePaint.shared(Realms.view(st, "deep")).any(func(x): return str(x.id) == sid) and not PlacePaint.shared(Realms.view(st, "deep")).any(func(x): return str(x.id) == gid),
		"the Lower Underdark's layer sees the deep stairs, not the way down")
	# The far end in a city: a warning.
	var cq := Vector2(sc) + Vector2(0.5, 0.5)
	_add(sp, "deep", {"k": "town", "q": [roundi(cq.x - 10), roundi(cq.y - 10)], "people": "duergar"})
	var fl := PlacePaint.cross_flags(_st(sp))
	check(fl.any(func(f): return str(f.id) == sid and str(f.why).contains("comes out in")), "deep stairs coming out in a city below: a warning (%s)" % str(fl.map(func(f): return f.why)))
	# A fairy ring placed from the Feywild layer: kept with the surface's places.
	check(PlacePaint.LAYER_GATES.feywild == ["ring"] and PlacePaint.gate_kinds_for("underdark").map(func(e): return e[0]) == ["down", "stairs"], "each layer's 🌀 tool offers its own crossings")
	check(PlacePaint.clean_rec({"k": "gate", "q": [0, 0], "kind": "ring"}, "feywild").is_empty(), "a realm keeps no gates of its own (they go with the surface's)")

# ================================================================ undo, save and load

func _undo_save_load() -> void:
	print("== undo, save and load")
	var sp := _endless()
	var hist := LandPaint.History.new()
	var q := Vector2(1200, 1900)
	var before := Realms.biome_at(_view(sp, "underdark"), q)
	hist.push(_stroke(sp, "underdark", "biome", q, 60.0, {"biome": "crystal" if before != "crystal" else "fungus"}))
	var painted := Realms.biome_at(_view(sp, "underdark"), q)
	var tiles: Dictionary = sp.realm.underdark.paint.t.duplicate(true)
	hist.push(_stroke(sp, "", "biome", q, 60.0, {"biome": "swamp"}))
	check(hist.undo(sp) and not sp.has("paint") and sp.realm.underdark.paint.t == tiles, "↶ undo of a surface stroke leaves the realm's paint alone")
	check(hist.undo(sp) and not sp.has("realm"), "↶ undo of the realm stroke takes its paint away exactly")
	check(Realms.biome_at(_view(sp, "underdark"), q) == before, "…the land is as it was")
	check(hist.redo(sp) and sp.realm.underdark.paint.t == tiles and Realms.biome_at(_view(sp, "underdark"), q) == painted, "↷ redo puts it back")
	# Places undo too.
	var h := LandPaint.layer_sp(sp, "feywild")
	var res: Array = PlacePaint.with_added(h, {"k": "lair", "q": [500, 500], "kind": "", "lvl": 0})
	var rec := PlacePaint.commit(h, res[0])
	LandPaint.layer_back(sp, "feywild", h)
	rec.layer = "feywild"
	hist.push(rec)
	check(PlacePaint.places_of(LandPaint.layer_sp(sp, "feywild")).size() == 1, "a Feywild lair placed")
	hist.undo(sp)
	check(PlacePaint.places_of(LandPaint.layer_sp(sp, "feywild")).is_empty() and sp.realm.underdark.paint.t == tiles, "↶ undo takes it away (the Underdark's paint stays)")
	hist.redo(sp)
	# Dials and paint through JSON and a saved world.
	sp.realm.underdark.dials = {"lava": 0.8, "hi": 7}
	sp.realm.feywild.dials = {"up": 3, "winter": 0.9}
	var clean := WorldSpec.clean(sp)
	var back := WorldSpec.clean(JSON.parse_string(JSON.stringify(clean)))
	check(WorldSpec.stamp_of(back, seed_n) == WorldSpec.stamp_of(clean, seed_n), "the realms' dials and paint come back exactly through JSON (the same stamp)")
	check(WorldSpec.save_world("Zz realm test", seed_n, clean), "saved")
	var w := WorldSpec.load_world("Zz realm test")
	check(not w.is_empty() and WorldSpec.stamp_of(WorldSpec.clean(w.spec), seed_n) == WorldSpec.stamp_of(clean, seed_n), "…and loaded the same")
	var ws := _st(WorldSpec.clean(w.spec))
	check(Realms.biome_at(Realms.view(ws, "underdark"), q) == painted and Feywild.up(Realms.view(ws, "feywild")) == 3, "the loaded world has its painted caves and its dials")
	# A new adventure in it.
	var adv := {"set": {"seed": seed_n, "terrain": "forest"}, "adv": true, "home": [WorldSpec.ANCHOR.x, WorldSpec.ANCHOR.y], "first": [40, 30], "ox": 0, "oy": 0}
	WorldSpec.apply(adv, WorldSpec.clean(w.spec))
	check(Realms.biome_at(Realms.view(adv, "underdark"), q) == painted, "an adventure in the world finds the painted caves below")

# ================================================================ the planet view of a realm

func _planet_view() -> void:
	print("== the planet view of a realm")
	var sp := _endless()
	_stroke(sp, "underdark", "biome", Vector2(400, 400), 200.0, {"biome": "lava"})
	var ud := _view(sp, "underdark")
	var job := PlanetView.render(ud, Rect2(-2000, -2000, 4000, 4000), 60, 60)
	var sh := PlanetView.shares(job)
	var under_classes := true
	for i in job.w * job.h:
		var c: int = job.data[i * 5]
		if c < 15 or c > 19:
			under_classes = false
	check(under_classes, "every pixel of the Upper Underdark is one of the deep's lands")
	check(float(sh.lava) > 0.0 and float(sh.tunnels) > 0.0 and float(sh.water) == 0.0, "shares: %s" % PlanetView.shares_text(sh))
	var px := PlanetView.at(job, Vector2(400, 400))
	check(px.size() == 5 and PlanetView.class_name_of(px[0]) == "lava chasm", "the painted spot shows as lava")
	check(PlanetView.at(job, Vector2(0, 0))[4] >= 3, "danger from the realm's band")
	var f := PlanetView.Features.new(ud)
	f.want(Rect2(-800, -800, 1600, 1600), 10.0, ["towns", "gates"])
	f.finish()
	check(f.gates.size() > 0, "the Land zoom shows the crossings below (%d)" % f.gates.size())
	check(f.gates.values().any(func(g): return str(g.here) == "lower") , "…the ways up among them")

# ================================================================ the painter screen

func _painter_screen() -> void:
	print("== the World Painter's layers")
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("endless")}
	add_child(wp)
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	var rp: OptionButton = wp.find_child("RealmPick", true, false)
	check(rp != null and rp.item_count == 4, "a layer switch: Surface, Upper Underdark, Lower Underdark, Feywild")
	wp.set_realm("underdark")
	check(wp.realm == "underdark" and str(wp.base_job.st.get("realm", "")) == "underdark", "the Upper Underdark picked: the map shows it")
	for n in ["RDial_lo", "RDial_hi", "RDial_glow", "RDial_cities", "RDial_ways", "Tool_glow_up", "Tool_pl_town", "Tool_pl_gate", "ResetRealmDials"]:
		check(wp.find_child(n, true, false) != null, "…%s" % n)
	check(wp.find_child("Tool_water", true, false) == null and wp.find_child("Tool_pl_cave", true, false) == null, "…and no surface-only tools")
	var r := Vector2i(5, 6)
	wp.centre = _rmid(r)
	wp.spp = 2.0
	wp._view_changed()
	wp.set_tool("biome")
	wp.brush.biome = "lava"
	wp.paint_stroke_at([_rmid(r)], 60.0)
	check(wp.spec.get("realm", {}).get("underdark", {}).get("paint", {}).get("t", {}).size() > 0 and not wp.spec.has("paint"), "a stroke paints the Upper Underdark")
	check(Realms.biome_at(wp.vst(), _rmid(r)) == "lava", "…lava there")
	wp.undo_paint()
	check(not wp.spec.has("realm"), "↶ Undo takes it away")
	wp.redo_paint()
	check(wp.spec.has("realm"), "↷ Redo puts it back")
	wp.set_tool("pl:town")
	wp.popt.people = "deep_gnome"
	wp.popt.name = "Zz Blingdon"
	var cid: String = wp.place_at(_rmid(r + Vector2i(2, 0)))
	check(cid != "" and PlacePaint.places_of(LandPaint.layer_sp(wp.spec, "underdark")).has(cid), "the City tool stamps a deep gnome city in the Upper Underdark's places")
	var t := Adventure.region_town(wp.vst(), r + Vector2i(2, 0))
	check(t != Adventure.NO_TOWN and Adventure.town_name(wp.vst(), t) == "Zz Blingdon", "…Zz Blingdon")
	wp.set_tool("pl:gate")
	check(wp.find_child("PlaceGate", true, false) != null, "the Stair tool picks where it leads")
	wp.popt.gate = "down"
	var gq := _rmid(r + Vector2i(-2, 1))
	var gid: String = wp.place_at(gq)
	check(gid != "" and PlacePaint.places_of(wp.spec).has(gid), "a way down placed from the Underdark is kept with the surface's places")
	check(wp.move_place(gid, "", _rmid(r + Vector2i(-3, 2))) and Vector2(PlacePaint.places_of(wp.spec)[gid].q[0], PlacePaint.places_of(wp.spec)[gid].q[1]).distance_to(_rmid(r + Vector2i(-3, 2))) < 1.5,
		"Move it: the crossing goes to the new spot")
	wp.undo_paint()
	check(Vector2(PlacePaint.places_of(wp.spec)[gid].q[0], PlacePaint.places_of(wp.spec)[gid].q[1]).distance_to(gq) < 1.5, "↶ Undo brings it back")
	# Pick → Move with clicks.
	wp.set_tool("pl:pick")
	var p := PlacePaint.pick(wp.vst(), gq, 30.0)
	check(str(p.get("painted", "")) == gid and str(p.layer) == "", "Pick finds the crossing from the Underdark")
	wp.pick_do("move", p, gq)
	check(not wp.moving_place.is_empty(), "Move it waits for a click")
	wp.place_at(_rmid(r + Vector2i(-4, 3)))
	check(wp.moving_place.is_empty() and Vector2(PlacePaint.places_of(wp.spec)[gid].q[0], PlacePaint.places_of(wp.spec)[gid].q[1]).distance_to(_rmid(r + Vector2i(-4, 3))) < 1.5,
		"…the click moves it")
	# Dials.
	var sl: HSlider = wp.find_child("RDial_lava", true, false)
	sl.value = 1.0
	check(float(WorldSpec.rdial_of(wp.spec, "underdark", "lava")) == 1.0, "the Lava chasms slider sets the realm's dial")
	wp._reset()
	check(float(WorldSpec.rdial_of(wp.spec, "underdark", "lava")) == 0.5 and PlacePaint.places_of(LandPaint.layer_sp(wp.spec, "underdark")).has(cid), "Reset these dials: back to the default (the places stay)")
	# The Feywild.
	wp.set_realm("feywild")
	for n in ["Tool_dusk", "Tool_dawn", "Tool_raise", "Tool_pl_court", "Tool_pl_site", "RDial_up", "RDial_twilight", "RDial_winter"]:
		check(wp.find_child(n, true, false) != null, "Feywild: %s" % n)
	wp.set_tool("pl:court")
	check(wp.find_child("PlaceCourt", true, false) != null, "the Court tool picks the court's season")
	wp.popt.court = "autumn"
	wp.popt.name = ""
	var fr := _region(wp.st, func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(25, 25)) and _dry(st, _rmid(rr) - Vector2(25, 25)) \
		and Adventure.region_town(st, rr) == Adventure.NO_TOWN, 6)
	var ctid: String = wp.place_at(_rmid(fr))
	var crec: Dictionary = PlacePaint.places_of(wp.spec).get(ctid, {})
	check(ctid != "" and str(crec.get("court", "")) == "autumn", "the Court tool stamps a court seat (with the surface's places)")
	var ct := Adventure.region_town(wp.st, fr)
	check(ct != Adventure.NO_TOWN and Feywild.court_season(wp.vst(), ct) == "autumn", "…its court keeps autumn")
	wp.set_tool("pl:site")
	check(wp.find_child("PlaceSite", true, false) != null, "the Feywild's Site tool")
	wp.set_realm("")
	check(wp.find_child("Tool_pl_cave", true, false) != null and wp.find_child("Dial_water", true, false) != null and wp.realm == "", "back on the surface: its own tools and dials")
	check(str(wp.base_job.st.get("realm", "")) == "", "…and its picture")
	wp.queue_free()
	await _frames(2)
