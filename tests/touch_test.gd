extends Node
## Headless: the battle map's touch gestures (phones / tablets), and the phone layout (polish chat 6): ✓ Move here,
## the enemy card, the object menu, and the HUD at three screen sizes (desktop, phone landscape, phone portrait). Events go through the real viewport (push_input),
## so a finger on the HUD is taken by the GUI just as on a device.
## Run: --headless --path . res://tests/touch_test.tscn

var fails := 0
var b: Node

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	Session.start_offline("Tester", 30, 20)
	var ch: Dictionary = CharacterStore.premades()[0].duplicate(true)
	var no_q := {}
	for fid in EngineBase.FIX_NAMES:
		no_q[fid] = true
	ch["auto_fix"] = no_q
	Session.add_character(ch, 1, Vector2i(10, 10))
	Session.add_monster("goblin", Vector2i(26, 17))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	var pc: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = pc.id
	b.selected_cid = pc.id
	b._refresh_ui()
	await _frames(2)
	b.stage.cam.position = Vector2(10.5, 10.5) * b.stage.CELL
	b.stage.cam.zoom = Vector2.ONE
	await _frames(2)

	# == pan: one finger drags the map; nobody moves.
	var start := _screen_of(Vector2i(12, 10))
	var cam0: Vector2 = b.stage.cam.position
	_touch(0, start, true)
	check(b.touches.size() == 1, "a finger on the map reaches the map")
	for i in 10:
		_drag(0, start + Vector2(-10 * (i + 1), 0), Vector2(-10, 0))
	_touch(0, start + Vector2(-100, 0), false)
	await _frames(2)
	check(absf(b.stage.cam.position.x - (cam0.x + 100.0)) < 1.0, "dragging 100 px left pans the camera 100 px (%.1f)" % (b.stage.cam.position.x - cam0.x))
	check(Session.engine.C(pc.id).pos == Vector2i(10, 10), "a drag doesn't move the character")
	check(b.touches.is_empty(), "lifted finger forgotten")

	# == small wobble still counts as a tap (out of combat: walks straight there).
	b.stage.cam.position = Vector2(10.5, 10.5) * b.stage.CELL
	await _frames(2)
	var dest := Vector2i(12, 10)
	var p := _screen_of(dest)
	_touch(0, p, true)
	_drag(0, p + Vector2(4, 3), Vector2(4, 3))
	_touch(0, p + Vector2(4, 3), false)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == dest, "a tap (with a little wobble) walks there out of combat (at %s)" % str(Session.engine.C(pc.id).pos))

	# == pinch: two fingers spread apart zoom in around the point between them.
	b.stage.cam.zoom = Vector2.ONE * 0.6
	await _frames(2)
	var mid := _screen_of(Vector2i(13, 11))
	var world_mid: Vector2 = b.stage.screen_to_world(mid)
	var z0: float = b.stage.cam.zoom.x
	_touch(0, mid + Vector2(-40, 0), true)
	_touch(1, mid + Vector2(40, 0), true)
	for i in 8:
		var d := 40.0 + 10.0 * (i + 1)
		_drag(0, mid + Vector2(-d, 0), Vector2(-10, 0))
		_drag(1, mid + Vector2(d, 0), Vector2(10, 0))
	_touch(0, mid + Vector2(-120, 0), false)
	_touch(1, mid + Vector2(120, 0), false)
	await _frames(2)
	check(absf(b.stage.cam.zoom.x - z0 * 3.0) < 0.01, "spreading two fingers 80 -> 240 px zooms in (%.2f -> %.2f)" % [z0, b.stage.cam.zoom.x])
	check(b.stage.screen_to_world(mid).distance_to(world_mid) < 2.0, "the point between the fingers stays put (%s vs %s)" % [b.stage.screen_to_world(mid), world_mid])
	check(Session.engine.C(pc.id).pos == dest, "a pinch never taps")

	# == a fight: moving takes two taps on the same square.
	b.stage.cam.zoom = Vector2.ONE
	b.stage.cam.position = Vector2(12.5, 10.5) * b.stage.CELL
	Session.request({"type": "dm_start_combat"})
	for i in 10:
		var cur = Session.engine.current()
		if cur.kind == "pc":
			break
		Session.request({"type": "ai_turn", "cid": cur.id})
	await _frames(2)
	b.control_cid = pc.id
	check(Session.engine.is_turn_of(Session.engine.C(pc.id)), "the character's turn")
	var from: Vector2i = Session.engine.C(pc.id).pos
	var to := from + Vector2i(0, 2)
	_tap(_screen_of(to))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == from, "first tap in a fight only previews the move")
	check(b.stage.marks.hover == to and not b.stage.marks.path_cells.is_empty(), "…and shows the path")
	_tap(_screen_of(to))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "second tap on the same square moves (at %s)" % str(Session.engine.C(pc.id).pos))

	# == long press: puts an action back (right-click with a mouse).
	b.mode = "aim_light"
	b._set_mode("aim_light")
	var hp := _screen_of(to + Vector2i(2, 0))
	_touch(0, hp, true)
	b.touch_start_ms -= b.TOUCH_HOLD_MS + 50
	await _frames(2)
	check(b.mode == "", "a long press cancels the action")
	_touch(0, hp, false)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "lifting after a long press doesn't tap")

	# == the HUD keeps its fingers: a tap on a button never reaches the map.
	var btn: Control = b.cancel_btn
	b._set_mode("aim_light")
	await _frames(2)
	var bp: Vector2 = btn.get_global_rect().get_center()
	_touch(0, bp, true)
	check(b.touches.is_empty(), "a finger on a HUD button isn't a map touch")
	_touch(0, bp, false)
	await _frames(2)
	b._cancel_mode()

	# == pretend-mouse clicks from a finger are ignored by the map (they would move on touch-down).
	var cell2 := to + Vector2i(1, 0)
	var mb := InputEventMouseButton.new()
	mb.device = InputEvent.DEVICE_ID_EMULATION
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = _win(_screen_of(cell2))
	mb.global_position = mb.position
	get_viewport().push_input(mb)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "an emulated mouse click doesn't move anyone")

	# == polish chat 6: ✓ Move here at the end of a previewed path (no second tap needed).
	var to2 := to + Vector2i(-1, 0)
	_tap(_screen_of(to2))
	await _frames(2)
	check(b.move_ok_btn.visible and b.move_ok_btn.text.contains("Move here"), "first tap shows ✓ Move here")
	check(Session.engine.C(pc.id).pos == to, "…without moving yet")
	var mo: Rect2 = b.move_ok_btn.get_global_rect()
	var cell_sp: Vector2 = _screen_of(to2)
	check(mo.position.y + mo.size.y <= cell_sp.y and absf(mo.get_center().x - cell_sp.x) < 4.0, "…just above the square (%s, square at %s)" % [_r(mo), cell_sp])
	b.stage.cam.position += Vector2(64, 0)
	await _frames(2)
	check(absf(b.move_ok_btn.get_global_rect().get_center().x - _screen_of(to2).x) < 4.0, "…and it follows the map when it pans")
	b.move_ok_btn.pressed.emit()
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to2, "pressing it moves (at %s)" % str(Session.engine.C(pc.id).pos))
	check(not b.move_ok_btn.visible, "…and it goes away")
	_tap(_screen_of(to2 + Vector2i(0, 1)))
	await _frames(2)
	b._user_cancel()
	b._refresh_ui()
	await _frames(1)
	check(not b.move_ok_btn.visible or b.touch_armed.x >= 0, "the button only shows while a move is armed")

	# == the enemy card: a tap on an enemy shows who it is, the odds and an Attack button.
	var gob: Dictionary = Session.state.combatants.values().filter(func(x): return x.kind != "pc")[0]
	Session.request({"type": "move", "cid": gob.id, "to": to2 + Vector2i(3, 0), "free": true})
	b._refresh_ui()
	await _frames(2)
	var gpos: Vector2i = Session.engine.C(gob.id).pos
	_tap(_screen_of(gpos))
	await _frames(2)
	check(b.enemy_card != null and b.enemy_card.visible, "tapping an enemy opens its card")
	if b.enemy_card != null:
		var atk_btn: Button = b.enemy_card.find_child("CardAttack", true, false)
		var texts := ""
		for r in b.enemy_card.find_children("*", "RichTextLabel", true, false):
			texts += r.get_parsed_text() + "\n"
		check(texts.contains(str(gob.name)) and texts.contains("Hit chance"), "…with its name and the hit chance (%s)" % texts.replace("\n", " | "))
		check(atk_btn != null and not atk_btn.disabled, "…and an Attack button (%s)" % (atk_btn.text if atk_btn else "none"))
		check(Rect2(Vector2.ZERO, b.ui.get_viewport_rect().size).encloses(b.enemy_card.get_global_rect()), "…kept on screen")
		check(b.card_attacks(Session.engine.C(pc.id), Session.engine.C(gob.id)).size() >= 2, "…with Other ▾ for its other attacks and spells")
		var acted0: int = int(Session.engine.C(pc.id).turn.get("action", 0))
		atk_btn.pressed.emit()
		await _frames(3)
		check(acted0 > 0 and int(Session.engine.C(pc.id).turn.get("action", 0)) == 0, "Attack spends the action on that enemy")
		check(b.enemy_card == null and b.mode == "", "…and the card closes")
	# A tap on empty ground closes a card.
	_tap(_screen_of(gpos))
	await _frames(2)
	var had_card: bool = b.enemy_card != null
	_tap(_screen_of(to2 + Vector2i(-3, -3)))
	await _frames(2)
	check(b.enemy_card == null, "a tap elsewhere closes the card (it was %s)" % ("open" if had_card else "not open: no action left"))

	# == the object menu (long press on a chest): every verb in a list by the finger.
	Session.request({"type": "dm_object", "k": "chest", "at": to2 + Vector2i(0, -1), "locked": false, "dc": 15, "spot": 15, "trap": "pit"})
	b._refresh_ui()
	await _frames(2)
	var chp := _screen_of(to2 + Vector2i(0, -1))
	_touch(0, chp, true)
	b.touch_start_ms -= b.TOUCH_HOLD_MS + 50
	await _frames(2)
	_touch(0, chp, false)
	var vm: Node = b.ui.get_node_or_null("VerbMenu")
	check(vm is PopupMenu and (vm as PopupMenu).item_count >= 3, "a long press on a chest lists its verbs (%d items)" % (vm.item_count if vm is PopupMenu else 0))
	if vm is PopupMenu:
		var items: PackedStringArray = []
		for i in vm.item_count:
			items.append(vm.get_item_text(i))
		check(" ".join(items).contains("Open") and " ".join(items).contains("Inspect"), "…Open and Inspect among them (%s)" % ", ".join(items))
		vm.hide()
		vm.queue_free()
	await _frames(2)

	# == the HUD at three screen sizes (the window draws bigger on a phone: content_scale_factor).
	var root: Window = get_tree().root
	var sizes := [["desktop 1600x900", Vector2i(1600, 900), 1.0, false],
		["phone landscape 2400x1080 at 180%", Vector2i(2000, 900), 1.8, true],
		["phone portrait 1080x2400 at 180%", Vector2i(1600, 3555), 1.8, true]]
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	for sz in sizes:
		root.content_scale_size = sz[1]
		UIKit.scale_override = sz[2]
		UIKit.apply_ui_scale(root)
		await _frames(3)
		b._layout_hud()
		await _frames(3)
		var vp: Vector2 = b.ui.get_viewport_rect().size
		var tag: String = "%s (%dx%d)" % [sz[0], int(vp.x), int(vp.y)]
		check(b.compact == sz[3], "%s: %s layout" % [tag, "phone" if sz[3] else "desktop"])
		await _check_hud(tag, vp)
		if not sz[3]:
			check(b.world_btn.get_parent() == b.top_row and b.end_btn.get_parent() == b.econ_col and b.card_box.get_parent() == b.bar_row, "%s: buttons and card back in their desktop places" % tag)
			check(b.right_panel.get_global_rect().position.x > vp.x - b.RIGHT_W - 10, "%s: details column on the right" % tag)
			continue
		# Phone: the top bar keeps Map and End Turn; the rest sits in the ☰ menu.
		check(b.world_btn.get_parent() == b.phone_row and b.end_btn.get_parent() == b.phone_row and b.view_menu.get_parent() == b.phone_row, "%s: 🌍 Map, End Turn and ☰ in the top bar" % tag)
		check(not b.top_btns.visible and not b.title_box.visible, "%s: the rest of the top bar folded away" % tag)
		b._fill_view_menu(b.view_menu.get_popup())
		var pm: PopupMenu = b.view_menu.get_popup()
		var labels: PackedStringArray = []
		for i in pm.item_count:
			labels.append(pm.get_item_text(i))
		var lj := " / ".join(labels)
		check(lj.contains("Leave") and lj.contains("Quests") and lj.contains("Mute sound") and not lj.contains("Details panel"), "%s: ☰ lists Leave, Quests, sound (%s)" % [tag, lj.substr(0, 120)])
		# One row of big buttons, plus More.
		var hb: Array = b._hot_buttons()
		check(hb.size() >= 3 and hb.all(func(x): return x.size.y >= b.PHONE_BTN_H - 1), "%s: one row of %d big buttons" % [tag, hb.size()])
		check(b.hot_row_scroll.size.y <= b.PHONE_BTN_H + 30 and b.bottom_bar.size.y <= b.PHONE_BTN_H + 40, "%s: the bar is one row tall (%d px)" % [tag, int(b.bottom_bar.size.y)])
		var more: Button = b.phone_more_box.get_node_or_null("PhoneMore")
		check(more != null, "%s: a More button" % tag)
		if more != null:
			more.pressed.emit()
			await _frames(3)
			b._layout_hud()
			await _frames(2)
			var dr: Rect2 = b.more_drawer.get_global_rect()
			check(b.more_drawer.visible and b.more_flow.get_child_count() > hb.size(), "%s: More opens the drawer with every action (%d)" % [tag, b.more_flow.get_child_count()])
			check(dr.end.y <= b.bottom_bar.get_global_rect().position.y + 1 and Rect2(Vector2.ZERO, vp).encloses(dr), "%s: the drawer sits above the bar, on screen %s" % [tag, _r(dr)])
			var tabs: Array = b.drawer_tabs.get_children().filter(func(x): return x.visible)
			tabs[2].pressed.emit()
			await _frames(2)
			check(b.hot_cat == "spell", "%s: the drawer's Spells tab" % tag)
			b.hot_cat = "all"
			var close: Button = b.phone_more_box.get_node_or_null("PhoneMore")
			close.pressed.emit()
			await _frames(2)
			check(not b.more_drawer.visible, "%s: ✕ closes the drawer" % tag)
		# The pull-up sheet: a handle above the bar; up, it shows the card, details, log and chat.
		var rp: Rect2 = b.right_panel.get_global_rect()
		var bb: Rect2 = b.bottom_bar.get_global_rect()
		check(b.sheet_handle.visible and not b.sheet_body.visible and rp.size.y <= b.SHEET_HANDLE_H + 12, "%s: the sheet starts down, just its handle (%d px)" % [tag, int(rp.size.y)])
		check(rp.end.y <= bb.position.y + 1 and rp.size.x > vp.x - 30, "%s: the handle spans the screen above the bar" % tag)
		check(b.sheet_handle.text.contains("HP"), "%s: the handle shows who and their HP (%s)" % [tag, b.sheet_handle.text])
		var map_h: float = b._map_bottom() - b.top_bar.size.y
		check(map_h >= vp.y * 0.5, "%s: the map keeps %d of %d px of height" % [tag, int(map_h), int(vp.y)])
		b.sheet_handle.pressed.emit()
		await _frames(3)
		rp = b.right_panel.get_global_rect()
		check(b.sheet_open and b.sheet_body.visible and b.card_box.get_parent() == b.sheet_top and b.sheet_top.visible, "%s: up, the sheet holds the card, details and log" % tag)
		check(rp.position.y >= b.top_bar.size.y - 1 and rp.end.y <= bb.position.y + 1, "%s: the open sheet fits between the bars %s" % [tag, _r(rp)])
		check(b.right_panel.get_combined_minimum_size().y <= rp.size.y + 1, "%s: its contents fit (need %d px)" % [tag, int(b.right_panel.get_combined_minimum_size().y)])
		await _check_hud(tag + " sheet up", vp)
		b.sheet_handle.pressed.emit()
		await _frames(2)
		check(not b.sheet_open and not b.sheet_body.visible, "%s: the handle pulls it down again" % tag)
		# Notes from the game show over the map (the log is folded away).
		b._flash("A test note")
		check(b.flash_lbl.visible and b.flash_lbl.text == "A test note", "%s: log notes flash over the map" % tag)
		# The enemy card sits above the sheet, centred.
		b._refresh_ui()
		var g2: Dictionary = Session.engine.C(gob.id)
		b._open_enemy_card(g2)
		await _frames(2)
		if b.enemy_card != null:
			var ec: Rect2 = b.enemy_card.get_global_rect()
			check(ec.end.y <= b._map_bottom() + 1 and ec.position.y >= b.top_bar.size.y and ec.size.x <= vp.x, "%s: the enemy card sits over the map %s" % [tag, _r(ec)])
			b._close_enemy_card()
	# == armory chat 19: the World Painter at the same sizes (dials in a fold-out sheet, pinch to zoom).
	b.visible = false
	b.ui.visible = false
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	for sz in sizes:
		root.content_scale_size = sz[1]
		UIKit.scale_override = sz[2]
		UIKit.apply_ui_scale(root)
		var wp := WorldPainter.new()
		root.add_child(wp)
		wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await _frames(4)
		var vp2: Vector2 = wp.get_viewport_rect().size
		var tag2: String = "painter %s (%dx%d)" % [sz[0], int(vp2.x), int(vp2.y)]
		check(wp.compact == sz[3], "%s: %s layout" % [tag2, "phone" if sz[3] else "desktop"])
		var off := []
		for bt in wp.find_child("TopBar", true, false).get_children():
			if bt is Control and bt.visible:
				var r: Rect2 = bt.get_global_rect()
				if r.position.x < -1 or r.end.x > vp2.x + 1 or r.end.y > vp2.y:
					off.append(str(bt.name))
		check(off.is_empty(), "%s: every top-bar button on screen %s" % [tag2, str(off)])
		var mr: Rect2 = wp.map.get_global_rect()
		check(mr.size.x > vp2.x * 0.5 and mr.size.y > vp2.y * 0.3 and mr.end.x <= vp2.x + 1, "%s: the map fills the screen %s" % [tag2, _r(mr)])
		if sz[3]:
			check(not wp.side.visible, "%s: dials folded away" % tag2)
			wp._show_side(true)
			await _frames(2)
			var sr: Rect2 = wp.side.get_global_rect()
			check(wp.side.visible and sr.position.x >= 0 and sr.end.x <= vp2.x + 1 and sr.end.y <= vp2.y + 1, "%s: ☰ Dials folds out the sheet on screen %s" % [tag2, _r(sr)])
			wp._show_side(false)
			# Two fingers spread apart: zoom in.
			var s0: float = wp.spp
			var pmid: Vector2 = wp.map.size * 0.5
			var ev := func(e: InputEvent): wp._map_input(e)
			for i in 2:
				var te := InputEventScreenTouch.new()
				te.index = i
				te.pressed = true
				te.position = pmid + Vector2(-40 if i == 0 else 40, 0)
				ev.call(te)
			for k in 4:
				var de := InputEventScreenDrag.new()
				de.index = 1
				de.position = pmid + Vector2(40 + 30 * (k + 1), 0)
				de.relative = Vector2(30, 0)
				ev.call(de)
			check(wp.spp < s0 * 0.8, "%s: pinch out zooms in (%.0f → %.0f squares a pixel)" % [tag2, s0, wp.spp])
			for i in 2:
				var tu := InputEventScreenTouch.new()
				tu.index = i
				tu.pressed = false
				ev.call(tu)
			# Armory chat 20: with a brush picked, one finger paints a stroke (and a lift ends it).
			wp.set_tool("raise")
			var c0: Vector2 = wp.centre
			var t1 := InputEventScreenTouch.new()
			t1.index = 0
			t1.pressed = true
			t1.position = pmid
			ev.call(t1)
			for k in 3:
				var d1 := InputEventScreenDrag.new()
				d1.index = 0
				d1.position = pmid + Vector2(20 * (k + 1), 0)
				d1.relative = Vector2(20, 0)
				ev.call(d1)
			var t2 := InputEventScreenTouch.new()
			t2.index = 0
			t2.pressed = false
			t2.position = pmid + Vector2(60, 0)
			ev.call(t2)
			check(LandPaint.has_paint(wp.spec) and wp.history.done.size() == 1 and wp.centre == c0, "%s: one finger paints a stroke with the Raise brush, the map stays put" % tag2)
			wp.undo_paint()
			wp.set_tool("")
		wp.queue_free()
		await _frames(2)
	# == armory chat 24: the painter in play (✓ Apply, 📤 Share) and the Squares tools at the same sizes.
	for sz in sizes:
		root.content_scale_size = sz[1]
		UIKit.scale_override = sz[2]
		UIKit.apply_ui_scale(root)
		var lp := WorldPainter.new()
		lp.pick_mode = true
		lp.live = true
		lp.pending_world = {"name": "", "seed": 7, "spec": WorldSpec.make("endless")}
		root.add_child(lp)
		lp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await _frames(4)
		var vp3: Vector2 = lp.get_viewport_rect().size
		var tag3: String = "live painter %s (%dx%d)" % [sz[0], int(vp3.x), int(vp3.y)]
		var off3 := []
		for bt in lp.find_child("TopBar", true, false).get_children():
			if bt is Control and bt.visible:
				var r3: Rect2 = bt.get_global_rect()
				if r3.position.x < -1 or r3.end.x > vp3.x + 1 or r3.end.y > vp3.y:
					off3.append(str(bt.name))
		check(off3.is_empty() and lp.find_child("UseButton", true, false) != null and lp.find_child("ShareButton", true, false) != null, "%s: ✓ Apply and 📤 Share on screen %s" % [tag3, str(off3)])
		if sz[3]:
			lp._show_side(true)
			await _frames(2)
		var tools := lp.find_child("SquareTools", true, false) as Control
		var sheet: Rect2 = lp.side.get_global_rect()
		check(tools != null and tools.get_global_rect().end.x <= sheet.end.x + 1 and tools.get_global_rect().position.x >= sheet.position.x - 1, "%s: the Squares tools fit the dials sheet" % tag3)
		lp.sq.zoom_in()
		lp.set_tool("sq:object")
		await _frames(3)
		var opt: Control = lp.sq.box
		var orect: Rect2 = opt.get_global_rect()
		check(lp.sq.active() and orect.end.x <= sheet.end.x + 1, "%s: zoomed to squares, the tool's options fit %s" % [tag3, _r(orect)])
		lp.queue_free()
		await _frames(2)
	layer.queue_free()
	b.visible = true
	b.ui.visible = true
	root.content_scale_size = Vector2i(1600, 900)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	UIKit.scale_override = 0.0
	UIKit.apply_ui_scale(root)
	await _frames(3)
	b._layout_hud()
	await _frames(2)
	check(not b.compact, "back on a desktop window: desktop layout")

	print("TOUCH TEST DONE, failures: %d" % fails)
	get_tree().quit()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _screen_of(cell: Vector2i) -> Vector2:
	return b.get_canvas_transform() * ((Vector2(cell) + Vector2(0.5, 0.5)) * b.stage.CELL)

