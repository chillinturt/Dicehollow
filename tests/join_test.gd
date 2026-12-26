extends Node
## Headless checks for connecting and join safety (plan-doc chat 7; Session "joining", "checking requests",
## "remembered join and host details", "opening the port"): the door check (version, password, barred), player
## names, sheet checks, one registration per connection and the second-character switch, portraits within the
## size limit, dropped characters taken back by id only, kick and bar, requests with the wrong shape, a request
## that breaks halfway rolled back, the password saved with the game but never in the state, and the menu's
## address helpers. Pretend players are registered with Session._register(peer, ...), as a real join does.
## Run: Godot --headless --path . res://tests/join_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
const GAME := "zz join_test (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func premade(i: int, id := "") -> Dictionary:
	var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
	ch.id = id
	return ch

func cids(peer: int) -> Array:
	return Session.players.get(peer, {}).get("cids", [])

## A refused portrait leaves the token without one, or with the class-icon template every character gets by default.
func _no_own_portrait(cid: String) -> bool:
	var k := str(Session.engine.C(cid).portrait)
	return k == "" or k.begins_with(PortraitTemplates.KEY_PREFIX)

func png(w: int, h: int) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.4, 0.2, 0.8))
	return img.save_png_to_buffer()

func _ready() -> void:
	print("== names and the door")
	check(Session.clean_player_name("  Al[b]ice[/b] ") == "Al(b)ice(/b)", "BBCode brackets are taken out of names")
	check(Session.clean_player_name("") == "Player", "an empty name becomes Player")
	check(Session.clean_player_name("x".repeat(80)).length() == Session.NAME_MAX, "names are cut to NAME_MAX")
	check(Session.clean_player_name("a\nb") == "a b", "no line breaks in names")
	Session.start_offline("DM")
	Session.game_password = ""
	var v := Session.VERSION
	check(Session.auth_refusal(null).contains("older"), "nothing sent at the door: an old build")
	check(Session.auth_refusal({"name": "x"}).contains("older"), "no version at the door: an old build")
	check(Session.auth_refusal({"v": "0.0.1", "name": "x"}).contains("Version mismatch"), "another version is turned away")
	check(Session.auth_refusal({"v": v, "name": "x"}) == "", "same version, no password: in")
	Session.game_password = "owlbear"
	check(Session.auth_refusal({"v": v, "name": "x"}).contains("has a password"), "no password typed: told the game has one")
	check(Session.auth_refusal({"v": v, "name": "x", "pw": "goblin"}).contains("Wrong password"), "wrong password")
	check(Session.auth_refusal({"v": v, "name": "x", "pw": "owlbear"}) == "", "right password: in")
	check(Session.auth_refusal({"v": v, "name": "x", "pw": "owlbear", "ids": "junk"}) == "", "a junk id list is ignored")
	Session.game_password = ""

	print("== sheets")
	check(Session.sheet_ok(premade(0)), "a premade is a good sheet")
	for i in CharacterStore.premades().size():
		check(Session.sheet_ok(premade(i)), "premade %d passes" % i)
	var bad := premade(0)
	bad.erase("classes")
	check(not Session.sheet_ok(bad), "no classes: refused")
	bad = premade(0)
	bad.classes = [{"id": "wizard", "level": 25}]
	check(not Session.sheet_ok(bad), "level 25: refused")
	bad = premade(0)
	bad.classes = [{"id": "astronaut", "level": 3}]
	check(not Session.sheet_ok(bad), "an unknown class: refused")
	bad = premade(0)
	bad.inventory = "lots"
	check(not Session.sheet_ok(bad), "inventory that isn't a list: refused")
	bad = premade(0)
	bad.name = 12
	check(not Session.sheet_ok(bad), "a name that isn't text: refused")
	bad = premade(0)
	bad.notes = "x".repeat(Session.SHEET_MAX_BYTES + 10)
	check(not Session.sheet_ok(bad), "a sheet over the size limit: refused")
	check(not Session.sheet_ok({}), "an empty sheet: refused")
	check(not Session.sheet_ok("hello"), "not a sheet at all: refused")

	print("== registering")
	var n0: int = Session.state.combatants.size()
	check(Session._register(5, "Al[ice]", premade(0, "zz_join_a"), PackedByteArray(), v) == "", "Alice joins")
	check(str(Session.players[5].name) == "Al(ice)", "her name is cleaned")
	check(cids(5).size() == 1 and Session.state.combatants.size() == n0 + 1, "one character on the map")
	check(Session._register(5, "Alice", premade(1, "zz_join_b"), PackedByteArray(), v) == "already", "registering again on the same connection is refused")
	check(cids(5).size() == 1 and Session.state.combatants.size() == n0 + 1, "and adds nothing")
	check(Session._register(6, "Bob", premade(1, "zz_join_b"), PackedByteArray(), "0.0.1") == "version", "a wrong version at register is refused")
	check(not Session.players.has(6), "and isn't a player")
	# The more-characters switch: on unless the DM switches it off.
	check(Session.allow_extra(), "more characters are allowed by default")
	Session._handle(1, {"type": "dm_allow_extra", "on": false})
	check(not Session.allow_extra(), "the DM switches them off")
	check(Session._register(6, "Bob", premade(1, "zz_join_b"), PackedByteArray(), v, premade(2, "zz_join_c")) == "", "Bob joins with two")
	check(cids(6).size() == 1, "only one comes in while the DM hasn't allowed more")
	Session._handle(1, {"type": "dm_allow_extra", "on": true})
	check(bool(Session.state.allow_extra), "the DM allows second characters")
	check(Session._game_state().get("allow_extra", false) == true, "the switch is saved with the game")
	Session._handle(6, {"type": "dm_allow_extra", "on": false})
	check(bool(Session.state.allow_extra), "a player can't switch it")
	check(Session._register(7, "Cat", premade(2, "zz_join_c"), PackedByteArray(), v, premade(3, "zz_join_d")) == "", "Cat joins with two")
	check(cids(7).size() == 2, "both come in now")
	check(Session._register(8, "Dan", premade(3, "zz_join_e"), PackedByteArray(), v, premade(3, "zz_join_e")) == "", "Dan joins with the same character twice")
	check(cids(8).size() == 1, "the same character can't come in twice")
	# One laptop, a whole table: three, then more than the limit (MAX_CHARS).
	check(Session._register(30, "Fay", premade(0, "zz_join_m0"), PackedByteArray(), v,
		[premade(1, "zz_join_m1"), premade(2, "zz_join_m2")], [PackedByteArray(), PackedByteArray()]) == "", "Fay joins with three")
	check(cids(30).size() == 3, "all three come in")
	check(cids(30).all(func(id): return int(Session.state.combatants[id].owner) == 30), "and Fay runs all three")
	var many: Array = []
	for k in Session.MAX_CHARS + 2:
		many.append(premade(k % 4, "zz_join_x%d" % k))
	check(Session._register(31, "Gil", premade(3, "zz_join_x_main"), PackedByteArray(), v, many) == "", "Gil joins with too many")
	check(cids(31).size() == Session.MAX_CHARS, "at most %d come in" % Session.MAX_CHARS)
	check(Session._register(32, "Hob", premade(0, "zz_join_y0"), PackedByteArray(), v, [{"name": "Broken"}, premade(1, "zz_join_y1"), "junk", 5]) == "", "Hob joins with a broken extra and junk")
	check(cids(32).size() == 2, "the broken one and the junk stay behind, the good one comes")
	check(Session.extras_list({"name": "x", "class": "y"}).size() == 1 and Session.extras_list([]).is_empty() and Session.extras_list("nope").is_empty(), "extras_list takes one sheet, a list or nothing")
	check(Session._register(9, "bob", premade(3, "zz_join_f"), PackedByteArray(), v) == "", "a second Bob joins")
	check(str(Session.players[9].name) == "bob (2)", "and gets a number")
	var before: int = Session.state.combatants.size()
	check(Session._register(10, "Eve", {"name": "Broken"}, PackedByteArray(), v) == "sheet", "a broken sheet is turned away")
	check(not Session.players.has(10) and Session.state.combatants.size() == before, "and nothing was added")

	print("== portraits")
	var big := PackedByteArray()
	big.resize(Session.PORTRAIT_MAX_BYTES + 1)
	var ch := premade(0, "zz_join_g")
	ch.portrait = "zzjoinbig"
	check(Session._register(11, "Gus", ch, big, v) == "", "a player with a huge portrait still joins")
	check(_no_own_portrait(cids(11)[0]) and not CharacterStore.portrait_bytes.has("zzjoinbig"), "without the portrait")
	ch = premade(0, "zz_join_h")
	ch.portrait = "zzjoinjunk"
	Session._register(12, "Hal", ch, "not a png".to_utf8_buffer(), v)
	check(_no_own_portrait(cids(12)[0]), "bytes that aren't a PNG are dropped")
	ch = premade(0, "zz_join_i")
	ch.portrait = "bad key!"
	Session._register(13, "Ida", ch, png(8, 8), v)
	check(_no_own_portrait(cids(13)[0]), "a portrait key with odd characters is dropped")
	ch = premade(0, "zz_join_j")
	ch.portrait = "zzjoinok"
	Session._register(14, "Jo", ch, png(8, 8), v)
	check(str(Session.engine.C(cids(14)[0]).portrait) == "zzjoinok" and CharacterStore.portrait_bytes.has("zzjoinok"), "a real small PNG is used")
	CharacterStore.portrait_bytes.erase("zzjoinok")

	print("== dropped connections: taken back by id only")
	var alice_cid: String = cids(5)[0]
	Session._on_peer_disconnected(5)
	check(Session.engine.C(alice_cid).get("orphan", false) and int(Session.engine.C(alice_cid).owner) == 1, "Alice's character waits with the DM")
	var twin := premade(0, "zz_join_other")   # same name, another character
	Session._register(15, "Mallory", twin, PackedByteArray(), v)
	check(cids(15)[0] != alice_cid, "the same name with another id doesn't take her character")
	check(Session.engine.C(alice_cid).get("orphan", false), "it is still waiting")
	Session._register(16, "Alice", premade(0, "zz_join_a"), PackedByteArray(), v)
	check(cids(16)[0] == alice_cid and int(Session.engine.C(alice_cid).owner) == 16, "the same id takes it back")
	check(Session.premade_id("Zz Premade") == Session.premade_id("Zz Premade") and Session.premade_id("Zz Premade") != "", "a premade keeps its id on this machine")
	check(Session._with_id({"name": "Zz Premade", "classes": []}).id == Session.premade_id("Zz Premade"), "and joins with it")
	check(not Session.remember_join, "tests don't touch the player's remembered details")

	print("== kick and bar")
	var bob_char := str(Session.engine.C(cids(6)[0]).char_id)
	Session.request({"type": "dm_kick", "pid": 6, "bar": true})
	check(Session.barred.names.has("bob") and Session.barred.ids.has(bob_char), "Bob is barred by name and by character")
	check(Session.is_barred("BOB", []), "whatever the case")
	check(Session.auth_refusal({"v": v, "name": "Bob"}).contains("barred"), "the door turns Bob away")
	check(Session.auth_refusal({"v": v, "name": "Robert", "ids": [bob_char]}).contains("barred"), "and his character under another name")
	Session._on_peer_disconnected(6)
	check(Session._register(17, "Robert", premade(1, bob_char), PackedByteArray(), v) == "barred", "register refuses the barred character too")
	Session._handle(9, {"type": "dm_unbar", "name": "Bob"})
	check(Session.barred.names.has("bob"), "a player can't lift a bar")
	Session._handle(1, {"type": "dm_unbar", "name": "Bob"})
	check(not Session.is_barred("Bob", [bob_char]), "the DM lets Bob back in")
	check(Session._kick(1, false) == false, "the DM can't kick themselves")
	check(Session._kick(99, false) == false, "nobody to kick")
	Session._handle(9, {"type": "dm_kick", "pid": 7})
	check(Session.players.has(7), "a player can't kick anyone")

	print("== request shapes")
	var P := 7
	check(Session.request_problem({"type": "move", "cid": "p1", "to": Vector2i(2, 3)}, P) == "", "a good move")
	check(Session.request_problem({"type": "move", "cid": "p1"}, P) != "", "a move without a square")
	check(Session.request_problem({"type": "move", "cid": 5, "to": Vector2i(2, 3)}, P) != "", "a creature id that isn't text")
	check(Session.request_problem({"type": "move", "cid": "p1", "to": [2, 3]}, P) != "", "a square that isn't a square")
	check(Session.request_problem({"type": "action", "cid": "p1", "aid": "attack", "params": "x"}, P) != "", "params that aren't a record")
	check(Session.request_problem({"type": "action", "cid": "p1"}, P) != "", "an action without its name")
	check(Session.request_problem({"type": "roll", "cids": ["p1", 3]}, P) != "", "a creature list with a number in it")
	check(Session.request_problem({"type": "inv", "cid": "p1", "qty": "ten"}, P) != "", "a quantity that isn't a number")
	check(Session.request_problem({"type": "inv_give", "cid": "p1", "to": "p2", "uid": "u1", "qty": 1}, P) == "", "a good give")
	check(Session.request_problem({"type": "fix_choice", "id": "fix3", "use": true}, P) == "", "a good answer to a question")
	check(Session.request_problem({"type": "dm_hp", "cid": "p1"}, P).contains("only the DM"), "a DM request from a player")
	check(Session.request_problem({"type": "undo"}, P).contains("only the DM"), "undo from a player")
	check(Session.request_problem({"type": "dm_hp", "cid": "p1"}, 1) == "", "the same from the DM is fine")
	check(Session.request_problem({}, P) != "", "no type")
	check(Session.request_problem({"type": 4}, P) != "", "a type that isn't text")
	check(Session.request_problem({"type": "roll", "cells": [Vector2i(1, 1), "x"]}, P) != "", "cells that aren't squares")
	var huge := {"type": "set_sheet", "cid": "p1", "sheet": {"notes": "x".repeat(Session.REQ_MAX_BYTES + 10)}}
	check(Session.request_problem(huge, P) == "too big", "a request over a megabyte")
	# Real handling of a bad move from a player changes nothing (the type check keeps it from the engine).
	var cat_cid: String = cids(7)[0]
	var pos: Vector2i = Session.engine.C(cat_cid).pos
	if Session.request_problem({"type": "move", "cid": cat_cid}, P) == "":
		Session._handle(P, {"type": "move", "cid": cat_cid})
	check(Session.engine.C(cat_cid).pos == pos, "a move with no square leaves the creature where it was")

	print("== a request that breaks halfway is rolled back")
	Session.debug_faults = true
	print("(the next 3 script errors are deliberate: they are the faults this section checks)")
	var undo_n: int = Session._undo.size()
	var log_n: int = Session.state.log.size()
	Session.state.log = []
	Session._handle(P, {"type": "zz_fault"})
	check(not Session.state.has("zz_touched"), "the half-made change is undone")
	check(Session._undo.size() == undo_n, "and leaves no undo step")
	check(Session.state.get("pending_fix", {}).is_empty(), "nothing is left waiting")
	Session._handle(1, {"type": "zz_fault"})
	check(not Session.state.has("zz_touched"), "the DM's too")
	Session.debug_faults = false
	Session._handle(P, {"type": "zz_fault"})
	check(not Session.state.has("zz_touched"), "without the test switch the fault request does nothing")
	check(not Session._guarded(func():
		Session.state.zz_g = 1
		var d: Dictionary = {}
		Session.state.zz_h = d.no_field), "_guarded notices a script error")
	check(not Session.state.has("zz_g"), "and puts the state back")
	check(Session._guarded(func(): Session.state.zz_ok = 1), "_guarded lets a clean change through")
	check(Session.state.get("zz_ok", 0) == 1, "and keeps it")
	Session.state.erase("zz_ok")
	print("(end of the deliberate errors)")
	# The game still works after all that.
	Session.add_monster("goblin", Vector2i(15, 8))
	Session._handle(1, {"type": "dm_start_combat"})
	check(Session.state.in_combat, "the game carries on: a fight starts")
	Session._handle(1, {"type": "dm_end_combat"})

	print("== password saved with the game, never in the state")
	CharacterStore.delete_campaign(GAME)
	Session.open_campaign(GAME)
	Session.game_password = "owlbear"
	check(Session._save_campaign(), "the game saves")
	check(str(CharacterStore.campaign_summary(GAME).get("password", "")) == "owlbear", "its password is in the save")
	check(not Session.state.has("password") and not str(var_to_str(Session.state)).contains("owlbear"), "but nowhere in the state players get")
	check(MENU.saved_game_text(CharacterStore.campaign_summary(GAME)).contains("password"), "the host screen mentions it")
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.campaign_summary(GAME).is_empty(), "test game deleted")
	Session.campaign_name = ""   # or leaving would write it again

	print("== menu and network helpers")
	check(MENU.split_address("10.0.0.5:7000", 7777) == ["10.0.0.5", 7000], "address:port is split")
	check(MENU.split_address(" 10.0.0.5 ", 7001) == ["10.0.0.5", 7001], "a bare address keeps the port box")
	check(MENU.split_address("fe80::1", 7777) == ["fe80::1", 7777], "an IPv6 address isn't split")
	var chars: Array = [{"name": "Saved", "id": "abc"}, {"name": "[Premade] Quill", "id": ""}]
	check(MENU.find_character(chars, "abc", "") == 0, "a saved character is found by id")
	check(MENU.find_character(chars, "zzz", "Quill") == 1, "a premade by name")
	check(MENU.find_character(chars, "zzz", "Gone") == -1, "a missing one is -1")
	check(Session.is_tailscale("100.101.5.6") and not Session.is_tailscale("100.5.1.1"), "Tailscale addresses")
	check(Session.is_private_ip("192.168.1.4") and Session.is_private_ip("10.1.2.3") and Session.is_private_ip("172.20.0.1") and Session.is_private_ip("100.70.1.1"), "private addresses")
	check(not Session.is_private_ip("81.2.69.160"), "a public address")
	check(Session.upnp_text(UPNP.UPNP_RESULT_CONFLICT_WITH_OTHER_MAPPING).contains("another computer"), "UPnP conflict explained")
	Session.leave()
	check(Session.role == "" and Session.game_password == "" and Session.barred.names.is_empty(), "leaving forgets the password and the bars")

	print("join_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
