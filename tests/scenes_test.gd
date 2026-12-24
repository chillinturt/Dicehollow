extends Node
## Headless checks for scenes (the DM's scene book in Session) and for the light / fog of war that new maps
## start with: generator defaults (medium fog), adding scenes, which ones players may see, moving the party
## between scenes and back (the scene left behind is kept as it was), fog-respecting scene pictures for
## players, and saving / resuming a game's scenes.
## Run: Godot --headless --path . res://tests/scenes_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
const GAME := "zz scenes_test (delete me)"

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

func named(n: String) -> Dictionary:
	for c in eng().all_combatants():
		if c.name == n:
			return c
	return {}

func gen_map(terrain: String, seed: int, extra := {}) -> Dictionary:
	var st := MapGenerator.defaults_for(terrain)
	st.seed = seed
	st.include_monsters = false
	st.merge(extra, true)
	var m := MapGenerator.generate(st)
	m.erase("report")
	return m

func ones(mask) -> int:
	var n := 0
	for b in mask:
		if b != 0:
			n += 1
	return n

func _ready() -> void:
	CharacterStore.delete_campaign(GAME)
	var hero_ch: Dictionary = CharacterStore.premades()[0].duplicate(true)
	var no_questions := {}
	for fid in EngineBase.FIX_NAMES:
		no_questions[fid] = true
	hero_ch["auto_fix"] = no_questions

	print("== fog presets and generator defaults")
	check(Fog.preset("heavy") == {"mode": "hard", "shared": true, "range": 60}, "heavy fog: hard, shared, 60 ft sight")
	check(Fog.preset("nonsense") == Fog.preset("medium"), "an unknown preset falls back to the default, medium")
	check(Fog.preset_of({"mode": "soft", "shared": true, "range": 0}) == "light", "soft fog reads as the light preset")
	check(Fog.preset_of({"mode": "hard", "shared": false, "range": 30}) == "custom", "odd settings read as custom")
	check(MapGenerator.DEFAULTS.fog == "medium" and MapGenerator.DEFAULTS.light == "bright", "generator defaults: medium fog (unlimited sight, RAW), bright light")
	var forest := gen_map("forest", 11)
	check(forest.fog == Fog.preset("medium"), "a generated map carries medium fog by default")
	check(forest.light == "bright", "and bright light")
	var cave := gen_map("cave", 12, {"light": "dark", "fog": "light"})
	check(cave.light == "dark" and cave.fog.mode == "soft", "the generator's light and fog settings reach the map")

	print("== loading a generated map applies its light and fog")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	check(Session.scenes.is_empty() and Session.state.get("scene_list", []).is_empty(), "a new game has no scenes")
	req({"type": "dm_place_character", "ch": hero_ch})
	var hero: Dictionary = eng().all_combatants().filter(func(c): return c.kind == "pc")[0]
	req({"type": "dm_load_map", "map": cave})
	check(Lighting.ambient_name(Session.state) == "dark" and Fog.settings(Session.state).mode == "soft", "applied map: darkness and soft fog")
	req({"type": "dm_load_map", "map": forest})
	var fs := Fog.settings(Session.state)
	check(fs.mode == "hard" and fs.range == 0, "applied map: medium fog, unlimited sight")
	var total: int = Session.state.w * Session.state.h
	var seen_now := 0
	for k in Session.state.fog_seen:
		seen_now = maxi(seen_now, ones(Session.state.fog_seen[k]))
	check(seen_now > 0 and seen_now < total / 2, "medium fog: the party has seen only a little of the new map (%d of %d)" % [seen_now, total])

	print("== building a scene book")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	Session.state.name = "Village"
	req({"type": "dm_place_character", "ch": hero_ch})
	hero = eng().all_combatants().filter(func(c): return c.kind == "pc")[0]
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(10, 5)})
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(12, 5)})
	req({"type": "dm_object", "k": "chest", "at": Vector2i(14, 8)})
	var gob: Dictionary = named("Goblin")
	req({"type": "dm_set_hp", "cid": gob.id, "hp": 2})
	req({"type": "dm_set_hp", "cid": named("Goblin 2").id, "hp": 0})
	var gob_id: String = gob.id
	var road := gen_map("forest", 21)
	road.name = "The Old Road"
	req({"type": "dm_scene_add", "map": road})
	check(Session.scene_order.size() == 2, "adding a scene also makes the live map a scene")
	var village_id: String = Session.active_scene
	var road_id: String = Session.scene_order[1]
	check(Session.scenes[village_id].name == "Village" and Session.scenes[village_id].shown, "the live map is the first scene, shown to the party")
	check(not Session.scenes[road_id].shown, "a new scene starts hidden from players")
	var pub: Array = Session.state.get("scene_list", [])
	check(pub.size() == 1 and pub[0].id == village_id, "players are told only about the scene they're in")
	check(not Session._player_may_see(road_id), "players can't look at a hidden scene")
	check(Session.scene_view(road_id, true).get("monsters", null) is Array, "the DM can look at a hidden scene")
	# A saved map without fog settings gets medium fog.
	var bare := gen_map("dungeon", 31)
	bare.erase("fog")
	bare.name = "Old crypt"
	req({"type": "dm_scene_add", "map": bare})
	var crypt_id: String = Session.scene_order[2]
	check(Session.scenes[crypt_id].map.fog == Fog.preset("medium"), "a map saved without fog gets medium fog as a scene")
	req({"type": "dm_scene_blank"})
	var blank_id: String = Session.scene_order[3]
	check(Session.scenes[blank_id].map.fog == Fog.preset("medium") and int(Session.scenes[blank_id].map.w) == Session.state.w, "a blank scene: medium fog, the current size")

	print("== configuring scenes")
	req({"type": "dm_scene_set", "id": road_id, "name": "King's Road", "light": "dim", "fog": "medium"})
	check(Session.scenes[road_id].name == "King's Road" and Session.scenes[road_id].map.light == "dim" and Session.scenes[road_id].map.fog == Fog.preset("medium"),
		"a waiting scene's name, light and fog can be set")
	check(Lighting.ambient_name(Session.state) == "bright" and not Fog.enabled(Session.state), "setting a waiting scene leaves the live map alone")
	req({"type": "dm_scene_set", "id": village_id, "fog": "light", "light": "dim"})
	check(Fog.settings(Session.state).mode == "soft" and Lighting.ambient_name(Session.state) == "dim", "setting the live scene changes the live map")
	req({"type": "dm_scene_set", "id": village_id, "fog": "off", "light": "bright", "name": "Millbrook"})
	check(Session.state.name == "Millbrook", "renaming the live scene renames the map")
	req({"type": "dm_scene_set", "id": road_id, "shown": true})
	pub = Session.state.get("scene_list", [])
	check(pub.size() == 2 and pub.any(func(r): return r.id == road_id), "a shown scene is listed for players")
	check("
".join(Session.state.log).contains("King's Road"), "sharing a scene tells the party")
	check(not "
".join(Session.state.log).contains("Old crypt"), "a hidden scene's name never reaches the log")
	req({"type": "dm_scene_move", "id": crypt_id, "dir": -1})
	check(Session.scene_order[1] == crypt_id, "scenes can be reordered")
	req({"type": "dm_scene_remove", "id": village_id})
	check(Session.scenes.has(village_id), "the scene the party is in can't be removed")
	req({"type": "dm_scene_remove", "id": blank_id})
	check(not Session.scenes.has(blank_id) and Session.scene_order.size() == 3, "another scene can be removed")

	print("== moving the party")
	# A familiar of the hero's goes along; it is a summon owned by the hero.
	var fam: Dictionary = CombatantFactory.from_monster("m900", "owl")
	fam.kind = "summon"
	fam.team = "party"
	fam.summoner = hero.id
	fam.pos = hero.pos + Vector2i(1, 0)
	Session.state.combatants[fam.id] = fam
	var chest_open := MapObjects.list(Session.state).filter(func(o): return o.k == "chest")
	chest_open[0].opened = true
	req({"type": "dm_scene_go", "id": road_id})
	check(Session.active_scene == road_id and Session.state.name == "King's Road", "the party is on the new scene")
	check(int(Session.state.w) == int(road.w) and Session.state.cells.size() == int(road.w) * int(road.h), "its terrain is loaded")
	check(Lighting.ambient_name(Session.state) == "dim" and Fog.settings(Session.state) == Fog.preset("medium"), "with the light and fog set for it")
	check(eng().C(gob_id).is_empty() and named("Goblin").is_empty(), "the village's goblins stay behind")
	check(not eng().C(hero.id).is_empty(), "the hero travels")
	var spawns: Array = road.spawns.map(func(p): return Vector2i(int(p[0]), int(p[1])))
	check(eng().C(hero.id).pos in spawns, "and arrives on a start point")
	check(not eng().C("m900").is_empty() and eng().in_bounds(eng().C("m900").pos), "the hero's familiar travels too")
	check(Session.scenes[village_id].live.creatures.size() == 2, "the village keeps its two goblins")
	check("
".join(Session.state.log).contains("arrives at King's Road"), "the log says where the party arrived")
	# A horse the hero rides goes where the hero goes, even though it is the DM's and nobody's summon.
	req({"type": "dm_place_monster", "mid": "warhorse", "at": eng().C(hero.id).pos + Vector2i(1, 0), "team": "party"})
	var horse: Dictionary = named("Warhorse")
	check(not horse.is_empty() and not Session._travelers().has(horse.id), "a warhorse standing by doesn't travel by itself")
	check(eng().mount_up(eng().C(hero.id), horse), "the hero mounts the warhorse")
	check(Session._travelers().has(horse.id), "ridden, it is one of the travellers")
	req({"type": "dm_scene_go", "id": village_id})
	var h2: Dictionary = eng().C(hero.id)
	check(not eng().C(horse.id).is_empty() and str(eng().mount_of(h2).get("id", "")) == str(horse.id) and h2.pos == eng().C(horse.id).pos, "the hero rides into the next scene, still in the saddle")
	check(eng().dismount(h2) and not h2.has("mount"), "and gets down there")
	Session.state.combatants.erase(horse.id)
	req({"type": "dm_scene_go", "id": road_id})

	print("== scene pictures for players")
	var v := Session.scene_view(village_id, false)
	check(v.monsters.is_empty() and v.spawns.is_empty(), "players' pictures never show monsters or start points")
	check(not v.has("explored"), "a scene without hard fog shows its terrain")
	req({"type": "dm_scene_set", "id": village_id, "fog": "heavy"})
	v = Session.scene_view(village_id, false)
	check(v.has("explored") and ones(v.explored) > 0, "under hard fog a picture carries what the party explored")
	var crypt_view := Session.scene_view(crypt_id, false)
	check(crypt_view.has("explored") and ones(crypt_view.explored) == 0, "an unvisited hard-fog scene shows nothing explored")
	check(crypt_view.get("labels", []).is_empty() and crypt_view.get("objects", []).is_empty(), "and none of its names or objects")
	var here := Session.scene_view(road_id, false)
	check(here.active and here.has("explored") and ones(here.explored) > 0, "the scene the party is in shows what they've seen")
	var dm_view := Session.scene_view(village_id, true)
	check(dm_view.monsters.size() == 1, "the DM's picture shows the living goblin left in the village")

	print("== coming back")
	req({"type": "dm_set_hp", "cid": hero.id, "hp": 3})
	req({"type": "dm_scene_go", "id": village_id})
	check(Session.active_scene == village_id and Session.state.name == "Millbrook", "back in the village")
	check(not eng().C(gob_id).is_empty() and int(eng().C(gob_id).hp) == 2, "the wounded goblin is still wounded")
	var g2 := named("Goblin 2")
	check(not g2.is_empty() and int(g2.hp) == 0, "the slain goblin is still down")
	var chests := MapObjects.list(Session.state).filter(func(o): return o.k == "chest")
	check(chests.size() == 1 and chests[0].get("opened", false), "the opened chest is still open")
	check(int(eng().C(hero.id).hp) == 3, "the hero's wounds came along")
	check(Session.scenes[road_id].live.seen.size() > 0, "the road remembers what the party explored there")
	var ids := {}
	for c in eng().all_combatants():
		check(not ids.has(c.id), "unique id %s" % c.id)
		ids[c.id] = true
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(2, 2)})
	check(eng().all_combatants().size() == ids.size() + 1, "a new monster gets a fresh id after a round trip")
	# Travel ends a fight.
	req({"type": "dm_start_combat"})
	check(Session.state.in_combat, "a fight starts")
	req({"type": "dm_scene_go", "id": crypt_id})
	check(not Session.state.in_combat and Session.active_scene == crypt_id, "moving the party ends the fight")
	check(Session.scenes[crypt_id].shown, "arriving at a scene shows it to the players")

	print("== saving and resuming a game's scenes")
	Session.campaign_name = GAME
	req({"type": "dm_scene_set", "id": road_id, "name": "King's Road"})   # any scene change saves
	check(GAME.validate_filename() in CharacterStore.list_campaigns(), "the scene book is saved under the game's name")
	var book := CharacterStore.load_campaign(GAME)
	check(book.order.size() == 3 and book.active == crypt_id, "the saved book has every scene and the live one")
	check(book.scenes[village_id].live.creatures.any(func(c): return c.id == gob_id and c.pos is Vector2i), "creatures keep their cells on disk")
	Session.start_offline("DM", 20, 12)
	check(Session.scenes.is_empty(), "a new game starts with no scenes")
	Session.open_campaign(GAME)
	check(Session.scene_order.size() == 3 and Session.active_scene == crypt_id, "opening the game brings its scenes back")
	check(Session.state.name == "Old crypt" and int(Session.state.w) == int(bare.w), "and resumes on the scene the party was in")
	var top := 0
	for sid in Session.scenes:
		for c in Session.scenes[sid].get("live", {}).get("creatures", []):
			top = maxi(top, int(str(c.id).substr(1)))
	check(top > 0 and int(Session.state.next_id) > top, "new ids come after every id in the book")
	# The campaign roster (see campaign_test): the DM's hero and its familiar come back with the book.
	var heroes: Array = eng().all_combatants().filter(func(c): return c.kind == "pc")
	check(heroes.size() == 1 and int(heroes[0].hp) == 3 and heroes[0].id == hero.id, "the DM's hero is back with the party, wounds and all")
	check(not eng().C("m900").is_empty() and str(eng().C("m900").summoner) == str(hero.id), "and so is its familiar")
	check(not book.scenes[crypt_id].live.creatures.any(func(c): return c.kind == "pc" or c.id == "m900"), "the scene on disk holds neither: the roster does")
	check(str(book.roster[str(hero.char_id)].scene) == crypt_id, "the roster knows which scene the hero is in")
	req({"type": "dm_remove", "cid": heroes[0].id})
	check(Session.roster_rows().size() == 1 and Session.roster_rows()[0].away, "removed from the map, the hero waits on the away list")
	req({"type": "dm_place_character", "ch": hero_ch})
	req({"type": "dm_scene_go", "id": village_id})
	check(not eng().C(gob_id).is_empty() and int(eng().C(gob_id).hp) == 2, "the village is as the party left it, even after a restart")
	Session.leave()
	check(Session.scenes.is_empty() and Session.campaign_name == "", "leaving clears the scene book from memory")
	check(not CharacterStore.load_campaign(GAME).is_empty(), "but it stays saved")
	CharacterStore.delete_campaign(GAME)
	check(CharacterStore.load_campaign(GAME).is_empty(), "test file removed")

	print("== backstage: the DM edits a scene the party isn't on")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	req({"type": "dm_place_character", "ch": hero_ch})
	var bhero: Dictionary = eng().all_combatants().filter(func(c): return c.kind == "pc")[0]
	var town_name := str(Session.state.name)
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(10, 6)})
	var live_count: int = eng().all_combatants().size()
	var live_cells: PackedByteArray = Session.state.cells.duplicate()
	var shown_events: Array = []
	var on_state := func(evs: Array): shown_events.append_array(evs)
	Session.state_changed.connect(on_state)
	req({"type": "dm_scene_add", "map": gen_map("forest", 31, {"w": 22, "h": 14})})
	var wood_id: String = Session.scene_order[-1]
	req({"type": "dm_scene_edit", "id": wood_id})
	check(Session.is_backstage() and Session.edit_scene == wood_id, "the DM opens a hidden scene backstage")
	check(shown_events.any(func(e): return e.get("t", "") == "backstage" and e.get("on", false)), "the DM's screen is told it's backstage")
	check(Session.active_scene != wood_id and str(Session.state.name) == town_name, "the party stays where it was")
	check(int(Session.vstate.w) == 22 and Session.vstate != Session.state, "the DM's view is the edited scene")
	check(not Session.scenes[wood_id].shown, "editing doesn't show the scene to the players")
	# Paint, place a monster, hide one, set a chest, light and fog: all backstage.
	req({"type": "dm_cells", "cells": [Vector2i(5, 5), Vector2i(6, 5)], "value": EngineBase.WALL})
	req({"type": "dm_place_monster", "mid": "wolf", "at": Vector2i(12, 7)})
	req({"type": "dm_cells", "cells": [Vector2i(12, 7), Vector2i(14, 7)], "value": EngineBase.FLOOR})
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(14, 7), "hidden": true})
	req({"type": "dm_object", "at": Vector2i(3, 3), "k": "chest"})
	req({"type": "dm_light", "light": "dim"})
	req({"type": "dm_fog_reveal"})
	check(eng().all_combatants().size() == live_count and Session.state.cells == live_cells, "the live map is untouched")
	check(Lighting.ambient_name(Session.state) != "dim", "and keeps its light")
	var wolf_bs: Dictionary = {}
	for c in Session.vengine.all_combatants():
		if str(c.get("monster_id", "")) == "wolf":
			wolf_bs = c
	check(not wolf_bs.is_empty(), "the wolf stands in the backstage scene")
	check(Session.vstate.get("reserve", {}).size() == 1, "the hidden goblin waits in its reserve")
	check(eng().C(wolf_bs.get("id", "")).is_empty() and wolf_bs.get("id", "") != bhero.id, "with an id that's free on the live map")
	var sc: Dictionary = Session.scenes[wood_id]
	check(int(sc.map.cells[5 * 22 + 5]) == EngineBase.WALL, "painting is saved into the scene book at once")
	check(sc.live.get("staged", false) and sc.live.creatures.any(func(c): return str(c.get("monster_id", "")) == "wolf"), "and so are the creatures (scene still unvisited)")
	check(str(sc.map.light) == "dim", "and the light")
	var row: Dictionary = Session.scene_rows().filter(func(r): return r.id == wood_id)[0]
	check(row.editing and not row.visited, "the scene list marks it as being edited and still not visited")
	# Moving creatures and the scene book's own settings while backstage.
	req({"type": "move", "cid": wolf_bs.id, "to": Vector2i(13, 8)})
	check(Session.vengine.C(wolf_bs.id).pos == Vector2i(13, 8), "the DM drags a backstage creature")
	req({"type": "dm_scene_set", "id": wood_id, "name": "Whispering Wood", "fog": "medium"})
	check(str(Session.vstate.name) == "Whispering Wood" and Session.scenes[wood_id].name == "Whispering Wood", "renaming the edited scene renames the open copy")
	check(Fog.preset_of(Fog.settings(Session.vstate)) == "medium" and Fog.preset_of(Session.scenes[wood_id].map.fog) == "medium", "and its fog")
	# Fights need the party's scene; party matters still reach the live game.
	req({"type": "dm_start_combat"})
	check(not Session.state.in_combat and not Session.vstate.in_combat, "no fight starts while the DM is backstage")
	req({"type": "dm_encumbrance", "mode": "variant"})
	check(str(Session.state.get("encumbrance", "")) == "variant", "party settings still apply to the live game")
	# A generated map applied backstage replaces the edited scene, not the party's.
	var cave2 := gen_map("cave", 41, {"w": 18, "h": 12})
	cave2.name = "Deep Cave"
	req({"type": "dm_load_map", "map": cave2})
	check(int(Session.vstate.w) == 18 and str(Session.scenes[wood_id].name) == "Deep Cave", "a generated map loads into the backstage scene")
	check(str(Session.state.name) == town_name and int(Session.state.w) == 20, "the party's map is still the town")
	req({"type": "dm_cells", "cells": [Vector2i(9, 6)], "value": EngineBase.FLOOR})
	req({"type": "dm_place_monster", "mid": "wolf", "at": Vector2i(9, 6)})
	var wolf2: Dictionary = Session.vengine.all_combatants().filter(func(c): return str(c.get("monster_id", "")) == "wolf")[0]
	req({"type": "dm_hp", "cid": wolf2.id, "amount": -3})
	var wolf_hp: int = int(Session.vengine.C(wolf2.id).hp)
	# Back to the party; then the party travels there and finds it as the DM left it.
	req({"type": "dm_scene_edit", "id": ""})
	check(not Session.is_backstage() and Session.vstate == Session.state, "back to the party's scene")
	check(shown_events.any(func(e): return e.get("t", "") == "backstage" and not e.get("on", true)), "the DM's screen is told it's back")
	req({"type": "dm_scene_edit", "id": wood_id})
	check(Session.vengine.C(wolf2.id).hp == wolf_hp, "reopening finds the wounded wolf")
	req({"type": "dm_scene_go", "id": wood_id})
	check(not Session.is_backstage(), "moving the party closes the backstage view")
	check(Session.active_scene == wood_id and str(Session.state.name) == "Deep Cave", "the party arrives at the edited scene")
	check(not eng().C(wolf2.id).is_empty() and int(eng().C(wolf2.id).hp) == wolf_hp, "the DM's wounded wolf is there")
	check(not eng().C(bhero.id).is_empty(), "with the party")
	req({"type": "dm_scene_edit", "id": wood_id})
	check(not Session.is_backstage(), "the party's own scene isn't opened backstage")
	var town_id: String = Session.scene_order[0]
	req({"type": "dm_scene_edit", "id": town_id})
	check(Session.is_backstage() and Session.vengine.all_combatants().any(func(c): return str(c.get("monster_id", "")) == "goblin"), "the town (visited) opens with its goblin")
	check(Session.vengine.all_combatants().all(func(c): return c.kind != "pc"), "and without the party")
	req({"type": "dm_scene_remove", "id": town_id})
	check(not Session.is_backstage() and not Session.scenes.has(town_id), "removing the edited scene closes it")
	Session.state_changed.disconnect(on_state)
	Session.leave()

	print("scenes_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
