extends Node
## Polish chat 3, the front door: the main menu's Play, the four level-1 starter heroes and the three-step start
## (hero card, name, Start), and the solo player's wording on the battle screen (Journal, no DM tools in the View
## menu, the chat line as a dice roller).
## Run: Godot --headless --path . res://tests/front_door_test.tscn

const GAME := "zz front_door_test (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	CharacterStore.delete_campaign(GAME)
	_starters()
	_fight()
	await _menu()
	await _battle()
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.campaign_summary(GAME).is_empty(), "test save deleted")
	print("FRONT DOOR DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ---------------------------------------------------------------- the starter heroes

func _starters() -> void:
	print("== starter heroes")
	var st: Array = CharacterStore.starters()
	check(st.size() == 4, "four starters (%d)" % st.size())
	check(st.map(func(c): return str(c.starter)) == ["fighter", "cleric", "rogue", "wizard"], "in card order: fighter, cleric, rogue, wizard")
	for ch in st:
		var nm := str(ch.name)
		check(Rules.total_level(ch) == 1, "%s is level 1" % nm)
		check(str(ch.get("id", "x")) == "", "%s is never saved to the character folder (no id)" % nm)
		check(Progression.proficiency_problem(ch) == "", "%s: legal skills (%s)" % [nm, Progression.proficiency_problem(ch)])
		check(Rules.spellbook_problem(ch) == "", "%s: spellbook fits" % nm)
		var info: Dictionary = ch.get("starter_info", {})
		check(str(info.get("style", "")) != "" and int(info.get("difficulty", 0)) in [1, 2, 3] and PortraitTemplates.has(str(info.get("icon", ""))),
			"%s has a play-style line, a difficulty and a portrait icon" % nm)
		check(not Inventory.list(ch).is_empty(), "%s starts with gear" % nm)
		# Point buy: 27 points, every score 8-15.
		var cost := {8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9}
		var pts := 0
		var ok := true
		for k in ch.base_scores:
			var v := int(ch.base_scores[k])
			ok = ok and cost.has(v)
			pts += int(cost.get(v, 99))
		check(ok and pts == 27, "%s uses a 27-point buy (%d)" % [nm, pts])
		# Spells: exactly the cantrips and prepared spells a 1st-level caster gets.
		for e in Rules.derive(ch).casting:
			var counts: Dictionary = e.get("counts", {})
			if counts.is_empty():
				continue
			var mine: Array = ch.get("spells", {}).get(str(e["class"]), [])
			var cantrips := mine.filter(func(s): return int(Data.spell(s).get("level", 0)) == 0).size()
			var leveled := mine.filter(func(s): return int(Data.spell(s).get("level", 0)) > 0).size()
			check(mine.all(func(s): return not Data.spell(s).is_empty()), "%s: every spell exists" % nm)
			check(cantrips == int(counts.cantrips), "%s: %d cantrips of %d" % [nm, cantrips, int(counts.cantrips)])
			check(leveled == int(counts.spells), "%s: %d prepared spells of %d" % [nm, leveled, int(counts.spells)])
	check(st[3].get("spellbook", []).size() == 6, "the wizard's spellbook has the six free spells")
	check(str(st[1].classes[0].subclass) == "life", "the cleric has a domain (Life) at level 1")

# ---------------------------------------------------------------- they can fight

func _fight() -> void:
	print("== starters in a fight")
	var state = EngineBase.new_state(20, 14)
	var eng = CombatEngine.new(state)
	var st: Array = CharacterStore.starters()
	var party: Array = []
	for i in st.size():
		var c: Dictionary = CombatantFactory.from_character(eng.new_id("p"), st[i], 1)
		c.pos = Vector2i(2, 2 + i * 2)
		state.combatants[c.id] = c
		party.append(c)
	for c in party:
		check(int(c.hp) > 0 and int(c.ac) >= 10, "%s: %d HP, AC %d" % [c.name, int(c.hp), int(c.ac)])
	check(int(party[0].ac) >= 19, "the fighter's chain mail, shield and Defense give AC 19+ (%d)" % int(party[0].ac))
	for i in 2:
		var g: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
		g.pos = Vector2i(10, 4 + i * 3)
		state.combatants[g.id] = g
	eng.start_combat()
	var ids := {}
	for c in party:
		for a in eng.get_actions(c):
			ids[str(a.id)] = true
	check(ids.keys().any(func(k): return str(k).contains("longsword")), "the fighter has a longsword attack")
	check(ids.has("spell:healing_word") or ids.keys().any(func(k): return str(k).contains("healing_word")), "the cleric can cast Healing Word")
	check(ids.keys().any(func(k): return str(k).contains("magic_missile")), "the wizard can cast Magic Missile")
	check(ids.keys().any(func(k): return str(k).contains("rapier")), "the rogue has a rapier attack")

# ---------------------------------------------------------------- the main menu

func _texts(n: Node, out: Array) -> void:
	if n is Button or n is Label:
		out.append(str(n.text))
	for c in n.get_children():
		_texts(c, out)

func _menu() -> void:
	print("== main menu")
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames()
	var t: Array = []
	_texts(m, t)
	for want in ["▶  Play", "Adventures", "Characters", "Play with friends", "Options", "Quit"]:
		check(t.has(want), "the menu has %s" % want)
	check(not t.has("Solo Test Battle") and not t.has("Host a Game (DM)"), "Solo Test Battle and Host sit under Characters and Play with friends")
	check(t.has("Explore an endless land, fight, loot, level up. Press Play."), "the welcome is one line")
	var saved: Array = CharacterStore.list_adventures()
	if saved.is_empty():
		check(m.play_sub.text == "Start your first adventure", "Play: start the first adventure")
	else:
		check(m.play_sub.text == "Continue \"%s\"" % str(saved[0]), "Play: continue the last adventure (%s)" % m.play_sub.text)
	m._show_characters()
	t = []
	_texts(m.right, t)
	check(t.has("⚔  Test a character") and t.has("✎  Make and edit characters"), "Characters: edit, or test a character")
	m._show_solo()
	t = []
	_texts(m.right, t)
	check(t.has("Test a character"), "the practice fight is called Test a character")
	m._show_friends()
	t = []
	_texts(m.right, t)
	check(t.has("👑  Host a game (Dungeon Master)") and t.has("🔗  Join a game"), "Play with friends: host or join")
	m._show_options()
	check(m.right.find_children("*", "HSlider", true, false).size() == 2, "Options: sound and music volume sliders")
	# New adventure: four cards, the fighter picked, the name follows the card until typed over.
	m._show_new_adventure()
	await _frames()
	check(m.new_cards.size() == 4, "four hero cards (%d)" % m.new_cards.size())
	check(m.new_pick == 0 and m.new_cards[0].button_pressed, "the fighter is picked to start with")
	var name_box: LineEdit = null
	for le in m.right.find_children("*", "LineEdit", true, false):
		if le.placeholder_text == "Your hero's name":
			name_box = le
	check(name_box != null and name_box.text == "Torva Ironhand", "the name is filled from the card")
	m.new_cards[3].pressed.emit()
	check(m.new_pick == 3 and m.new_cards[3].button_pressed and not m.new_cards[0].button_pressed, "picking the wizard card marks it")
	check(name_box.text == "Mira Quickwick", "the name follows the card")
	name_box.text = "Zed"
	name_box.text_changed.emit("Zed")
	m.new_cards[2].pressed.emit()
	check(name_box.text == "Zed", "a typed name stays when the card changes")
	check(m.right.find_child("StartButton", true, false) != null, "a Start button")
	var opt_heads: Array = m.right.find_children("*", "Button", true, false).filter(func(b): return b.has_meta("section_key") and str(b.get_meta("section_key")) == "menu.adv_options")
	check(opt_heads.size() == 1, "where to set out and resting sit under Adventure options")
	t = []
	_texts(m.right, t)
	check(t.has("Make my own hero") and t.has("Bring a party"), "Make my own hero and Bring a party links")
	m._show_party()
	check(m.right.find_children("*", "CheckBox", true, false).size() >= 4, "Bring a party lists characters to tick")
	var groups: Array = MENU.picker_groups(m._all_characters(), CharacterLibrary.blank())
	check(groups.any(func(g): return g.title == "Starter heroes (level 1)" and g.items.size() == 4), "the pickers list the starters in their own group")
	# The party a card sets out with: the picked hero first, renamed, then the other three.
	var party: Array = MENU.starter_party(CharacterStore.starters(), 2, "  Kit  ")
	check(party.size() == 4 and party[0].name == "Kit" and str(party[0].starter) == "rogue", "the picked hero leads the party under the typed name")
	check(party.slice(1).map(func(c): return str(c.starter)) == ["fighter", "cleric", "wizard"], "the other three come along")
	m.queue_free()
	await _frames(1)

# ---------------------------------------------------------------- the solo player's battle screen

func _battle() -> void:
	print("== solo wording")
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Hero"), "town", "safe")
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	check(pcs.size() == 4, "four heroes set out (%d)" % pcs.size())
	check(pcs.any(func(c): return str(c.name) == "Hero"), "the hero has the typed name")
	check(Adventure.start_kind(Session.state.stream) == "town", "the default start is a town")
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	if b.admin_on:
		b._set_admin(false)
		await _frames(1)
	var pm: PopupMenu = b.view_menu.get_popup()
	check(pm.get_item_index(0) == -1, "no DM tools item in the View menu")
	check(pm.get_item_index(12) >= 0, "Admin mode is still there, under Advanced")
	var adv := -1
	for i in pm.item_count:
		if pm.is_item_separator(i) and pm.get_item_text(i) == "Advanced":
			adv = i
	check(adv >= 0 and adv < pm.get_item_index(12), "an Advanced heading above Admin mode")
	check(b.notes_btn.text == "📜 Journal", "Notes is the Journal (%s)" % b.notes_btn.text)
	check(not b.quests_btn.tooltip_text.contains("Write and run"), "the Quests tooltip has no DM wording")
	check(not b.chat_to.visible, "no whisper picker with nobody else here")
	check(b.chat_in.placeholder_text.begins_with("Roll dice"), "the chat line is a dice roller")
	b._set_admin(true)
	await _frames(1)
	check(b.notes_btn.text == "📜 Notes" and b.quests_btn.tooltip_text.contains("Write and run"), "Admin mode brings the DM wording back")
	b._set_admin(false)
	await _frames(1)
	check(b.notes_btn.text == "📜 Journal", "and Admin off takes it away again")
	b._open_notes()
	await _frames(1)
	check(b.notes_win.title_lbl.text.contains("Journal"), "the window is the Journal (%s)" % b.notes_win.title_lbl.text)
	check(b.notes_panel.tabs.is_tab_hidden(2), "no Handouts tab in solo play")
	b.queue_free()
	await _frames(1)
	Session.leave()
