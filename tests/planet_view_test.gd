extends Node
## World Painter II (armory chat 19): the planet view. A Planet-size preview draws in under 2 s; every dial moves
## the picture and its land shares; layers recolour without sampling again; rerolls change their own layer only;
## the start marker moves (refused at sea), stays put through apply and saves with the world; worlds save, list and
## open; an adventure set in a saved world is that world; towns, roads, rivers and names appear from the Land zoom.
## Players (poll): the DM shows parts of a world, or all of it, on the 🌍 Map; maps bought in towns do the same,
## with a DM switch on by default. The painter screen builds at desktop and phone sizes.
## Run: Godot --headless --path . res://tests/planet_view_test.tscn [-- <seed>]

const GAME := "zz planet_view_test (delete me)"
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
	WorldSpec.test_dir = "user://worlds_planet_view_test"
	_clear_worlds()
	_preview_speed()
	_dials_move_it()
	_layers()
	_rerolls()
	_start_marker()
	_saved_worlds()
	_features()
	await _painter_screen()
	_adventure_in_world()
	_reveal()
	_shop_maps()
	_clear_worlds()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	print("planet_view_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _clear_worlds() -> void:
	for w in WorldSpec.list_worlds():
		WorldSpec.delete_world(str(w.name))

func _planet(dials := {}) -> Dictionary:
	return WorldSpec.prepare(WorldSpec.make("finite", "planet", "", dials), seed_n)

func _render(sp: Dictionary, px := 120) -> PlanetView.Job:
	var st := WorldSpec.probe_stream(sp, seed_n)
	var area := PlanetView.world_area(st)
	var sz := PlanetView.fit_size(area, px)
	return PlanetView.render(st, area, sz.x, sz.y)

# ================================================================ speed

func _preview_speed() -> void:
	print("== a Planet-size preview")
	var sp := _planet()
	var st := WorldSpec.probe_stream(sp, seed_n)
	var area := PlanetView.world_area(st)
	check(Rect2i(area) == WorldSpec.bounds(st), "the planet view shows the whole finite world (%s)" % str(area.size))
	var sz := PlanetView.fit_size(area, WorldPainter.MAX_PX)
	var t := Time.get_ticks_msec()
	var job := PlanetView.render(st, area, sz.x, sz.y)
	var ms := Time.get_ticks_msec() - t
	# The target is 2 s on an idle PC; the limit leaves room for other tests running beside this one.
	check(ms < 6000, "a %d × %d planet picture in %d ms (limit 6 s; target 2 s on PC)" % [sz.x, sz.y, ms])
	var sh := PlanetView.shares(job)
	check(float(sh.water) > 0.3 and float(sh.water) < 0.8, "a planet has oceans: %s" % PlanetView.shares_text(sh))
	check(float(sh.forest) > 0.05 and float(sh.cold) > 0.02, "…and forests and snow")
	# Stepping in batches gives the same picture as one go.
	var j2 := PlanetView.Job.new(st, area, 60, 30)
	var steps := 0
	while not j2.step(5):
		steps += 1
	var j3 := PlanetView.render(st, area, 60, 30)
	check(steps >= 1 and j2.data == j3.data, "stepped a batch at a time (%d steps), the picture is the same" % steps)

# ================================================================ dials

func _dials_move_it() -> void:
	print("== every dial moves the picture")
	var base := PlanetView.shares(_render(_planet()))
	var cases := [["water", 0.15, 0.85, "water", 1], ["heat", 0.15, 0.85, "cold", -1], ["moisture", 0.15, 0.85, "desert", -1],
		["mountains", 0.2, 0.8, "mountain", 1], ["barrows", 0.1, 0.9, "barrow", 1], ["caves", 0.1, 0.9, "cave", 1]]
	for c in cases:
		var lo := PlanetView.shares(_render(_planet({c[0]: c[1]})))
		var hi := PlanetView.shares(_render(_planet({c[0]: c[2]})))
		var a: float = lo[c[3]]
		var b: float = hi[c[3]]
		if int(c[4]) == 0:
			check(PlanetView.shares_text(lo) != PlanetView.shares_text(hi), "%s dial changes the land shares" % c[0])
		else:
			check((b > a) == (int(c[4]) > 0) and absf(b - a) > 0.005, "%s %.2f → %.2f: %s %d%% → %d%%" % [c[0], c[1], c[2], c[3], roundi(a * 100), roundi(b * 100)])
	# Forest cover thickens the trees inside the land (woods_at), not the kinds of land.
	var stf0 := WorldSpec.probe_stream(_planet({"forest": 0.1}), seed_n)
	var stf1 := WorldSpec.probe_stream(_planet({"forest": 0.9}), seed_n)
	var wsum := [0.0, 0.0]
	for i in 300:
		var p := Vector2(WorldSpec.ANCHOR) + Vector2(400 + i * 37.0, 200 + (i % 17) * 53.0)
		wsum[0] += Adventure.woods_at(stf0, p)
		wsum[1] += Adventure.woods_at(stf1, p)
	check(wsum[1] > wsum[0], "the forest dial thickens the woods (%.1f → %.1f)" % [wsum[0], wsum[1]])
	var j := _render(_planet({"continents": 1}))
	var j8 := _render(_planet({"continents": 8}))
	check(j.data != j8.data, "the continents dial redraws the world")
	check(PlanetView.shares_text(base).begins_with("Water"), "the readout leads with the biggest share: %s" % PlanetView.shares_text(base))

# ================================================================ layers

func _layers() -> void:
	print("== layers recolour, no new samples")
	var job := _render(_planet(), 80)
	var imgs := {}
	for l in PlanetView.LAYERS:
		imgs[l[0]] = PlanetView.image(job, str(l[0])).get_data()
	var distinct := {}
	for k in imgs:
		distinct[hash(imgs[k])] = true
	check(distinct.size() == PlanetView.LAYERS.size(), "lands, height, temperature, moisture and danger each look different (%d)" % distinct.size())
	var s := PlanetView.at(job, job.area.get_center())
	check(s.size() == 5, "a pixel holds class, height, temperature, moisture and danger")
	var stp := WorldSpec.probe_stream(_planet(), seed_n)
	var d0 := PlanetView.sample(stp, Vector2(WorldSpec.ANCHOR))
	var d1 := PlanetView.sample(stp, Vector2(WorldSpec.ANCHOR) + Vector2(300, 0))
	var far := PlanetView.at(job, job.area.position + job.area.size * Vector2(0.95, 0.5))
	check(int(d0[4]) <= 2 and int(d1[4]) > int(d0[4]) and int(far[4]) >= int(d1[4]), "danger is low at the start, higher further off (%d, %d, %d)" % [int(d0[4]), int(d1[4]), int(far[4]) if far.size() else -1])

# ================================================================ rerolls

func _rerolls() -> void:
	print("== rerolls change their own layer")
	var sp := _planet()
	var st0 := WorldSpec.probe_stream(sp, seed_n)
	var plain := sp.duplicate(true)
	plain.salt = {}
	check(WorldSpec.stamp_of(WorldSpec.clean(plain), seed_n) == WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n), "no salt = the seed's own world (same stamp)")
	var spc := sp.duplicate(true)
	spc.salt = {"climate": 4242}
	var stc := WorldSpec.probe_stream(spc, seed_n)
	var diff_b := 0
	var diff_sea := 0
	for i in 400:
		var p := Vector2(WorldSpec.ANCHOR) + Vector2(1000 + i * 977.0, 300 + (i % 20) * 1531.0)
		if Adventure.biome_at(st0, p) != Adventure.biome_at(stc, p):
			diff_b += 1
		if (Adventure.sea_value(st0, p) < Adventure.SEA_LEVEL) != (Adventure.sea_value(stc, p) < Adventure.SEA_LEVEL):
			diff_sea += 1
	check(diff_b > 40 and diff_sea == 0, "a new climate moves the biomes (%d of 400 points), not the seas (%d)" % [diff_b, diff_sea])
	var spt := sp.duplicate(true)
	spt.salt = {"towns": 99}
	var stt := WorldSpec.probe_stream(spt, seed_n)
	var r0 := Adventure._region_of(Adventure._chunk_of(Vector2(WorldSpec.ANCHOR)))
	var a := Adventure.towns_in(st0, r0 - Vector2i(12, 12), r0 + Vector2i(12, 12))
	var b := Adventure.towns_in(stt, r0 - Vector2i(12, 12), r0 + Vector2i(12, 12))
	check(a != b and a.size() > 5 and b.size() > 5, "new towns stand elsewhere (%d and %d towns)" % [a.size(), b.size()])
	check(Adventure.biome_at(st0, Vector2(WorldSpec.ANCHOR) + Vector2(3000, 0)) == Adventure.biome_at(stt, Vector2(WorldSpec.ANCHOR) + Vector2(3000, 0)), "…the land under them stays")
	var spr := sp.duplicate(true)
	spr.salt = {"rivers": 5}
	var str_ := WorldSpec.probe_stream(spr, seed_n)
	var ck := Adventure._chunk_of(Vector2(WorldSpec.ANCHOR) + Vector2(2000, 400))
	var w0: Dictionary = Adventure._trace_near(st0, ck)
	var n0: int = w0.rivers.size()
	var first0: Vector2 = w0.rivers[0].pts[0] if n0 > 0 else Vector2.ZERO
	var w1: Dictionary = Adventure._trace_near(str_, ck)
	var first1: Vector2 = w1.rivers[0].pts[0] if w1.rivers.size() > 0 else Vector2.ZERO
	check(n0 > 0 and w1.rivers.size() > 0 and first0 != first1, "new rivers spring elsewhere (%d and %d rivers)" % [n0, w1.rivers.size()])

