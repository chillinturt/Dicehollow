extends Node
## Tool proficiencies (grants and the player's picks), tool checks, custom backgrounds and downtime crafting
## (Crafting), under the 2014 rules, the Fabricate spell, plus the game server's "craft", "dm_downtime" and
## "dm_fabricate_free" requests.
## Run: Godot --headless --path . res://tests/crafting_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func _ready() -> void:
	_data()
	_tool_picks()
	_tool_checks()
	_custom_background()
	_crafting_core()
	_session()
	_fabricate()
	_scrolls()
	_restcasting()
	_rest_downtime()
	_rest_order()
	_rituals()
	print("CRAFTING DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _data() -> void:
	print("== tools in the data")
	var artisan := Crafting.all_tools(["artisan"])
	check(artisan.size() == 17, "all 17 PHB artisan's tools (%d)" % artisan.size())
	check(Crafting.all_tools(["instrument"]).size() == 10, "all 10 PHB musical instruments")
	check(Crafting.all_tools(["gaming"]).size() == 4, "all 4 PHB gaming sets")
	check(Crafting.is_tool_id("vehicles_land") and Crafting.tool_name("vehicles_water") == "Vehicles (water)", "vehicles are proficiencies without an item")
	for r in Crafting.recipes():
		if Data.item(str(r.tool)).is_empty():
			check(false, "%s is made with a tool that exists (%s)" % [r.id, r.tool])
	check(Crafting.tool_for("longsword") == "smiths_tools" and Crafting.tool_for("longbow") == "woodcarvers_tools" and Crafting.tool_for("leather") == "leatherworkers_tools", "weapons and armor go by their material")
	check(Crafting.tool_for("potion_healing") == "herbalism_kit" and Crafting.tool_for("antitoxin") == "herbalism_kit", "an herbalism kit makes potions of healing and antitoxin (PHB p.154)")
	check(Crafting.tool_for("poison_basic") == "poisoners_kit" and Crafting.tool_for("alchemists_fire") == "alchemists_supplies", "poison and alchemist's fire")
	check(Crafting.tool_for("bag_of_holding") == "" and Crafting.tool_for("explorers_pack") == "" and Crafting.tool_for("gem_100") == "" and Crafting.tool_for("holy_water") == "", "no magic items, packs, treasure or holy water")

func _tool_picks() -> void:
	print("== tool proficiencies and picks")
	var bard := Rules.new_character()
	bard.classes = [{"id": "bard", "level": 1, "subclass": ""}]
	bard.background = "entertainer"
	var st := Rules.derive(bard)
	check("lute" in st.tools and "flute" in st.tools and "lyre" in st.tools and "disguise_kit" in st.tools, "a bard entertainer, unpicked: the default instruments and a disguise kit")
	bard.tool_picks = {"class:bard:0": "bagpipes", "class:bard:1": "viol", "bg:entertainer:1": "drum"}
	st = Rules.derive(bard)
	check("bagpipes" in st.tools and "viol" in st.tools and "drum" in st.tools and not "lute" in st.tools and not "flute" in st.tools, "picked: bagpipes, viol and a drum instead")
	bard.tool_picks = {"class:bard:0": "smiths_tools"}
	check("lute" in Rules.derive(bard).tools and not "smiths_tools" in Rules.derive(bard).tools, "a pick that isn't allowed (smith's tools as an instrument) falls back to the default")
	var dwarf := premade("Brannoc")
	check("smiths_tools" in Rules.derive(dwarf).tools, "a dwarf knows smith's tools by default")
	dwarf.tool_picks = {"race:dwarf:0": "masons_tools"}
	check("masons_tools" in Rules.derive(dwarf).tools and not "smiths_tools" in Rules.derive(dwarf).tools, "or mason's tools if picked")
	dwarf.tool_picks = {"race:dwarf:0": "weavers_tools"}
	check("smiths_tools" in Rules.derive(dwarf).tools, "but not weaver's tools (only smith's, brewer's or mason's)")
	var soldier := premade("Grukka")
	check("vehicles_land" in Rules.derive(soldier).tools and "dice_set" in Rules.derive(soldier).tools, "a soldier: a gaming set and land vehicles")
	soldier.tools = ["cooks_utensils"]
	check("cooks_utensils" in Rules.derive(soldier).tools, "extra proficiencies on the sheet count too")
	var art := Rules.new_character()
	art.classes = [{"id": "artificer", "level": 1, "subclass": ""}]
	art.tool_picks = {"class:artificer:2": "jewelers_tools"}
	check("jewelers_tools" in Rules.derive(art).tools and "tinkers_tools" in Rules.derive(art).tools, "an artificer picks an artisan's tool on top of thieves' and tinker's tools")
	# Starting equipment: the picked tool, not the default.
	var folk := Rules.new_character()
	folk.background = "folk_hero"
	folk.tool_picks = {"bg:folk_hero:0": "potters_tools"}
	Inventory.starting_inventory(folk)
	check(Inventory.count(folk, "potters_tools") == 1 and Inventory.count(folk, "carpenters_tools") == 0, "a folk hero who picked potter's tools starts with potter's tools")

func _tool_checks() -> void:
	print("== tool checks")
	var rogue := premade("Pip")
	var st := Rules.derive(rogue)
	var base := {"mods": st.mods, "prof": st.prof, "tools": st.tools, "tool_exp": st.tool_exp, "features": st.features}
	check(Crafting.check_bonus(base, "thieves_tools", "dex") == int(st.mods.dex) + int(st.prof), "thieves' tools: DEX + proficiency")
	check(Crafting.check_bonus(base, "smiths_tools", "str") == int(st.mods.str), "not proficient: the ability alone")
	rogue.expertise = rogue.get("expertise", []) + ["thieves_tools"]
	st = Rules.derive(rogue)
	check("thieves_tools" in st.tool_exp, "a rogue's Expertise can go on thieves' tools")
	var c := CombatantFactory.from_character("p1", rogue, 1)
	check(Crafting.check_bonus(c, "thieves_tools", "dex") == int(st.mods.dex) + 2 * int(st.prof), "double proficiency on the check")
	var art := Rules.new_character()
	art.classes = [{"id": "artificer", "level": 6, "subclass": ""}]
	var ast := Rules.derive(art)
	check("tinkers_tools" in ast.tool_exp and "thieves_tools" in ast.tool_exp, "artificer Tool Expertise (6th level): every proficient tool")
	var bard := Rules.new_character()
	bard.classes = [{"id": "bard", "level": 2, "subclass": ""}]
	var bst := Rules.derive(bard)
	var bc := {"mods": bst.mods, "prof": bst.prof, "tools": bst.tools, "tool_exp": bst.tool_exp, "features": bst.features}
	check(Crafting.check_bonus(bc, "smiths_tools", "str") == int(bst.mods.str) + int(bst.prof / 2), "Jack of All Trades: half proficiency with other tools")

func _custom_background() -> void:
	print("== custom background")
	var ch := Rules.new_character()
	ch.background = "custom"
	ch.custom_bg = {"name": "Exiled Alchemist", "skills": ["arcana", "medicine"], "tools": ["alchemists_supplies", "lang:Draconic"], "feature": "sage", "kit": "hermit"}
	check(Crafting.custom_problem(ch) == "", "a valid custom background")
	var st := Rules.derive(ch)
	check("arcana" in st.skill_prof and "medicine" in st.skill_prof, "its two skills are proficient")
	check("alchemists_supplies" in st.tools, "its tool pick is a proficiency")
	check(Crafting.bg_languages(ch) == ["Draconic"], "its language pick is a language")
	check(Crafting.bg_name(ch) == "Exiled Alchemist" and str(Crafting.bg_feature(ch)[0]) == "Researcher", "its name and the sage's feature")
	Inventory.starting_inventory(ch)
	check(int(ch.coins.gp) == 5 and Inventory.count(ch, "herbalism_kit") == 1, "a hermit's equipment: an herbalism kit and 5 gp")
	ch.custom_bg.skills = ["arcana", "arcana"]
	check(Crafting.custom_problem(ch) != "", "the same skill twice is refused")
	var fresh := Crafting.new_custom_bg("criminal")
	check(fresh.skills == ["deception", "stealth"] and "thieves_tools" in fresh.tools and fresh.tools.size() == 2, "a new custom background starts from a standard one")

func _crafting_core() -> void:
	print("== crafting")
	var ch := premade("Grukka")
	ch.erase("inventory")
	Inventory.ensure(ch)
	ch.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	var profs: Array = Rules.derive(ch).tools
	check(Crafting.start_problem(ch, ch, profs, "longsword", 1) != "", "a soldier can't forge a longsword (no smith's tools proficiency)")
	ch.tools = ["smiths_tools"]
	profs = Rules.derive(ch).tools
	check(Crafting.start_problem(ch, ch, profs, "longsword", 1).contains("with you"), "proficient but without the tools: refused")
	Inventory.add(ch, "smiths_tools", 1)
	check(Crafting.start_problem(ch, ch, profs, "longsword", 1) == "", "with smith's tools in the pack: allowed")
	var p := Crafting.start(ch, ch, "longsword", 1)
	check(Inventory.wealth_cp(ch.coins) == 10000 - 750, "the raw materials cost half the price (7 gp 5 sp of 15 gp)")
	check(Crafting.days_left(p) == 3, "15 gp at 5 gp a day: 3 days")
	ch.downtime = 2
	check(Crafting.work_problem(ch, ch, profs, p, 3) != "", "can't spend more downtime than you have")
	check(Crafting.work(ch, p, 2) == 2 and Crafting.days_left(p) == 1 and Crafting.downtime(ch) == 0, "two days: one left")
	ch.downtime = 10
	check(Crafting.work(ch, p, 5) == 1 and Crafting.downtime(ch) == 9, "no more days are used than the work needs")
	var swords := Inventory.count(ch, "longsword")
	check(Crafting.finished(p) and Crafting.complete(ch, ch, str(p.pid)) == "Longsword" and Inventory.count(ch, "longsword") == swords + 1, "done: the longsword is in the pack")
	check(Crafting.projects(ch).is_empty(), "and the project is gone")
	# Cheap things: many in one day (PHB: items worth 5 gp in total per day).
	ch.tools = ["woodcarvers_tools"]
	Inventory.add(ch, "woodcarvers_tools", 1)
	profs = Rules.derive(ch).tools
	var arrows := Inventory.count(ch, "arrows")
	var pa := Crafting.start(ch, ch, "arrows", 5)
	check(Crafting.days_left(pa) == 1, "100 arrows (5 gp) take one day")
	Crafting.work(ch, pa, 1)
	Crafting.complete(ch, ch, str(pa.pid))
	check(Inventory.count(ch, "arrows") == arrows + 100, "and give 100 arrows")
	# Abandoning: the unworked share of the materials comes back.
	ch.tools = ["smiths_tools"]
	var pp := Crafting.start(ch, ch, "plate", 1)   # 1,500 gp: materials 750 gp
	check(pp.is_empty(), "plate armor's materials (750 gp) are more than 92 gp")
	ch.coins.gp = 1000
	pp = Crafting.start(ch, ch, "plate", 1)
	var w := Inventory.wealth_cp(ch.coins)
	Crafting.work(ch, pp, 9)   # 45 of 1,500 gp
	var back := Crafting.abandon(ch, ch, str(pp.pid))
	check(back == int(floor(75000 * (1.0 - 4500.0 / 150000.0))) and Inventory.wealth_cp(ch.coins) == w + back, "abandoning sells back the unworked materials")

func _session() -> void:
	print("== the game server")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	var ch := premade("Brannoc")   # a hill dwarf: smith's tools
	ch.id = "craft_test_dwarf"
	ch.erase("inventory")
	var cid := Session.add_character(ch, 1, Vector2i(3, 3))
	var c: Dictionary = Session.engine.C(cid)
	Inventory.add(c, "smiths_tools", 1)
	c.coins = {"pp": 0, "gp": 200, "ep": 0, "sp": 0, "cp": 0}
	var ch2 := premade("Grukka")
	ch2.id = "craft_test_helper"
	ch2.tools = ["smiths_tools"]
	var cid2 := Session.add_character(ch2, 1, Vector2i(4, 3))
	var c2: Dictionary = Session.engine.C(cid2)
	Inventory.add(c2, "smiths_tools", 1)
	Session.request({"type": "craft", "cid": cid, "op": "start", "id": "chain_mail", "qty": 1})
	var projs := Crafting.projects(Session.sheets[cid])
	check(projs.size() == 1 and Inventory.wealth_cp(Session.sheets[cid].coins) == 20000 - 3750, "the dwarf starts chain mail (75 gp: 37 gp 5 sp of materials), saved on the sheet")
	var pid := str(projs[0].pid)
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": pid, "days": 3})
	check(int(projs[0].done) == 0, "no downtime yet: no work")
	Session.request({"type": "dm_downtime", "cids": [cid, cid2], "days": 7})
	check(Crafting.downtime(Session.sheets[cid]) == 7 and Crafting.downtime(Session.sheets[cid2]) == 7, "the DM grants a week of downtime")
	var gob := Session.add_monster("goblin", Vector2i(12, 8))
	Session.request({"type": "dm_start_combat"})
	check(Session.state.in_combat, "a fight starts")
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": pid, "days": 3})
	check(int(Crafting.projects(Session.sheets[cid])[0].done) == 0, "no crafting in a fight")
	Session.request({"type": "dm_end_combat"})
	Session.request({"type": "dm_remove", "cid": gob})
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": pid, "days": 7})
	check(int(Crafting.projects(Session.sheets[cid])[0].done) == 3500 and Crafting.downtime(Session.sheets[cid]) == 0, "7 days: 35 of 75 gp")
	Session.request({"type": "craft", "cid": cid2, "op": "work", "pid": pid, "owner": cid, "days": 7})
	check(int(Crafting.projects(Session.sheets[cid])[0].done) == 7000 and Crafting.downtime(Session.sheets[cid2]) == 0, "a party member with smith's tools helps with their own days (70 of 75 gp)")
	var mails := Inventory.count(c, "chain_mail")
	Session.request({"type": "dm_downtime", "cids": [cid], "days": 3})
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": pid, "days": 3})
	check(Crafting.projects(Session.sheets[cid]).is_empty() and Inventory.count(c, "chain_mail") == mails + 1 and Inventory.count(Session.sheets[cid], "chain_mail") == mails + 1, "one more day finishes it: the chain mail is in the dwarf's pack and on the sheet")
	check(Crafting.downtime(Session.sheets[cid]) == 2, "only the day it needed is spent")
	# Helping takes the same tool proficiency.
	var ch3 := premade("Pip")
	ch3.id = "craft_test_rogue"
	var cid3 := Session.add_character(ch3, 1, Vector2i(5, 3))
	Session.request({"type": "craft", "cid": cid, "op": "start", "id": "mace", "qty": 1})
	var pid2 := str(Crafting.projects(Session.sheets[cid])[0].pid)
	Session.request({"type": "dm_downtime", "cids": [cid3], "days": 2})
	Session.request({"type": "craft", "cid": cid3, "op": "work", "pid": pid2, "owner": cid, "days": 1})
	check(int(Crafting.projects(Session.sheets[cid])[0].done) == 0 and Crafting.downtime(Session.sheets[cid3]) == 2, "a rogue without smith's tools can't help")
	Session.request({"type": "craft", "cid": cid, "op": "abandon", "pid": pid2})
	check(Crafting.projects(Session.sheets[cid]).is_empty(), "the dwarf abandons the mace")
	# A player editing the sheet can't hand themselves downtime.
	var edited: Dictionary = Session.sheets[cid].duplicate(true)
	edited.downtime = 999
	Session.request({"type": "set_sheet", "cid": cid, "sheet": edited})
	check(Crafting.downtime(Session.sheets[cid]) == 2, "downtime on an edited sheet stays what the DM granted")
	# A tool check from the roller.
	var got: Array = []
	var grab := func(evs: Array): got.append_array(evs)
	Session.state_changed.connect(grab)
	Session.request({"type": "roll", "cids": [cid], "kind": "check", "tool": "smiths_tools"})
	Session.state_changed.disconnect(grab)
	var logs: String = " | ".join(got.filter(func(e): return e is Dictionary and e.get("t", "") == "log").map(func(e): return str(e.get("text", ""))))
	check(logs.contains("Smith's Tools") and logs.contains("(proficient)"), "a check with smith's tools adds proficiency (and says so)")

func _fabricate() -> void:
	print("== fabricate")
	check(Crafting.fabricable("rope_hempen") and Crafting.fab_tool("rope_hempen") == "" and Crafting.fab_tool("chest") == "", "plain things (rope, a chest) need no tool proficiency")
	check(Crafting.fab_tool("longsword") == "smiths_tools" and Crafting.fab_tool("longbow") == "woodcarvers_tools" and Crafting.fab_tool("padded") == "weavers_tools" and Crafting.fab_tool("shield") == "smiths_tools", "weapons, armor and shields need their artisan's tools")
	check(Crafting.fab_tool("spyglass") == "glassblowers_tools" and Crafting.fab_tool("holy_symbol_amulet") == "jewelers_tools" and Crafting.fab_tool("lock") == "tinkers_tools", "glass, jewelry and fine mechanisms too")
	check(not Crafting.fabricable("potion_healing") and not Crafting.fabricable("alchemists_fire") and not Crafting.fabricable("poison_basic") and not Crafting.fabricable("rations") and not Crafting.fabricable("ink"), "no potions, alchemy, poison, food or ink")
	check(not Crafting.fabricable("bag_of_holding") and not Crafting.fabricable("explorers_pack"), "no magic items or packs")
	var plain := Crafting.fab_recipes([]).map(func(r): return str(r.id))
	check("rope_hempen" in plain and "chest" in plain and not "longsword" in plain and not "antitoxin" in plain, "with no tools: plain things only")
	check("longsword" in Crafting.fab_recipes(["smiths_tools"]).map(func(r): return str(r.id)), "with smith's tools: a longsword")
	# The server.
	var ch := Rules.new_character()
	ch.name = "Fabricating Wizard"
	ch.id = "craft_test_wizard"
	ch.classes = [{"id": "wizard", "level": 9, "subclass": ""}]
	ch.spells = {"wizard": ["fabricate"]}
	var cid := Session.add_character(ch, 1, Vector2i(6, 3))
	var c: Dictionary = Session.engine.C(cid)
	check(Session.engine.knows_spell(c, "fabricate") and Session.engine.slots_free(c, 4) == 3 and Session.engine.slots_free(c, 5) == 1, "a 9th-level wizard with Fabricate: three 4th-level slots and one 5th")
	c.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	Session.request({"type": "dm_fabricate_free", "on": false})
	var ropes := Inventory.count(c, "rope_hempen")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "rope_hempen"})
	check(Inventory.count(c, "rope_hempen") == ropes + 1 and Inventory.count(Session.sheets[cid], "rope_hempen") == ropes + 1, "Fabricate makes a hempen rope at once (on the sheet too)")
	check(Inventory.wealth_cp(c.coins) == 10000 - Crafting.materials_cp("rope_hempen", 1), "paying half its price for the materials")
	check(Session.engine.slots_free(c, 4) == 2, "it spends a 4th-level slot")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "longsword"})
	check(Inventory.count(c, "longsword") == 0 and Session.engine.slots_free(c, 4) == 2, "no longsword without smith's tools, and no slot spent")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "potion_healing"})
	check(Inventory.count(c, "potion_healing") == 0 and Session.engine.slots_free(c, 4) == 2, "no potion of healing")
	Session.request({"type": "dm_fabricate_free", "on": true})
	check(bool(Session.state.get("fabricate_free", false)), "the DM says the raw materials are on hand")
	var before := Inventory.wealth_cp(c.coins)
	var chests := Inventory.count(c, "chest")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "chest"})
	check(Inventory.count(c, "chest") == chests + 1 and Inventory.wealth_cp(c.coins) == before, "a chest from materials on hand costs nothing")
	var arrows := Inventory.count(c, "arrows")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "arrows"})
	check(Inventory.count(c, "arrows") == arrows + 20, "ammunition comes as one lot (20 arrows)")
	check(Session.engine.slots_free(c, 4) == 0 and Session.engine.slots_free(c, 5) == 1, "the 4th-level slots are gone")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "bucket"})
	check(Session.engine.slots_free(c, 5) == 0 and Inventory.count(c, "bucket") >= 1, "then it uses the 5th-level slot")
	var buckets := Inventory.count(c, "bucket")
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "bucket"})
	check(Inventory.count(c, "bucket") == buckets, "no slot of 4th level or higher left: no more")
	# Someone without the spell.
	var rogue: Dictionary = Session.state.combatants.values().filter(func(o): return o.get("kind", "") == "pc" and str(o.name).contains("Pip"))[0]
	var r_ropes := Inventory.count(rogue, "rope_hempen")
	Session.request({"type": "craft", "cid": str(rogue.id), "op": "fabricate", "id": "rope_hempen"})
	check(Inventory.count(rogue, "rope_hempen") == r_ropes, "a rogue without Fabricate can't")
	Session.request({"type": "dm_fabricate_free", "on": false})

