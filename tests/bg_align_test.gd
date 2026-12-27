extends Node
## Headless checks for lining a background picture up with the map grid (BgAlign, the Align grid window, the
## background library, Universal VTT import) and the bigger map limit:
##  - the maths: counts from file names, the four ways to place the picture, crop, stored resolution;
##  - the spec's acceptance picture (2100 x 1400 px, 70 px squares, a 35 px border) lines up within 1 px across
##    the whole map from a roughly drawn box, and "Find it for me" finds the same with no help;
##  - state.bg_rect / grid_style survive save, load, a scene change, a backstage edit and an endless-map shift;
##  - pictures are stored by content: originals kept, the working copy re-made for the placement;
##  - the Align grid window: count, crop, drag, corner scale, nudge, box, Done;
##  - the library: thumbnails, use, delete; a dd2vtt export becomes a map with walls;
##  - a 120 x 120 map: the cap, and how long fog, light and the screen take on it.
## Everything it imports is deleted again (never anything else in the user's background folder).
## Run: Godot --headless --path . res://tests/bg_align_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
var made_ids: Array = []   # library pictures this test imported (deleted at the end)
const GAME := "zz bg_align_test (delete me)"

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps

func rect_near(r: Array, want: Array, eps := 0.001) -> bool:
	if r.size() != 4:
		return false
	for i in 4:
		if not near(float(r[i]), float(want[i]), eps):
			return false
	return true

## The acceptance picture: textured, a dark 35 px border, 70 px printed squares (2 px dark lines centred on the
## grid lines) over the area inside the border. With grid=false the same picture without lines.
func test_picture(grid := true, w := 2100, h := 1400, sq := 70, border := 35) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	img.fill(Color(0.55, 0.5, 0.42))
	for by in range(0, h, 10):
		for bx in range(0, w, 10):
			var t := rng.randf_range(-0.07, 0.07)
			img.fill_rect(Rect2i(bx, by, 10, 10), Color(0.55 + t, 0.5 + t, 0.42 + t))
	img.fill_rect(Rect2i(0, 0, w, border), Color(0.12, 0.1, 0.1))
	img.fill_rect(Rect2i(0, h - border, w, border), Color(0.12, 0.1, 0.1))
	img.fill_rect(Rect2i(0, 0, border, h), Color(0.12, 0.1, 0.1))
	img.fill_rect(Rect2i(w - border, 0, border, h), Color(0.12, 0.1, 0.1))
	if grid:
		var line := Color(0.2, 0.18, 0.16)
		var x := border
		while x <= w - border:
			img.fill_rect(Rect2i(x - 1, border, 2, h - 2 * border), line)
			x += sq
		var y := border
		while y <= h - border:
			img.fill_rect(Rect2i(border, y - 1, w - 2 * border, 2), line)
			y += sq
	return img

## Worst distance (image pixels) between a printed grid line and the game grid line it should sit on.
func worst_px(rect: Array, img_w: float, img_h: float, sq := 70.0, border := 35.0) -> float:
	var worst := 0.0
	var spx := img_w / float(rect[2])
	var spy := img_h / float(rect[3])
	var x := border
	while x <= img_w - border + 0.1:
		var c := float(rect[0]) + x / img_w * float(rect[2])
		worst = maxf(worst, absf(c - roundf(c)) * spx)
		x += sq
	var y := border
	while y <= img_h - border + 0.1:
		var c2 := float(rect[1]) + y / img_h * float(rect[3])
		worst = maxf(worst, absf(c2 - roundf(c2)) * spy)
		y += sq
	return worst

func save_temp(img: Image, file_name: String) -> String:
	var p := OS.get_temp_dir().path_join(file_name)
	img.save_png(p)
	return p