# ================================================================ the start marker

func _start_marker() -> void:
	print("== moving the start")
	var sp := _planet()
	check(sp.get("start", null) is Array and sp.get("origin", null) is Array, "a prepared world has a start and an origin")
	var st := WorldSpec.probe_stream(sp, seed_n)
	var job := _render(sp, 200)
	# Find open sea and dry inland spots on the picture.
	var sea_q := Vector2i(-1, -1)
	var land_q := Vector2i(-1, -1)
	var o := Vector2(int(sp.origin[0]), int(sp.origin[1]))
	for y in range(job.h / 4, job.h * 3 / 4):
		for x in range(job.w / 8, job.w * 7 / 8):
			var cls: int = job.data[(y * job.w + x) * 5]
			var wp := job.area.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * job.area.size / Vector2(job.w, job.h)
			var q := Vector2i((wp - o).round())
			if cls == 0 and sea_q.x < 0:
				sea_q = q
			if cls == PlanetView.class_id("forest") and land_q.x < 0 and WorldSpec.move_start(sp, seed_n, q).ok:
				land_q = q
	var bad := WorldSpec.move_start(sp, seed_n, sea_q)
	check(sea_q.x >= 0 and not bad.ok and str(bad.why).contains("sea"), "refused out at sea: %s" % str(bad.get("why", "")))
	var edge := WorldSpec.move_start(sp, seed_n, Vector2i(10, 10))
	check(not edge.ok, "refused at the world's edge: %s" % str(edge.why))
	var good := WorldSpec.move_start(sp, seed_n, land_q)
	check(land_q.x >= 0 and good.ok, "taken on dry land at %s" % str(land_q))
	if not good.ok:
		return
	var moved: Dictionary = good.spec
	check(Vector2i(int(moved.start[0]), int(moved.start[1])) == land_q and Vector2i(int(moved.origin[0]), int(moved.origin[1])) == WorldSpec.ANCHOR - land_q, "the origin moves so the start lies at ANCHOR")
	check(bool(moved.fixed), "the spec is fixed")
	var applied := {"set": {"seed": seed_n}}
	WorldSpec.apply(applied, moved)
	check(applied.spec.origin == moved.origin and applied.spec.start == moved.start, "apply keeps a fixed start (no new pick)")
	check(WorldSpec.clean(moved).get("fixed", false), "clean keeps the fixed flag")
	var unfixed := moved.duplicate(true)
	unfixed.erase("fixed")
	check(not WorldSpec.clean(unfixed).has("fixed"), "…and nothing fixes a spec by itself")

