extends Node
## Layout audit: builds every screen (and its tabs, panels and dialogs) at the minimum logical size
## (1600x900; the window stretches with aspect "expand", so the canvas is never smaller) and reports
## any control that runs off the screen, spills out of its parent, or has text clipped away.

var issues := 0
var checked := 0
var verbose := false
const SAVE_GAME := "zz layout_test (delete me)"

func _ready() -> void:
	verbose = "verbose" in OS.get_cmdline_user_args()
	# Walk every collapsible section open, whatever this machine last saved.
	UIKit.sections_override = 1
	get_window().size = Vector2i(1600, 900)
	await _frames(2)
	print("viewport ", get_viewport().get_visible_rect().size)
	# Premades are added for the audit and removed again afterwards (the player's own characters stay).
	var added: Array = []
	for p in CharacterStore.premades():
		if CharacterStore.list_characters().filter(func(c): return c.name == p.name).is_empty():
			CharacterStore.save_character(p)
			added.append(p.id)
	await _menu()
	await _characters()
	await _battle()
	for id in added:
		CharacterStore.delete_character(id)
	print("LAYOUT DONE screens=%d issues=%d" % [checked, issues])
	get_tree().quit(1 if issues > 0 else 0)

func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

# ---------------------------------------------------------------- screens

func _menu() -> void:
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames()
	await audit(m, "menu/welcome")
	for f in ["_show_host", "_show_join", "_show_solo", "_show_adventure"]:
		m.call(f)
		await audit(m, "menu/" + f.trim_prefix("_show_"))
	# The host screen with a saved game under the name typed in: its summary and the "start rested" tick box.
	var chars := {}
	for p in CharacterStore.premades():
		chars[CharacterStore.new_id()] = {"sheet": p, "player": "Bartholomew the Long-Named Player", "c": {}}
	CharacterStore.save_campaign(SAVE_GAME, {"version": 2, "saved": 1795000000, "scenes": {"s1": {"id": "s1", "name": "The Whispering Wood beyond the Old King's Road", "map": {"w": 8, "h": 8}, "live": {}},
		"s2": {"id": "s2", "name": "Two", "map": {"w": 8, "h": 8}, "live": {}}}, "order": ["s1", "s2"], "active": "s1", "roster": chars})
	m._show_host()
	for n in m.right.find_children("*", "LineEdit", true, false):
		if n.text == "The Sunless Citadel":
			n.text = SAVE_GAME
			n.text_changed.emit(SAVE_GAME)
	await audit(m, "menu/host-saved-game")
	var found := false
	for n in m.right.find_children("*", "CheckBox", true, false):
		found = found or (n.visible and str(n.text).begins_with("Start everyone rested"))
	if not found:
		print("FAIL menu/host-saved-game: no 'Start everyone rested' tick box for a saved game")
		issues += 1
	CharacterStore.delete_campaign(SAVE_GAME)
	m._show_changelog()
	await _frames()
	await audit(m, "menu/changelog")
	m.changelog_win.close()
	m.queue_free()
	await _frames(1)

func _characters() -> void:
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames()
	for i in ce.chars.size():
		ce.list_box.select(i)
		ce._on_pick(i)
		for t in ce.tabs.get_tab_count():
			ce.tabs.current_tab = t
			await audit(ce, "characters/%s/%s" % [ce.chars[i].name, ce.tabs.get_tab_title(t)])
	ce._new_char()
	for t in ce.tabs.get_tab_count():
		ce.tabs.current_tab = t
		await audit(ce, "characters/new/%s" % ce.tabs.get_tab_title(t))
	# A custom background (Basics) and a bard's tool picks (Skills).
	ce.ch.background = "custom"
	ce.ch.custom_bg = Crafting.new_custom_bg("guild_artisan")
	ce.ch.classes = [{"id": "bard", "level": 3, "subclass": ""}]
	ce._rebuild()
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) in ["Basics", "Skills"]:
			ce.tabs.current_tab = t
			await audit(ce, "characters/custom-bg/%s" % ce.tabs.get_tab_title(t))
	# Dialogs opened from the builder.
	if ce.has_method("_open_level_up"):
		ce.list_box.select(0)
		ce._on_pick(0)
		await _dialogs_from(ce, ce, "characters")
	ce.queue_free()
	await _frames(1)

