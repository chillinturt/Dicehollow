extends Node
## Records the "Dungeon Master basics" tutorial: hosts a real game on localhost (three stand-in players join
## from headless tutorial_bot processes), then walks the DM tools step by step, one screenshot per step.
## Godot --path . res://tests/tutorial/tutorial_dm.tscn -- <out folder>

const Kit = preload("res://tests/tutorial/tutorial_kit.gd")
const PORT := 7791
const GAME := "The Goblin Warrens"

var k: Kit
var b
var bots: Array = []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	get_window().size = Vector2i(1600, 900)
	k = Kit.new(args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("tutorial_dm"))
	add_child(k)
	await _run()
	k.finish()
	for p in bots:
		OS.kill(p)
	Session.leave()
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func T(root: Node, text: String) -> Control:
	return Kit.find_text(root, text)

func _tab(name: String) -> void:
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == name:
			b.dm_tabs.current_tab = t
	b._refresh_dm()

func _section_rect(title: String, upto := "") -> Rect2:
	var h: Control = T(b.dm_box, title)
	if h == null:
		return Rect2()
	var r := Kit.rect_of(h)
	if upto != "":
		var e: Control = T(b.dm_box, upto)
		if e:
			r = r.merge(Kit.rect_of(e))
	return r

## Open a DM toolbox section and scroll it into view.
func _goto(text: String) -> Control:
	var n: Control = null
	for c in b.dm_box.find_children("*", "Control", true, false):
		var t = c.get("text")
		if t != null and str(t).find(text) >= 0:
			n = c
			if c is BaseButton:
				break
	if n:
		b.dm_goto(n)
		await _wait(1.0)
		# Scroll so the section starts at the top of the toolbox, not the bottom.
		var p: Node = n.get_parent()
		while p != null and not p is ScrollContainer:
			p = p.get_parent()
		if p:
			var sc: ScrollContainer = p
			sc.scroll_vertical = int(n.get_global_rect().position.y - sc.get_child(0).get_global_rect().position.y) - 6
		await _wait(0.4)
	return n

## A box from the control with this text, down h pixels, kept inside the toolbox.
func _down(text: String, h: float) -> Rect2:
	var r := Kit.rect_of(T(b.dm_box, text))
	r = Rect2(r.position - Vector2(6, 2), Vector2(Kit.rect_of(b.dm_tabs).size.x - 16, h))
	return r.intersection(Kit.rect_of(b.dm_tabs))