# ================================================================ saved worlds

func _saved_worlds() -> void:
	print("== saved worlds")
	var sp := WorldSpec.make("finite", "kingdom", "", {"heat": 0.8})
	sp = WorldSpec.prepare(sp, seed_n)
	sp.fixed = true
	sp.salt = {"towns": 12}
	check(WorldSpec.save_world("zz Test Kingdom", seed_n, sp), "save a world")
	check(not WorldSpec.save_world("bad/name", seed_n, sp), "refuse a name that can't be a file")
	var l := WorldSpec.list_worlds()
	check(l.size() == 1 and str(l[0].name) == "zz Test Kingdom", "it is listed (%d)" % l.size())
	var w := WorldSpec.load_world("zz Test Kingdom")
	check(int(w.seed) == seed_n and str(w.spec.size) == "kingdom" and float(w.spec.dials.heat) == 0.8 and int(w.spec.salt.towns) == 12, "it opens with its seed, size, dials and salts")
	check(w.spec.origin == sp.origin and bool(w.spec.fixed), "…and its start")
	check(WorldSpec.stamp_of(w.spec, seed_n) == WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n), "the same world after a round trip (stamp)")
	var gs := WorldSpec.world_settings(w)
	check(int(gs.seed) == seed_n and gs.world is Dictionary, "a world's generator settings: seed and spec")
	WorldSpec.delete_world("zz Test Kingdom")
	check(WorldSpec.list_worlds().is_empty(), "deleted")