func _scrolls() -> void:
	print("== spell scrolls")
	check(Crafting.scribe_cost(1, false) == 2500 and Crafting.scribe_halves(1, false) == 2, "a 1st-level scroll: 25 gp and a day (Xanathar's)")
	check(Crafting.scribe_cost(3, false) == 50000 and Crafting.scribe_halves(3, false) == 10, "a 3rd-level scroll: 500 gp and a workweek")
	check(Crafting.scribe_cost(1, true) == 1250 and Crafting.scribe_halves(1, true) == 1, "Master Scrivener: half the gold and half a day")
	check(Crafting.scribe_cost(3, true) == 25000 and Crafting.scribe_halves(3, true) == 5, "Master Scrivener: a 3rd-level scroll for 250 gp in 2½ days")
	check(Crafting.fmt_halves(1) == "½ day" and Crafting.fmt_halves(2) == "1 day" and Crafting.fmt_halves(5) == "2½ days", "half days read nicely")
	# A 10th-level Order of Scribes wizard.
	var ch := Rules.new_character()
	ch.name = "Scrivener Test"
	ch.id = "craft_test_scribe"
	ch.background = "sage"   # Arcana and History
	ch.classes = [{"id": "wizard", "level": 10, "subclass": "scribes"}]
	ch.spellbook = ["magic_missile", "shield", "scorching_ray", "misty_step", "mage_armor", "fireball"]
	ch.spells = {"wizard": ["magic_missile", "shield", "scorching_ray", "misty_step"]}
	var cid := Session.add_character(ch, 1, Vector2i(7, 3))
	var c: Dictionary = Session.engine.C(cid)
	var sh: Dictionary = Session.sheets[cid]
	check(Crafting.is_master_scrivener(sh) and Crafting.has_wizardly_quill(sh), "Order of Scribes 10th level: Wizardly Quill and Master Scrivener")
	check("arcana" in Rules.derive(sh).skill_prof, "a sage is proficient in Arcana")
	c.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	Session.request({"type": "craft", "cid": cid, "op": "scribe", "spell": "fireball"})
	check(Crafting.projects(sh).is_empty(), "a spell in the book but not prepared: no scroll")
	Session.request({"type": "craft", "cid": cid, "op": "scribe", "spell": "magic_missile"})
	var projs := Crafting.projects(sh)
	check(projs.size() == 1 and Crafting.is_scroll(projs[0]) and int(projs[0].need) == 1, "scribing Magic Missile: half a day of work")
	check(Inventory.wealth_cp(c.coins) == 10000 - 1250, "12 gp 5 sp of inks and parchment (half of 25 gp)")
	Session.request({"type": "dm_downtime", "cids": [cid], "days": 1})
	var before := Inventory.list(c).filter(func(e): return str(e.get("spell", "")) == "magic_missile").size()
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": str(projs[0].pid), "days": 1})
	var scrolls := Inventory.list(c).filter(func(e): return str(e.get("spell", "")) == "magic_missile" and str(e.id) == "spell_scroll_1")
	check(Crafting.projects(sh).is_empty() and scrolls.size() == before + 1, "done: a scroll of Magic Missile in the pack")
	check(Crafting.half_days(sh) == 1 and Crafting.downtime(sh) == 0, "half a day of downtime is left over")
	Session.request({"type": "craft", "cid": cid, "op": "scribe", "spell": "shield"})
	var p2: Dictionary = Crafting.projects(sh)[0]
	Session.request({"type": "craft", "cid": cid, "op": "work", "pid": str(p2.pid), "days": 1})
	check(Crafting.projects(sh).is_empty() and Crafting.half_days(sh) == 0, "the half day writes a scroll of Shield")
	# 75 gp left: not enough for a 2nd-level scroll (125 gp with the quill).
	Session.request({"type": "craft", "cid": cid, "op": "scribe", "spell": "scorching_ray"})
	check(Crafting.projects(sh).is_empty() and Inventory.wealth_cp(c.coins) == 7500, "can't afford Scorching Ray's 125 gp")
	c.coins.gp = 200
	Session.request({"type": "craft", "cid": cid, "op": "scribe", "spell": "scorching_ray"})
	var p3: Dictionary = Crafting.projects(sh)[0] if not Crafting.projects(sh).is_empty() else {}
	check(int(p3.get("need", 0)) == 3 and int(p3.get("paid", 0)) == 12500, "Scorching Ray: 1½ days and 125 gp")
	Session.request({"type": "craft", "cid": cid, "op": "abandon", "pid": str(p3.get("pid", ""))})
	# A plain wizard: full price and time.
	var ch2 := Rules.new_character()
	ch2.name = "Plain Wizard"
	ch2.id = "craft_test_plainwiz"
	ch2.background = "sage"
	ch2.classes = [{"id": "wizard", "level": 5, "subclass": "evocation"}]
	ch2.spellbook = ["magic_missile", "shield"]
	ch2.spells = {"wizard": ["magic_missile"]}
	var cid2 := Session.add_character(ch2, 1, Vector2i(8, 3))
	var c2: Dictionary = Session.engine.C(cid2)
	c2.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	Session.request({"type": "craft", "cid": cid2, "op": "scribe", "spell": "magic_missile"})
	var pp := Crafting.projects(Session.sheets[cid2])
	check(pp.size() == 1 and int(pp[0].need) == 2 and Inventory.wealth_cp(c2.coins) == 7500, "an evoker pays 25 gp and needs a whole day")
	# No Arcana: no scrolls.
	var ch3 := Rules.new_character()
	ch3.name = "Unlearned Cleric"
	ch3.id = "craft_test_cleric_noarc"
	ch3.background = "soldier"
	ch3.classes = [{"id": "cleric", "level": 3, "subclass": "life"}]
	ch3.skills = ["insight", "medicine"]
	var cid3 := Session.add_character(ch3, 1, Vector2i(9, 3))
	var c3: Dictionary = Session.engine.C(cid3)
	c3.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	var known: Array = Crafting.scribable(c3)
	if not known.is_empty() and not "arcana" in Rules.derive(Session.sheets[cid3]).skill_prof:
		Session.request({"type": "craft", "cid": cid3, "op": "scribe", "spell": str(known[0])})
		check(Crafting.projects(Session.sheets[cid3]).is_empty(), "without proficiency in Arcana: no scroll")
	# Master Scrivener.
	print("== master scrivener")
	check(not c.get("scriv_ready", false), "no scrivener's scroll before the first long rest")
	Session.request({"type": "craft", "cid": cid, "op": "scrivener", "spell": "scorching_ray"})
	check(Inventory.list(c).filter(func(e): return str(e.get("scriv", "")) != "").is_empty(), "refused before a long rest")
	Session.request({"type": "dm_long_rest"})
	check(c.get("scriv_ready", false), "after a long rest the wizard can write one")
	check(not "misty_step" in Crafting.scrivener_spells(sh) and "scorching_ray" in Crafting.scrivener_spells(sh) and not "fireball" in Crafting.scrivener_spells(sh), "1st or 2nd level, casting time 1 action, from the book")
	Session.request({"type": "craft", "cid": cid, "op": "scrivener", "spell": "misty_step"})
	check(Inventory.list(c).filter(func(e): return str(e.get("scriv", "")) != "").is_empty(), "Misty Step (a bonus action) can't go on one")
	Session.request({"type": "craft", "cid": cid, "op": "scrivener", "spell": "scorching_ray"})
	var sv := Inventory.list(c).filter(func(e): return str(e.get("scriv", "")) == cid)
	check(sv.size() == 1 and str(sv[0].id) == "spell_scroll_3" and str(sv[0].spell) == "scorching_ray", "a scrivener's scroll of Scorching Ray, one level higher (3rd)")
	check(Inventory.display_name(sv[0]) == "Scrivener's Scroll of Scorching Ray", "named as a scrivener's scroll")
	Session.request({"type": "craft", "cid": cid, "op": "scrivener", "spell": "magic_missile"})
	check(Inventory.list(c).filter(func(e): return str(e.get("scriv", "")) != "").size() == 1, "only one per long rest")
	var acts := Inventory.actions(Session.engine, c).filter(func(a): return str(a.get("item_uid", "")) == str(sv[0].uid))
	check(acts.size() == 1 and acts[0].enabled and acts[0].slots == [3], "its scribe can cast it at 3rd level")
	var w: Dictionary = Session.engine.caster_entry(c, "wizard")
	check(int(acts[0].dc) == int(w.dc), "with the wizard's own save DC")
	# Hand it to the evoker: unintelligible.
	var moved := Inventory.take(c, str(sv[0].uid), 1)
	var e2 := Inventory.add_entry(c2, moved)
	check(str(e2.get("scriv", "")) == cid, "it stays a scrivener's scroll when handed over")
	var acts2 := Inventory.actions(Session.engine, c2).filter(func(a): return str(a.get("item_uid", "")) == str(e2.uid))
	check(acts2.size() == 1 and not acts2[0].enabled, "nobody else can read it")
	check(Inventory.apply_op(c2, {"op": "sell", "uid": str(e2.uid), "qty": 1}, {"shop": {"kind": "magic", "buyback": 50}}) != "", "no shop buys it")
	Session.request({"type": "dm_long_rest"})
	check(Inventory.list(c2).filter(func(e): return str(e.get("scriv", "")) != "").is_empty(), "the next long rest fades it, wherever it is")
	check(c.get("scriv_ready", false), "and the wizard can write a new one")

