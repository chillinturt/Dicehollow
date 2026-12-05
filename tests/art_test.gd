extends Node
## Polish chat 5 (Look and sound): textured ground (TerrainArt: every ground code and theme has a floor and a wall
## material, the per-cell index picture, the noise pictures, MapView's switch), the music (Music.mood_for /
## ambience_for, every loop and ambient bed renders to real sound of the right length), the bundled fonts, the
## title backdrop, Credits and the new Options rows. Never writes the player's settings.cfg.
## Run: Godot --headless --path . res://tests/art_test.tscn   (exit code 1 on failure)

var errors := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_materials()
	_index()
	_noise()
	await _map_view()
	_moods()
	_renders()
	await _fonts_and_menu()
	print("ART DONE passed=%d failed=%d" % [passes, errors])
	get_tree().quit(1 if errors > 0 else 0)

func _materials() -> void:
	print("== materials")
	check(TerrainArt.mat_count() < 256, "the material table fits a byte (%d rows)" % TerrainArt.mat_count())
	check(TerrainArt.mat_id("none") == 0, "row 0 is the fallback")
	for k in TerrainArt.MATS:
		var m: Array = TerrainArt.MATS[k]
		check(m.size() == 8, "%s has all eight fields" % k)
		check(int(m[0]) in range(0, 19) or int(m[0]) in range(20, 27), "%s has a known pattern" % k)
		for i in [1, 2, 3, 4]:
			check(Color.html_is_valid(str(m[i])), "%s colour %d is a colour" % [k, i])
	# Every ground code the generator uses, on every theme: a real floor and a real wall, never the fallback.
	var codes := []
	for c in range(0, 33):
		codes.append(c)
	var themes: Array = load("res://scripts/ui/map_view.gd").THEMES.keys()
	var missing := []
	for th in themes:
		for c in codes:
			if c == MapGenerator.G_DEEP:
				continue
			var fk := TerrainArt.floor_key(c, th)
			var wk := TerrainArt.wall_key(c, th)
			if not TerrainArt.MATS.has(fk) or fk == "none":
				missing.append("floor %d/%s" % [c, th])
			if not TerrainArt.MATS.has(wk) or wk == "none":
				missing.append("wall %d/%s" % [c, th])
			if TerrainArt.MATS.has(wk) and int(TerrainArt.MATS[wk][0]) < 20:
				missing.append("wall %d/%s is not a wall pattern" % [c, th])
			if TerrainArt.MATS.has(fk) and int(TerrainArt.MATS[fk][0]) >= 20:
				missing.append("floor %d/%s is a wall pattern" % [c, th])
	check(missing.is_empty(), "every ground code and theme has a floor and a wall %s" % str(missing.slice(0, 6)))
	for th in themes:
		check(TerrainArt.MATS.has("t_" + th) and TerrainArt.MATS.has("w_" + th), "theme %s has its own floor and wall" % th)
	check(TerrainArt.floor_key(MapGenerator.G_BIOME + 2, "forest") == "t_snow", "a snowfield beyond a forest map uses snow")
	check(TerrainArt.wall_key(MapGenerator.G_COBBLE, "village") == "wg2", "a cobble-code wall is brick")
	check(TerrainArt.cell_key(EngineBase.WATER, MapGenerator.G_DEEP, "forest", false) == "deep", "deep water")
	check(TerrainArt.cell_key(EngineBase.WATER, 0, "forest", false) == "water", "shallow water")
	check(TerrainArt.cell_key(EngineBase.PIT, MapGenerator.G_LAVA, "cave", false) == "g18", "lava")
	check(TerrainArt.cell_key(EngineBase.PIT, 0, "cave", false) == "pit", "a pit")
	check(TerrainArt.cell_key(EngineBase.WALL, MapGenerator.G_GRASS, "forest", true) == "g5", "a free-standing prop stands on floor")
	check(TerrainArt.cell_key(EngineBase.DIFFICULT, MapGenerator.G_ICE, "snow", false) == "g13", "lake ice")
	# Blend groups: natural floors blend, built floors and walls never, water only with water.
	check(int(TerrainArt.MATS["g5"][6]) == TerrainArt.G_LAND and int(TerrainArt.MATS["g2"][6]) == TerrainArt.G_NONE, "grass blends, cobbles don't")
	check(int(TerrainArt.MATS["water"][6]) == TerrainArt.G_WATER and int(TerrainArt.MATS["deep"][6]) == TerrainArt.G_WATER, "water blends with water")
	check(int(TerrainArt.MATS["g12"][5]) > int(TerrainArt.MATS["g5"][5]), "snow lies over grass at an edge")
	var img := TerrainArt.mat_image()
	check(img.get_width() == 4 and img.get_height() == TerrainArt.mat_count(), "material table picture 4 × rows")
	var gid := TerrainArt.mat_id("g5")
	check(absi(int(round(img.get_pixel(0, gid).a * 255.0)) - TerrainArt.P_GRASS) == 0, "pattern stored in the first texel's alpha")
	check(absi(int(round(img.get_pixel(1, gid).a * 255.0)) - int(TerrainArt.MATS["g5"][5])) == 0, "priority in the second")