# ================================================================ features at the Land zoom

func _features() -> void:
	print("== towns, roads, rivers and names from the Land zoom")
	var sp := _planet()
	var st := WorldSpec.probe_stream(sp, seed_n)
	var a := Rect2(Vector2(WorldSpec.ANCHOR) - Vector2(1600, 1600), Vector2(3200, 3200))
	var t := Time.get_ticks_msec()
	var f := PlanetView.features(st, a)
	var ms := Time.get_ticks_msec() - t
	var fj := PlanetView.Features.new(st)
	fj.want(a, PlanetView.FEATURE_SPP)
	var steps := 0
	while not fj.step(10):
		steps += 1
	check(steps >= 1 and fj.towns.values().filter(func(d): return a.has_point(Vector2(float(d.x), float(d.y)))).size() == f.towns.size() and fj.roads.is_empty(), "worked out a piece at a time (%d steps); at the Land zoom towns and names, no roads yet (towns %d vs %d, roads %d)" % [steps, fj.towns.size(), f.towns.size(), fj.roads.size()])
	fj.want(a, PlanetView.FEATURE_SPP)
	check(not fj.busy(), "asked again for the same view: nothing more to do")
	check(not f.get("cut", false), "a 3 × 3 mile view is small enough")
	check(f.towns.size() >= 5 and f.towns.all(func(x): return str(x.name) != ""), "towns, named (%d)" % f.towns.size())
	check(f.roads.size() >= 3, "roads between them (%d)" % f.roads.size())
	check(f.rivers.size() >= 1, "rivers (%d)" % f.rivers.size())
	check(f.names.size() >= 4, "region names (%d)" % f.names.size())
	print("     (%d ms)" % ms)
	var wa := PlanetView.world_area(st)
	t = Time.get_ticks_msec()
	var big := PlanetView.features(st, wa, ["towns"])
	var R := float(WorldSpec.REGION_SQ)
	var nreg := ceilf(wa.size.x / R + 1) * ceilf(wa.size.y / R + 1)
	var kk := sqrt(float(PlanetView.FEATURE_REGIONS) / nreg)
	var mid_box := Rect2(wa.get_center() - wa.size * kk * 0.5, wa.size * kk).grow(2 * R)
	check(big.get("cut", false) and big.towns.size() > 0 and big.towns.all(func(x): return mid_box.has_point(Vector2(float(x.x), float(x.y)))),
		"too wide a view: towns only round its middle (%d, %d ms)" % [big.towns.size(), Time.get_ticks_msec() - t])
	check(PlanetView.FEATURE_SPP <= 20.0, "names only from the Land zoom in (a chunk a pixel or more; poll)")