func _launch_bot(who: String, idx: int) -> void:
	var exe := OS.get_executable_path()
	var pid := OS.create_process(exe, ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tests/tutorial/tutorial_bot.tscn", "--", str(PORT), who, str(idx)])
	bots.append(pid)

func _foes() -> Array:
	return Session.state.combatants.values().filter(func(o): return o.team != "party" and not o.get("dead", false))

func _pcs() -> Array:
	return Session.state.combatants.values().filter(func(o): return o.kind == "pc")

# ------------------------------------------------------------------------------------------------

func _run() -> void:
	# ---------------- 1. Hosting
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _wait(1.0)
	await k.title_card("Dungeon Master Basics", "Host a game · add monsters · build encounters for your party · import maps · hand out loot and XP",
		"Welcome to Dicehollow. This short tutorial covers the basics of running a game as the Dungeon Master: hosting, monsters, building encounters for your party, importing maps, and handing out loot and experience.")
	k.chapter = "1 · Hosting"
	m._show_friends()
	await k.step("Play with friends", "On the main menu, choose Play with friends, then Host a game. As the host you are the Dungeon Master: you build the maps, run the monsters and referee the rules.",
		[T(m, "Play with friends"), T(m.right, "Host a game")])
	m._show_host()
	await _wait(0.2)
	for n in m.right.find_children("*", "LineEdit", true, false):
		if n.text == "Dungeon Master" or n.placeholder_text == "Dungeon Master":
			n.text = "Morgan"
		if n.placeholder_text == "The Sunless Citadel" or n.text == "The Sunless Citadel":
			n.text = GAME
			n.text_changed.emit(GAME)
	await k.step("Name your game", "Type your name and a name for the game. Hosting under the same name later carries on where you left off, with its maps, characters and shop. The password is optional.",
		[Kit.union([T(m.right, "Your name").get_parent(), T(m.right, "Password").get_parent()])], {"pos": "bottom-right", "width": 1000})
	await k.step("Players outside your home", "Friends on your home network join with the address shown here. For friends elsewhere, tick the UPnP box to open the port on your router, or use port forwarding or Tailscale.",
		[Kit.union([T(m.right, "UPnP"), T(m.right, "Players in your home")])], {"pos": "bottom-right", "width": 1000})
	await k.step("Start Hosting", "Press Start Hosting to open your table. Players can join as soon as it is open.", [T(m.right, "Start Hosting")], {"pos": "bottom-right", "width": 1000})
	if Session.host("Morgan", GAME, PORT, 26, 16, "", false) != OK:
		push_error("TUTORIAL could not host on port %d" % PORT)
	Session.open_campaign(GAME)
	m.queue_free()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	_launch_bot("Sam", 0)
	_launch_bot("Jess", 2)
	_launch_bot("Rory", 3)
	for i in 120:
		await _wait(0.25)
		if _pcs().size() >= 3:
			break
	await _wait(2.0)
	b._set_tips(false)
	b._refresh_ui()
	_center_party()

	# ---------------- 2. The table
	k.chapter = "2 · Your table"
	_tab("Party")
	await k.step("Your table", "This is your table. The map fills the middle, your DM toolbox sits on the left, and the details panel, log and chat are on the right.",
		[b.dm_box], {"pos": "bottom-right", "width": 760})
	await _goto("Connected players")
	await k.step("Players join", "When players join, their characters appear on the map and in the Party tab, with each player listed under Connected players. Kick or bar anyone from here.",
		[_down("Connected players", 175)], {"pos": "bottom-right", "width": 760})
	await _goto("Players outside your home")
	await k.step("Your address", "The Party tab also shows the address and port your players type in, and says whether players outside your home can reach you.",
		[_down("Players outside your home", 220)], {"pos": "bottom-right", "width": 760})

	# ---------------- 3. Monsters
	k.chapter = "3 · Monsters"
	_tab("Monsters")
	await _wait(0.2)
	var search: LineEdit = b.dm_box.find_children("*", "LineEdit", true, false).filter(func(n): return n.placeholder_text.begins_with("Search the bestiary") and n.is_visible_in_tree()).front()
	search.text = "goblin"
	search.text_changed.emit("goblin")
	await _wait(0.2)
	var il: ItemList = b.mon_list
	for i in il.item_count:
		if il.get_item_text(i).ends_with(" Goblin"):
			il.select(i)
			il.item_selected.emit(i)
			break
	await k.step("Add monsters", "Open the Monsters tab and search the bestiary. Click a monster in the list, then click the map to place it. Every click places another one.",
		[search, il], {"pos": "bottom-right", "width": 760})
	var spots := [Vector2i(9, 4), Vector2i(10, 6), Vector2i(9, 8), Vector2i(11, 7)]
	for i in spots.size():
		Session.request({"type": "dm_place_monster", "mid": "goblin" if i < 3 else "hobgoblin", "at": spots[i]})
	b._cancel_mode()
	b._refresh_ui()
	await k.step("Allies and ambushes", "Tick Place as ally for a friendly creature, or Place hidden for an ambush: hidden monsters stay invisible to the players until you reveal them.",
		[Kit.union([T(b.dm_box, "Place as ally"), T(b.dm_box, "Place hidden")])], {"pos": "bottom-right", "width": 760})
	b._open_monster_editor(b._editor_template("goblin"))
	await k.step("Make your own", "New builds a monster from scratch. Edit or copy starts from any bestiary entry, so a tougher goblin chief takes seconds. Your monsters are marked with a star.",
		[], {"pos": "bottom"})
	for n in b.ui.get_children():
		if n is MonsterEditor:
			n.queue_free()
	await _wait(0.2)

	# ---------------- 4. Encounters for the party
	k.chapter = "4 · Encounters"
	_tab("Map")
	await k.step("The encounter generator", "The fastest way to a fair fight: Generate encounter map, at the top of the Map tab. It builds a map and picks monsters to suit your party.",
		[T(b.dm_box, "Generate encounter map")], {"pos": "bottom-right", "width": 760})
	b._open_map_generator()
	await _wait(0.8)
	var gen: MapGeneratorPanel = null
	for n in b.ui.get_children():
		if n is MapGeneratorPanel:
			gen = n
	gen.settings.types = ["humanoid"]
	gen._rebuild()
	await _wait(0.5)
	# The Goblin Warrens should have goblins in it: reroll the monsters (not the map) until it does.
	for i in 60:
		if gen.summary.get_parsed_text().find("Goblin") >= 0:
			break
		gen.settings.enc_seed = int(gen.settings.get("enc_seed", 0)) + 1
		gen.regenerate()
		await get_tree().process_frame
	await _wait(0.4)
	var gt: TabContainer = gen._find_tabs()
	_gen_tab(gt, "Party")
	await k.step("Built for your party", "Under Party, choose Characters on the map. It reads each hero's level and class to set the XP budget. Untick anyone who's sitting this fight out, or plan ahead with a custom party.",
		[[gt, "Party"], gt], {"pos": "top-right", "width": 700})
	_gen_tab(gt, "Monsters")
	await k.step("Difficulty and mix", "Under Monsters, set the difficulty from Easy to Deadly using the DMG's bands. Party power allows for magic items and strong builds. Then pick a composition, enemy types and how they're placed.",
		[[gt, "Monsters"], gt], {"pos": "top-right", "width": 700})
	await k.step("Check the budget", "The summary shows the XP budget and the monsters picked to fit it. Reroll monsters keeps the map, and New map keeps the monsters. Happy? Apply to table.",
		[gen.summary, T(gen, "Reroll monsters"), T(gen, "Apply to table")], {"pos": "top-left", "width": 640})
	_gen_tab(gt, "Terrain")
	await k.step("Where the fight happens", "Terrain picks the setting: forest, caves, a dungeon, town streets and more. Structures and Environment add buildings, light, fog, hazards and treasure chests.",
		[[gt, "Terrain"], [gt, "Structures"], [gt, "Environment"]], {"pos": "top-right", "width": 700})
	gen._apply()
	await _wait(1.5)
	b._refresh_ui()
	_center_party()
	await k.step("Ready to play", "The new map is on the table, with the monsters placed and the party at its start points. Add as scene instead saves it for later.",
		[], {"pos": "bottom-right", "width": 760})

	# ---------------- 5. Running the fight
	k.chapter = "5 · Combat"
	_tab("Combat")
	b._open_surprise()
	await k.step("Start combat", "In the Combat tab, Start Combat asks first who is surprised, if anyone, for an ambush. Then everyone rolls initiative.",
		[], {"pos": "bottom"})
	if is_instance_valid(b.surprise_win):
		b.surprise_win.close()
	Session.request({"type": "dm_start_combat"})
	for i in 40:
		await _wait(0.25)
		if not b.playing and Session.engine.current().get("kind", "") == "pc":
			break
	await _wait(1.0)
	b._refresh_ui()
	await k.step("Running turns", "The turn order runs along the top. Monsters play automatically, or untick that box to run them yourself. Force next turn, Run AI turn and Undo keep things moving.",
		[_section_rect("Fight", "Monsters play automatically")], {"pos": "bottom-right", "width": 760})
	var foes := _foes()
	if not foes.is_empty():
		b.selected_cid = foes[0].id
		b.selected_ids = [foes[0].id]
		b._refresh_ui()
		await k.step("Inspect and adjust", "Click any token to inspect it. From the details panel you can deal damage, heal, add conditions, or roll saves and checks. Ctrl-click to pick several at once.",
			[b.inspect_box.get_parent()], {"pos": "bottom-left", "width": 760})
	# Let a few turns play out, then finish the fight.
	for i in 30:
		await _wait(0.3)
		if Session.state.get("round", 1) >= 2:
			break
	Session.request({"type": "dm_hp", "cids": _foes().map(func(o): return o.id), "amount": -999})
	await _wait(1.5)
	Session.request({"type": "dm_end_combat"})
	await _wait(0.5)
	b.selected_cid = ""
	b.selected_ids = []
	b.control_cid = ""
	b._refresh_ui()
	_center_party()

	# ---------------- 6. Experience
	k.chapter = "6 · Experience"
	Session.request({"type": "dm_advancement", "mode": "xp"})
	_tab("Party")
	await _goto("Advancement")
	await k.step("Experience points", "The Party tab picks how characters level up: milestones, where you grant levels, or experience points.",
		[T(b.dm_box, "Experience points")], {"pos": "bottom-right", "width": 760})
	await k.step("Award XP", "After a fight, Award defeated foes' XP shares out the XP for every monster beaten. Or type any amount and award it, split or each. Characters with enough XP can then level up.",
		[T(b.dm_box, "Award defeated foes"), T(b.dm_box, "Award XP to")], {"pos": "bottom-right", "width": 760})
	Session.request({"type": "dm_award_encounter"})
	await _wait(0.6)
	b._refresh_ui()

	# ---------------- 7. Loot
	k.chapter = "7 · Loot"
	_tab("Loot")
	await _goto("Give treasure")
	await k.step("Give treasure", "In the Loot tab, give coins or any item to the selected characters, or to the whole party if no one is selected. Split coins evenly shares out the party's purse.",
		[_section_rect("Give treasure", "Give item")], {"pos": "bottom-right", "width": 760})
	await _goto("Shop")
	await k.step("Open a shop", "Open a shop that players can buy from and sell to: pick its kind, prices and how much magic it stocks, then Open. Shop stock puts particular items on its shelves.",
		[_section_rect("Shop", "Open / update")], {"pos": "bottom-right", "width": 760})
	await _goto("Treasure on slain monsters")
	await k.step("Found treasure", "Under House rules, choose which slain monsters carry coins when searched. Chests you place, or that the generator adds, hold loot to suit the party's level.",
		[_down("Treasure on slain monsters", 60)], {"pos": "bottom-right", "width": 760})

	# ---------------- 8. Importing maps
	k.chapter = "8 · Maps"
	_tab("Map")
	await _goto("Background image")
	await k.step("Import a map", "Have a battle map image? In the Map tab, choose Upload, or simply drag the file onto the window. PNG, JPG and WEBP all work.",
		[T(b.dm_box, "Upload"), T(b.dm_box, "Library")], {"pos": "bottom-right", "width": 760})
	Session.request({"type": "dm_clear_map"})
	Session.request({"type": "dm_resize", "w": 20, "h": 14})
	await _wait(0.4)
	var pic := _make_map_picture()
	b._on_bg_file(pic)
	await _wait(1.2)
	await k.step("Line up the grid", "Align grid lines the game's squares up with the picture's: count the squares, box a few, or drag and scale by hand. Put the size in the file name, like Crypt_20x14, and it's done for you.",
		[], {"pos": "top"})
	for n in b.ui.get_children():
		if n is BgAlignPanel:
			n.close()
	await _wait(0.6)
	b._refresh_ui()
	var row := 3
	for p in _pcs():
		Session.request({"type": "move", "cid": p.id, "free": true, "to": Vector2i(4, row)})
		row += 1
	await _wait(0.8)
	b._center_on(_pcs()[0].id)
	await _goto("Paint terrain")
	await k.step("Walls and VTT files", "Paint walls and difficult ground over the picture so the rules know about them. Universal VTT exports (dd2vtt or uvtt) bring their walls, doors and lights in by themselves.",
		[_section_rect("Paint terrain")], {"pos": "bottom-right", "width": 760})
	await _goto("Save & load maps")
	await k.step("Save maps and scenes", "Save a map with its monsters to use again. The Scenes tab holds every map prepared for this game, so you can move the party from the tavern to the dungeon in one click.",
		[_section_rect("Save & load maps"), [b.dm_tabs, "Scenes"]], {"pos": "bottom-right", "width": 760})

	# ---------------- 9. Wrap-up
	k.chapter = "Wrap-up"
	await k.title_card("You're ready to run a game", "Host · Monsters tab · Generate encounter map · Upload a map · Party tab for XP · Loot tab for treasure",
		"That's it. Your game saves as you play, so host it again under the same name to pick up where you left off. Have a great session!")

func _center_party() -> void:
	var p := _pcs()
	if p.is_empty():
		return
	var c := Vector2.ZERO
	for o in p:
		c += Vector2(o.pos)
	c /= p.size()
	var best: Dictionary = p[0]
	for o in p:
		if Vector2(o.pos).distance_to(c) < Vector2(best.pos).distance_to(c):
			best = o
	b._center_on(best.id)

func _gen_tab(gt: TabContainer, name: String) -> void:
	for t in gt.get_tab_count():
		if gt.get_tab_title(t) == name:
			gt.current_tab = t

## A simple painted dungeon picture, 20 x 14 squares of 64 px, saved as Crypt_20x14.png.
func _make_map_picture() -> String:
	const S := 64
	var w := 20
	var h := 14
	var img := Image.create(w * S, h * S, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	img.fill(Color("#1b1712"))
	var rooms := [Rect2i(1, 1, 7, 5), Rect2i(11, 1, 8, 6), Rect2i(1, 8, 6, 5), Rect2i(9, 9, 10, 4), Rect2i(4, 6, 2, 2), Rect2i(8, 3, 3, 2), Rect2i(13, 7, 2, 2)]
	for r in rooms:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c := Color("#8a7d68").darkened(rng.randf_range(0.0, 0.18))
				img.fill_rect(Rect2i(x * S, y * S, S, S), c)
				img.fill_rect(Rect2i(x * S + 6, y * S + 6, S / 2 - 8, S / 2 - 8), c.lightened(0.06))
				img.fill_rect(Rect2i(x * S + S / 2 + 2, y * S + S / 2 + 2, S / 2 - 8, S / 2 - 8), c.darkened(0.05))
	# Grid lines.
	for x in w + 1:
		img.fill_rect(Rect2i(x * S - 1, 0, 2, h * S), Color(0, 0, 0, 1).lerp(Color("#1b1712"), 0.5))
	for y in h + 1:
		img.fill_rect(Rect2i(0, y * S - 1, w * S, 2), Color(0, 0, 0, 1).lerp(Color("#1b1712"), 0.5))
	# A pool, some rubble and a sarcophagus.
	img.fill_rect(Rect2i(14 * S + 8, 2 * S + 8, 3 * S - 16, 2 * S - 16), Color("#2c5d74"))
	img.fill_rect(Rect2i(3 * S + 10, 10 * S + 16, 2 * S - 20, S - 32), Color("#4b4237"))
	for i in 14:
		var p := Vector2i(rng.randi_range(10, 18) * S + rng.randi_range(8, 40), rng.randi_range(9, 12) * S + rng.randi_range(8, 40))
		img.fill_rect(Rect2i(p, Vector2i(14, 12)), Color("#5d5446"))
	var path := OS.get_user_data_dir().path_join("Crypt_20x14.png")
	img.save_png(path)
	return path