func _restcasting() -> void:
	print("== restcasting")
	var ch := Rules.new_character()
	ch.name = "Restcasting Cleric"
	ch.id = "craft_test_restcaster"
	ch.classes = [{"id": "cleric", "level": 3, "subclass": "life"}]
	ch.spells = {"cleric": ["aid", "bless", "cure_wounds"]}
	var cid := Session.add_character(ch, 1, Vector2i(10, 3))
	var c: Dictionary = Session.engine.C(cid)
	var eng: CombatEngine = Session.engine
	check(eng.knows_spell(c, "aid"), "the cleric has Aid prepared")
	var base_max := int(c.max_hp)
	# Without restcasting: Aid cast before the rest is gone after it.
	eng.execute(cid, "sp:aid", {"targets": [cid], "slot": 2})
	check(int(c.get("aid_bonus", 0)) > 0 and int(c.slots_used[1]) == 1, "Aid cast before resting")
	Session.request({"type": "dm_long_rest"})
	check(int(c.get("aid_bonus", 0)) == 0 and int(c.max_hp) == base_max, "a plain long rest ends it")
	# With restcasting.
	Session.request({"type": "dm_long_rest", "window": true})
	check(str(eng.resting().get("kind", "")) == "long", "the DM starts a long rest with a casting window")
	eng.execute(cid, "sp:aid", {"targets": [cid], "slot": 2})
	check(int(c.get("aid_bonus", 0)) > 0 and int(c.slots_used[1]) == 1, "Aid cast at the end of the rest")
	check(int(eng.resting().get("cast_s", 0)) == 6, "an action of casting counted (6 seconds)")
	Session.request({"type": "dm_long_rest", "window": true})
	check(int(eng.resting().get("cast_s", 0)) == 6, "a second rest can't start over the first")
	Session.request({"type": "dm_finish_rest"})
	check(eng.resting().is_empty(), "the DM finishes the rest")
	check(int(c.slots_used[1]) == 0, "the slot comes back")
	check(int(c.get("aid_bonus", 0)) > 0 and int(c.max_hp) > base_max and int(c.hp) == int(eng.eff_max_hp(c)), "Aid lasts, and its extra hit points are healed")
	# An hour of casting spoils the rest.
	Session.request({"type": "dm_long_rest", "window": true})
	Session.state.resting.spent[cid] = 3595
	var used := int(c.slots_used[0])
	eng.execute(cid, "sp:bless", {"targets": [cid], "slot": 1})
	check(int(c.slots_used[0]) == used, "a spell that would make an hour of casting isn't cast")
	Session.request({"type": "dm_interrupt_rest"})
	check(eng.resting().is_empty(), "the DM can interrupt a rest")
	# A fight breaks a short rest, not a long one.
	Session.request({"type": "dm_short_rest", "window": true})
	var gob := Session.add_monster("goblin", Vector2i(15, 9))
	Session.request({"type": "dm_start_combat"})
	check(eng.resting().is_empty(), "a fight breaks a short rest")
	Session.request({"type": "dm_end_combat"})
	Session.request({"type": "dm_long_rest", "window": true})
	Session.request({"type": "dm_start_combat"})
	check(not eng.resting().is_empty(), "a long rest survives a short fight")
	Session.request({"type": "dm_finish_rest"})
	check(not eng.resting().is_empty(), "but can't be finished mid-fight")
	Session.request({"type": "dm_end_combat"})
	Session.request({"type": "dm_remove", "cid": gob})
	Session.request({"type": "dm_finish_rest"})
	check(eng.resting().is_empty(), "finished after the fight")