# ================================================================ the painter screen

func _painter_screen() -> void:
	print("== the World Painter screen")
	var wp := WorldPainter.new()
	add_child(wp)
	await _frames(2)
	check(wp.sliders.size() == WorldSpec.DIALS.size(), "a slider or switch for every dial (%d)" % wp.sliders.size())
	check(str(wp.spec.mode) == "finite" and str(wp.spec.size) == "planet", "it opens on a default planet")
	var t := Time.get_ticks_msec()
	while not wp.base_job.done() and Time.get_ticks_msec() - t < 8000:
		await _frames(1)
	check(wp.base_job.done() and wp.share_lbl.text.contains("%"), "the preview draws and the readout fills: %s" % wp.share_lbl.text)
	var before: PackedByteArray = wp.base_job.data.duplicate()
	var sl: HSlider = wp.sliders.water
	sl.value = 0.9
	check(wp._rebuild_at > 0, "moving a slider waits for it to settle")
	wp._rebuild()
	while not wp.base_job.done() and Time.get_ticks_msec() - t < 16000:
		await _frames(1)
	check(wp.base_job.data != before and float(wp.spec.dials.water) == 0.9, "a slider changes the preview")
	# Zoom in to the Land zoom: features come.
	wp.centre = Vector2(WorldSpec.ANCHOR) - wp.origin()
	wp.spp = 8.0
	wp._view_changed()
	wp._detail_at = 1
	t = Time.get_ticks_msec()
	while (wp.detail_job == null or not wp.detail_job.done()) and Time.get_ticks_msec() - t < 8000:
		await _frames(1)
	check(wp.detail_tex != null, "zoomed in, the view is drawn in detail")
	t = Time.get_ticks_msec()
	while (wp._feat_key == "" or wp.feats.busy()) and Time.get_ticks_msec() - t < 20000:
		await _frames(1)
	check(wp.feats.towns.size() > 0 and wp.feats.names.size() > 0, "…with towns and names at the Land zoom (%d, %d)" % [wp.feats.towns.size(), wp.feats.names.size()])
	wp.spp = 4.0
	wp._view_changed()
	t = Time.get_ticks_msec()
	await _frames(2)
	while (wp.detail_job != null and not wp.detail_job.done()) or wp.feats.busy():
		await _frames(1)
		if Time.get_ticks_msec() - t > 30000:
			break
	check(wp.feats.roads.size() > 0 and wp.feats.rivers.size() > 0, "closer in, roads and rivers too (%d, %d)" % [wp.feats.roads.size(), wp.feats.rivers.size()])
	# Move the start, then save: moving it again saves at once.
	wp.name_box.text = "zz Painted"
	check(wp._save(), "💾 Save")
	var job: PlanetView.Job = wp.base_job
	var spot := Vector2(-1, -1)
	for y in range(job.h / 3, job.h * 2 / 3):
		for x in range(job.w / 4, job.w * 3 / 4):
			if int(job.data[(y * job.w + x) * 5]) == PlanetView.class_id("forest"):
				var wpnt := job.area.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * job.area.size / Vector2(job.w, job.h)
				if WorldSpec.move_start(wp.spec, wp.seed_n, Vector2i((wpnt - wp.origin()).round())).ok:
					spot = wpnt - wp.origin()
					break
		if spot.x >= 0:
			break
	wp._set_moving(true)
	wp.spp = 2000.0
	wp.centre = spot
	wp.tap_at(wp.map.size * 0.5)
	var saved := WorldSpec.load_world("zz Painted")
	check(wp.dm_start and saved.spec.get("start", []) == wp.spec.start, "moving the start marker saves the world (%s)" % str(wp.spec.get("start", [])))
	check(not wp.move_btn.button_pressed, "…and leaves move mode")
	wp.queue_free()
	await _frames(1)
	# Phone sizes: the dials fold into a side sheet over the map.
	var root: Window = get_tree().root
	var old_size := root.content_scale_size
	var old_aspect := root.content_scale_aspect
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	for sz in [["desktop", Vector2i(1600, 900), false], ["phone landscape", Vector2i(1000, 450), true], ["phone portrait", Vector2i(450, 1000), true]]:
		root.content_scale_size = sz[1]
		await _frames(2)
		var p := WorldPainter.new()
		add_child(p)
		await _frames(3)
		p._fit_layout()
		await _frames(2)
		var vp := p.get_viewport_rect().size
		check(p.compact == sz[2], "%s (%dx%d): %s layout" % [sz[0], int(vp.x), int(vp.y), "phone" if sz[2] else "desktop"])
		var screen := Rect2(Vector2.ZERO, vp).grow(1.0)
		var off: Array = []
		for b in p.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and not screen.encloses(b.get_global_rect()) and not _scrolled(b):
				off.append(str(b.text))
		check(off.is_empty(), "%s: every button on screen %s" % [sz[0], ", ".join(off)])
		check(p.map.get_global_rect().size.x > 150 and p.map.get_global_rect().size.y > 100, "%s: the map has room (%s)" % [sz[0], str(p.map.get_global_rect().size)])
		if sz[2]:
			check(not p.side.visible and p.dials_btn.visible, "%s: dials folded away behind ☰ Dials" % sz[0])
			p._show_side(true)
			await _frames(2)
			check(p.side.visible and screen.encloses(p.side.get_global_rect()), "%s: ☰ Dials opens the sheet on screen" % sz[0])
		p.queue_free()
		await _frames(1)
	root.content_scale_size = old_size
	root.content_scale_aspect = old_aspect
	await _frames(2)

