extends Node
## Screenshots of the calendar (GameCalendar): the clock in the top bar, the calendar window in player view
## with a raid announced, the raid arriving, night on the map, the DM's calendar controls, and a season boss.
## Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/calendar_shots.tscn -- <folder>

const GAME := "zz calendar_shots (delete me)"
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
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 3), "classic", "safe")
	if Session.state.in_combat:
		Session.engine.end_combat()
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	b.admin_on = false
	b.fog_preview = true
	b._apply_panels()
	await get_tree().create_timer(0.4).timeout
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = hero.id
	b.selected_cid = hero.id
	# (No wandering monsters nearby: waiting needs no enemy in sight.)
	for c in Session.engine.all_combatants():
		if c.kind == "monster":
			Session.state.combatants.erase(c.id)
	# A raid announced: due in 90 minutes.
	var cal: Dictionary = Session.state.cal
	cal.next_raid = int(Session.state.clock) + GameCalendar.HOUR * 3
	cal.next_boss = int(Session.state.clock) + GameCalendar.DAY * 10
	Session.request({"type": "adv_wait", "cid": hero.id, "what": "hour"})
	Session.request({"type": "adv_wait", "cid": hero.id, "what": "hour"})
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("cal_top_bar_warned", 1.0)
	b._open_calendar()
	await _snap("cal_window_player", 0.5)
	b.cal_win.close()
	# Night falls, then the raid arrives.
	Session.request({"type": "adv_wait", "cid": hero.id, "what": "hour"})
	await _snap("cal_raid_arrives", 1.2)
	if Session.state.in_combat:
		for c in Session.engine.all_combatants():
			if c.kind == "monster":
				c.hp = 0
				c.dead = true
		Session.engine.end_combat()
	Session.request({"type": "adv_wait", "cid": hero.id, "what": "night"})
	b._refresh_ui()
	await _snap("cal_night", 1.0)
	# The DM's view.
	b._set_admin(true)
	b._open_calendar()
	await _snap("cal_window_dm", 0.6)
	b.cal_win.close()
	b._set_admin(false)
	# A season boss (level 14 party: an adult dragon, or another great beast).
	for c in Session.engine.all_combatants():
		if c.kind == "pc":
			c.level = 14
	Session.request({"type": "dm_event_now", "kind": "boss"})
	b._refresh_ui()
	await _snap("cal_boss", 1.5)
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	get_tree().quit()
