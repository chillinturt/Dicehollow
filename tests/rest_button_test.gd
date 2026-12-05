extends Node
## The 🏕 Rest button after the opening's goblin fight, with real clicks: it opens its menu (again after closing
## it); a rest with the restcasting pause opens the 🌙 Restcasting window; closing that window turns the button
## into 🌙 Finish resting, which brings the window back (also from minimised); ✔ Finish the rest stays on screen
## and ends the rest, and the button goes back to 🏕 Rest. Short and long rests.
## Run: Godot --headless --path . res://tests/rest_button_test.tscn   (exit code 1 on failure)

const GAME := "zz rest_button_test (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var errors := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame

func eng() -> CombatEngine:
	return Session.engine

func pcs() -> Array:
	return eng().all_combatants().filter(func(c): return c.kind == "pc")

func _find_btn(root: Node, prefix: String) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and str(b.text).begins_with(prefix):
			return b
	return null

func _popups(b: Node) -> Array:
	return b.ui.get_children().filter(func(x): return x is PopupMenu and not x.is_queued_for_deletion())

func _win_open(b: Node) -> bool:
	return is_instance_valid(b.rest_win) and not b.rest_win.is_queued_for_deletion() and not b.rest_win.minimized

## A real click at the button's centre (fails if anything is drawn over it).
func _click(btn: Control) -> void:
	var at: Vector2 = btn.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	get_viewport().push_input(mv)
	await _frames(1)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		get_viewport().push_input(e)
		await _frames(1)
	await _frames(2)

func _ready() -> void:
	Hints._seen_cache = {}
	get_window().size = Vector2i(1600, 900)
	await _round(false)
	await _round(true)
	CharacterStore.delete_campaign(GAME)
	print("REST BUTTON DONE passed=%d failed=%d" % [passes, errors])
	get_tree().quit(1 if errors > 0 else 0)

func _round(long_r: bool) -> void:
	print("== %s rest after the opening's fight" % ("long" if long_r else "short"))
	var party: Array = MENU.starter_party(CharacterStore.starters(), 0, "Hero").slice(0, 2)
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, party, Opening.KIND, "safe")
	Session.auto_monsters = false
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(4)
	var s: Dictionary = Session.state
	var stream: Dictionary = s.stream
	var hero: Dictionary = pcs()[0]
	Session.request({"type": "move", "cid": hero.id, "to": Opening.ring_cell(stream) + Vector2i(-1, 0), "free": true})
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	var q: Dictionary = Quests.offers(s, Opening.NID)[0]
	Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": Opening.NID})
	for g in eng().all_combatants().filter(func(c): return str(c.get("quest", "")) == str(q.id)):
		g.hp = 0
		eng()._kill(g, "test")
	if s.in_combat:
		eng().end_combat()
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	b.control_cid = hero.id
	await _frames(4)
	var vp: Rect2 = b.ui.get_viewport_rect()
	var rb := _find_btn(b, "🏕 Rest")
	check(rb != null, "a Rest button under the portrait")
	if rb == null:
		await _end(b)
		return
	# The menu opens, closes, and opens again.
	await _click(rb)
	check(_popups(b).size() == 1, "a click opens the rest menu")
	for p in _popups(b):
		p.hide()
	await _frames(3)
	rb = _find_btn(b, "🏕 Rest")
	if rb:
		await _click(rb)
	check(_popups(b).size() == 1, "a second click opens it again")
	if _popups(b).is_empty():
		await _end(b)
		return
	var pm: PopupMenu = _popups(b)[0]
	pm.id_pressed.emit(1 if long_r else 0)
	pm.hide()
	await _frames(4)
	check(not eng().resting().is_empty(), "the rest is under way")
	check(_win_open(b), "the Restcasting window opens")
	# The window fits, and Finish is on screen.
	if _win_open(b):
		check(vp.encloses(b.rest_win.get_global_rect()), "the window fits on screen (%s)" % b.rest_win.get_global_rect())
		var fb := _find_btn(b.rest_win, "✔ Finish the rest")
		check(fb != null and vp.encloses(fb.get_global_rect()), "✔ Finish the rest is on screen")
	# Closed: the portrait button becomes Finish resting, and brings the window back.
	if is_instance_valid(b.rest_win):
		b.rest_win.close()
	await _frames(3)
	check(_find_btn(b, "🏕 Rest") == null, "no 🏕 Rest while the rest is paused")
	var fr := _find_btn(b, "🌙 Finish resting")
	check(fr != null, "🌙 Finish resting under the portrait instead")
	if fr:
		await _click(fr)
	check(_win_open(b), "which reopens the Restcasting window")
	# Minimised: the top button and the portrait button both restore it.
	if is_instance_valid(b.rest_win):
		b.rest_win.set_minimized(true)
	await _frames(2)
	var tb := _find_btn(b, "🌙 Restcasting")
	check(tb != null, "a 🌙 Restcasting button at the top")
	if tb:
		await _click(tb)
	check(_win_open(b), "the top button restores a minimised window")
	if is_instance_valid(b.rest_win):
		b.rest_win.set_minimized(true)
	await _frames(2)
	fr = _find_btn(b, "🌙 Finish resting")
	if fr:
		await _click(fr)
	check(_win_open(b), "so does 🌙 Finish resting")
	# Finish: the rest ends and the Rest button is back.
	var fin: Button = _find_btn(b.rest_win, "✔ Finish the rest") if _win_open(b) else null
	if fin:
		await _click(fin)
	await _frames(3)
	check(eng().resting().is_empty(), "✔ Finish the rest ends it")
	check(logged(s, "The party takes a %s rest" % ("long" if long_r else "short")), "the party gets the rest")
	check(not is_instance_valid(b.rest_win) or b.rest_win.is_queued_for_deletion(), "the window goes")
	check(_find_btn(b, "🏕 Rest") != null and _find_btn(b, "🌙 Finish resting") == null, "🏕 Rest is back")
	await _end(b)

func logged(s: Dictionary, text: String) -> bool:
	return s.log.any(func(l): return str(l).contains(text))

func _end(b: Node) -> void:
	b.queue_free()
	await _frames(1)
	Session.leave()