func _battle() -> void:
	Session.start_offline("Tester", 26, 18)
	var y := 4
	for ch in CharacterStore.premades():
		Session.add_character(ch, 1, Vector2i(4 + (y % 2), y))
		y += 2
	for mid in ["goblin", "goblin", "hobgoblin", "orc", "mage", "young_red_dragon"]:
		Session.add_monster(mid, Vector2i(17 + (y % 3), y - 8))
		y += 2
	Session.auto_monsters = false
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames()
	for t in b.dm_tabs.get_tab_count():
		b.dm_tabs.current_tab = t
		await audit(b.ui, "battle/setup/dm-" + b.dm_tabs.get_tab_title(t), b)
	# A saved game's Party tab: two characters on the away list (one ticked for awards) and the save status.
	Session.campaign_name = SAVE_GAME
	var pcs: Array = Session.state.combatants.values().filter(func(o): return o.kind == "pc")
	pcs[-1].player = "Bartholomew the Long-Named Player"
	for i in 2:
		Session.request({"type": "dm_roster", "op": "away", "cid": pcs[-1 - i].id})
	b.dm_away_sel[str(pcs[-1].char_id)] = true
	Session.last_save = {"t": int(Time.get_unix_time_from_system()), "ok": true, "error": ""}
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == "Party":
			b.dm_tabs.current_tab = t
	b._refresh_dm()
	await audit(b.ui, "battle/setup/dm-Party-away", b)
	if Session.roster_rows().filter(func(r): return r.away).size() != 2:
		print("FAIL battle/setup/dm-Party-away: the away list should hold two characters")
		issues += 1
	Session.last_save = {"t": 0, "ok": false, "error": "can't write to C:/Users/someone/AppData/Roaming/Godot/app_userdata/Dicehollow/campaigns (error 12)"}
	b._refresh_dm()
	await audit(b.ui, "battle/setup/dm-Party-save-failed", b)
	await _frames(2)
	if b.dm_box.get_combined_minimum_size().x > b.DM_W + 1:
		print("FAIL DM tools Party tab with an away list needs %d px (column is %d)" % [int(b.dm_box.get_combined_minimum_size().x), b.DM_W])
		issues += 1
	b._confirm_forget(str(pcs[-1].char_id), str(pcs[-1].name))
	await audit(b.ui, "battle/setup/forget-dialog", b)
	for n in b.ui.get_children():
		if n is ConfirmationDialog:
			n.queue_free()
	# Connected players with Kick / Bar, a barred player, the second-character switch, a password, and the
	# "Players outside your home" box as UPnP fails, then works.
	var keep_players: Dictionary = Session.players.duplicate(true)
	Session.players[41] = {"name": "Bartholomew the Long-Named", "cids": [pcs[0].id]}
	Session.players[42] = {"name": "Sam", "cids": [pcs[1].id, pcs[2].id] if pcs.size() > 2 else []}
	Session.barred.names["mallory"] = "Mallory the Troublesome"
	Session.game_password = "owlbear"
	Session.net_info = {"port": 7777, "upnp": "failed", "why": "no router on this network answered (UPnP is switched off on the router, or the network doesn't allow it)",
		"public": "", "local": ["192.168.1.23", "100.101.102.103"]}
	b._refresh_dm()
	await audit(b.ui, "battle/setup/dm-Party-players-upnp-failed", b)
	await _frames(2)
	if b.dm_box.get_combined_minimum_size().x > b.DM_W + 1:
		print("FAIL DM tools Party tab with players and UPnP help needs %d px (column is %d)" % [int(b.dm_box.get_combined_minimum_size().x), b.DM_W])
		issues += 1
	Session.net_info.upnp = "behind"
	Session.net_info.why = "your router opened the port, but it sits behind another router (often your internet provider's), so players outside still can't reach you"
	b._refresh_dm()
	await audit(b.ui, "battle/setup/dm-Party-upnp-behind", b)
	Session.net_info.upnp = "open"
	Session.net_info.public = "81.2.69.160"
	b._refresh_dm()
	await audit(b.ui, "battle/setup/dm-Party-upnp-open", b)
	b._confirm_bar(41, "Bartholomew the Long-Named")
	await audit(b.ui, "battle/setup/bar-dialog", b)
	for n in b.ui.get_children():
		if n is ConfirmationDialog:
			n.queue_free()
	Session.players = keep_players
	Session.barred = {"names": {}, "ids": {}}
	Session.game_password = ""
	Session.net_info = {}
	for i in 2:
		Session.request({"type": "dm_roster", "op": "enter", "id": str(pcs[-1 - i].char_id)})
	Session.campaign_name = ""   # the rest of the audit is a solo game again: nothing is written to disk
	Session.roster = {}
	Session.last_save = {"t": 0, "ok": true, "error": ""}
	b.dm_away_sel.clear()
	b._refresh_dm()
	await _frames(1)
	# Scenes: a book with a long-named hidden scene, then the Places window (the DM's view of a scene).
	var sm := MapGenerator.generate(MapGenerator.defaults_for("forest"))
	sm.name = "The Whispering Wood beyond the Old King's Road"
	Session.request({"type": "dm_scene_add", "map": sm})
	Session.request({"type": "dm_scene_blank"})
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == "Scenes":
			b.dm_tabs.current_tab = t
	b.scene_sel = Session.scene_order[1]
	b._scene_sig = ""
	b._refresh_scenes()
	await audit(b.ui, "battle/setup/dm-Scenes-book", b)
	b._open_places(Session.scene_order[1])
	await audit(b.ui, "battle/places", b)
	# Minimised, a window keeps only its title bar (and comes back to full size).
	b.places_win.set_minimized(true)
	await audit(b.ui, "battle/places-minimised", b)
	if b.places_win.size.y > 80:
		print("FAIL battle/places-minimised: still %d px tall" % int(b.places_win.size.y))
		issues += 1
	b.places_win.set_minimized(false)
	await audit(b.ui, "battle/places-restored", b)
	b.places_win.close()
	await _frames(1)
	# A background picture: the Map tab with it, the Align grid window and the background library.
	var bimg := Image.create(1400, 1000, false, Image.FORMAT_RGB8)
	bimg.fill(Color(0.4, 0.35, 0.3))
	var bpath := OS.get_temp_dir().path_join("zz layout test map with a long file name_20x14.png")
	bimg.save_png(bpath)
	var bkey := CharacterStore.import_background(bpath)
	DirAccess.remove_absolute(bpath)
	var bid := CharacterStore.bg_original_of(bkey)
	Session.request({"type": "dm_background", "key": bkey})
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == "Map":
			b.dm_tabs.current_tab = t
	await audit(b.ui, "battle/setup/dm-Map-with-picture", b)
	if b.dm_box.get_combined_minimum_size().x > b.DM_W + 1:
		print("FAIL Map tab with the background controls needs %d px (column is %d)" % [int(b.dm_box.get_combined_minimum_size().x), b.DM_W])
		issues += 1
	b._open_bg_align()
	await audit(b.ui, "battle/align-grid", b)
	b.bg_align.close()
	await _frames(1)
	b._open_bg_library()
	await audit(b.ui, "battle/background-library", b)
	b.bg_library._delete(bid)
	await audit(b.ui, "battle/background-library-confirm-delete", b)
	b.bg_library.close()
	Session.request({"type": "dm_background", "key": ""})
	CharacterStore.delete_bg(bid)
	await _frames(1)
	# Plan chat 9: the DM's 📜 Notes window (scene notes, journal, handouts), a handout popping up, a player's
	# 📜 Handouts window, and a door and a trap in the details panel.
	var himg := Image.create(900, 600, false, Image.FORMAT_RGB8)
	himg.fill(Color(0.5, 0.45, 0.3))
	var hkey := CharacterStore.handout_image_from(himg)
	Session.request({"type": "dm_journal", "op": "add", "title": "Session one: the long road to the Sunless Citadel and what the party found there", "text": "A long entry. ".repeat(60), "on": true})
	Session.request({"type": "dm_note", "text": "Read aloud: ".repeat(80)})
	Session.request({"type": "dm_handout", "op": "add", "title": "A letter sealed with black wax, found on the body of the goblin chief", "text": "Meet me at midnight. ".repeat(40), "image": hkey, "on": false})
	b._open_notes()
	await _frames(2)
	for tab in b.notes_panel.tabs.get_tab_count():
		b.notes_panel.tabs.current_tab = tab
		if tab == 2:
			b.notes_panel.show_handout(str(Session.handout_order[-1]))
			b.notes_panel._h_everyone.button_pressed = false
		await audit(b.ui, "battle/notes/%s" % b.notes_panel.tabs.get_tab_title(tab), b)
	b.notes_win.close()
	await _frames(1)
	b._show_handout(Session.handouts[Session.handout_order[-1]])
	await audit(b.ui, "battle/handout-popup", b)
	b.handout_win.close()
	await _frames(1)
	var pwin := DialogPanel.new("📜 Handouts", Vector2(940, 640))
	var ppanel := NotesPanel.new(false)
	pwin.body.add_child(ppanel)
	b.ui.add_child(pwin)
	Session.my_handouts = Session.handouts_for(1)
	ppanel.refresh()
	for tab in ppanel.tabs.get_tab_count():
		ppanel.tabs.current_tab = tab
		await audit(b.ui, "battle/player-handouts/%s" % ppanel.tabs.get_tab_title(tab), b)
	pwin.close()
	await _frames(1)
	var spot_d := Vector2i(1, 1)
	var spot_t := Vector2i(2, 1)
	Session.request({"type": "dm_object", "at": spot_d, "k": "secret_door", "spot": 14})
	Session.request({"type": "dm_object", "at": spot_t, "k": "trap", "trap": "darts"})
	b.selected_cid = ""
	b.selected_ids = []
	for pick in [spot_d, spot_t]:
		b.sel_obj = pick
		b._inspect_key = "~"
		b._refresh_ui()
		await audit(b.ui, "battle/object-editor/%s" % ("door" if pick == spot_d else "trap"), b)
	b.sel_obj = Vector2i(-1, -1)
	Session.request({"type": "dm_object", "at": spot_d})
	Session.request({"type": "dm_object", "at": spot_t})
	DirAccess.remove_absolute(CharacterStore.BG_DIR + "/" + hkey + ".jpg")
	await _frames(1)
	# NPCs and quests: an NPC in the details panel (the DM's editor), talking with them (an offer with a long
	# story, a quest to hand in), the 🧭 Quests window for the DM (with the editor) and for a player.
	var npc_at := Vector2i(1, 1)
	Session.request({"type": "dm_object", "at": npc_at, "k": "npc"})
	var npc := Quests.npc_at(Session.state, npc_at)
	Session.request({"type": "dm_npc", "at": npc_at, "params": {"name": "Wilhelmina Thistlewaite-Underbough", "title": "Keeper of the Old Lighthouse",
		"greet": "Long words. ".repeat(30), "story": "A long story about the lighthouse and the storm. ".repeat(12)}})
	var gob_l: String = Session.add_monster("goblin", Vector2i(6, 6))
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "The light that went out on the night of the great storm, and what came ashore",
		"giver": str(npc.nid), "intro": "She leans close. ".repeat(40), "goal": "Find out what put the light out and deal with it.", "target": {"kind": "kill", "cids": [gob_l]},
		"reward": {"gp": 1250, "xp": 2300, "items": [{"id": "potion_greater_healing", "qty": 2}, {"id": "cloak_of_protection", "qty": 1}]}, "dm_note": "It was the goblins. ".repeat(10)}})
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "Bring back the lens", "giver": str(npc.nid), "target": {"kind": "fetch", "item": "The great lens"}, "reward": {"gp": 50}}})
	Session.request({"type": "dm_quest", "op": "status", "qid": str(Quests.list(Session.state)[-1].id), "status": "ready"})
	b.selected_cid = ""
	b.selected_ids = []
	b.sel_obj = npc_at
	b._inspect_key = "~"
	b._refresh_ui()
	await audit(b.ui, "battle/object-editor/npc", b)
	b.sel_obj = Vector2i(-1, -1)
	b._open_talk("", str(npc.nid))
	await _frames(2)
	await audit(b.ui, "battle/talk", b)
	b.talk_win.close()
	await _frames(1)
	b._open_quests()
	await _frames(2)
	await audit(b.ui, "battle/quests-dm", b)
	b.quest_panel._sel = str(Quests.list(Session.state)[0].id)
	b.quest_panel._key = 0
	b.quest_panel.refresh()
	await audit(b.ui, "battle/quests-dm-edit", b)
	b.quest_panel._sel = "+"
	b.quest_panel._key = 0
	b.quest_panel.refresh()
	await audit(b.ui, "battle/quests-dm-new", b)
	b.quest_win.close()
	await _frames(1)
	# The calendar (GameCalendar), the DM's view with its controls, a warning and some history.
	var lcal: Dictionary = GameCalendar.ensure(Session.state)
	lcal.events = true
	lcal.raid = {"warned": true, "name": "Wolf pack", "warn": GameCalendar.RAIDS[0].warn}
	lcal.history = [{"at": 100, "kind": "raid", "name": "Goblin raiders", "result": "beaten"}, {"at": 900, "kind": "boss", "name": "Kalthrax, an adult white dragon", "result": "came"}]
	b._open_calendar()
	await _frames(2)
	await audit(b.ui, "battle/calendar-dm", b)
	b.cal_win.close()
	lcal.erase("raid")
	await _frames(1)
	# The world map (WorldMapPanel), with a pin.
	b._open_world_map()
	b.world_panel.pin = Vector2i(3, -4)
	b.world_panel._update_hover()
	await _frames(2)
	await audit(b.ui, "battle/world-map", b)
	b.world_win.close()
	await _frames(1)
	var qwin := DialogPanel.new("🧭 Quests", Vector2(980, 680))
	var qpanel := QuestPanel.new(false, func(): return {})
	qwin.body.add_child(qpanel)
	b.ui.add_child(qwin)
	await _frames(2)
	await audit(b.ui, "battle/quests-player", b)
	qwin.close()
	Session.state.quests = []
	Session.request({"type": "dm_object", "at": npc_at})
	Session.state.combatants.erase(gob_l)
	await _frames(1)
	# The 🌙 Restcasting window during a long rest that waits for the DM.
	Session.request({"type": "dm_long_rest", "window": true})
	b._refresh_ui()
	b._open_restcast()
	await audit(b.ui, "battle/restcasting", b)
	b.rest_win.close()
	# The 📖 Prepare spells window the long rest opens, for every character that prepares spells.
	var asked_pc := ""
	for pc in Session.state.combatants.values():
		if pc.kind != "pc":
			continue
		asked_pc = str(pc.id)
		if Session.engine.prepares_spells(pc):
			var pw = b._open_prepare(str(pc.id))
			if pw != null:
				await audit(b.ui, "battle/prepare-spells/%s" % str(pc.name), b)
				pw.close()
				await _frames(1)
	Session.request({"type": "dm_finish_rest"})
	await _frames(1)
	# A reaction question with choices (Counterspell's slot levels), No, and "No, stop asking".
	if asked_pc != "":
		var slot_choices: Array = []
		for l in range(3, 10):
			slot_choices.append(["Level %d slot" % l, l])
		Session.state.pending_fix = {"id": "fix_layout", "cid": asked_pc, "key": "counterspell", "title": "%s: use Counterspell?" % str(Session.engine.C(asked_pc).name),
			"detail": "An Archmage With A Long Name is casting a spell. Counterspell it? A slot of the spell's level or higher stops it; a lower one needs an ability check (DC 10 + the spell's level). You can't tell which spell it is.",
			"options": slot_choices}
		b._refresh_ui()
		await audit(b.ui, "battle/reaction-question", b)
		Session.state.erase("pending_fix")
		b._refresh_ui()
		await _frames(1)
	# Start Combat's surprise list, after a Stealth roll, and a player's request to undo a move.
	b._open_surprise()
	if is_instance_valid(b.surprise_win):
		for id in b.surprise_rows:
			if Session.engine.C(id).get("team", "") == "enemy":
				b.surprise_rows[id].sneak.button_pressed = true
		var sl := Label.new()
		b._roll_surprise(sl)
		await audit(b.ui, "battle/surprise", b)
		b.surprise_win.close()
		await _frames(1)
	else:
		print("FAIL layout: Start Combat opened no surprise window")
		issues += 1
	Session.state.undo_ask = {"id": 1, "peer": 2, "name": "A Player With A Long Name", "label": "Sir Reginald the Unnecessarily Long-Named moves"}
	b._refresh_ui()
	await audit(b.ui, "battle/undo-request", b)
	Session.state.erase("undo_ask")
	b._refresh_ui()
	await _frames(1)
	# Skill checks (chat 6): the DM's tally of a called group check (one rolled, the rest waiting), then the roll
	# box with one creature selected (helper pick) and with two (the contest row).
	var callees: Array = []
	var mons_n := 0
	for o in Session.state.combatants.values():
		if o.kind == "pc":
			callees.push_front(str(o.id))
		elif o.kind == "monster" and mons_n < 2:
			callees.append(str(o.id))
			mons_n += 1
	if not callees.is_empty():
		Session.request({"type": "dm_call_check", "cids": callees, "pick": "tool:thieves_tools", "dc": 15, "group": true})
		var lcl: Dictionary = Session.state.check_calls[-1]
		Session.request({"type": "call_roll", "id": lcl.id, "cid": callees[0]})
		b._refresh_ui()
		await audit(b.ui, "battle/called-check", b)
		Session.request({"type": "dm_call_close", "id": lcl.id})
		b.selected_cid = callees[0]
		b.selected_ids = []
		b._inspect_key = "~"
		b._refresh_ui()
		await audit(b.ui, "battle/roll-box-one", b)
		var others: Array = []
		for k in Session.state.combatants.keys():
			if str(k) != callees[0]:
				others.append(str(k))
		if not others.is_empty():
			b.selected_ids = [str(others[0])]
			b._inspect_key = "~"
			b._refresh_ui()
			await audit(b.ui, "battle/roll-box-contest", b)
		b.selected_ids = []
		b._refresh_ui()
		await _frames(1)
	# Familiars and mounts: a character riding a Phantom Steed with a familiar out (the card's riding line, the
	# mount's actions on the hotbar, the DM's mount switch in the inspect panel), then the steed and the owl inspected.
	if asked_pc != "":
		var rider: Dictionary = Session.engine.C(asked_pc)
		var steed: Dictionary = Session.engine.summon_creature(rider, "riding_horse", rider.pos + Vector2i(1, 0), {"name": "Phantom Steed", "role": "phantom", "speed": 100})
		var owl: Dictionary = Session.engine.summon_creature(rider, "owl", rider.pos + Vector2i(0, 2), {"role": "familiar", "spirit": "fey"})
		if not steed.is_empty() and not owl.is_empty():
			rider.pos = steed.pos + Vector2i(-1, 0)
			if not Session.engine.mount_up(rider, steed):
				print("FAIL layout: the character could not mount the Phantom Steed")
				issues += 1
			b.control_cid = asked_pc
			for pick in [asked_pc, str(steed.id), str(owl.id)]:
				b.selected_cid = pick
				b._refresh_ui()
				await audit(b.ui, "battle/riding/inspect-%s" % str(Session.engine.C(pick).name), b)
			Session.engine.dismount(rider)
			for o in [steed, owl]:
				Session.state.combatants.erase(o.id)
			b.selected_cid = ""
			b._refresh_ui()
			await _frames(1)
	# The DM toolbox keeps to its column on every tab (a wide row would push it over the map).
	# Show it first: a hidden panel (the player's saved F1 setting) keeps stale sizes.
	b.dm_shown = true
	b._apply_panels()
	for t in b.dm_tabs.get_tab_count():
		b.dm_tabs.current_tab = t
		await _frames(2)
		if b.dm_box.get_combined_minimum_size().x > b.DM_W + 1:
			print("FAIL DM tools tab %s needs %d px (column is %d)" % [b.dm_tabs.get_tab_title(t), int(b.dm_box.get_combined_minimum_size().x), b.DM_W])
			issues += 1
	b.dm_tabs.current_tab = 0
	for t in [3, 0]:
		b.dm_tabs.current_tab = t
		await _frames(3)
	if b.dm_tabs.get_tab_bar().get_offset_buttons_visible():
		print("FAIL DM tools: the tab titles don't fit (scroll arrows showing)")
		issues += 1
	# Side panels hidden (F1 / F2 / F3), set directly so this machine's saved choice is left alone.
	for combo in [[false, true], [true, false], [false, false]]:
		b.dm_shown = combo[0]
		b.side_shown = combo[1]
		b._apply_panels()
		await audit(b.ui, "battle/panels-dm%s-side%s" % ["on" if combo[0] else "off", "on" if combo[1] else "off"], b)
		if b.dm_stub.visible == combo[0] or b.side_stub.visible == combo[1]:
			print("FAIL edge tabs don't match the hidden panels ", combo)
			issues += 1
	b.dm_shown = true
	b.side_shown = true
	b._apply_panels()
	b.dm_tabs.current_tab = 0
	Session.request({"type": "dm_start_combat"})
	await _frames()
	for c in Session.state.combatants.values():
		b.control_cid = c.id
		b.selected_cid = c.id
		b.selected_ids = []
		# Make the card as busy as it gets: conditions, concentration, dying.
		b._refresh_ui()
		await audit(b.ui, "battle/combat/" + str(c.name), b)
	# A battered PC with lots of effects.
	var pc: Dictionary = Session.state.combatants.values().filter(func(o): return o.kind == "pc")[0]
	for cond in ["poisoned", "frightened", "restrained", "prone", "blinded"]:
		Session.request({"type": "dm_condition", "cid": pc.id, "cond": cond})
	Session.request({"type": "dm_exhaustion", "cid": pc.id, "delta": 1})
	# Inspiration, cover and Knock Out showing on the inspect panel; the DM's fix-numbers section lists it all.
	Session.request({"type": "dm_inspiration", "cids": [pc.id], "on": true})
	Session.request({"type": "cover", "cids": [pc.id], "value": 5})
	pc.toggles["knockout"] = true
	b.control_cid = pc.id
	b.selected_cid = pc.id
	b._refresh_ui()
	await audit(b.ui, "battle/combat/conditions", b)
	b._select_team("enemy")
	await audit(b.ui, "battle/combat/multi-select", b)
	# Targeting mode label.
	b.selected_ids = []
	for a in Session.engine.get_actions(pc):
		if a.kind == "weapon" and a.enabled:
			b.control_cid = pc.id
			b._on_action_pressed(a)
			break
	await audit(b.ui, "battle/combat/targeting", b)
	b._cancel_mode()
	# Panels opened over the map.
	b._open_map_generator()
	await audit(b.ui, "battle/map-generator", b)
	for n in b.ui.get_children():
		if n is MapGeneratorPanel:
			var gt: TabContainer = n._find_tabs()
			for t in gt.get_tab_count():
				if gt.get_tab_title(t) == "Environment":
					gt.current_tab = t
					await audit(b.ui, "battle/map-generator/Environment", b)
	for n in b.ui.get_children():
		if n is MapGeneratorPanel:
			n.close()
	b._open_monster_editor({})
	await audit(b.ui, "battle/monster-editor", b)
	for n in b.ui.get_children():
		if n is MonsterEditor:
			n.queue_free()
	await _frames(1)
	# A copied dragon fills the editor's new blocks: saves, skills, traits and a save ability.
	b._open_monster_editor(b._editor_template("young_green_dragon"))
	await audit(b.ui, "battle/monster-editor/dragon", b)
	for n in b.ui.get_children():
		if n is MonsterEditor:
			n.queue_free()
	await _frames(1)
	if b.has_method("_open_sheet"):
		await _dialogs_from(b, b.ui, "battle")
	Session.request({"type": "dm_end_combat"})
	await _frames()
	b.queue_free()
	Session.leave()
	await _frames(1)

