extends Node
## The main menu's Adventure screen: a new solo adventure is an offline game on an Adventure map, saved under its
## name, and the same name continues it with the party as it was left.
## Run: Godot --headless --path . res://tests/adventure_menu_test.tscn

const GAME := "zz adventure_menu_test (delete me)"
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	var heroes: Array = CharacterStore.premades().slice(0, 2)
	MainMenu._start_adventure(GAME, heroes, "town", "inn")
	var st: Dictionary = Session.state
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	check(Adventure.on(st), "the map is an Adventure map")
	check(Adventure.start_kind(st.stream) == "town", "it sets out from the chosen start (%s)" % Adventure.start_kind(st.stream))
	check(pcs.size() == 2, "both heroes are on the map (%d)" % pcs.size())
	check(pcs.all(func(c): return int(c.owner) == 1), "the solo player controls them")
	check(Session.advancement() == "xp", "it levels by XP")
	check(Session.campaign_name == GAME, "the game has the adventure's name")
	check(not CharacterStore.campaign_summary(GAME).is_empty(), "it is saved straight away")
	var names: Array = pcs.map(func(c): return str(c.name))
	Session.leave()
	check(Session.campaign_name == "", "leaving closes it")
	# Continue: the menu's path for a name with a save.
	Session.start_offline("You", 20, 12)
	Session.game_name = GAME
	Session.open_campaign(GAME)
	var back: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	check(back.size() == 2, "continuing brings the party back (%d)" % back.size())
	check(back.all(func(c): return str(c.name) in names), "the same heroes")
	check(Adventure.on(Session.state), "on the Adventure map")
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.campaign_summary(GAME).is_empty(), "test save deleted")
	print("ADVENTURE MENU DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