func _index() -> void:
	print("== index picture")
	var w := 6
	var h := 3
	var cells := PackedByteArray()
	cells.resize(w * h)
	var ground := PackedByteArray()
	ground.resize(w * h)
	cells[0] = EngineBase.WALL
	cells[1] = EngineBase.WATER
	ground[1] = MapGenerator.G_DEEP
	cells[2] = EngineBase.DIFFICULT
	cells[3] = EngineBase.PIT
	ground[3] = MapGenerator.G_LAVA
	ground[4] = MapGenerator.G_ROAD
	cells[5] = EngineBase.WALL   # a tree stands here (a free-standing prop)
	ground[5] = MapGenerator.G_GRASS
	cells[8] = EngineBase.DIFFICULT   # a table on difficult ground
	var props := [{"k": "tree", "x": 5, "y": 0}, {"k": "table", "x": 2, "y": 1}]
	var st := {"w": w, "h": h, "cells": cells, "ground": ground, "theme": "forest"}
	var im := TerrainArt.index_image(st, MapDecor.covered(props))
	check(im.get_width() == w and im.get_height() == h and im.get_format() == Image.FORMAT_RG8, "one RG texel a cell")
	var mat := func(x: int, y: int) -> int:
		return int(round(im.get_pixel(x, y).r * 255.0))
	var flg := func(x: int, y: int) -> int:
		return int(round(im.get_pixel(x, y).g * 255.0))
	check(mat.call(0, 0) == TerrainArt.mat_id("w_forest"), "a forest wall")
	check(mat.call(1, 0) == TerrainArt.mat_id("deep"), "deep water")
	check(mat.call(2, 0) == TerrainArt.mat_id("t_forest") and flg.call(2, 0) == 1, "difficult ground: the floor, flagged")
	check(mat.call(3, 0) == TerrainArt.mat_id("g18"), "lava")
	check(mat.call(4, 0) == TerrainArt.mat_id("g11"), "a road")
	check(mat.call(5, 0) == TerrainArt.mat_id("g5") and flg.call(5, 0) == 2, "grass under a tree, marked as under a prop")
	check(flg.call(2, 1) == 3, "difficult ground under furniture: no rubble drawn (flags 1 + 2)")
	check(mat.call(0, 2) == TerrainArt.mat_id("t_forest") and flg.call(0, 2) == 0, "plain forest floor")

func _noise() -> void:
	print("== noise pictures")
	var t := Time.get_ticks_msec()
	var a := TerrainArt.noise_image()
	var b := TerrainArt.noise2_image()
	print("  both pictures in %d ms" % (Time.get_ticks_msec() - t))
	for im: Image in [a, b]:
		check(im.get_width() == TerrainArt.NOISE_SIZE and im.get_format() == Image.FORMAT_RGBA8, "512 square RGBA")
		var lo := [1.0, 1.0, 1.0, 1.0]
		var hi := [0.0, 0.0, 0.0, 0.0]
		for i in 400:
			var c: Color = im.get_pixel((i * 37) % 512, (i * 91) % 512)
			for k in 4:
				lo[k] = minf(lo[k], c[k])
				hi[k] = maxf(hi[k], c[k])
		for k in 4:
			check(hi[k] - lo[k] > 0.3, "channel %d varies (%.2f..%.2f)" % [k, lo[k], hi[k]])
	# Seamless: the left and right edges match closely (the picture repeats across the map).
	var diff := 0.0
	for y in range(0, 512, 8):
		diff += absf(a.get_pixel(0, y).r - a.get_pixel(511, y).r)
	check(diff / 64.0 < 0.08, "the broad noise wraps left to right (mean step %.3f)" % (diff / 64.0))