## The character sheet, level plan, history and level-up wizard (every step) for each premade.
func _dialogs_from(owner: Node, ui_root: Control, tag: String) -> void:
	if tag == "battle":
		for c in Session.state.combatants.values():
			if c.kind != "pc":
				continue
			var w = owner._open_sheet(c.id)
			for t in w.tabs.get_tab_count():
				w.tabs.current_tab = t
				await audit(ui_root, "%s/sheet/%s/%s" % [tag, c.name, w.tabs.get_tab_title(t)], owner)
			w.close()
			await _frames(1)
		# Portrait picker (first PC is enough: the layout doesn't depend on the character).
		for c in Session.state.combatants.values():
			if c.kind == "pc":
				var pw = owner._open_portrait_picker(c.id)
				await audit(ui_root, "%s/portrait/%s" % [tag, c.name], owner)
				pw.close()
				await _frames(1)
				break
		# Inventory for every PC, and the shop (every filter, buy and sell) for the first.
		for c in Session.state.combatants.values():
			if c.kind != "pc" or not owner.has_method("_open_inventory"):
				continue
			var iw = owner._open_inventory(c.id)
			await audit(ui_root, "%s/inventory/%s" % [tag, c.name], owner)
			iw.close()
			await _frames(1)
		Session.request({"type": "dm_shop", "open": true, "kind": "magic", "magic_max": "very_rare"})
		await _frames(1)
		for c in Session.state.combatants.values():
			if c.kind == "pc" and owner.has_method("_open_shop"):
				await audit(ui_root, "%s/card-with-shop/%s" % [tag, c.name], owner)
				for kind in ["magic", "general", "smith"]:
					Session.request({"type": "dm_shop", "open": true, "kind": kind, "magic_max": "very_rare"})
					await _frames(1)
					var sw = owner._open_shop(c.id)
					await audit(ui_root, "%s/shop-%s/%s" % [tag, kind, c.name], owner)
					owner.shop_panel._mode = "sell"
					owner.shop_panel.refresh()
					await audit(ui_root, "%s/shop-%s-sell/%s" % [tag, kind, c.name], owner)
					sw.close()
					await _frames(1)
				break
		Session.request({"type": "dm_shop", "open": false})
		# A storage chest beside the first PC: the card with its 📦 Storage button, the storage window (empty, then
		# holding things), and the sheet's inventory tab with the chest in reach.
		if owner.has_method("_open_stash"):
			for c in Session.state.combatants.values():
				if c.kind != "pc":
					continue
				var spot := Vector2i(-1, -1)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1)]:
					var p: Vector2i = c.pos + d
					if Session.engine.in_bounds(p) and Session.engine.cell(p) == EngineBase.FLOOR and MapObjects.at(Session.state, p).is_empty() and Session.engine.creature_at(p).is_empty():
						spot = p
						break
				if spot.x < 0:
					continue
				Session.request({"type": "dm_object", "at": spot, "k": "stash"})
				await _frames(1)
				var oid := str(MapObjects.at(Session.state, spot)[0].id)
				owner.control_cid = c.id
				owner._refresh_ui()
				await audit(ui_root, "%s/card-with-storage/%s" % [tag, c.name], owner)
				# A lit bullseye lantern too: the 🔦 Aim light button on the busiest card, then aiming mode.
				if owner.has_method("_start_aim_light"):
					Session.engine.add_effect(c, {"name": "Bullseye lantern (lit)", "src": c.id, "light_uid": "lt_layout", "light_ft": 120, "light_bright": 60, "light_id": "lantern_bullseye", "rounds": 600, "tick_cid": c.id})
					owner._refresh_ui()
					await audit(ui_root, "%s/card-with-lantern/%s" % [tag, c.name], owner)
					owner._start_aim_light()
					await audit(ui_root, "%s/aiming-lantern/%s" % [tag, c.name], owner)
					owner._cancel_mode()
					Session.engine.remove_effects_where(c, func(e): return str(e.get("light_uid", "")) == "lt_layout")
					owner._refresh_ui()
				var stw = owner._open_stash(c.id, oid)
				await audit(ui_root, "%s/storage-empty/%s" % [tag, c.name], owner)
				var st := MapObjects.store_of(MapObjects.by_id(Session.state, oid))
				for id in ["cloak_of_protection", "rope_hempen", "arrows", "gem_50", "potion_healing", "longsword"]:
					Inventory.add(st, id, 3)
				Inventory.give_coins(st, {"gp": 1234, "sp": 56})
				owner.stash_panel.refresh()
				await audit(ui_root, "%s/storage-full/%s" % [tag, c.name], owner)
				stw.close()
				var w = owner._open_sheet(c.id)
				for t in w.tabs.get_tab_count():
					if w.tabs.get_tab_title(t) == "Inventory":
						w.tabs.current_tab = t
						await audit(ui_root, "%s/sheet-inventory-by-chest/%s" % [tag, c.name], owner)
				w.close()
				Session.request({"type": "dm_object", "at": spot})
				for o in MapObjects.at(Session.state, spot):
					MapObjects.remove(Session.engine, o)
				await _frames(1)
				break
		# The crafting window for every PC: no downtime, then a week of it with a project under way.
		if owner.has_method("_open_crafting"):
			for c in Session.state.combatants.values():
				if c.kind != "pc":
					continue
				var cw = owner._open_crafting(c.id)
				await audit(ui_root, "%s/crafting/%s" % [tag, c.name], owner)
				cw.close()
				await _frames(1)
			Session.request({"type": "dm_downtime", "days": 7})
			for c in Session.state.combatants.values():
				var makers: Array = c.get("tools", []).filter(func(t): return not Crafting.recipes_for([t]).is_empty()) if c.kind == "pc" else []
				if makers.is_empty():
					continue
				var t0: String = str(makers[0])
				Inventory.add(c, t0, 1)
				Inventory.give_coins(c, {"gp": 500})
				Session.request({"type": "craft", "cid": c.id, "op": "start", "id": str(Crafting.recipes_for([t0])[0].id), "qty": 2})
				await _frames(1)
				owner.control_cid = c.id
				owner._refresh_ui()
				await audit(ui_root, "%s/card-with-downtime/%s" % [tag, c.name], owner)
				var cw2 = owner._open_crafting(c.id)
				owner.craft_panel._all = true
				owner.craft_panel.refresh()
				await audit(ui_root, "%s/crafting-project/%s" % [tag, c.name], owner)
				cw2.close()
				var sw2 = owner._open_sheet(c.id)
				await audit(ui_root, "%s/sheet-with-crafting/%s" % [tag, c.name], owner)
				sw2.close()
				await _frames(1)
				break
		# Level-up wizard for every PC, walking every step.
		for c in Session.state.combatants.values():
			if c.kind != "pc":
				continue
			var lw = owner._open_level_up(c.id, true)
			await _walk_wizard(lw, ui_root, "%s/level-up/%s" % [tag, c.name], owner)
	else:
		for i in owner.chars.size():
			owner.list_box.select(i)
			owner._on_pick(i)
			var lw = owner._open_level_up()
			await _walk_wizard(lw, ui_root, "%s/level-up/%s" % [tag, owner.chars[i].name], owner)
		# Multiclass path from the first character.
		owner.list_box.select(0)
		owner._on_pick(0)
		var mw = owner._open_level_up()
		var other := ""
		for cid in Data.classes:
			if Rules.class_level(owner.ch, cid) == 0:
				other = cid
				break
		mw.allow_unmet = true
		mw.pick_class(other)
		await _walk_wizard(mw, ui_root, "%s/level-up/multiclass-%s" % [tag, other], owner)

