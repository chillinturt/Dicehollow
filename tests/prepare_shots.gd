extends Node
## Screenshots of spellcasting control: the Prepare spells window (one class, two classes), a Counterspell
## question with its slot buttons, and the 🎲 menu's ask me / automatic / off settings. Into the folder given
## as the first user arg. Needs a real window: Godot --path . res://tests/prepare_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.3) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 24, 16)
	var ids: Array = []
	var y := 4
	for ch in CharacterStore.premades().slice(0, 4):
		ids.append(Session.add_character(ch, 1, Vector2i(7, y)))
		y += 2
	var mid: String = Session.add_monster("mage", Vector2i(13, 6))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	b.control_cid = ids[2]
	b.selected_cid = ids[2]
	Session.request({"type": "dm_long_rest", "window": true})
	await get_tree().create_timer(0.3).timeout
	if is_instance_valid(b.rest_win):
		await _snap("prepare_restcasting")
		b.rest_win.close()
	var w = b._open_prepare(ids[2])
	await _snap("prepare_cleric")
	if w != null:
		w.close()
	w = b._open_prepare(ids[0])
	await _snap("prepare_two_classes")
	if w != null:
		w.close()
	Session.request({"type": "dm_finish_rest"})
	# A Counterspell question for the wizard (Tamsin knows it at higher level; teach Quill for the picture).
	var pc: Dictionary = Session.engine.C(ids[0])
	for e in pc.casting:
		if e["class"] == "wizard" and not "counterspell" in e.spells:
			e.spells.append("counterspell")
	pc.slots_max = [4, 3, 3, 2]
	pc.slots_used = [0, 0, 0, 0]
	Session.auto_monsters = false
	Session.request({"type": "dm_start_combat"})
	Session.engine.s.turn = Session.engine.s.order.find(mid)
	Session.engine.begin_turn(Session.engine.C(mid))
	Session._handle(1, {"type": "action", "cid": mid, "aid": "sp:fireball", "params": {"cell": pc.pos}})
	b.control_cid = ids[0]
	b.selected_cid = ids[0]
	b._refresh_ui()
	await _snap("reaction_counterspell", 0.6)
	var q: Dictionary = Session.state.get("pending_fix", {})
	if not q.is_empty():
		Session.request({"type": "fix_choice", "id": q.id, "value": 0})
	# Answer whatever else comes up (Shield, Absorb Elements...) with no.
	for i in 6:
		q = Session.state.get("pending_fix", {})
		if q.is_empty():
			break
		if i == 0:
			b._refresh_ui()
			await _snap("reaction_yes_no", 0.4)
		Session.request({"type": "fix_choice", "id": q.id, "use": false})
	get_tree().quit()