func _scrolled(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

# ================================================================ an adventure in a saved world

func _adventure_in_world() -> void:
	print("== an adventure in a saved world")
	var w := WorldSpec.load_world("zz Painted")
	check(not w.is_empty(), "the painted world is saved")
	if w.is_empty():
		return
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 2), "town", "safe", w)
	var st: Dictionary = Session.state.stream
	check(Adventure.on(Session.state) and int(st.set.seed) == int(w.seed), "it uses the world's seed (%d)" % int(st.set.seed))
	check(st.spec.origin == w.spec.origin and st.spec.start == w.spec.start, "the start is where the painter put it")
	check(WorldSpec.stamp_of(st.spec, int(w.seed)) == WorldSpec.stamp_of(w.spec, int(w.seed)), "the very world painted (stamp)")

# ================================================================ showing players the map

func _reveal() -> void:
	print("== the DM shows players the map")
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	st.erase("reveal")
	var home := Vector2i(Adventure._home(st).round())
	Session._handle(2, {"type": "dm_reveal", "op": "rect", "rect": [home.x, home.y, 800, 800]})
	check(not st.has("reveal"), "a player can't show the map")
	Session.request({"type": "dm_reveal", "op": "rect", "rect": [home.x - 400, home.y - 400, 800, 800]})
	check(st.get("reveal", {}).get("rects", []).size() == 1, "the DM shows an area")
	Session.request({"type": "dm_reveal", "op": "rect", "rect": [home.x - 100, home.y - 100, 200, 200]})
	check(st.reveal.rects.size() == 1, "an area already shown adds nothing")
	var v := Session.world_map_view()
	check(v.get("reveal", {}).get("pics", []).size() == 1, "the 🌍 Map gets a picture of it")
	var pic: Dictionary = v.reveal.pics[0]
	check(pic.cls.size() == int(pic.w) * int(pic.h) and int(pic.w) <= PlanetView.REVEAL_PX, "a coarse picture (%d × %d)" % [int(pic.w), int(pic.h)])
	check(v.reveal.towns.size() >= 1 and v.towns.size() >= v.reveal.towns.size(), "its towns are named on the map (%d)" % v.reveal.towns.size())
	var img := PlanetView.class_image(pic.cls, int(pic.w), int(pic.h))
	check(img.get_width() == int(pic.w), "drawn from the land kinds")
	Session.request({"type": "dm_reveal", "op": "all"})
	v = Session.world_map_view()
	var ar := PlanetView.all_rect(st)
	check(bool(st.reveal.all) and v.reveal.pics.size() == 2 and ar == WorldSpec.bounds(st), "the whole map: a finite world's every mile")
	var kept := MapStream.clean(st)
	check(kept.get("reveal", {}) == st.reveal, "what's shown is saved with the game")
	check("reveal" in Realms.OWN_KEYS, "each realm keeps its own")
	Session.request({"type": "dm_reveal", "op": "clear"})
	check(not st.has("reveal") and not Session.world_map_view().has("reveal"), "the DM takes it all back")
	# The window: the DM row for the DM only, the shown parts drawn.
	var dm_panel := WorldMapPanel.new(func(): return {}, func(): return "", func(): return true)
	var pl_panel := WorldMapPanel.new(func(): return {}, func(): return "", func(): return false)
	add_child(dm_panel)
	add_child(pl_panel)
	check(dm_panel.dm_row.visible and not pl_panel.dm_row.visible, "the 🌍 Map's Show players row is the DM's alone")
	Session.request({"type": "dm_reveal", "op": "rect", "rect": [home.x - 400, home.y - 400, 800, 800]})
	pl_panel.set_data(Session.world_map_view())
	check(pl_panel._reveal_tex.size() == 1, "a player's 🌍 Map draws the part shown")
	check(WorldMapPanel.ZOOMS[0] <= 0.005, "the 🌍 Map zooms far out (%s px a square)" % str(WorldMapPanel.ZOOMS[0]))
	dm_panel.queue_free()
	pl_panel.queue_free()
	Session.request({"type": "dm_reveal", "op": "clear"})