func _walk_wizard(lw, ui_root: Control, label: String, owner: Node) -> void:
	var guard := 0
	while is_instance_valid(lw) and guard < 14:
		await audit(ui_root, "%s/%s" % [label, lw.step_name()], owner)
		if lw.is_last_step():
			break
		lw.next_step(true)
		guard += 1
	if is_instance_valid(lw):
		lw.close()
	await _frames(1)

# ---------------------------------------------------------------- the audit

func audit(root: Control, label: String, battle: Node = null) -> void:
	await _frames(3)
	checked += 1
	var found: Array = []
	var vp: Rect2 = get_viewport().get_visible_rect()
	_walk(root, vp, false, false, found)
	if battle != null and "ui" in battle:
		_hud_overlaps(battle, found)
	if found.is_empty():
		if verbose:
			print("ok   ", label)
		return
	print("FAIL ", label)
	for f in found:
		print("     - ", f)
	issues += found.size()

func _desc(n: Node) -> String:
	var s := n.get_class()
	if n is Label or n is Button:
		s += " \"%s\"" % str(n.text).left(40).replace("\n", " ")
	elif n is RichTextLabel:
		s += " \"%s\"" % n.get_parsed_text().left(40).replace("\n", " ")
	var p := n.get_parent()
	var chain: PackedStringArray = []
	var k := 0
	while p != null and k < 3:
		chain.append(p.get_class() + ("(" + p.name + ")" if not str(p.name).begins_with("@") else ""))
		p = p.get_parent()
		k += 1
	return s + "  in " + " < ".join(chain)

