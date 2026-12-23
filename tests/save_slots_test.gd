extends Node
## Adventure save slots, the solo adventure's player view (no DM tools, the party's fog, only the party under
## control, Admin mode bringing the tools back) and the DM tools' settings search.
## Run: Godot --headless --path . res://tests/save_slots_test.tscn   (exit code 1 on failure)

const GAME := "zz save_slots_test (delete me)"
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func pcs() -> Array:
	return Session.engine.all_combatants().filter(func(c): return c.kind == "pc")

func _ready() -> void:
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 2), "town", "safe")
	check(Session.is_solo(), "a solo adventure is a game on this computer only")
	check(GAME in CharacterStore.list_adventures(), "it is listed as an adventure")
	check(CharacterStore.campaign_summary(GAME).adventure, "its save says it is an Adventure game")
	check(CharacterStore.used_slots(GAME) == 0, "no slots used yet")
	check(CharacterStore.list_slots(GAME).size() == CharacterStore.ADVENTURE_SLOTS, "%d slots listed" % CharacterStore.ADVENTURE_SLOTS)

	# --- Saving into slots and loading them.
	var hero: Dictionary = pcs()[0]
	var hid: String = str(hero.get("char_id", ""))
	var start_hp := int(hero.max_hp)
	check(Session.save_slot(1, "at the start"), "saved in slot 1")
	var s1: Dictionary = CharacterStore.list_slots(GAME)[0]
	check(not s1.empty and str(s1.label) == "at the start", "slot 1 holds the save with its note (%s)" % str(s1.get("label", "")))
	check(s1.characters.size() == 2, "slot 1 has the party")
	hero.hp = 3
	Session._save_dirty = true
	check(Session.save_slot(2), "saved in slot 2 (hurt)")
	check(CharacterStore.used_slots(GAME) == 2, "two slots used")
	# A fight blocks saving into a slot.
	Session.state.in_combat = true
	check(Session.slot_save_blocked() != "", "no slot saves during a fight")
	check(not Session.save_slot(3), "slot 3 refused during the fight")
	Session.state.in_combat = false
	check(CharacterStore.list_slots(GAME)[2].empty, "slot 3 still empty")
	# Load slot 1: the hero is back at full health, and the save it replaced is kept as the undo copy.
	check(Session.load_slot(1), "slot 1 loaded")
	var back: Array = pcs()
	check(back.size() == 2, "the party is back (%d)" % back.size())
	var h1: Dictionary = {}
	for c in back:
		if str(c.get("char_id", "")) == hid:
			h1 = c
	check(not h1.is_empty() and int(h1.hp) == start_hp, "slot 1's hero is unhurt (%s/%d)" % [str(h1.get("hp", "?")), start_hp])
	check(FileAccess.file_exists(CharacterStore._campaign_path(GAME) + ".undo"), "the replaced save is kept as the undo copy")
	check(Adventure.on(Session.state), "still on the Adventure map")
	check(Session.load_slot(2), "slot 2 loaded")
	var h2: Dictionary = {}
	for c in pcs():
		if str(c.get("char_id", "")) == hid:
			h2 = c
	check(not h2.is_empty() and int(h2.hp) == 3, "slot 2's hero is hurt (%s)" % str(h2.get("hp", "?")))
	check(not Session.load_slot(5), "an empty slot doesn't load")
	CharacterStore.delete_slot(GAME, 2)
	check(CharacterStore.used_slots(GAME) == 1, "a slot can be deleted")

	# --- The battle screen in a solo adventure: the player's side.
	Session.request({"type": "dm_place_monster", "mid": "goblin", "at": _free_cell()})
	var gob: Dictionary = {}
	for c in Session.engine.all_combatants():
		if c.kind == "monster" and str(c.get("team", "")) == "enemy":   # not the town watch, who turn out on the party's side
			gob = c
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	b.admin_on = false
	b.fog_preview = true
	b._apply_panels()
	for i in 3:
		await get_tree().process_frame
	check(b._solo_adventure(), "the screen knows it's a solo adventure")
	check(b._player_view(), "player view by default")
	check(not b._dm(), "the DM's side isn't shown")
	check(b.dm_box != null and not b.dm_box.visible, "the DM tools are hidden")
	check(not b.dm_stub.visible, "no tab to bring them back")
	check(b.fog_preview, "the fog is the party's view")
	check(b.saves_btn.visible, "the 💾 Saves button shows")
	check(b._can_control(pcs()[0]), "the party can be controlled")
	check(not gob.is_empty() and not b._can_control(gob), "a monster can't")
	var win: DialogPanel = b._open_saves()
	check(win != null and b.saves_panel != null, "the Saves window opens")
	check(b.saves_panel.get_child_count() >= CharacterStore.ADVENTURE_SLOTS, "it lists the slots")
	win.close()
	# Admin mode brings the tools back.
	b._set_admin(true)
	await get_tree().process_frame
	check(b._dm() and b.dm_box.visible, "Admin mode shows the DM tools")
	check(b._can_control(gob), "and the admin can move monsters")
	check(b.fog_preview, "the fog still starts as the party's view")
	# --- Settings search.
	var hits: Array = b.dm_search_hits("fog")
	check(not hits.is_empty(), "\"fog\" finds DM tools (%d)" % hits.size())
	check(hits.any(func(h): return str(h.path).begins_with("Map")), "on the Map tab")
	var rest: Array = b.dm_search_hits("long rest")
	check(rest.any(func(h): return str(h.text) == "Long Rest" and str(h.path).begins_with("Combat")), "\"long rest\" finds the Long Rest button on the Combat tab")
	check(b.dm_search_hits("zzqx nothing").is_empty(), "nonsense finds nothing")
	b.dm_search.text = "cover"
	b._on_dm_search("cover")
	check(b.dm_results.visible and not b.dm_tabs.visible, "typing shows the results instead of the tabs")
	check(b.dm_results_box.get_child_count() > 0, "with result rows")
	# Going to a result: a tool on another tab, inside a folded section.
	var shop: Array = b.dm_search_hits("restock")
	if shop.is_empty():
		shop = b.dm_search_hits("shop")
	check(not shop.is_empty(), "\"shop\" finds the shop tools")
	if not shop.is_empty():
		var node: Control = shop[0].node
		b.dm_tabs.current_tab = 0
		await b.dm_goto(node)
		var tab_ok := false
		var n: Node = node
		while n != null:
			if n == b.dm_tabs.get_current_tab_control():
				tab_ok = true
			n = n.get_parent()
		check(tab_ok, "going to it switches to its tab (%s)" % b.dm_tabs.get_tab_title(b.dm_tabs.current_tab))
		check(node.is_visible_in_tree(), "and opens its sections")
		check(b.dm_search.text == "" and b.dm_tabs.visible, "the search is cleared")
	b._set_admin(false)
	check(b._player_view() and not b.dm_box.visible and b.fog_preview, "Admin mode off: back to the party's view")
	b.queue_free()
	await get_tree().process_frame

	# --- The menu's continue-from-a-slot path.
	Session.leave()
	check(CharacterStore.load_slot(GAME, 1).size() > 0, "slot 1 is still there after leaving")
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.campaign_summary(GAME).is_empty(), "test save deleted")
	check(CharacterStore.used_slots(GAME) == 0, "with its slots")
	print("SAVE SLOTS DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _free_cell() -> Vector2i:
	var eng: CombatEngine = Session.engine
	var p: Vector2i = pcs()[0].pos
	for r in range(3, 12):
		for d in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r)]:
			var q: Vector2i = p + d
			if eng.in_bounds(q) and eng.cell(q) == EngineBase.FLOOR and eng.creature_at(q).is_empty():
				return q
	return p + Vector2i(4, 0)