func _shop_maps() -> void:
	print("== maps for sale")
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	check(bool(s.get("shop_maps", true)) and Inventory.maps_on, "maps are for sale by default in Adventure mode")
	var c: Dictionary = Session.engine.all_combatants().filter(func(x): return x.kind == "pc")[0]
	var t0 := Adventure.first_town(st)
	var wpos: Vector2i = c.pos + Vector2i(int(st.ox), int(st.oy))
	st.sites.append({"key": "%d,%d,9" % [t0.x, t0.y], "kind": "shop", "shop": "general", "name": "Test Store", "town": "Testford",
		"rect": [wpos.x - 3, wpos.y - 3, 7, 7]})
	var sh := Adventure.shop_for(s, c, true)
	check("map_local" in sh.get("stock", []) and int(sh.qty.get("map_local", 0)) > 0, "a general store sells a local map (%s)" % str(sh.get("stock", []).filter(func(i): return str(i).begins_with("map_"))))
	check(sh.get("map_at", null) is Array, "…of the land round its town")
	c.coins = {"gp": 100}
	Session.request({"type": "inv", "cid": c.id, "op": "buy", "id": "map_local", "qty": 1})
	var e := {}
	for x in c.inventory:
		if str(x.get("id", "")) == "map_local":
			e = x
	check(not e.is_empty() and e.get("map_at", null) == sh.map_at, "bought, it knows where it was bought")
	st.erase("reveal")
	Session.request({"type": "inv", "cid": c.id, "op": "read_map", "uid": str(e.get("uid", ""))})
	var rects: Array = st.get("reveal", {}).get("rects", [])
	check(rects.size() == 1 and int(rects[0][2]) == 2 * int(Data.item("map_local").reveal), "reading it shows its land on the 🌍 Map")
	check(Inventory.find(c, str(e.get("uid", ""))).get("map_read", false), "…and it is marked read")
	# The DM's switch: off, a newly stocked shop sells none.
	Session._handle(2, {"type": "dm_shop_maps", "on": false})
	check(Inventory.maps_on, "a player can't turn maps off")
	Session.request({"type": "dm_shop_maps", "on": false})
	check(not Inventory.maps_on and s.shop_maps == false, "the DM turns maps off")
	st.shops.erase("%d,%d,9" % [t0.x, t0.y])
	var sh2 := Adventure.shop_for(s, c, true)
	check(not sh2.get("stock", []).has("map_local"), "…and a newly stocked store has none")
	Session.request({"type": "dm_shop_maps", "on": true})
	check(Inventory.maps_on, "and back on")