func _rest_downtime() -> void:
	print("== restcasting: goodberries, 8-hour spells, downtime work")
	var eng: CombatEngine = Session.engine
	var ch := Rules.new_character()
	ch.name = "Berry Ranger"
	ch.id = "craft_test_berry_ranger"
	ch.classes = [{"id": "ranger", "level": 3, "subclass": "hunter"}]
	ch.spells = {"ranger": ["goodberry", "longstrider"]}
	ch.tools = ["herbalism_kit"]
	var cid := Session.add_character(ch, 1, Vector2i(12, 3))
	var c: Dictionary = eng.C(cid)
	check(eng.knows_spell(c, "goodberry") and eng.knows_spell(c, "longstrider"), "the ranger knows Goodberry and Longstrider")
	var batches := func(): return c.effects.filter(func(e): return e.get("tag", "") == "repeat" and e.get("spell", "") == "goodberry")
	Session.request({"type": "dm_long_rest", "window": true})
	var hp0 := int(c.hp)
	eng.execute(cid, "sp:goodberry", {"targets": [cid], "slot": 1})
	eng.execute(cid, "sp:goodberry", {"targets": [cid], "slot": 1})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	check(int(c.slots_used[0]) == 3, "three 1st-level slots spent at the end of the rest")
	check(batches.call().size() == 2 and batches.call().all(func(e): return int(e.uses) == 10), "two castings: two batches of ten berries (none eaten on casting)")
	check(int(c.hp) == hp0, "casting Goodberry heals no one by itself")
	check(eng.rest_spent(cid) == 18, "three actions of casting: 18 seconds of the rest")
	Session.request({"type": "dm_finish_rest"})
	check(int(c.slots_used[0]) == 0, "the slots come back when the rest ends")
	check(batches.call().size() == 2, "the berries keep after the rest")
	check(c.effects.any(func(e): return str(e.get("spell", "")) == "longstrider" or "Longstrider" in str(e.get("name", ""))), "Longstrider lasts from the end of the rest")
	var feeds: Array = eng.get_actions(c).filter(func(a): return str(a.id).begins_with("rp:") and a.name == "Feed a Goodberry")
	check(feeds.size() == 2 and feeds.all(func(a): return a.enabled), "a Feed a Goodberry action for each batch, out of a fight")
	c.hp = int(c.hp) - 2
	eng.execute(cid, str(feeds[0].id), {"targets": [cid]})
	check(int(batches.call()[0].uses) + int(batches.call()[1].uses) == 19, "eating a berry uses one up")
	Session.request({"type": "dm_time", "rounds": 14400})
	check(batches.call().is_empty(), "the berries spoil after 24 hours")
	# Downtime work in the rest: clock time, not downtime days.
	Inventory.add(c, "herbalism_kit", 1)
	c.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	Session.request({"type": "craft", "cid": cid, "op": "start", "id": "potion_healing", "qty": 1})
	var projs := Crafting.projects(Session.sheets[cid])
	check(projs.size() == 1, "the ranger starts a potion of healing")
	var pid := str(projs[0].pid)
	Session.request({"type": "craft", "cid": cid, "op": "rest_work", "pid": pid, "minutes": 30})
	check(int(Crafting.project(Session.sheets[cid], pid).done) == 0, "no work-in-rest without a rest")
	Session.request({"type": "dm_long_rest", "window": true})
	Session.request({"type": "craft", "cid": cid, "op": "rest_work", "pid": pid, "minutes": 48})
	var p: Dictionary = Crafting.project(Session.sheets[cid], pid)
	check(int(p.done) == 50 and eng.rest_spent(cid) == 48 * 60, "48 minutes of work: a tenth of a day (50 cp), out of the rest's hour (done %d)" % int(p.done))
	check(Crafting.downtime(Session.sheets[cid]) == 0, "no downtime days needed or spent")
	Session.request({"type": "craft", "cid": cid, "op": "rest_work", "pid": pid, "minutes": 12})
	check(int(p.done) == 50 and eng.rest_spent(cid) == 48 * 60, "work that would make an hour is refused")
	Session.request({"type": "craft", "cid": cid, "op": "rest_work", "pid": pid, "minutes": 11, "seconds": 59})
	check(eng.rest_time_left(cid) == 0 and int(p.done) == 62, "up to 59:59 in all (done %d)" % int(p.done))
	Session.request({"type": "dm_finish_rest"})
	# Helping needs the tool proficiency too.
	check(Crafting.rest_work_problem(c, [], p) != "", "work needs the tool proficiency")
	Session.request({"type": "craft", "cid": cid, "op": "abandon", "pid": pid})