func _map_view() -> void:
	print("== map view")
	var was := TerrainArt._enabled
	var m: Dictionary = MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 30, "h": 20, "include_monsters": false})
	var st := {"w": m.w, "h": m.h, "cells": m.cells, "ground": m.get("ground", PackedByteArray()), "props": m.get("props", []),
		"objects": [], "labels": [], "theme": m.theme, "combatants": {}, "order": []}
	var mv = load("res://scripts/ui/map_view.gd").new()
	add_child(mv)
	TerrainArt._enabled = 1
	mv.set_state(st)
	await get_tree().process_frame
	await get_tree().process_frame
	check(mv.textured, "textured ground by default")
	check(mv.ground_layer.visible and mv.ground_layer.size == Vector2i(30, 20), "the ground layer covers the map")
	check(mv._ground_tex != null and mv._ground_tex.get_width() == 30, "the index picture is up")
	var key: int = mv._ground_key
	mv.queue_redraw()
	await get_tree().process_frame
	check(mv._ground_key == key, "redrawing an unchanged map doesn't rebuild the index")
	var cells2: PackedByteArray = st.cells.duplicate()
	cells2[0] = EngineBase.WATER
	st.cells = cells2
	mv.set_state(st)
	await get_tree().process_frame
	check(mv._ground_key != key and int(round(mv.ground_image.get_pixel(0, 0).r * 255.0)) == TerrainArt.mat_id("water"), "a changed cell rebuilds it")
	TerrainArt._enabled = 0
	mv.queue_redraw()
	await get_tree().process_frame
	check(not mv.textured and not mv.ground_layer.visible, "the Options switch turns it off (flat colours as before)")
	TerrainArt._enabled = 1
	st["bg"] = "zz_no_such_picture"
	mv.queue_redraw()
	await get_tree().process_frame
	check(mv.textured, "an unknown background key still draws textured ground")
	# A door swings when it opens: part way through, its prop carries "swing" (0 shut .. 1 open).
	var door := {"k": "door_obj", "x": 3, "y": 4, "vert": false}
	mv._swing_doors([door])
	var opened := door.duplicate()
	opened.k = "door_open"
	var mid: Array = mv._swing_doors([opened])
	check(mid[0].has("swing") and float(mid[0].swing) < 0.5, "a door that just opened starts its swing")
	check(not opened.has("swing"), "the state's own prop is left alone")
	mv._door_anim[Vector2i(3, 4)][1] = Time.get_ticks_msec() - 1000
	check(not mv._swing_doors([opened])[0].has("swing") and mv._door_anim.is_empty(), "and ends after a moment")
	var shut := door.duplicate()
	var closing: Array = mv._swing_doors([shut])
	check(closing[0].has("swing") and float(closing[0].swing) > 0.5, "shutting swings the other way")
	mv.queue_free()
	TerrainArt._enabled = was
	# Shadows under standing props, none under flat ones; the token whose turn it is bobs.
	check(MapDecor.SHADOW_HEIGHT.get("tree", 0.0) > 0.5 and not MapDecor.SHADOW_HEIGHT.has("rug") and not MapDecor.SHADOW_HEIGHT.has("door_obj"), "trees cast shadows, rugs and doors don't")
	var tk = load("res://scripts/ui/token.gd").new()
	add_child(tk)
	tk.setup({"name": "Hero", "hp": 5, "max_hp": 5, "team": "party", "effects": []})
	tk.is_current = true
	tk._pulse = 2.0
	check(tk._bob() > 0.0, "the active token lifts")
	tk.is_current = false
	check(tk._bob() == 0.0, "the others stay put")
	tk.queue_free()