func import_temp(img: Image, file_name: String) -> String:
	var key := CharacterStore.import_background(save_temp(img, file_name))
	var id := CharacterStore.bg_original_of(key)
	if id != "" and not id in made_ids:
		made_ids.append(id)
	return key

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	print("== the maths")
	check(BgAlign.parse_count("Crypt_30x20.jpg") == Vector2i(30, 20), "Crypt_30x20.jpg is 30 x 20 squares")
	check(BgAlign.parse_count("forest [22x34].png") == Vector2i(22, 34), "forest [22x34].png is 22 x 34")
	check(BgAlign.parse_count("cave 18 X 24.webp") == Vector2i(18, 24), "cave 18 X 24.webp is 18 x 24")
	check(BgAlign.parse_count("Tomb_25×15_night.png") == Vector2i(25, 15), "the × sign works too")
	check(BgAlign.parse_count("map_1920x1080.png") == Vector2i.ZERO, "pixel sizes are not squares")
	check(BgAlign.parse_count("Keep_40x30_gridded_2800x2100.jpg") == Vector2i(40, 30), "squares beside a pixel size")
	check(BgAlign.parse_count("plain map.png") == Vector2i.ZERO, "no size in the name")
	check(BgAlign.rect_from_count(30, 20) == [0.0, 0.0, 30.0, 20.0], "count: the picture covers 30 x 20 squares from the corner")
	var r1 := BgAlign.rect_from_box(Vector2(2100, 1400), Rect2(245, 175, 350, 350), Vector2i(5, 5))
	check(rect_near(r1, [-0.5, -0.5, 30.0, 20.0]), "box maths: 5 x 5 squares of 70 px, lines at 35 px -> half a square off the map (%s)" % str(r1))
	var cr := BgAlign.crop(r1)
	check(cr.w == 29 and cr.h == 19 and rect_near(cr.rect, r1), "crop: the 29 x 19 whole squares inside the border (%s)" % str(cr))
	var cr2 := BgAlign.crop([2.3, 1.0, 20.0, 10.0])
	check(cr2.w == 19 and cr2.h == 10 and rect_near(cr2.rect, [-0.7, 0.0, 20.0, 10.0]), "crop: a picture that starts inside the map moves to its first whole square (%s)" % str(cr2))
	var cr3 := BgAlign.crop([0.0, 0.0, 200.0, 150.0])
	check(cr3.w == BgAlign.MAX_MAP_W and cr3.h == BgAlign.MAX_MAP_H, "crop stops at the map limit")
	var sp := BgAlign.square_px(Vector2(2100, 1400), r1)
	var off := BgAlign.offset_px(Vector2(2100, 1400), r1)
	check(near(sp.x, 70.0) and near(sp.y, 70.0) and near(off.x, 35.0) and near(off.y, 35.0), "fields: 70 px squares, grid from (35, 35)")
	check(rect_near(BgAlign.rect_from_fields(Vector2(2100, 1400), sp, off), r1), "fields give the rect back")
	var sc := BgAlign.scale_about([0.0, 0.0, 10.0, 10.0], Vector2(2, 2), Vector2(5, 5))
	check(rect_near(sc, [-5.0, -5.0, 20.0, 20.0]), "scaling about a point keeps that point still")
	check(BgAlign.clean_rect([1, 2, 3, 4]) == [1.0, 2.0, 3.0, 4.0] and BgAlign.clean_rect([1, 2]).is_empty() and BgAlign.clean_rect("x").is_empty() \
		and BgAlign.clean_rect([0, 0, 0, 5]).is_empty() and BgAlign.clean_rect([NAN, 0, 4, 4]).is_empty(), "rects from requests are checked")
	check(BgAlign.clean_style({"show": false, "color": "#ff0000", "alpha": 3}) == {"show": false, "color": "#ff0000", "alpha": 1.0} \
		and BgAlign.clean_style({"color": "nonsense"}).color == "#ffffff" and BgAlign.clean_style({}).is_empty(), "grid styles are checked")
	print("== stored resolution")
	check(near(BgAlign.store_scale(Vector2(4000, 2000), [0.0, 0.0, 10.0, 5.0]), 0.25), "400 px squares are stored at 100 px")
	check(near(BgAlign.store_scale(Vector2(2100, 1400), [-0.5, -0.5, 30.0, 20.0]), 1.0), "70 px squares are kept as they are (never enlarged)")
	check(near(BgAlign.store_scale(Vector2(30000, 30000), [0.0, 0.0, 100.0, 100.0]), 8192.0 / 30000.0), "no side over 8192 px")
	check(near(BgAlign.store_scale(Vector2(30000, 30000), [0.0, 0.0, 100.0, 100.0], 4096), 4096.0 / 30000.0), "nor over the graphics card's limit")
	check(near(BgAlign.store_scale(Vector2(6000, 3000), []), 4096.0 / 6000.0), "a picture not lined up yet is kept at 4096 px at most")
	check(BgAlign.max_texture_size() <= BgAlign.TEX_CAP and BgAlign.max_texture_size() >= 4096, "this machine's texture limit is known (%d)" % BgAlign.max_texture_size())

	print("== the acceptance picture: method 2 within 1 px")
	var pic := test_picture()
	var t_cal := Time.get_ticks_msec()
	# A rough box over 5 x 5 squares: corners 4 to 7 px off.
	var rough := Rect2(249, 171, 343, 356)
	var cal := BgAlign.calibrate(pic, rough, Vector2i(5, 5))
	var cal_ms := Time.get_ticks_msec() - t_cal
	var wp := worst_px(cal, 2100, 1400)
	check(wp <= 1.0, "every printed line within 1 px of its grid line (worst %.2f px, rect %s, %d ms)" % [wp, str(cal), cal_ms])
	check(BgAlign.crop(cal).w == 29 and BgAlign.crop(cal).h == 19, "and crop gives the 29 x 19 squares inside the border")
	var plain := BgAlign.rect_from_box(Vector2(2100, 1400), rough, Vector2i(5, 5))
	check(worst_px(plain, 2100, 1400) > 5.0, "(the box alone would be %.1f px off at the far side)" % worst_px(plain, 2100, 1400))
	var cal2 := BgAlign.calibrate(pic, Rect2(1505, 875, 210, 140), Vector2i(3, 2))
	check(worst_px(cal2, 2100, 1400) <= 1.0, "a 3 x 2 box near the far corner works too (worst %.2f px)" % worst_px(cal2, 2100, 1400))
	var t_det := Time.get_ticks_msec()
	var det := BgAlign.detect(pic)
	var det_ms := Time.get_ticks_msec() - t_det
	check(det.ok and worst_px(det.rect, 2100, 1400) <= 1.0, "Find it for me: the grid found with no help (%s, worst %.2f px, %d ms)" % [str(det.get("sq_px", "")), worst_px(det.get("rect", [0, 0, 1, 1]), 2100, 1400) if det.ok else 99.0, det_ms])
	var gridless := test_picture(false)
	check(not BgAlign.detect(gridless).ok, "a picture with no printed grid: nothing found")
	var pic2 := test_picture(true, 1610, 1150, 46, 0)
	var det2 := BgAlign.detect(pic2)
	check(det2.ok and near(det2.sq_px.x, 46.0, 0.2), "46 px squares and no border found too (%s)" % str(det2.get("sq_px", "")))

	print("== storage by content")
	Session.start_offline("DM", 24, 16)
	Session.auto_monsters = false
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	var key := import_temp(pic, "zz Align Test_30x20.png")
	check(CharacterStore.is_hash_key(key), "a picture's key is a hash of its bytes (%s)" % key)
	var id := CharacterStore.bg_original_of(key)
	check(id != "" and FileAccess.file_exists("%s/%s.png" % [CharacterStore.BG_ORIG_DIR, id]), "the original file is kept")
	check(FileAccess.file_exists("%s/%s.jpg" % [CharacterStore.BG_THUMB_DIR, id]), "with a thumbnail")
	check(CharacterStore.bg_source_name(key) == "zz Align Test_30x20.png" and CharacterStore.bg_source_size(key) == Vector2(2100, 1400), "its name and size are remembered")
	check(CharacterStore.bg_size(key) == Vector2i(2100, 1400), "the working copy's size is read from its header")
	var n_lib := CharacterStore.bg_library().size()
	var key_again := import_temp(pic, "zz Align Test_30x20.png")
	check(key_again == key and CharacterStore.bg_library().size() == n_lib, "importing the same file again reuses it")
	var bytes := CharacterStore.get_bg_bytes(key)
	check(CharacterStore.register_bg(key, bytes) and not CharacterStore.register_bg(key, bytes.slice(0, bytes.size() - 10)), "bytes that don't match their key are refused")

	print("== state, requests and the map")
	req({"type": "dm_background", "key": key})
	check(Session.state.bg == key and not Session.state.has("bg_rect"), "a new picture starts stretched over the map")
	req({"type": "dm_bg_rect", "rect": cal})
	check(rect_near(Session.state.get("bg_rect", []), cal), "dm_bg_rect places it")
	var pr: Rect2 = b.stage.map_view.bg_pixel_rect()
	check(near(pr.position.x, float(cal[0]) * 64.0) and near(pr.size.x, float(cal[2]) * 64.0), "the map draws it there")
	var c := BgAlign.crop(cal)
	req({"type": "dm_bg_rect", "rect": c.rect, "w": c.w, "h": c.h})
	check(Session.state.w == 29 and Session.state.h == 19, "crop resizes the map in the same step (%dx%d)" % [Session.state.w, Session.state.h])
	req({"type": "dm_bg_rect", "rect": c.rect, "final": true})
	check(Session.state.bg == key, "Done: 70 px squares need no new copy")
	req({"type": "dm_grid_style", "style": {"show": true, "color": "#ff0000", "alpha": 0.5}})
	check(Session.state.get("grid_style", {}) == {"show": true, "color": "#ff0000", "alpha": 0.5}, "dm_grid_style sets the grid's look")
	check(b.stage.map_view._grid_color(b.stage.map_view.THEMES.stone, true) == Color(1, 0, 0, 0.5), "and the map draws it that way")
	check(b.grid_color_btn.color == Color(1, 0, 0) and near(b.grid_alpha_sl.value, 0.5) and b.grid_show_chk.button_pressed, "the Map tab's grid controls follow")
	req({"type": "dm_grid_style", "style": {"show": false, "color": "#ff0000", "alpha": 0.5}})
	check(b.stage.map_view._grid_color(b.stage.map_view.THEMES.stone, true).a == 0.0 and not b.grid_show_chk.button_pressed, "the grid can be hidden")
	print("== save, load, scenes, backstage")
	var snap: Dictionary = Session.map_snapshot()
	check(rect_near(snap.get("bg_rect", []), c.rect) and snap.get("grid_style", {}).get("show", true) == false, "the map snapshot carries the rect and the grid style")
	var old := snap.duplicate(true)
	old.erase("bg_rect")
	old.erase("grid_style")
	req({"type": "dm_load_map", "map": old})
	check(not Session.state.has("bg_rect") and not Session.state.has("grid_style"), "a map saved before this: stretched picture, default grid")
	req({"type": "dm_load_map", "map": snap})
	check(rect_near(Session.state.get("bg_rect", []), c.rect) and Session.state.get("grid_style", {}).get("show", true) == false, "loading the map brings both back")
	CharacterStore.delete_campaign(GAME)
	Session.open_campaign(GAME)
	var road := MapGenerator.generate(MapGenerator.defaults_for("forest"))
	road.erase("report")
	road.name = "Road"
	req({"type": "dm_scene_add", "map": road})
	var here: String = Session.active_scene
	var road_id: String = Session.scene_order[1]
	req({"type": "dm_scene_go", "id": road_id})
	check(not Session.state.has("bg_rect") and str(Session.state.get("bg", "")) == "", "another scene: no picture")
	req({"type": "dm_scene_go", "id": here})
	check(Session.state.bg == key and rect_near(Session.state.get("bg_rect", []), c.rect), "back again: the picture where it was lined up")
	req({"type": "dm_save"})
	var book := CharacterStore.load_campaign(GAME)
	check(rect_near(book.scenes[here].map.get("bg_rect", []), c.rect), "the saved game keeps it")
	# Backstage: the DM lines up the road's picture while the party stays here.
	Session.open_backstage(road_id)
	req({"type": "dm_background", "key": key})
	req({"type": "dm_bg_rect", "rect": [1.0, 2.0, 30.0, 20.0]})
	check(rect_near(Session.vstate.get("bg_rect", []), [1.0, 2.0, 30.0, 20.0]), "backstage: the DM's screen shows the road lined up")
	check(rect_near(Session.state.get("bg_rect", []), c.rect), "backstage: the party's map is untouched")
	check(rect_near(Session.scenes[road_id].map.get("bg_rect", []), [1.0, 2.0, 30.0, 20.0]), "backstage: the scene book has it")
	Session.close_backstage()
	req({"type": "dm_scene_go", "id": road_id})
	check(Session.state.bg == key and rect_near(Session.state.get("bg_rect", []), [1.0, 2.0, 30.0, 20.0]), "the party arrives: lined up as the DM left it")
	req({"type": "dm_scene_go", "id": here})
	Session.campaign_name = ""
	CharacterStore.delete_campaign(GAME)

	print("== endless maps move the picture with the ground")
	var s := {"w": 20, "h": 10, "cells": PackedByteArray(), "bg": key, "spawns": [], "items": [], "objects": []}
	s.cells.resize(200)
	MapStream.resize_shift(s, 30, 10, Vector2i(10, 0))
	check(rect_near(s.get("bg_rect", []), [10.0, 0.0, 20.0, 10.0]), "a stretched picture is pinned to its ground, then moved with it (%s)" % str(s.get("bg_rect")))
	MapStream.resize_shift(s, 30, 14, Vector2i(0, 4))
	check(rect_near(s.bg_rect, [10.0, 4.0, 20.0, 10.0]), "and again")
	var s2 := {"w": 20, "h": 10, "cells": PackedByteArray(), "spawns": [], "items": [], "objects": []}
	s2.cells.resize(200)
	MapStream.resize_shift(s2, 30, 10, Vector2i(10, 0))
	check(not s2.has("bg_rect"), "no picture: nothing added")

	print("== resolution follows the alignment; the original is kept")
	var bigpic := Image.create(4000, 2000, false, Image.FORMAT_RGB8)
	bigpic.fill(Color(0.3, 0.4, 0.5))
	bigpic.fill_rect(Rect2i(0, 0, 2000, 1000), Color(0.7, 0.2, 0.2))
	var bkey := import_temp(bigpic, "zz Big Test_10x5.png")
	check(CharacterStore.bg_size(bkey) == Vector2i(4000, 2000), "not lined up yet: kept at full size (under 4096)")
	req({"type": "dm_background", "key": bkey})
	req({"type": "dm_bg_rect", "rect": [0.0, 0.0, 10.0, 5.0], "w": 10, "h": 8})
	check(Session.state.bg == bkey, "lining up alone doesn't re-make it")
	req({"type": "dm_bg_rect", "rect": [0.0, 0.0, 10.0, 5.0], "final": true})
	var k100: String = Session.state.bg
	check(k100 != bkey and CharacterStore.bg_size(k100) == Vector2i(1000, 500), "Done: 400 px squares re-made at 100 px (%s)" % str(CharacterStore.bg_size(k100)))
	check(rect_near(Session.state.bg_rect, [0.0, 0.0, 10.0, 5.0]), "the re-made copy keeps its place")
	check(CharacterStore.bg_original_of(k100) == CharacterStore.bg_original_of(bkey), "both copies come from the one original")
	req({"type": "dm_bg_rect", "rect": [0.0, 0.0, 40.0, 20.0], "final": true})
	check(CharacterStore.bg_size(Session.state.bg) == Vector2i(4000, 2000), "made bigger again from the original, not from the small copy (%s)" % str(CharacterStore.bg_size(Session.state.bg)))
	req({"type": "dm_background", "key": k100})
	check(rect_near(Session.state.get("bg_rect", []), [0.0, 0.0, 40.0, 20.0]), "switching between copies of one picture keeps the placement")
	req({"type": "dm_background", "key": key})
	check(not Session.state.has("bg_rect"), "a different picture starts stretched")

	print("== the Align grid window")
	Session.start_offline("DM", 24, 16)
	Session.auto_monsters = false
	b.queue_free()
	await get_tree().process_frame
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	req({"type": "dm_background", "key": key})
	b._open_bg_align()
	await get_tree().process_frame
	var ap: BgAlignPanel = b.bg_align
	check(ap != null and b.stage.map_view.aligning, "Align grid opens; the map shows the lining-up view")
	check(int(ap.n_spin.value) == 30 and int(ap.m_spin.value) == 20 and ap.name_hint.text != "", "the count is pre-filled from the file name")
	ap._apply_count()
	check(Session.state.w == 30 and Session.state.h == 20 and rect_near(Session.state.bg_rect, [0.0, 0.0, 30.0, 20.0]), "count: map 30 x 20, picture over it exactly")
	check(near(ap.sqw_spin.value, 70.0) and near(ap.offx_spin.value, 0.0), "the fields show 70 px squares from 0")
	ap.offx_spin.value = 35.0
	check(rect_near(Session.state.bg_rect, [-0.5, 0.0, 30.0, 20.0]), "typing an offset moves the picture (%s)" % str(Session.state.bg_rect))
	ap.offy_spin.value = 35.0
	ap._crop()
	check(Session.state.w == 29 and Session.state.h == 19, "crop map to image")
	# Dragging: the picture follows the mouse; a corner scales it about the opposite corner.
	var r0: Array = Session.state.bg_rect.duplicate()
	ap._begin(Vector2(500, 500))
	ap._move(Vector2(564, 532))
	check(rect_near(b.stage.map_view.bg_preview, [float(r0[0]) + 1.0, float(r0[1]) + 0.5, r0[2], r0[3]]), "dragging previews the move")
	ap._end(Vector2(564, 532))
	check(rect_near(Session.state.bg_rect, [float(r0[0]) + 1.0, float(r0[1]) + 0.5, r0[2], r0[3]]), "letting go places it")
	var r2: Array = Session.state.bg_rect.duplicate()
	var corner := Vector2(float(r2[0]) + float(r2[2]), float(r2[1]) + float(r2[3])) * 64.0
	ap._begin(corner)
	var pivot := Vector2(float(r2[0]), float(r2[1]))
	ap._move(pivot * 64.0 + (corner - pivot * 64.0) * 1.1)
	ap._end(pivot * 64.0 + (corner - pivot * 64.0) * 1.1)
	check(rect_near(Session.state.bg_rect, [r2[0], r2[1], float(r2[2]) * 1.1, float(r2[3]) * 1.1], 0.01), "a corner handle scales it, squares kept square")
	var r3: Array = Session.state.bg_rect.duplicate()
	var key_ev := InputEventKey.new()
	key_ev.keycode = KEY_RIGHT
	key_ev.pressed = true
	ap.map_input(key_ev)
	check(near(float(Session.state.bg_rect[0]), float(r3[0]) + 1.0 / (b.stage.cam.zoom.x * 64.0)), "an arrow key nudges it one screen pixel")
	key_ev.shift_pressed = true
	ap.map_input(key_ev)
	check(near(float(Session.state.bg_rect[0]), float(r3[0]) + 1.0 / (b.stage.cam.zoom.x * 64.0) + 0.1), "Shift+arrow: 0.1 square")
	check(ap.wants_arrows(), "the camera leaves the arrow keys alone meanwhile")
	# The box: drawn roughly on the map over 5 x 5 printed squares, then applied.
	req({"type": "dm_bg_rect", "rect": [0.0, 0.0, 30.0, 20.0]})
	await get_tree().process_frame
	ap._set_box_mode(true)
	var to_map := func(img_px: Vector2) -> Vector2: return img_px / Vector2(2100, 1400) * Vector2(30, 20) * 64.0
	ap._begin(to_map.call(Vector2(250, 170)))
	ap._move(to_map.call(Vector2(590, 532)))
	ap._end(to_map.call(Vector2(590, 532)))
	check(not ap.box_apply.disabled and not ap.box_mode, "a box was drawn")
	ap.a_spin.value = 5
	ap.b_spin.value = 5
	ap._apply_box()
	var wp2 := worst_px(Session.state.bg_rect, 2100, 1400)
	check(wp2 <= 1.0, "apply the box: lined up within 1 px across the map (worst %.2f px)" % wp2)
	ap._find_grid()
	await get_tree().create_timer(0.1).timeout
	for i in 100:
		if ap.find_lbl.text != "Looking…":
			break
		await get_tree().process_frame
	check(worst_px(Session.state.bg_rect, 2100, 1400) <= 1.0 and ap.find_lbl.text.begins_with("Found"), "Find it for me from the window (%s)" % ap.find_lbl.text)
	ap._reset()
	check(not Session.state.has("bg_rect"), "Reset: stretched again")
	ap._apply_count()
	ap.close()
	await get_tree().process_frame
	check(not b._align_open() and not b.stage.map_view.aligning, "Done closes the window and the map's lining-up view")
	print("== the library")
	b._open_bg_library()
	await get_tree().process_frame
	var lib: BgLibraryPanel = b.bg_library
	check(lib.grid.get_child_count() == CharacterStore.bg_library().size() and lib.grid.get_child_count() >= 2, "every imported picture has a tile")
	var big_id := CharacterStore.bg_original_of(bkey)
	lib._use(big_id)
	check(CharacterStore.bg_original_of(Session.state.bg) == big_id, "Use on this map")
	lib._delete(big_id)
	check(lib._confirm_id == big_id and FileAccess.file_exists("%s/%s.png" % [CharacterStore.BG_ORIG_DIR, big_id]), "Delete asks first")
	lib._delete(big_id)
	check(not FileAccess.file_exists("%s/%s.png" % [CharacterStore.BG_ORIG_DIR, big_id]) and not CharacterStore.has_bg(k100) \
		and str(Session.state.get("bg", "")) == "", "then deletes the original and every copy, and takes it off the map")
	made_ids.erase(big_id)
	lib.close()

	print("== Universal VTT import")
	var vimg := Image.create(500, 400, false, Image.FORMAT_RGB8)
	vimg.fill(Color(0.2, 0.2, 0.25))
	vimg.fill_rect(Rect2i(100, 100, 250, 200), Color(0.6, 0.55, 0.45))
	var room := [{"x": 2, "y": 2}, {"x": 4, "y": 2}]
	var room2 := [{"x": 5, "y": 2}, {"x": 7, "y": 2}, {"x": 7, "y": 6}, {"x": 2, "y": 6}, {"x": 2, "y": 2}]
	var pillar := [{"x": 5.5, "y": 4.1}, {"x": 5.5, "y": 4.9}]
	var vtt := {"format": 0.3, "resolution": {"map_origin": {"x": 0, "y": 0}, "map_size": {"x": 10, "y": 8}, "pixels_per_grid": 50},
		"line_of_sight": [room, room2], "objects_line_of_sight": [pillar],
		"portals": [{"position": {"x": 4.5, "y": 2}, "bounds": [{"x": 4, "y": 2}, {"x": 5, "y": 2}], "closed": true}],
		"lights": [{"position": {"x": 3.5, "y": 4.5}, "range": 6, "intensity": 1, "color": "ffeccd8b"}, {"position": {"x": 1.6, "y": 3.5}, "range": 2}],
		"image": Marshalls.raw_to_base64(vimg.save_png_to_buffer())}
	var vp := OS.get_temp_dir().path_join("zz_vtt_test.dd2vtt")
	var vf := FileAccess.open(vp, FileAccess.WRITE)
	vf.store_string(JSON.stringify(vtt))
	vf.close()
	var parsed := VttImport.parse(JSON.stringify(vtt))
	check(parsed.ok and parsed.w == 10 and parsed.h == 8 and parsed.ppg == 50 and parsed.walls == 3 and parsed.doors == 1, "the file reads: 10 x 8 squares, 50 px, 3 walls, 1 door")
	var cells: PackedByteArray = parsed.cells
	var at := func(x: int, y: int) -> int: return cells[y * 10 + x]
	var inside_floor := true
	for y in range(2, 6):
		for x in range(2, 7):
			if at.call(x, y) == EngineBase.WALL and not (x == 5 and y == 4):
				inside_floor = false
	check(inside_floor, "the room inside its walls stays floor (5 x 4)")
	check(at.call(2, 1) == EngineBase.WALL and at.call(6, 1) == EngineBase.WALL and at.call(1, 3) == EngineBase.WALL and at.call(7, 3) == EngineBase.WALL \
		and at.call(3, 6) == EngineBase.WALL, "walls on the edges become the squares outside the room")
	check(at.call(4, 1) == EngineBase.FLOOR and at.call(4, 2) == EngineBase.FLOOR, "the door is an opening")
	check(parsed.door_spots.size() == 1 and parsed.door_spots[0].x == 4 and parsed.door_spots[0].y == 1 and not parsed.door_spots[0].open, "the portal becomes a closed door on the wall line's square (4, 1)")
	check(VttImport.to_map(parsed, "k", "x").objects.filter(func(o): return o.k == "door").size() == 1, "the map carries it as a door object")
	check(at.call(5, 4) == EngineBase.WALL, "a pillar across the middle of a square walls that square")
	check(at.call(0, 0) == EngineBase.FLOOR and at.call(9, 7) == EngineBase.FLOOR, "open ground away from the walls stays floor")
	check(not VttImport.parse("nonsense").ok and not VttImport.parse("{}").ok, "a broken file is refused")
	b._import_vtt(vp)
	check(Session.state.w == 10 and Session.state.h == 8 and rect_near(Session.state.get("bg_rect", []), [0.0, 0.0, 10.0, 8.0]) \
		and Session.state.get("bg_top", false) and Session.engine.cell(Vector2i(2, 1)) == EngineBase.WALL, "importing it: a new map, picture lined up on top, walls painted")
	check(not MapObjects.door_at(Session.state, Vector2i(4, 1)).is_empty() and Session.engine.cell(Vector2i(4, 1)) == EngineBase.WALL, "the imported map has the door, closed")
	# Lights in the file: lamp objects that are part of the picture.
	check(int(parsed.lights) == 2, "the file's two lights are read")
	var lamps: Array = VttImport.to_map(parsed, "k", "x").objects.filter(func(o): return o.k == "lamp")
	check(lamps.size() == 2 and lamps.all(func(o): return o.get("on_picture", false)), "they become lamps marked part of the picture")
	check(lamps.any(func(o): return int(o.x) == 3 and int(o.y) == 4 and int(o.bright) == 15 and int(o.dim) == 15), "a 6-square light: bright 15 ft, dim 15 ft more, on its square (3, 4)")
	check(lamps.any(func(o): return int(o.x) == 2 and int(o.y) == 3 and int(o.bright) == 5 and int(o.dim) == 5), "a light inside a wall moves to the nearest open square (2, 3)")
	var lamp_objs: Array = MapObjects.list(Session.state).filter(func(o): return MapObjects.is_lamp(o))
	check(lamp_objs.size() == 2, "the imported map has both lamps")
	Session.request({"type": "dm_light", "light": "dark"})
	check(Lighting.level_at(Session.engine, Vector2i(3, 4)) == Lighting.BRIGHT and Lighting.level_at(Session.engine, Vector2i(5, 4)) == Lighting.BRIGHT \
		and Lighting.level_at(Session.engine, Vector2i(8, 4)) == Lighting.DARK, "in the dark, the lamps light the room but not through its wall")
	check(MapObjects.as_props(Session.state.objects, false, Session.state).filter(func(p): return str(p.k).begins_with("lamp")).is_empty(), "players see no lamp drawn over the picture")
	check(MapObjects.as_props(Session.state.objects, true, Session.state).filter(func(p): return str(p.k) == "lamp" and p.get("hidden", false)).size() == 2, "the DM sees faint markers")
	Session.request({"type": "dm_lamp", "at": Vector2i(3, 4), "params": {"out": true}})
	check(Lighting.level_at(Session.engine, Vector2i(5, 4)) == Lighting.DARK, "the DM puts a lamp out: dark beyond the small one's reach")
	Session.request({"type": "dm_lamp", "at": Vector2i(3, 4), "params": {"out": false, "bright": 33, "dim": 999, "on_picture": false}})
	var lmp: Dictionary = MapObjects.at(Session.state, Vector2i(3, 4))[0]
	check(not lmp.get("out", true) and int(lmp.bright) == 30 and int(lmp.dim) == MapObjects.LAMP_MAX_FT and not lmp.on_picture, "lit again, reach rounded to 5 ft and capped (%d / %d)" % [int(lmp.bright), int(lmp.dim)])
	check(MapObjects.as_props(Session.state.objects, false, Session.state).any(func(p): return str(p.k) == "lamp"), "no longer part of the picture: players see the lamp")
	var saved: Array = MapObjects.to_map(Session.state.objects)
	var eng2 := CombatEngine.new(EngineBase.new_state(10, 8))
	MapObjects.load_into(eng2, saved)
	check(MapObjects.list(eng2.s).filter(func(o): return MapObjects.is_lamp(o) and o.get("on_picture", false) and int(o.bright) == 5).size() == 1, "lamps are kept in the map file")
	Session.request({"type": "dm_light", "light": "bright"})
	var vid := CharacterStore.bg_original_of(Session.state.bg)
	if vid != "":
		made_ids.append(vid)
	check(CharacterStore.bg_size(Session.state.bg) == Vector2i(500, 400), "its picture is kept at 50 px a square (not enlarged)")
	vtt.resolution.map_size = {"x": 150, "y": 20}
	var huge := VttImport.parse(JSON.stringify(vtt))
	check(huge.w == BgAlign.MAX_MAP_W and huge.size.x == 150.0 and VttImport.to_map(huge, "k", "x").bg_rect[2] == 150.0, "a map wider than the limit is cut, its picture still lined up")
	DirAccess.remove_absolute(vp)

	print("== 120 x 120 maps")
	req({"type": "dm_resize", "w": 130, "h": 125})
	check(Session.state.w == 120 and Session.state.h == 120, "the map limit is 120 x 120")
	check(MapGenerator.generate(MapGenerator.defaults_for("dungeon").merged({"w": 120, "h": 120, "seed": 3, "include_monsters": false}, true)).w == 120, "the generator makes 120-wide maps")
	var hero: Dictionary = CharacterStore.premades()[0].duplicate(true)
	req({"type": "dm_place_character", "ch": hero})
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var walls: Array = []
	for i in 2500:
		walls.append(Vector2i(rng.randi_range(0, 119), rng.randi_range(0, 119)))
	req({"type": "dm_cells", "cells": walls, "value": EngineBase.WALL})
	for i in 24:
		req({"type": "dm_object", "k": "torch", "at": Vector2i(5 + (i % 6) * 20, 5 + (i / 6) * 28)})
	req({"type": "dm_fog", "mode": "hard", "shared": true, "range": 0})
	req({"type": "dm_light", "light": "bright"})
	var pc: Dictionary = Session.engine.all_combatants().filter(func(cc): return cc.kind == "pc")[0]
	var t_f := Time.get_ticks_usec()
	for i in 10:
		Fog.vision(Session.engine, pc, Vector2i(60, 60))
	var fog_ms := (Time.get_ticks_usec() - t_f) / 10000.0
	check(Lighting.sources(Session.engine).size() >= 20, "(profiling with %d lights)" % Lighting.sources(Session.engine).size())
	var t_l := Time.get_ticks_usec()
	for i in 10:
		Lighting.maps(Session.engine)
	var light_ms := (Time.get_ticks_usec() - t_l) / 10000.0
	var t_u := Time.get_ticks_usec()
	for i in 5:
		b._on_state([])
	var ui_ms := (Time.get_ticks_usec() - t_u) / 5000.0
	print("   120x120: fog %.1f ms, light %.1f ms, screen update %.1f ms" % [fog_ms, light_ms, ui_ms])
	check(fog_ms < 750 and light_ms < 750 and ui_ms < 1800, "fog, light and the screen keep up on a 120 x 120 map")

	# Leave nothing behind in the user's background folder.
	for mid in made_ids:
		CharacterStore.delete_bg(mid)
	print("bg_align_test: %d passed, %d failed (%d ms)" % [passes, fails, Time.get_ticks_msec() - t0])
	get_tree().quit(1 if fails > 0 else 0)
