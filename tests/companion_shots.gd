extends Node
## Screenshots of familiars, steeds and mounted combat: a paladin's turn in the saddle (the mount's reach and
## its Dash / Disengage / Dodge on the hotbar), a wizard on a Phantom Steed with an owl familiar inspected,
## and Find Familiar's form picker. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/companion_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.3) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _premade(part: String) -> Dictionary:
	for ch in CharacterStore.premades():
		if part in str(ch.name):
			return ch.duplicate(true)
	return {}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 26, 16)
	Session.auto_monsters = false
	var wiz_sheet := _premade("Quill")
	wiz_sheet.classes = [{"id": "artificer", "level": 1, "subclass": ""}, {"id": "wizard", "level": 5, "subclass": "scribes"}]
	wiz_sheet.spells.wizard.append("phantom_steed")
	wiz_sheet.spellbook.append("phantom_steed")
	var pal_sheet := _premade("Seraphine")
	pal_sheet.spells = {"paladin": ["bless", "cure_wounds", "shield_of_faith", "divine_favor", "find_steed"]}
	var wid: String = Session.add_character(wiz_sheet, 1, Vector2i(6, 5))
	var pid: String = Session.add_character(pal_sheet, 1, Vector2i(6, 9))
	Session.add_character(_premade("Grukka"), 1, Vector2i(5, 7))
	var eng: CombatEngine = Session.engine
	var wiz: Dictionary = eng.C(wid)
	var pal: Dictionary = eng.C(pid)
	wiz.coins = {"gp": 40}
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	# The form picker (before anything is summoned).
	b.control_cid = wid
	b.selected_cid = wid
	b._refresh_ui()
	Input.warp_mouse(Vector2(520, 200))
	await get_tree().create_timer(0.2).timeout
	b._on_action_pressed(eng.find_action(wiz, "rit:find_familiar"))
	await _snap("familiar_form_picker", 0.5)
	for ch in b.ui.get_children():
		if ch is PopupMenu:
			ch.hide()
	b._cancel_mode()
	# Familiar, steed, Phantom Steed; both riders mounted.
	Session.request({"type": "action", "cid": wid, "aid": "rit:find_familiar", "params": {"cell": Vector2i(7, 4), "opts": {"form": "owl", "spirit": "fey"}}})
	Session.request({"type": "action", "cid": wid, "aid": "rit:phantom_steed", "params": {"cell": Vector2i(7, 5)}})
	Session.request({"type": "action", "cid": pid, "aid": "sp:find_steed", "params": {"cell": Vector2i(7, 9), "slot": 2, "opts": {"form": "warhorse", "spirit": "celestial"}}})
	var ps: Dictionary = eng.companions_of(wiz, "phantom")[0]
	var steed: Dictionary = eng.companions_of(pal, "steed")[0]
	var owl: Dictionary = eng.companions_of(wiz, "familiar")[0]
	b.control_cid = pid
	b.selected_cid = pid
	b._refresh_ui()
	await _snap("steed_beside_paladin", 0.5)
	Session.request({"type": "action", "cid": pid, "aid": "mount:" + str(steed.id), "params": {}})
	Session.request({"type": "action", "cid": wid, "aid": "mount:" + str(ps.id), "params": {}})
	Session.request({"type": "move", "cid": owl.id, "to": Vector2i(10, 3)})
	Session.add_monster("goblin", Vector2i(15, 8))
	Session.add_monster("goblin", Vector2i(16, 10))
	Session.add_monster("orc", Vector2i(17, 6))
	Session.request({"type": "dm_start_combat"})
	eng.s.turn = eng.s.order.find(pid)
	eng.begin_turn(pal)
	Session._broadcast([])
	b.control_cid = pid
	b.selected_cid = pid
	b._refresh_ui()
	await _snap("mounted_paladin_turn", 0.8)
	# The wizard on the Phantom Steed, inspected (the DM's mount switch is in the panel).
	eng.s.turn = eng.s.order.find(wid)
	eng.begin_turn(wiz)
	Session._broadcast([])
	b.control_cid = wid
	b.selected_cid = wid
	b._refresh_ui()
	await _snap("phantom_steed_rider_turn", 0.8)
	b.selected_cid = str(owl.id)
	b._refresh_ui()
	await _snap("familiar_inspected", 0.4)
	b.selected_cid = str(ps.id)
	b._refresh_ui()
	await _snap("phantom_steed_inspected", 0.4)
	get_tree().quit()