func _moods() -> void:
	print("== music moods")
	check(Music.mood_for({}) == "title", "the menu: title music")
	var st := EngineBase.new_state(10, 10)
	st.theme = "forest"
	check(Music.mood_for(st) == "wilds", "a forest map: wilds")
	st.theme = "stone"
	check(Music.mood_for(st) == "dungeon", "a dungeon: dungeon")
	st.theme = "village"
	check(Music.mood_for(st) == "town", "a village: town")
	st.in_combat = true
	check(Music.mood_for(st) == "battle", "a fight: battle")
	st.in_combat = false
	check(Music.ambience_for(st, "dungeon") == "cave", "cave drips underground")
	st.theme = "snow"
	check(Music.ambience_for(st, "wilds") == "wind", "wind on the snow")
	st.theme = "forest"
	check(Music.ambience_for(st, "wilds") == "birds", "birds by day")
	# An Adventure: in the first town, then out in the wilds, then under the earth and in the Feywild.
	var m: Dictionary = MapGenerator.generate({"terrain": "forest", "seed": 5, "w": 40, "h": 30, "include_monsters": false, "adventure": true})
	var strm: Dictionary = m.stream
	var t0 := Adventure.first_town(strm)
	var C := MapStream.CHUNK
	var ox := int(strm.get("ox", 0))
	var oy := int(strm.get("oy", 0))
	var adv := {"cells": PackedByteArray(), "w": 1, "h": 1, "stream": strm, "theme": "forest", "combatants": {"p1": {"kind": "pc", "pos": t0 * C + Vector2i(5, 5) - Vector2i(ox, oy)}}}
	check(Music.mood_for(adv) == "town", "an Adventure hero in a town: town")
	adv.combatants.p1.pos = (t0 + Vector2i(12, 12)) * C + Vector2i(5, 5) - Vector2i(ox, oy)
	var far := Music.mood_for(adv)
	check(far in ["wilds", "dungeon"], "far from the town: the land's music (%s)" % far)
	var under := strm.duplicate()
	under.realm = "underdark"
	adv.stream = under
	check(Music.mood_for(adv) == "dungeon", "the Underdark: dungeon")
	var fey := strm.duplicate()
	fey.realm = "feywild"
	adv.stream = fey
	check(Music.mood_for(adv) == "fey", "the Feywild: fey")
	adv.stream = strm
	adv["cal"] = {"offset": 22 * GameCalendar.HOUR}
	adv["clock"] = 0
	check(Music.ambience_for(adv, "wilds") == "night", "crickets at night")
	adv["cal"] = {"offset": 12 * GameCalendar.HOUR}
	check(Music.ambience_for(adv, "wilds") == "birds", "birds at noon")
	# follow(): a fight's end waits a moment before the place's music.
	Music.auto_build = false
	Music.mood = "battle"
	st.theme = "forest"
	Music.follow(st)
	check(Music.mood == "battle" and Music._pending_battle_end > 0.0, "the battle music rings on a moment after the fight")
	Music._process(3.5)
	check(Music.mood == "wilds", "then the place's music returns")
	Music.set_mood("")
	Music.set_ambience("")