func _rest_order() -> void:
	print("== restcasting: the order of the last hour")
	var eng: CombatEngine = Session.engine
	var ch := Rules.new_character()
	ch.name = "Order Ranger"
	ch.id = "craft_test_order_ranger"
	ch.classes = [{"id": "ranger", "level": 5, "subclass": "hunter"}]
	ch.spells = {"ranger": ["goodberry", "longstrider"]}
	var cid := Session.add_character(ch, 1, Vector2i(14, 3))
	var c: Dictionary = eng.C(cid)
	var stride := func() -> Dictionary:
		for e in c.effects:
			if "Longstrider" in str(e.get("name", "")):
				return e
		return {}
	var berries := func() -> Dictionary:
		for e in c.effects:
			if str(e.get("spell", "")) == "goodberry" and e.get("tag", "") == "repeat":
				return e
		return {}
	# Default order: tasks first, then the spells from longest to shortest.
	Session.request({"type": "dm_long_rest", "window": true})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	eng.execute(cid, "sp:goodberry", {"targets": [cid], "slot": 1})
	Session.request({"type": "rest_task", "cid": cid, "minutes": 30, "what": "keeping watch"})
	var order: Array = eng.rest_order(cid)
	var whats: Array = order.map(func(i): return str(eng.resting().tasks.filter(func(t): return str(t.get("id", "")) == i)[0].what))
	check(whats == ["keeping watch", "Goodberry", "Longstrider"], "default order: the task, then Goodberry (24 h), then Longstrider (1 h) last (%s)" % str(whats))
	check(eng.rest_after(cid, order[2]) == 0 and eng.rest_after(cid, order[1]) == 6, "Longstrider ends the rest; Goodberry has 6 seconds after it")
	Session.request({"type": "dm_finish_rest"})
	check(int(stride.call().get("rounds", 0)) == 600, "Longstrider lasts its full hour from the end of the rest (%d rounds)" % int(stride.call().get("rounds", 0)))
	check(int(berries.call().get("rounds", 0)) == 14399, "Goodberry has run one round (%d)" % int(berries.call().get("rounds", 0)))
	# The player's order: Longstrider first, half an hour of watch, berries last.
	c.effects = c.effects.filter(func(e): return not ("Longstrider" in str(e.get("name", ""))) and str(e.get("spell", "")) != "goodberry")
	Session.request({"type": "dm_long_rest", "window": true})
	eng.execute(cid, "sp:goodberry", {"targets": [cid], "slot": 1})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	Session.request({"type": "rest_task", "cid": cid, "minutes": 30, "what": "keeping watch"})
	var ids: Array = eng.rest_order(cid)
	var by_what := {}
	for t in eng.resting().tasks:
		if str(t.get("cid", "")) == cid:
			by_what[str(t.what)] = str(t.id)
	Session.request({"type": "rest_order", "cid": cid, "ids": [by_what["Longstrider"], by_what["keeping watch"], by_what["Goodberry"]]})
	check(eng.rest_order(cid) == [by_what["Longstrider"], by_what["keeping watch"], by_what["Goodberry"]], "the player reorders the hour")
	Session.request({"type": "rest_order", "cid": cid, "ids": [by_what["Longstrider"]]})
	check(eng.rest_order(cid).size() == 3, "an order that leaves something out is refused")
	check(eng.rest_after(cid, by_what["Longstrider"]) == 1806, "Longstrider then has 30:06 after it")
	check(Session.request_problem({"type": "rest_order", "cid": cid, "ids": ids}, 2) == "", "a player may send rest_order")
	Session.request({"type": "dm_finish_rest"})
	check(int(stride.call().get("rounds", 0)) == 600 - 301, "Longstrider has run 30:06 by the end (%d rounds left)" % int(stride.call().get("rounds", 0)))
	check(int(berries.call().get("rounds", 0)) == 14400, "the berries, last, keep their full 24 hours")
	# Too much after it: a spell runs out before the rest ends.
	c.effects = c.effects.filter(func(e): return not ("Longstrider" in str(e.get("name", ""))))
	Session.request({"type": "dm_long_rest", "window": true})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	Session.request({"type": "rest_task", "cid": cid, "minutes": 50, "what": "a long watch"})
	var ids2: Array = eng.rest_order(cid)
	Session.request({"type": "rest_order", "cid": cid, "ids": [ids2[1], ids2[0]]})
	Session.request({"type": "dm_finish_rest"})
	check(int(stride.call().get("rounds", 0)) == 100, "Longstrider before 50 minutes of watch: 10 minutes left (%d rounds)" % int(stride.call().get("rounds", 0)))
	c.effects = c.effects.filter(func(e): return not ("Longstrider" in str(e.get("name", ""))))
	Session.request({"type": "dm_long_rest", "window": true})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	var lid: String = eng.rest_order(cid)[0]
	Session.request({"type": "rest_task", "cid": cid, "minutes": 59, "what": "the longest watch"})
	var tid: String = eng.rest_order(cid)[0]
	Session.request({"type": "rest_order", "cid": cid, "ids": [lid, tid]})
	Session.request({"type": "dm_finish_rest"})
	check(int(stride.call().get("rounds", 0)) == 10, "Longstrider before 59 minutes of watch: one minute left (%d rounds)" % int(stride.call().get("rounds", 0)))
	# A shorter spell (Longstrider's effect cut to 5 minutes here) runs out.
	c.effects = c.effects.filter(func(e): return not ("Longstrider" in str(e.get("name", ""))))
	Session.request({"type": "dm_long_rest", "window": true})
	eng.execute(cid, "sp:longstrider", {"targets": [cid], "slot": 1})
	stride.call().rounds = 50
	var lid2: String = eng.rest_order(cid)[0]
	Session.request({"type": "rest_task", "cid": cid, "minutes": 10, "what": "a short watch"})
	var tid2: String = eng.rest_order(cid)[0]
	Session.request({"type": "rest_order", "cid": cid, "ids": [lid2, tid2]})
	Session.request({"type": "dm_finish_rest"})
	check(stride.call().is_empty(), "a 5-minute effect cast before 10 minutes of watch has run out by the end")

