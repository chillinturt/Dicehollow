extends Node
## Screenshots for polish chat 4 (the opening and hints): the intro's first step (card and ring on the road), the
## talk step by the villager, the shed with its goblins, a one-time hint card, the first-turn arrows and a roll
## toast. Into the folder given as the first user arg. Writes nothing to settings.cfg.
## Needs a real window: Godot --path . res://tests/opening_shots.tscn -- <folder>

const GAME := "zz opening_shots (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Hints._seen_cache = {}
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), Opening.KIND, "safe")
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b._center_on(hero.id)
	await _snap("opening_1_move", 0.8)
	# Walk to the ring: the talk step.
	Session.request({"type": "move", "cid": hero.id, "to": Opening.ring_cell(s.stream) + Vector2i(-1, 0), "free": true})
	b._center_on(hero.id)
	await _snap("opening_2_talk", 1.2)
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	var q: Dictionary = Quests.offers(s, Opening.NID)[0]
	Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": Opening.NID})
	await get_tree().create_timer(0.3).timeout
	b.stage.cam.position = Vector2(Opening.door_cell(s.stream)) * b.stage.CELL + Vector2(0, b.stage.CELL * 2)
	await _snap("opening_3_shed", 0.8)
	# A fight at the shed door: the fight hint, then the first turn's arrows, and a roll toast.
	hero.pos = Opening.door_cell(s.stream) + Vector2i(0, -1)
	Session.request({"type": "use_object", "cid": hero.id, "aid": "obj_open", "at": Opening.door_cell(s.stream), "walk": false, "window": true})
	await get_tree().create_timer(0.3).timeout
	if not s.in_combat:
		eng.start_combat()
	for i in 8:
		if str(eng.current().get("kind", "")) == "pc":
			break
		Session.request({"type": "dm_next_turn"})
	b.control_cid = str(eng.current().id)
	Session._broadcast([])
	b.hint_now = ""
	b.hint_queue = [["fight", {}]]
	b._show_next_hint()
	b._center_on(str(eng.current().id))
	await _snap("opening_4_fight_hint", 0.6)
	b._hint_dismiss()
	b.hint_queue = [["your_turn", {}]]
	b._show_next_hint()
	b._roll_toast({"t": "dice", "cid": str(eng.current().id), "tid": "", "label": "Longsword · AC 15", "dice": [{"s": 20, "v": 14}], "mod": 5, "total": 19, "result": "HIT", "kind": "d20"})
	await _snap("opening_5_turn_arrows_toast", 0.3)
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	get_tree().quit(0)
