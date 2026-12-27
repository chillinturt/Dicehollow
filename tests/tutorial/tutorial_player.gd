extends Node
## Records the "Player basics" tutorial: builds a character in the real character builder, then joins a
## real game hosted on localhost by a headless stand-in DM (tutorial_host), and plays a first fight.
## Godot --path . res://tests/tutorial/tutorial_player.tscn -- <out folder>

const Kit = preload("res://tests/tutorial/tutorial_kit.gd")
const PORT := 7792
const HERO := "Kestrel"

var k: Kit
var b
var host_pid := -1
var me := ""          # my character's combatant id

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	get_window().size = Vector2i(1600, 900)
	k = Kit.new(args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("tutorial_player"))
	add_child(k)
	await _run()
	k.finish()
	_cmd("quit")
	await _wait(0.5)
	if host_pid > 0:
		OS.kill(host_pid)
	get_tree().quit()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func T(root: Node, text: String) -> Control:
	return Kit.find_text(root, text)

func _cmd(c: String) -> void:
	var path := "user://tut_cmd.txt"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	f.seek_end()
	f.store_line(c)
	f.close()

func _tab(tabs: TabContainer, title: String) -> void:
	for t in tabs.get_tab_count():
		if tabs.get_tab_title(t) == title:
			tabs.current_tab = t

## The screen rect of a map square.
func _cell_rect(cell: Vector2i, grow := 0.0) -> Rect2:
	var xf: Transform2D = b.get_viewport().get_canvas_transform()
	var a: Vector2 = xf * (Vector2(cell) * b.stage.CELL)
	var z: Vector2 = xf * (Vector2(cell + Vector2i.ONE) * b.stage.CELL)
	return Rect2(a, z - a).grow(grow)

func _mine() -> Dictionary:
	return Session.vengine.C(me) if me != "" else {}

func _foes() -> Array:
	return Session.vengine.all_combatants().filter(func(o): return o.team != "party" and not o.get("dead", false) and int(o.get("hp", 0)) > 0)

func _my_turn() -> bool:
	return Session.state.get("in_combat", false) and str(Session.vengine.current().get("id", "")) == me and not b.playing

func _hover(cell: Vector2i) -> void:
	var r := _cell_rect(cell)
	get_viewport().warp_mouse(r.get_center())
	await get_tree().process_frame
	b._preview_at(cell)

# ------------------------------------------------------------------------------------------------