func _walk(n: Node, vp: Rect2, scrolled: bool, reported: bool, found: Array) -> void:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree():
			return
		var r := c.get_global_rect()
		if r.size.x > 0.5 and r.size.y > 0.5:
			if not scrolled and not reported and not _inside(r, vp):
				found.append("off-screen %s  rect=%s  culprit: %s" % [_desc(c), _rs(r), _culprit(c)])
				reported = true
			var p := c.get_parent() as Control
			if p != null and not p is ScrollContainer and p.is_visible_in_tree() and not c.top_level:
				var pr := p.get_global_rect()
				if not _inside(r, pr) and not (p is TabContainer and r.position.y < pr.position.y):
					if not reported:
						found.append("overflows parent %s  rect=%s parent=%s  culprit: %s" % [_desc(c), _rs(r), _rs(pr), _culprit(c)])
					reported = true
			if c is RichTextLabel and not c.scroll_active and not c.fit_content:
				if c.get_content_height() > c.size.y + 2:
					found.append("clipped text %s  content=%d box=%d" % [_desc(c), c.get_content_height(), int(c.size.y)])
			if c is Label and (c.clip_text or c.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING) and c.autowrap_mode == TextServer.AUTOWRAP_OFF:
				var font: Font = c.get_theme_font("font")
				var fs: int = c.get_theme_font_size("font_size")
				var w := font.get_string_size(c.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if w > c.size.x + 2:
					found.append("truncated label %s  text=%d box=%d" % [_desc(c), int(w), int(c.size.x)])
		if c is ScrollContainer:
			scrolled = true
	for ch in n.get_children():
		_walk(ch, vp, scrolled, reported, found)

## Follows the widest (or tallest) child down to whatever is forcing the size.
func _culprit(c: Control) -> String:
	var out: PackedStringArray = []
	var cur: Control = c
	for depth in 12:
		var best: Control = null
		var bm := Vector2.ZERO
		for ch in cur.get_children():
			if ch is Control and ch.visible and not ch.top_level:
				var m: Vector2 = ch.get_combined_minimum_size()
				if best == null or m.x + m.y > bm.x + bm.y:
					best = ch
					bm = m
		if best == null:
			break
		var d := best.get_class()
		if best is Label or best is Button:
			d += " \"%s\"" % str(best.text).left(50).replace("
", " ")
		out.append("%s min=%dx%d" % [d, bm.x, bm.y])
		cur = best
	return " > ".join(out)

## The fixed HUD panels on the battle screen must not cover one another.
func _hud_overlaps(b: Node, found: Array) -> void:
	var panels: Array = []
	for ch in b.ui.get_children():
		if ch is Control and ch.is_visible_in_tree() and (ch is PanelContainer or ch is TabContainer or ch is BoxContainer) and ch != b.tip and ch != b.banner:
			if ch.get_global_rect().size.x > 1:
				panels.append(ch)
	for i in panels.size():
		for j in range(i + 1, panels.size()):
			var a: Rect2 = panels[i].get_global_rect().grow(-1)
			var c: Rect2 = panels[j].get_global_rect().grow(-1)
			# Dialogs float above the HUD on purpose.
			if _floating(panels[i]) or _floating(panels[j]):
				continue
			if a.intersects(c):
				found.append("HUD overlap %s %s  with  %s %s" % [_desc(panels[i]), _rs(a), _desc(panels[j]), _rs(c)])

func _floating(c: Control) -> bool:
	return c is MonsterEditor or c is MapGeneratorPanel or c.has_meta("dialog")

func _inside(r: Rect2, outer: Rect2) -> bool:
	return r.position.x >= outer.position.x - 1.5 and r.position.y >= outer.position.y - 1.5 \
		and r.end.x <= outer.end.x + 1.5 and r.end.y <= outer.end.y + 1.5

func _rs(r: Rect2) -> String:
	return "(%d,%d %dx%d)" % [r.position.x, r.position.y, r.size.x, r.size.y]