func _renders() -> void:
	print("== music renders")
	var expect := {"title": 60.0 / 76 * 4 * 16, "town": 60.0 / 100 * 3 * 16, "wilds": 60.0 / 66 * 4 * 16, "fey": 60.0 / 84 * 3 * 16,
		"dungeon": 60.0 / 54 * 4 * 12, "battle": 60.0 / 132 * 4 * 16}
	for name in Music.MOODS:
		var t := Time.get_ticks_msec()
		var buf := Music.render(name)
		var ms := Time.get_ticks_msec() - t
		var sec := float(buf.size()) / Music.RATE
		var stats := _stats(buf)
		print("  %s: %.1f s of music in %d ms (peak %.2f, rms %.3f)" % [name, sec, ms, stats.x, stats.y])
		check(absf(sec - float(expect[name])) < 0.05, "%s loops after whole bars (%.2f s)" % [name, sec])
		check(stats.x > 0.05 and stats.y > 0.01 and is_finite(stats.x), "%s makes sound" % name)
		check(_ends_quiet_enough(buf), "%s wraps without a click" % name)
	for a in Music.AMBIENCES:
		var buf2 := Music.render("amb_" + a)
		var s2 := _stats(buf2)
		print("  ambience %s: %.1f s (peak %.2f, rms %.3f)" % [a, float(buf2.size()) / Music.RATE, s2.x, s2.y])
		check(buf2.size() > Music.RATE * 15 and s2.y > 0.002 and is_finite(s2.x), "ambience %s makes sound" % a)
	check(Music.render("nonsense").is_empty(), "an unknown name renders nothing")
	var wav := Music._to_wav(Music.render("amb_cave"))
	check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end > 0 and wav.mix_rate == Music.RATE, "loops as a 16-bit WAV")

func _stats(buf: PackedFloat32Array) -> Vector2:
	var peak := 0.0
	var sq := 0.0
	for v in buf:
		peak = maxf(peak, absf(v))
		sq += v * v
	return Vector2(peak, sqrt(sq / maxf(1, buf.size())))

## The step from the last sample to the first is no bigger than the loop's ordinary steps.
func _ends_quiet_enough(buf: PackedFloat32Array) -> bool:
	var jump := absf(buf[0] - buf[buf.size() - 1])
	var typical := 0.0
	for i in range(1, 2000):
		typical = maxf(typical, absf(buf[i] - buf[i - 1]))
	return jump <= typical * 1.5 + 0.01

func _fonts_and_menu() -> void:
	print("== fonts, backdrop, menu")
	var bf := UIKit.body_font()
	var hf := UIKit.heading_font()
	check(bf is FontVariation and (bf as FontVariation).base_font is FontFile, "body font: Source Sans 3")
	check(hf is FontVariation and (hf as FontVariation).base_font is FontFile, "heading font: Cinzel")
	check(UIKit.theme().default_font == bf, "the theme uses the body font")
	check(ThemeDB.fallback_font == bf, "text drawn on the map uses it too")
	check(UIKit.header("Options").get_theme_font("font") == hf, "headers use Cinzel")
	check(UIKit.lbl("small", 14).get_theme_font("font") != hf, "small labels don't")
	check(bf.get_string_size("Dicehollow", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > 30, "the font measures text")
	for f in ["res://assets/fonts/Cinzel-OFL.txt", "res://assets/fonts/SourceSans3-OFL.txt"]:
		check(FileAccess.get_file_as_string(f).contains("SIL OPEN FONT LICENSE"), "%s is the OFL" % f.get_file())
	var bd := TitleBackdrop.new()
	bd.size = Vector2(1600, 900)
	add_child(bd)
	await get_tree().process_frame
	bd._process(0.5)
	check(bd._stars.size() > 50 and bd._flies.size() > 10, "the backdrop has its stars and fireflies")
	bd.queue_free()
	var mm = load("res://scenes/main_menu.tscn").instantiate()
	add_child(mm)
	await get_tree().process_frame
	check(mm.get_child(0) is TitleBackdrop, "the main menu sits on the backdrop")
	mm._show_options()
	check(mm.right.find_child("MusicVolume", true, false) is HSlider, "Options: a music volume slider")
	check(mm.right.find_child("TexturedGround", true, false) is CheckBox, "Options: the textured ground switch")
	var cr = mm.right.find_child("Credits", true, false)
	check(cr is Button, "Options: a Credits button")
	mm._show_credits()
	var txt := ""
	for l in mm.right.find_children("*", "Label", true, false):
		txt += l.text + "\n"
	check(txt.contains("Cinzel") and txt.contains("Source Sans 3") and txt.contains("made") or txt.contains("synthesised"), "Credits name the fonts and how the art is made")
	check(mm.right.find_child("LicenceCinzel", true, false) != null and mm.right.find_child("LicenceSourceSans3", true, false) != null, "Credits show both licences")
	mm.queue_free()
	await get_tree().process_frame