func _run() -> void:
	# Start the stand-in DM.
	host_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tests/tutorial/tutorial_host.tscn", "--", str(PORT)])
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _wait(1.0)
	await k.title_card("Player Basics", "Make a character · join your DM's game · fight your first battle",
		"Welcome to Dicehollow. This short tutorial is for players: making a character, joining your Dungeon Master's game, and playing your first fight.")

	# ---------------- 1. Character creation
	k.chapter = "1 · Your character"
	m._show_characters()
	await k.step("Characters", "Start on the main menu with Characters, then Make and edit characters. Ready-made heroes are there too if you want to jump straight in.",
		[T(m, "Characters"), T(m.right, "Make and edit characters")])
	m.queue_free()
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _wait(0.8)
	ce._new_char()
	await _wait(0.3)
	await k.step("A new character", "Press New. The builder walks you through the tabs from left to right, and the sheet on the right updates as you go.",
		[T(ce, "＋ New"), [ce.tabs, "Basics"]], {"pos": "bottom-right", "width": 760})
	ce.ch.name = HERO
	ce.ch.race = "elf"
	ce.ch.subrace = "wood"
	ce.ch.race_asi_choice = []
	ce.ch.alignment = "cg"
	ce._rebuild()
	_tab(ce.tabs, "Basics")
	await _wait(0.3)
	await k.step("Basics", "On Basics, give your hero a name, then pick a race, a background and an alignment. Each choice lists what it grants, such as darkvision, skills or extra languages.",
		[ce.tabs], {"pos": "bottom-right", "width": 700})
	_tab(ce.tabs, "Classes & Feats")
	await k.step("Class", "Classes sets your class and level. Fighters, rogues, wizards, clerics: twelve classes plus the artificer, each with its subclasses. You can multiclass later.",
		[ce.tabs], {"pos": "bottom-right", "width": 700})
	_tab(ce.tabs, "Abilities")
	await k.step("Ability scores", "Abilities sets your six scores, with the standard array, point buy or rolled dice. Put the highest in what your class uses most: Strength for a fighter, Intelligence for a wizard.",
		[ce.tabs], {"pos": "bottom-right", "width": 700})
	ce.ch.skills = ["acrobatics", "survival"]
	ce._rebuild()
	_tab(ce.tabs, "Skills")
	await k.step("Skills", "Skills is where you choose the proficiencies your class lets you pick: two for a fighter. The ones your background and race already give you are ticked for you.",
		[ce.tabs], {"pos": "bottom-right", "width": 700})
	_tab(ce.tabs, "Inventory")
	if ce.tabs.get_tab_title(ce.tabs.current_tab) != "Inventory":
		_tab(ce.tabs, "Gear")
	await k.step("Equipment", "Your class and background starting gear is already packed: armor, weapons and an adventurer's kit. Swap anything you like.",
		[ce.tabs], {"pos": "bottom-right", "width": 700})
	_tab(ce.tabs, "Spells")
	await k.step("Spells", "Spellcasters pick their cantrips and spells on Spells. A fighter has none, so this tab stays empty for now.",
		[[ce.tabs, "Spells"]], {"pos": "bottom-right", "width": 700})
	ce._save()
	await _wait(0.6)
	await k.step("Save your hero", "Press Save Character. Level Up walks you through every new level later: hit points, features, feats and spells.",
		[T(ce, "Save Character"), T(ce, "Level Up")], {"pos": "bottom-right", "width": 700})
	ce.queue_free()
	await _wait(0.3)

	# ---------------- 2. Joining the DM's game
	k.chapter = "2 · Joining a game"
	m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _wait(0.8)
	m._show_friends()
	await k.step("Play with friends", "When your Dungeon Master is hosting, choose Play with friends, then Join a game.",
		[T(m, "Play with friends"), T(m.right, "Join a game")])
	m._show_join()
	await _wait(0.3)
	var lines: Array = m.right.find_children("*", "LineEdit", true, false)
	lines[0].text = "Alex"
	lines[1].text = "127.0.0.1"
	for n in m.right.find_children("*", "SpinBox", true, false):
		n.value = PORT
	var opt: OptionButton = m.right.find_children("*", "OptionButton", true, false)[0]
	for i in opt.item_count:
		if opt.get_item_text(i).begins_with(HERO):
			opt.select(i)
			opt.item_selected.emit(i)
	await k.step("Join a Game", "Type your name and the address and port your DM gives you. You can paste them as address colon port. Add the password if there is one, and pick your character.",
		[Kit.union([T(m.right, "Your name").get_parent(), opt])], {"pos": "bottom-right", "width": 1000})
	await k.step("Join", "Press Join. Your character travels with you into the DM's game, and the DM can see your sheet.",
		[T(m.right, "Join")], {"pos": "bottom-right", "width": 1000})
	# Join for real.
	var ch: Dictionary = {}
	for c in CharacterStore.list_characters():
		if str(c.name) == HERO:
			ch = c
	m.queue_free()
	var ok := [false]
	Session.joined.connect(func(): ok[0] = true, CONNECT_ONE_SHOT)
	Session.join("127.0.0.1", PORT, "Alex", ch, "")
	for i in 120:
		await _wait(0.25)
		if ok[0]:
			break
	if not ok[0]:
		push_error("TUTORIAL join failed")
		return
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _wait(1.5)
	for c in Session.state.combatants.values():
		if int(c.get("owner", 0)) == multiplayer.get_unique_id():
			me = str(c.id)
	_cmd("setup")
	await _wait(2.5)
	b.control_cid = me
	b.selected_cid = me
	b._refresh_ui()
	b._center_on(me)
	await _wait(0.8)

	# ---------------- 3. At the table
	k.chapter = "3 · At the table"
	var mine := _mine()
	await k.step("You're in", "You're at the table. Your token is on the map, and your DM sees the same map, along with everything you can't.",
		[_cell_rect(Vector2i(mine.pos), 4)], {"pos": "bottom-right", "width": 700})
	await k.step("Your character", "Bottom left is your character: hit points, armor class and speed. Below the map is your hotbar, with every attack, spell and action you have.",
		[b.card_box, b.hotbar], {"pos": "top-right", "width": 700})
	# ---------------- 4. Combat
	k.chapter = "4 · Your first fight"
	_cmd("combat")
	for i in 80:
		await _wait(0.25)
		if _my_turn():
			break
	b.control_cid = me
	b._refresh_ui()
	b._center_on(me)
	await _wait(0.8)
	await k.step("Roll for initiative", "When the DM starts a fight, everyone rolls initiative. The turn order runs along the top, and the glowing card is whoever acts now.",
		[b.init_row], {"pos": "bottom-right", "width": 700})
	await k.step("Your turn", "On your turn you get a move, one action, maybe a bonus action, and one reaction a round. What you have left shows here. The guide on the right reminds you how.",
		[b.econ_lbl, b.end_btn], {"pos": "top-right", "width": 700})
	# Walk up to the nearest goblin: a free square beside it, on our side.
	var foes := _foes()
	foes.sort_custom(func(x, y): return Vector2(x.pos).distance_to(Vector2(_mine().pos)) < Vector2(y.pos).distance_to(Vector2(_mine().pos)))
	if not foes.is_empty():
		var fp := Vector2i(foes[0].pos)
		var mp := Vector2i(_mine().pos)
		var dest := fp
		var best := 1e9
		for d in [Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, -1), Vector2i(1, 1)]:
			var c: Vector2i = fp + d
			if Session.vengine.cell(c) != EngineBase.FLOOR or not Session.vengine.creature_at(c).is_empty():
				continue
			var dist := Vector2(c).distance_to(Vector2(mp))
			if dist < best:
				best = dist
				dest = c
		if dest != fp and Vector2(dest).distance_to(Vector2(mp)) > 0.5:
			await _hover(dest)
			await _wait(0.3)
			await k.step("Moving", "To move, click a square. The highlighted path shows the way your hero will walk, and your speed in feet is how far you can go each turn. A red path means an enemy gets a free swing.",
				[_cell_rect(dest, 4)], {"pos": "bottom-left", "width": 700})
			Session.request({"type": "move", "cid": me, "to": dest})
			for i in 20:
				await _wait(0.2)
				if not b.playing and Vector2i(_mine().pos) == dest:
					break
			await _wait(0.6)
	# Aim the first weapon at that goblin.
	foes = _foes()
	foes.sort_custom(func(x, y): return Vector2(x.pos).distance_to(Vector2(_mine().pos)) < Vector2(y.pos).distance_to(Vector2(_mine().pos)))
	var weapon: Dictionary = {}
	for a in Session.vengine.get_actions(_mine()):
		if a.kind == "weapon" and a.enabled:
			weapon = a
			break
	if not weapon.is_empty() and not foes.is_empty():
		b._on_action_pressed(weapon)
		await _wait(0.2)
		await _hover(Vector2i(foes[0].pos))
		await k.step("Attack", "To attack, click a weapon on your hotbar, or press its number key, then hover over a target. The tip shows your chance to hit and the damage. Click the target to swing.",
			[_cell_rect(Vector2i(foes[0].pos), 4)], {"pos": "bottom-left", "width": 700})
		b._on_left_click(Vector2i(foes[0].pos), false)
		await _wait(0.4)
		if b.mode == "target":
			b._confirm_targets()
		await _wait(0.5)
		await k.step("The dice roll", "The dice roll for you, and the result floats over the target. Every roll is written in the log on the right, so the whole table can see what happened.",
			[], {"pos": "bottom-left", "width": 700})
	await k.step("End your turn", "When you're done, press End Turn, or the E key. Auto Turn lets the game play a turn for you if you're ever unsure.",
		[b.end_btn], {"pos": "top-right", "width": 700})
	b.end_btn.pressed.emit()
	# Let the fight run, with Auto Turn on our own turns, then the DM wraps it up.
	for i in 120:
		await _wait(0.3)
		if _foes().is_empty() or int(Session.state.get("round", 1)) >= 2:
			break
		if _my_turn():
			Session.request({"type": "ai_turn", "cid": me})
			await _wait(1.0)
	_cmd("win")
	await _wait(3.0)
	b._refresh_ui()

	# ---------------- 5. After the fight
	k.chapter = "5 · After the fight"
	var inv = b._open_inventory(me)
	await _wait(0.8)
	await k.step("Loot and inventory", "Treasure the DM hands out lands in your pack. Search fallen foes and open chests for more. Your inventory is where you equip, use and drink things.",
		[], {"pos": "bottom-right", "width": 700})
	if is_instance_valid(inv):
		inv.close()
	var sh = b._open_sheet(me)
	await _wait(0.8)
	await k.step("Your sheet", "Press C, or the Sheet button, any time for your full character sheet: abilities, skills, features and spells, always up to date.",
		[], {"pos": "bottom-right", "width": 700})
	if is_instance_valid(sh):
		sh.queue_free()
	_cmd("level")
	await _wait(2.0)
	var lw = b._open_level_up(me)
	await _wait(1.0)
	await k.step("Level up", "When you earn enough XP, or the DM grants a level, Level Up walks you through it one step at a time: new hit points, features and choices.",
		[], {"pos": "bottom-right", "width": 700})
	if is_instance_valid(lw):
		lw.queue_free()
	k.chapter = "Wrap-up"
	await k.title_card("Have fun out there!", "Characters to build · Play with friends to join · click to move · hotbar to act · End Turn",
		"That's all you need to start. Your character is saved on your computer and comes with you to every game. Have fun!")
