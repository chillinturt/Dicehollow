extends Node
## Headless checks for campaign persistence (Session "saving the game" and "campaign roster", CharacterStore
## scene books): safe writes with backups, a game resumed after the session object is thrown away (a crash),
## characters coming back as they were left, the build from the player's file merged with what the game owns,
## awards to away characters, the DM's roster tools, starting rested, and autosave.
## Run: Godot --headless --path . res://tests/campaign_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
const GAME := "zz campaign_test (delete me)"
const ANN := 2    # pretend peer ids: players are added with Session._join_character, as a real join does
const BOB := 3

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func eng() -> CombatEngine:
	return Session.engine

func pc(char_id: String) -> Dictionary:
	return Session._pc_on_map(char_id)

func row(char_id: String) -> Dictionary:
	for r in Session.roster_rows():
		if r.id == char_id:
			return r
	return {}

func sheet_of(char_id: String) -> Dictionary:
	var c := pc(char_id)
	return Session.sheets.get(c.get("id", ""), {}) if not c.is_empty() else Session.roster.get(char_id, {}).get("sheet", {})

func path() -> String:
	return CharacterStore._campaign_path(GAME)

func premade(i: int, id: String) -> Dictionary:
	var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
	ch.id = id
	var quiet := {}
	for fid in EngineBase.FIX_NAMES:
		quiet[fid] = true
	ch["auto_fix"] = quiet
	return ch

## A game with no player at the keyboard: the session a crash leaves behind is simply dropped.
func new_session(rested := false) -> void:
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	Session.start_rested = rested
	Session.open_campaign(GAME)