func _act_of(c: Dictionary, aid: String) -> Dictionary:
	return Session.engine.find_action(c, aid)

func _rituals() -> void:
	print("== rituals / restcasting time / awakened spellbook")
	var eng: CombatEngine = Session.engine
	var ch := Rules.new_character()
	ch.name = "Ritual Scribe"
	ch.id = "craft_test_ritual_scribe"
	ch.classes = [{"id": "wizard", "level": 2, "subclass": "scribes"}]
	ch.spellbook = ["mage_armor", "detect_magic", "identify", "alarm", "find_familiar", "magic_missile"]
	ch.spells = {"wizard": ["mage_armor", "magic_missile"]}
	var cid := Session.add_character(ch, 1, Vector2i(4, 5))
	var c: Dictionary = eng.C(cid)
	var ch2 := Rules.new_character()
	ch2.name = "Ritual Cleric"
	ch2.id = "craft_test_ritual_cleric"
	ch2.classes = [{"id": "cleric", "level": 3, "subclass": "life"}]
	ch2.spells = {"cleric": ["detect_magic", "bless", "cure_wounds"]}
	var cid2 := Session.add_character(ch2, 1, Vector2i(5, 5))
	var cl: Dictionary = eng.C(cid2)
	# Ritual Casting.
	var dm := _act_of(c, "rit:detect_magic")
	check(not dm.is_empty() and dm.enabled, "a wizard can cast Detect Magic as a ritual from the spellbook, unprepared")
	check(_act_of(c, "rit:mage_armor").is_empty() and _act_of(c, "rit:magic_missile").is_empty(), "only ritual spells get ritual actions")
	check(not _act_of(cl, "rit:detect_magic").is_empty() and _act_of(cl, "rit:purify_food_and_drink").is_empty(), "a cleric: prepared rituals only")
	var used0 := int(c.slots_used[0])
	eng.execute(cid, "rit:detect_magic", {"targets": [cid]})
	check(int(c.slots_used[0]) == used0, "a ritual spends no spell slot")
	check(CombatEngine.action_cast_seconds(dm, Data.spell("detect_magic")) == 606, "a ritual takes 10 minutes longer (action + 10 min)")
	# The quick ritual (Awakened Spellbook, Order of Scribes 2nd).
	check(eng.res_left(c, "awakened_ritual") == 1, "the Awakened Spellbook gives one quick ritual per long rest")
	# Identify needs its 100 gp pearl, kept (a costly component that isn't used up).
	check(not _act_of(c, "ritq:identify").get("enabled", true) and "Pearl" in str(_act_of(c, "ritq:identify").get("reason", "")), "Identify needs a pearl worth 100 gp")
	Inventory.add(c, "pearl_100", 1)
	var q := _act_of(c, "ritq:identify")
	check(not q.is_empty() and q.enabled and CombatEngine.action_cast_seconds(q, Data.spell("identify")) == 60, "quick ritual: Identify in its normal minute")
	check(_act_of(cl, "ritq:detect_magic").is_empty(), "no quick rituals without the Awakened Spellbook")
	# Restcasting time: 59:59 each.
	Session.request({"type": "dm_long_rest", "window": true})
	check(eng.rest_time_left(cid) == 3599, "a fresh rest leaves 59:59 of activity")
	eng.execute(cid, "rit:identify", {"targets": [cid]})
	check(eng.rest_spent(cid) == 660, "a ritual Identify uses 11 minutes of the rest")
	eng.execute(cid, "ritq:alarm", {"cell": Vector2i(4, 6)})
	check(eng.rest_spent(cid) == 720 and eng.res_left(c, "awakened_ritual") == 0, "the quick ritual Alarm uses 1 minute, and the day's quick ritual")
	check(not _act_of(c, "ritq:detect_magic").enabled, "only one quick ritual per long rest")
	check(not _act_of(c, "rit:find_familiar").enabled, "Find Familiar as a ritual (1 hour 10 minutes) would spoil the rest")
	Session.request({"type": "rest_task", "cid": cid, "minutes": 59, "seconds": 0, "what": "pacing"})
	check(eng.rest_spent(cid) == 720, "a task that would make an hour is refused")
	Session.request({"type": "rest_task", "cid": cid, "minutes": 47, "seconds": 59, "what": "studying the map"})
	check(eng.rest_spent(cid) == 3599 and eng.rest_time_left(cid) == 0, "tasks can fill the rest up to 59:59")
	check(not _act_of(c, "sp:mage_armor").enabled, "then not even a 6-second spell fits")
	Session.request({"type": "rest_task", "cid": cid, "seconds": 1, "what": "one more second"})
	check(eng.rest_spent(cid) == 3599, "one more second is refused")
	check(eng.rest_time_left(cid2) == 3599 and _act_of(cl, "sp:bless").enabled, "each character has their own hour")
	Session.request({"type": "dm_finish_rest"})
	check(eng.res_left(c, "awakened_ritual") == 1, "the quick ritual comes back after the long rest")
	# Fights: no slow rituals, but the quick ritual works in its normal casting time.
	var gob := Session.add_monster("goblin", Vector2i(14, 9))
	Session.request({"type": "dm_long_rest", "window": true})
	Session.request({"type": "dm_start_combat"})
	check(_act_of(c, "rit:detect_magic").is_empty(), "no 10-minute rituals in a fight")
	check(not _act_of(c, "ritq:detect_magic").is_empty() and str(_act_of(c, "ritq:detect_magic").cost) == "action", "the quick ritual can be cast in a fight, as an action")
	Session.request({"type": "dm_end_combat"})
	check(eng.rest_spent(cid) >= 6, "a fight during a long rest counts toward the hour")
	Session.request({"type": "dm_remove", "cid": gob})
	Session.request({"type": "dm_finish_rest"})
	check(eng.resting().is_empty(), "rest finished")