func _touch(idx: int, pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = _win(pos)
	e.pressed = down
	get_viewport().push_input(e)

func _drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = _win(pos)
	e.relative = get_viewport().get_final_transform().basis_xform(rel)
	get_viewport().push_input(e)

func _tap(pos: Vector2) -> void:
	_touch(0, pos, true)
	_touch(0, pos, false)

## Viewport (1600-wide) coordinates -> window coordinates, which push_input expects (headless windows are tiny).
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p

func _r(r: Rect2) -> String:
	return "(%d,%d %dx%d)" % [r.position.x, r.position.y, r.size.x, r.size.y]

## Every visible HUD panel and button stays on the screen, and the bars don't overlap.
func _check_hud(tag: String, vp: Vector2) -> void:
	var screen := Rect2(Vector2.ZERO, vp).grow(1.0)
	var off: PackedStringArray = []
	for p in [b.top_bar, b.bottom_bar, b.right_panel]:
		if p.visible and not screen.encloses(p.get_global_rect()):
			off.append("%s %s" % [p.name, _r(p.get_global_rect())])
	for btn in b.top_bar.find_children("*", "Button", true, false) + b.bottom_bar.find_children("*", "Button", true, false):
		if btn.is_visible_in_tree() and not screen.encloses(btn.get_global_rect()) and not _scrolled(btn):
			off.append("%s %s" % [btn.text, _r(btn.get_global_rect())])
	check(off.is_empty(), "%s: everything on screen %s" % [tag, ", ".join(off)])
	var top: Rect2 = b.top_bar.get_global_rect()
	var bot: Rect2 = b.bottom_bar.get_global_rect()
	check(top.end.y <= bot.position.y, "%s: top bar (%d px) clear of the bottom bar (%d px)" % [tag, int(top.size.y), int(bot.size.y)])
	await _frames(1)

func _scrolled(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false