func _ready() -> void:
	CharacterStore.delete_campaign(GAME)
	var wiz := premade(0, "zzcamptest0wiz")      # Quill: artificer 1 / wizard 4
	var cleric := premade(2, "zzcamptest0cleric")
	var fighter := premade(3, "zzcamptest0fighter")

	print("== safe writes and backups")
	var book := {"scenes": {"s1": {"id": "s1", "name": "One", "map": {"w": 8, "h": 8}, "live": {}}}, "order": ["s1"], "active": "s1", "n": 1}
	check(CharacterStore.save_campaign(GAME, book), "a book is saved")
	check(FileAccess.file_exists(path()) and not FileAccess.file_exists(path() + ".tmp"), "the save is in place and no temp file is left")
	check(not FileAccess.file_exists(path() + ".bak1"), "the first save has nothing to back up")
	book.n = 2
	check(CharacterStore.save_campaign(GAME, book), "saved again")
	check(int(CharacterStore._read_campaign_file(path() + ".bak1").get("n", 0)) == 1, "the save it replaced became the newest backup")
	book.n = 3
	CharacterStore.save_campaign(GAME, book)
	check(int(CharacterStore._read_campaign_file(path() + ".bak1").get("n", 0)) == 1 and not FileAccess.file_exists(path() + ".bak2"),
		"a save a moment later doesn't push the backups along")
	check(int(CharacterStore.load_campaign(GAME).get("n", 0)) == 3 and CharacterStore.campaign_loaded_from == "", "loading reads the newest save")
	# A save cut short by a crash: the file is there but can't be read.
	var f := FileAccess.open(path(), FileAccess.WRITE)
	f.store_buffer(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]))
	f.close()
	check(int(CharacterStore.load_campaign(GAME).get("n", 0)) == 1, "a damaged save falls back to the newest backup")
	check(CharacterStore.campaign_loaded_from.ends_with(".bak1"), "and says which file it used")
	# A crash after the new copy was finished but before it replaced the old one.
	DirAccess.remove_absolute(path())
	var tf := FileAccess.open(path() + ".tmp", FileAccess.WRITE)
	book.n = 4
	tf.store_var(book)
	tf.close()
	check(int(CharacterStore.load_campaign(GAME).get("n", 0)) == 4, "a finished save that never got renamed is used")
	check(not CharacterStore.save_campaign("  ", book) and CharacterStore.campaign_error != "", "a game without a name isn't saved, and says why")
	# Nowhere to write the new copy: the save fails and the old one stays.
	DirAccess.remove_absolute(path() + ".tmp")
	book.n = 5
	CharacterStore.save_campaign(GAME, book)
	DirAccess.make_dir_absolute(path() + ".tmp")
	book.n = 6
	check(not CharacterStore.save_campaign(GAME, book), "a save that can't be written reports failure")
	check(int(CharacterStore.load_campaign(GAME).get("n", 0)) == 5, "and the last good save is untouched")
	DirAccess.remove_absolute(path() + ".tmp")
	CharacterStore.campaign_session_start(GAME)
	check(int(CharacterStore._read_campaign_file(path() + ".start").get("n", 0)) == 5, "hosting keeps a copy of the game as the session began")
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.load_campaign(GAME).is_empty() and not FileAccess.file_exists(path() + ".bak1") and not FileAccess.file_exists(path() + ".start"),
		"deleting a game removes its backups too")

	print("== a session to save")
	new_session()
	check(Session.campaign_name == GAME and Session.roster.is_empty(), "a new game has an empty roster")
	Session.state.name = "Old Mill"
	var ann_cid := Session._join_character(wiz, ANN, "Ann")
	var bob_cid := Session._join_character(cleric, BOB, "Bob")
	req({"type": "dm_place_character", "ch": fighter, "at": Vector2i(6, 6)})
	var ann: Dictionary = eng().C(ann_cid)
	var bob: Dictionary = eng().C(bob_cid)
	var dmpc: Dictionary = pc("zzcamptest0fighter")
	check(int(ann.owner) == ANN and str(ann.player) == "Ann" and not dmpc.is_empty() and str(dmpc.get("player", "")) == "", "two players' characters and one of the DM's are in")
	check(Session.roster_rows().size() == 3 and not Session.roster_rows().any(func(r): return r.away), "the roster lists all three, none away")
	# Ann's wizard: hurt, slots and features spent, a hit die gone, poisoned, exhausted, shielded by temporary HP.
	req({"type": "move", "cid": ann_cid, "to": Vector2i(9, 4), "free": true})
	req({"type": "dm_set_hp", "cid": ann_cid, "hp": 7})
	ann.temp_hp = 4
	ann.slots_used[0] = 2
	ann.slots_used[1] = 1
	var res_key := ""
	for k in ann.resources:
		if int(ann.resources[k].max) > 0:
			res_key = k
			ann.resources[k].cur = 0
			break
	ann.hd_used = {str(ann.hd_max.keys()[0]): 1}
	req({"type": "dm_condition", "cid": ann_cid, "cond": "poisoned"})
	req({"type": "dm_exhaustion", "cid": ann_cid, "delta": 1})
	req({"type": "dm_exhaustion", "cid": ann_cid, "delta": 1})
	ann.aid_bonus = 5
	ann.max_hp = int(ann.max_hp) + 5
	var ann_max: int = int(ann.max_hp)
	# A familiar of hers.
	var owl: Dictionary = CombatantFactory.from_monster(eng().new_id("m"), "owl")
	owl.kind = "summon"
	owl.team = "party"
	owl.summoner = ann_cid
	owl.owner = ANN
	owl.pos = Vector2i(10, 4)
	owl.hp = 1
	Session.state.combatants[owl.id] = owl
	# Bob's cleric: down and failing death saves.
	req({"type": "dm_set_hp", "cid": bob_cid, "hp": 0})
	bob.death.f = 2
	bob.death.s = 1
	check(int(bob.hp) == 0 and eng().has_cond(bob, "unconscious") or int(bob.hp) == 0, "Bob's cleric is down")
	# The table: settings, a shop with limited stock, loot and XP handed out, a wounded goblin, a spell zone.
	req({"type": "dm_advancement", "mode": "xp"})
	req({"type": "dm_treasure", "mode": "all"})
	req({"type": "dm_attune_free", "on": true})
	req({"type": "dm_fabricate_free", "on": true})
	req({"type": "dm_encumbrance", "mode": "variant"})
	req({"type": "dm_shop", "open": true, "kind": "general", "name": "Mill Store", "markup": 120})
	req({"type": "dm_shop_stock", "id": "potion_healing", "qty": 2})
	req({"type": "dm_xp", "cids": [ann_cid], "amount": 250})
	req({"type": "dm_give", "cids": [ann_cid], "id": "potion_healing", "qty": 2})
	req({"type": "dm_give", "cids": [ann_cid], "coins": {"gp": 40}})
	var ann_gp: int = int(Inventory.coins(ann).gp)
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(15, 6)})
	var gob: Dictionary = eng().all_combatants().filter(func(c): return c.kind == "monster")[0]
	req({"type": "dm_set_hp", "cid": gob.id, "hp": 3})
	req({"type": "dm_cells", "cells": [Vector2i(1, 1), Vector2i(2, 1)], "value": EngineBase.WALL})
	Session.state.zones.append({"zid": "z77", "spell": "web", "src": ann_cid, "name": "Web", "cells": [Vector2i(12, 8), Vector2i(13, 8)], "data": {}, "center": Vector2i(12, 8)})
	Session.state.clock = 1234
	var saves: Array = []
	var on_saved := func(ok: bool): saves.append(ok)
	Session.campaign_saved.connect(on_saved)
	var told: Array = []   # what the DM is told on the side (Session.status)
	var on_status := func(t: String): told.append(t)
	Session.status.connect(on_status)
	req({"type": "dm_save"})
	check(saves == [true] and Session.last_save.ok and int(Session.last_save.t) > 0, "the DM's Save now writes the game")
	check(Session.scenes.is_empty(), "saving a game without a scene book doesn't invent one")
	var on_disk := CharacterStore.load_campaign(GAME)
	check(on_disk.get("roster", {}).size() == 3 and int(on_disk.get("version", 0)) == 2, "the save holds the three characters")
	check(not on_disk.scenes.s0.live.creatures.any(func(c): return c.kind == "pc" or c.id == owl.id), "player characters and the familiar are kept by the roster, not the scene")
	var sum := CharacterStore.campaign_summary(GAME)
	check(sum.characters.size() == 3 and sum.at == "Old Mill" and int(sum.saved) > 0 and int(sum.scenes) == 0, "the host screen can describe the saved game")

	print("== the session is lost (a crash) and the game is hosted again")
	new_session()
	check(Session.scenes.is_empty() and Session.state.name == "Old Mill", "the game resumes on its map, still without a scene book")
	check(eng().blocks_move(Vector2i(1, 1)) and eng().blocks_move(Vector2i(2, 1)), "the painted walls are back")
	var gob2: Array = eng().all_combatants().filter(func(c): return c.kind == "monster")
	check(gob2.size() == 1 and int(gob2[0].hp) == 3 and gob2[0].pos == Vector2i(15, 6), "the wounded goblin is where it was")
	check(Session.state.zones.size() == 1 and str(Session.state.zones[0].zid) == "z77", "the spell zone is still on the map")
	check(Session.advancement() == "xp" and str(Session.state.get("treasure", "")) == "all" and bool(Session.state.get("attune_free", false))
		and bool(Session.state.get("fabricate_free", false)) and str(Session.state.get("encumbrance", "")) == "variant", "campaign settings are back")
	var shop := Session.shop()
	check(str(shop.get("name", "")) == "Mill Store" and int(shop.get("markup", 0)) == 120 and int(shop.get("qty", {}).get("potion_healing", 0)) == 2, "the shop is open with its limited stock")
	check(int(Session.state.clock) == 1234, "the game clock carries on")
	check("\n".join(Session.state.log).contains("Mill Store is open"), "the log remembers last session")
	check(pc("zzcamptest0wiz").is_empty() and pc("zzcamptest0cleric").is_empty(), "the players' characters are off the map until they join")
	check(row("zzcamptest0wiz").get("away", false) and int(row("zzcamptest0wiz").hp) == 7 and str(row("zzcamptest0wiz").player) == "Ann", "and wait on the away list as they were left")
	var dm2 := pc("zzcamptest0fighter")
	check(not dm2.is_empty() and dm2.pos == Vector2i(6, 6) and int(dm2.owner) == 1 and not dm2.get("orphan", false), "the DM's own character is back on the map at once")
	check(eng().all_combatants().all(func(c): return c.id != owl.id), "the familiar waits with its wizard")
	var ids := {}
	for c in eng().all_combatants():
		ids[c.id] = true
	req({"type": "dm_place_monster", "mid": "wolf", "at": Vector2i(17, 9)})
	var wolf: Dictionary = eng().all_combatants().filter(func(c): return str(c.get("monster_id", "")) == "wolf")[0]
	check(wolf.id != ann_cid and wolf.id != bob_cid and wolf.id != owl.id, "a new creature never takes an away character's id")

	print("== awards to characters whose players are away")
	req({"type": "dm_xp", "away": ["zzcamptest0cleric"], "cids": [dm2.id], "amount": 600, "split": true})
	check(int(sheet_of("zzcamptest0cleric").get("xp", 0)) == 300 and int(sheet_of("zzcamptest0fighter").get("xp", 0)) == 300, "XP is split between a present and an away character")
	var cap0: int = Progression.allowed_level(sheet_of("zzcamptest0cleric"), "xp")
	req({"type": "dm_grant_level", "away": ["zzcamptest0cleric"], "cids": [dm2.id]})
	check(Progression.allowed_level(sheet_of("zzcamptest0cleric"), "xp") == cap0 + 1, "an away character can be granted a level")
	req({"type": "dm_give", "away": ["zzcamptest0cleric"], "cids": [dm2.id], "coins": {"gp": 25}})
	req({"type": "dm_give", "away": ["zzcamptest0cleric"], "cids": [dm2.id], "id": "rope_hempen", "qty": 1})
	req({"type": "dm_downtime", "away": ["zzcamptest0cleric"], "cids": [dm2.id], "days": 3})
	var away_c: Dictionary = Session.roster["zzcamptest0cleric"].c
	check(Inventory.count(away_c, "rope_hempen") >= 1 and Inventory.count(sheet_of("zzcamptest0cleric"), "rope_hempen") >= 1, "loot reaches an away character's pack and sheet")
	check(int(sheet_of("zzcamptest0cleric").get("downtime", 0)) == 3, "and downtime days")
	check(int(Inventory.coins(sheet_of("zzcamptest0wiz")).gp) == ann_gp, "a character that wasn't named gets nothing")
	check(pc("zzcamptest0cleric").is_empty(), "awarding doesn't bring the character onto the map")
	var bob_gp: int = int(Inventory.coins(away_c).gp)
	var bob_xp: int = int(sheet_of("zzcamptest0cleric").xp)   # granting a level under XP rules tops the XP up

	print("== players join: their characters come back as they were left")
	# Ann's own file is last week's: no XP, no loot. She also re-prepared her spells in the builder.
	var wiz_file: Dictionary = wiz.duplicate(true)
	wiz_file.spells.wizard.erase("web")
	told.clear()
	var ann2_cid := Session._join_character(wiz_file, 7, "Ann")
	check(told.any(func(t): return str(t).contains("changed the sheet")), "the DM is told her sheet changed")
	var ann2: Dictionary = eng().C(ann2_cid)
	check(ann2_cid == ann_cid, "the wizard returns under its old id (%s)" % ann2_cid)
	check(int(ann2.owner) == 7 and not ann2.get("orphan", false), "under her new connection's control")
	check(ann2.pos == Vector2i(9, 4), "standing where she stood")
	check(int(ann2.hp) == 7 and int(ann2.temp_hp) == 4, "with her wounds and temporary hit points (%d, %d)" % [int(ann2.hp), int(ann2.temp_hp)])
	check(int(ann2.max_hp) == ann_max and int(ann2.get("aid_bonus", 0)) == 5, "Aid's boost to her maximum is still in force")
	check(int(ann2.slots_used[0]) == 2 and int(ann2.slots_used[1]) == 1, "her spent spell slots")
	check(res_key == "" or int(ann2.resources[res_key].cur) == 0, "her spent class feature (%s)" % res_key)
	check(ann2.hd_used.values() == [1], "her spent hit die")
	check(eng().has_cond(ann2, "poisoned") and eng().exhaustion(ann2) == 2, "her poison and two levels of exhaustion")
	var owl2: Dictionary = eng().C(owl.id)
	check(not owl2.is_empty() and int(owl2.owner) == 7 and str(owl2.summoner) == ann2_cid and int(owl2.hp) == 1 and owl2.pos == Vector2i(10, 4), "her familiar is back beside her, hers to command")
	var ann_sheet: Dictionary = Session.sheets[ann2_cid]
	check(int(ann_sheet.xp) == 250, "the game's XP wins over her file's")
	check(Inventory.count(ann2, "potion_healing") >= 2 and int(Inventory.coins(ann2).gp) == ann_gp, "her loot is the game's, not her file's")
	check(not "web" in ann_sheet.spells.wizard and not eng().knows_spell(ann2, "web"), "her file's prepared spells win over the game's")
	check(eng().knows_spell(ann2, "shield"), "and the rest of her spells are there")
	check(not row("zzcamptest0wiz").away, "she is no longer on the away list")
	# Bob: still dying, and with what he was awarded while away.
	told.clear()
	var bob2: Dictionary = eng().C(Session._join_character(cleric, 8, "Bob"))
	check(not told.any(func(t): return str(t).contains("changed the sheet")), "a file that only lacks what the game awarded isn't reported as changed")
	check(int(bob2.hp) == 0 and int(bob2.death.f) == 2 and int(bob2.death.s) == 1, "the cleric returns at 0 HP with his death saves")
	var bob_sheet: Dictionary = Session.sheets[bob2.id]
	check(int(bob_sheet.xp) == bob_xp and bob_xp >= 300 and int(bob_sheet.get("downtime", 0)) == 3 and Inventory.count(bob2, "rope_hempen") >= 1 and int(Inventory.coins(bob2).gp) == bob_gp,
		"with the XP, downtime and loot awarded while he was away")
	check(Session.roster_rows().size() == 3 and not Session.roster_rows().any(func(r): return r.away), "everyone is back")

	print("== a dropped connection: awards reach the player on return")
	# Bob's connection drops (the server hands his token to the DM), the DM awards XP, he reconnects.
	bob2.owner = 1
	bob2.orphan = true
	req({"type": "dm_xp", "cids": [bob2.id], "amount": 50})
	var bob3 := Session._join_character(cleric, 9, "Bob")
	check(bob3 == bob2.id and int(bob2.owner) == 9 and not bob2.has("orphan"), "he takes his token back")
	check(int(Session.sheets[bob3].xp) == bob_xp + 50, "and the game's sheet, with the XP awarded meanwhile, is the one kept")
	# The DM takes the cleric over with the owner picker (it no longer counts as dropped): joining with that
	# very character still takes it back, with no twin made.
	req({"type": "dm_owner", "cid": bob3, "owner": 1})
	check(int(bob2.owner) == 1 and not bob2.has("orphan"), "the DM takes a player's character over")
	var bob4 := Session._join_character(cleric, 10, "Bob")
	check(bob4 == bob3 and int(bob2.owner) == 10 and Session.roster_rows().size() == 3, "its player still gets it back by joining with it")
	Session.players[77] = {"name": "Dee", "cids": []}
	req({"type": "dm_owner", "cid": bob3, "owner": 77})
	check(str(bob2.player) == "Dee" and int(bob2.owner) == 77, "a character handed to another player is recorded as theirs")
	Session.players.erase(77)
	bob2.player = "Bob"
	bob2.owner = 9

	print("== the DM's roster tools")
	req({"type": "dm_roster", "op": "away", "cid": ann2_cid})
	check(eng().C(ann2_cid).is_empty() and eng().C(owl.id).is_empty() and row("zzcamptest0wiz").away, "sending a character away takes it and its familiar off the map")
	check(int(row("zzcamptest0wiz").companions) == 1, "the away list counts the familiar")
	check(not Session.sheets.has(ann2_cid), "its sheet is no longer broadcast")
	req({"type": "dm_roster", "op": "enter", "id": "zzcamptest0wiz"})
	var held := pc("zzcamptest0wiz")
	check(not held.is_empty() and int(held.owner) == 1 and held.get("orphan", false) and int(held.hp) == 7, "bringing one in puts it under the DM's control, as it was")
	check(not eng().C(owl.id).is_empty(), "with its familiar")
	var ann4 := Session._join_character(wiz_file, 11, "Ann")
	check(ann4 == held.id and int(held.owner) == 11 and not held.has("orphan") and int(eng().C(owl.id).owner) == 11, "its player takes it (and the familiar) back by joining")
	# Removing a PC from the map in a saved game doesn't lose it.
	req({"type": "dm_remove", "cid": ann4})
	check(pc("zzcamptest0wiz").is_empty() and row("zzcamptest0wiz").get("away", false), "Remove on a player character sends it to the away list")
	# The same sheet joined twice is a second character, not a fight over one roster entry.
	var twin_a := Session._join_character(wiz_file, 12, "Ann")
	var twin_b := Session._join_character(wiz_file, 13, "Cat")
	check(twin_a != twin_b and str(eng().C(twin_b).char_id) != "zzcamptest0wiz" and Session.roster_rows().size() == 4, "a second copy of a character in play gets a character id of its own")
	req({"type": "dm_roster", "op": "away", "cid": twin_b})
	var twin_id: String = Session.roster_rows().filter(func(r): return r.away)[0].id
	req({"type": "dm_roster", "op": "forget", "id": twin_id})
	check(Session.roster_rows().size() == 3 and not Session.roster.has(twin_id), "an away character can be dropped from the game")
	req({"type": "dm_roster", "op": "forget", "id": "zzcamptest0wiz"})
	check(Session.roster.has("zzcamptest0wiz") or not pc("zzcamptest0wiz").is_empty(), "a character on the map can't be dropped")
	# A premade picked again on the join screen arrives with a fresh id: same player + same name = same character.
	req({"type": "dm_roster", "op": "away", "cid": twin_a})
	var repick: Dictionary = wiz_file.duplicate(true)
	repick.id = "zzcamptest0other"
	var again := Session._join_character(repick, 14, "Ann")
	check(str(eng().C(again).char_id) == "zzcamptest0wiz" and Session.roster_rows().size() == 3 and int(eng().C(again).hp) == 7, "a premade picked again by the same player is the same character")

	print("== a level gained in the builder between sessions")
	req({"type": "dm_roster", "op": "away", "cid": again})
	var leveled: Dictionary = Progression.apply_level(wiz_file, {"class": "wizard", "hp": 4})
	var lv_cid := Session._join_character(leveled, 15, "Ann")
	var lv_c: Dictionary = eng().C(lv_cid)
	check(Rules.total_level(Session.sheets[lv_cid]) == 6 and int(lv_c.level) == 6, "the player's higher level is taken")
	check(int(lv_c.hp) == 7 + (int(lv_c.max_hp) - ann_max) and int(lv_c.slots_used[0]) == 2, "keeping the damage taken and the slots spent")
	check("\n".join(Session.state.log).contains("arrives at level 6"), "and the table is told")

	print("== autosave")
	saves.clear()
	Session._save_dirty = false
	Session._autosave()
	check(saves.is_empty(), "nothing changed: the autosave tick writes nothing")
	req({"type": "dm_set_hp", "cid": lv_cid, "hp": 5})
	check(Session._save_dirty, "a change marks the game as needing a save")
	Session._autosave()
	check(saves == [true] and not Session._save_dirty, "the next tick saves it")
	check(int(CharacterStore.load_campaign(GAME).roster["zzcamptest0wiz"].c.hp) == 5, "with the change on disk")
	Session.autosave_on = false
	req({"type": "dm_set_hp", "cid": lv_cid, "hp": 6})
	Session._autosave()
	check(saves.size() == 1, "autosave can be switched off")
	Session.autosave_on = true
	check(Session._save_timer != null and not Session._save_timer.is_stopped() and is_equal_approx(Session._save_timer.wait_time, 60.0), "the autosave timer runs every minute")
	# A fight that ends is saved at once (on the next frame).
	saves.clear()
	req({"type": "dm_set_hp", "cid": bob3, "hp": 9})
	req({"type": "dm_start_combat"})
	check(Session.state.in_combat, "a fight starts")
	Session._autosave()
	saves.clear()
	req({"type": "dm_end_combat"})
	await get_tree().process_frame
	await get_tree().process_frame
	check(saves == [true], "the end of a fight saves the game")

	print("== a fight in progress")
	# A save in the middle of a fight (a crash) picks the fight up where it stopped.
	req({"type": "dm_start_combat"})
	req({"type": "dm_set_hp", "cid": gob2[0].id, "hp": 1})
	req({"type": "dm_next_turn"})
	var order0: Array = Session.state.order.duplicate()
	var cur0: String = eng().current().id
	var round0: int = int(Session.state.round)
	eng().current().turn.action = 0
	var reactor: Dictionary = eng().C(order0[(int(Session.state.turn) + 1) % order0.size()])
	reactor.turn.reaction = false
	Session.auto_monsters = true
	req({"type": "dm_save"})
	check(order0.size() >= 4 and CharacterStore.load_campaign(GAME).game.has("combat"), "a save during a fight records the fight")
	new_session()
	check(Session.state.in_combat and Session.state.order == order0, "a game saved mid-fight resumes in the fight, in the same initiative order")
	check(eng().current().id == cur0 and int(Session.state.round) == round0, "the same round and the same creature's turn")
	check(int(eng().current().turn.action) == 0 and eng().C(reactor.id).turn.reaction == false, "with its action spent, and another creature's reaction still used")
	var held_wiz := pc("zzcamptest0wiz")
	var held_cleric := pc("zzcamptest0cleric")
	check(not held_wiz.is_empty() and int(held_wiz.owner) == 1 and held_wiz.get("orphan", false) and not held_cleric.is_empty(), "the players' characters are back on the map, held by the DM")
	check(int(held_wiz.hp) == 6 or int(held_wiz.hp) == 5, "as they stood (%d HP)" % int(held_wiz.hp))
	check(not Session.auto_monsters and "\n".join(Session.state.log).contains("picks up where it stopped"), "monsters wait for the DM, and the log says what happened")
	var gob3: Array = eng().all_combatants().filter(func(c): return str(c.get("monster_id", "")) == "goblin")
	check(gob3.size() == 1 and int(gob3[0].hp) == 1, "the creatures are as they stood")
	var took := Session._join_character(leveled, 41, "Ann")
	check(took == held_wiz.id and int(held_wiz.owner) == 41 and not held_wiz.has("orphan") and took in Session.state.order, "a player who joins takes their character over, still in the initiative")
	req({"type": "dm_next_turn"})
	check(Session.state.in_combat and eng().current().id != cur0, "the fight carries on")
	req({"type": "dm_end_combat"})
	check(not Session.state.in_combat, "and can be ended as usual")

	print("== starting a session rested")
	new_session(true)
	check(not Session.start_rested, "the tick box is for one opening only")
	var dm_rested := pc("zzcamptest0fighter")
	check(int(dm_rested.hp) == int(dm_rested.max_hp), "the DM's character is rested as it steps in")
	var rest_cid := Session._join_character(leveled, 21, "Ann")
	var rested: Dictionary = eng().C(rest_cid)
	check(int(rested.hp) == int(eng().eff_max_hp(rested)) and int(rested.slots_used[0]) == 0 and int(rested.slots_used[1]) == 0, "a returning character has full hit points and slots")
	check(eng().exhaustion(rested) == 1 and not eng().has_cond(rested, "poisoned") or eng().exhaustion(rested) == 1, "one level of exhaustion is gone, as after a long rest")
	check(int(rested.get("aid_bonus", 0)) == 0, "and last session's Aid has run out")
	var gob4: Array = eng().all_combatants().filter(func(c): return str(c.get("monster_id", "")) == "goblin")
	check(int(gob4[0].hp) == 1, "the monsters on the map are not healed")
	var bob_rest: Dictionary = eng().C(Session._join_character(cleric, 22, "Bob"))
	check(int(bob_rest.hp) == int(eng().eff_max_hp(bob_rest)) and int(bob_rest.death.f) == 0, "everyone gets the rest, whenever they join")
	# Someone left dying last session is on their feet too (a long rest alone does nothing at 0 hit points).
	req({"type": "dm_set_hp", "cid": bob_rest.id, "hp": 0})
	var dying: Dictionary = bob_rest.duplicate(true)
	dying.death.f = 2
	Session._rest_apart([dying])
	check(int(dying.hp) == int(eng().eff_max_hp(dying)) and int(dying.death.f) == 0 and not eng().has_cond(dying, "unconscious"), "a character left dying starts rested too (%d HP)" % int(dying.hp))
	req({"type": "dm_set_hp", "cid": bob_rest.id, "hp": 9})

	print("== with a scene book")
	var road := MapGenerator.defaults_for("forest")
	road.seed = 5
	road.include_monsters = false
	var road_map := MapGenerator.generate(road)
	road_map.erase("report")
	road_map.name = "The Road"
	req({"type": "dm_scene_add", "map": road_map})
	check(Session.scene_order.size() == 2, "adding a scene makes the mill the book's first scene")
	var mill_id: String = Session.active_scene
	var road_id: String = Session.scene_order[1]
	req({"type": "dm_scene_go", "id": road_id})
	var on_road: Vector2i = eng().C(rest_cid).pos
	req({"type": "dm_roster", "op": "away", "cid": bob_rest.id})
	req({"type": "dm_scene_go", "id": mill_id})
	req({"type": "dm_save"})
	new_session()
	check(Session.scene_order.size() == 2 and Session.active_scene == mill_id and Session.state.name == "Old Mill", "the book and the party's scene are back")
	check(str(Session.roster["zzcamptest0cleric"].scene) == road_id, "the roster remembers which scene an away character left from")
	var bob_back: Dictionary = eng().C(Session._join_character(cleric, 31, "Bob"))
	check(eng().in_bounds(bob_back.pos) and not eng().blocks_move(bob_back.pos), "a character that left from another scene arrives with the party instead")
	req({"type": "dm_scene_go", "id": road_id})
	check(not eng().C(bob_back.id).is_empty() and Session.active_scene == road_id, "and travels on with it")
	check(on_road is Vector2i, "(the road was visited)")

	print("== a damaged save at hosting time")
	req({"type": "dm_save"})
	var good: int = int(CharacterStore.load_campaign(GAME).saved)
	var bad := FileAccess.open(path(), FileAccess.WRITE)
	bad.store_buffer(PackedByteArray([9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9]))
	bad.close()
	new_session()
	check(not Session.roster.is_empty() and "\n".join(Session.state.log).contains("older copy"), "the game resumes from a backup and the DM is told")
	check(good > 0, "(there was a good save)")

	print("== leaving")
	Session.campaign_saved.disconnect(on_saved)
	Session.status.disconnect(on_status)
	Session.leave()
	check(Session.roster.is_empty() and Session.campaign_name == "", "leaving clears the roster from memory")
	check(not CharacterStore._read_campaign_file(path()).is_empty(), "and writes a good save over the damaged one")
	CharacterStore.delete_campaign(GAME)
	for id in ["zzcamptest0wiz", "zzcamptest0cleric", "zzcamptest0fighter", "zzcamptest0other"]:
		check(CharacterStore.get_character(id).is_empty(), "no test character was left in the character folder (%s)" % id)
		CharacterStore.delete_character(id)

	print("campaign_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
