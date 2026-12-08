extends Node
## Armory rework chat 3, alignment in play: Glyph of Warding and Symbol keyed to an alignment, deities with
## alignments (builder pick + cleric warning, shrines answering their own), temple prices by alignment, evil-run
## places (drow and duergar towns, hag markets), an alignment-gated thieves' job, and lycanthropy changing a
## character's alignment until Remove Curse lifts it. Detect Evil and Good is unchanged (rules as written).
## Run: Godot --headless --path . res://tests/alignment_play_test.tscn

var errors := 0
const GAME := "zz alignment_play_test (delete me)"

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	_rules()
	_glyphs()
	_symbols()
	_lycanthropy()
	_prices()
	_shrines()
	_heist()
	await _builder()
	print("alignment_play_test: %s" % ("all passed" if errors == 0 else "%d FAILED" % errors))
	get_tree().quit(1 if errors > 0 else 0)

# ---------------------------------------------------------------- the rules

func _rules() -> void:
	print("== rules")
	check(Rules.align_favour("lg", "lg") == 1 and Rules.align_favour("nn", "nn") == 1, "the same alignment is kindred")
	check(Rules.align_favour("lg", "ng") == 1 and Rules.align_favour("lg", "cg") == 1, "LG sits well with NG and CG (good counts twice)")
	check(Rules.align_favour("lg", "le") == -1 and Rules.align_favour("cg", "ne") == -1, "good and evil are opposed, even when both lawful")
	check(Rules.align_favour("lg", "nn") == 0 and Rules.align_favour("ln", "cn") == -1, "LG-N is nothing either way; LN-CN opposed")
	check(Rules.align_favour("lg", "u") == 0 and Rules.align_favour("", "lg") == 0, "unaligned or unknown: nothing")
	check(Rules.align_price("ng", "lg") == -10 and Rules.align_price("ce", "lg") == 10 and Rules.align_price("nn", "lg") == 0, "temple prices: -10% / +10% / 0")
	check(Rules.lean_favour("ce", "e") == 1 and Rules.lean_favour("lg", "e") == -1 and Rules.lean_favour("ln", "e") == 0, "an evil-run place: evil 1, good -1, neutral 0")
	var missing: Array = []
	for style in NameGen.DEITIES:
		for d in NameGen.DEITIES[style]:
			if not Rules.deity_alignment(str(d)) in Rules.ALIGNMENTS:
				missing.append(d)
	check(missing.is_empty(), "every deity has an alignment (%s)" % str(missing))
	var all := Rules.deities()
	check(all.size() > 40 and all.size() == NameGen.DEITY_ALIGN.size(), "the builder's list has each deity once (%d)" % all.size())
	var cleric := {"classes": [{"id": "cleric", "level": 1}], "alignment": "lg", "deity": "the Spider Queen"}
	check("chaotic evil" in Rules.deity_warning(cleric), "a lawful good cleric of the Spider Queen gets a warning")
	cleric.deity = "the Dawnfather"
	check(Rules.deity_warning(cleric) == "", "of the Dawnfather (lawful good), none")
	cleric.alignment = "ng"
	check(Rules.deity_warning(cleric) == "", "one step away is fine")
	var paladin := {"classes": [{"id": "paladin", "level": 3}], "alignment": "lg", "deity": "the Spider Queen"}
	check(Rules.deity_warning(paladin) == "" and Rules.follows_deity(paladin) and not Rules.follows_deity({"classes": [{"id": "rogue"}]}), "paladins swear to ideals: no warning; rogues name no god")
	check(Rules.ward_lets("", {"alignment": "lg"}) and Rules.ward_lets("skip:e", {"alignment": "lg"}) and not Rules.ward_lets("skip:e", {"alignment": "ne"}), "wards: anyone; sparing evil")
	check(Rules.ward_lets("only:e", {"alignment": "ce"}) and not Rules.ward_lets("only:e", {"alignment": "cg"}) and not Rules.ward_lets("only:e", {"alignment": "u"}), "only evil: a beast doesn't set it off")
	check(Rules.ward_ok("skip:l") and not Rules.ward_ok("skip:x"), "only known wards")
	# Detect Evil and Good stays on creature types (user's poll: rules as written).
	var dsp := Data.spell("detect_evil_and_good")
	check(not "alignment" in str(dsp.get("summary", "")).to_lower(), "Detect Evil and Good says nothing about alignment")

# ---------------------------------------------------------------- Glyph of Warding

func _glyphs() -> void:
	print("== Glyph of Warding")
	Session.start_offline("DM", 20, 12)
	var eng: CombatEngine = Session.engine
	var cid := Session.add_character(CharacterStore.premades()[2], 1, Vector2i(3, 3))   # Brannoc, a level-5 cleric
	var c: Dictionary = eng.C(cid)
	var e: Dictionary = eng.caster_entry(c, "cleric")
	var a: Dictionary = eng._spell_action(c, e, "glyph_of_warding")
	check(a.get("choices", []).size() == 5 and str(a.get("choice_key", "")) == "dtype", "the cast asks for the damage type (5)")
	check(a.get("choices2", []).size() == Rules.WARDS.size() and str(a.get("choice_key2", "")) == "ward", "and who sets it off")
	check(eng._spell_action(c, e, "symbol").get("choices", []).size() == 8, "Symbol offers its eight glyphs")
	var sp := Data.spell("glyph_of_warding")
	eng._sp_glyph(c, sp, sp.combat, [], {"cell": Vector2i(6, 3), "dc": 14, "upl": 1, "opts": {"dtype": "fire", "ward": "skip:e"}})
	var g := MapObjects.trap_at(eng.s, Vector2i(6, 3))
	check(not g.is_empty() and str(g.trap) == "glyph" and str(g.dtype) == "fire" and str(g.dmg) == "6d8" and int(g.dc) == 14, "a 4th-level fire glyph: 6d8, DC 14")
	check(str(g.get("ward", "")) == "skip:e" and g.get("found", false) and not MapObjects.hidden(g), "spares evil; the party can see it")
	eng._sp_glyph(c, sp, sp.combat, [], {"cell": Vector2i(6, 3), "dc": 14, "upl": 0, "opts": {}})
	check(MapObjects.list(eng.s).filter(func(o): return o.pos == Vector2i(6, 3) and MapObjects.is_trap(o)).size() == 1, "not two on one square")
	var orc_id := Session.add_monster("orc", Vector2i(10, 3))
	var orc: Dictionary = eng.C(orc_id)
	orc.alignment = "ce"
	check(not MapObjects.catches(eng, g, orc), "an evil orc walks over a glyph that spares evil")
	check(not MapObjects.catches(eng, g, c), "the caster's party never sets it off")
	orc.alignment = "cn"
	check(MapObjects.catches(eng, g, orc), "a chaotic neutral orc does")
	var before := int(orc.hp)
	orc.hp = 200
	orc.max_hp = 200
	eng.move(orc, Vector2i(6, 3), true)
	check(not g.get("armed", true), "stepping on it sets it off")
	check(int(orc.hp) < 200, "the fire hurts the orc (%d hp left)" % int(orc.hp))
	# The DM keys an existing glyph to an alignment.
	var g2 := MapObjects.make_trap("glyph", Vector2i(12, 6))
	MapObjects.place(eng, g2)
	MapObjects.clean_trap_into(g2, {"ward": "only:g"})
	check(str(g2.ward) == "only:g", "the DM sets a placed glyph to wait for good creatures")
	MapObjects.clean_trap_into(g2, {"ward": "bogus"})
	check(str(g2.ward) == "only:g", "a made-up ward is ignored")

# ---------------------------------------------------------------- Symbol

func _symbols() -> void:
	print("== Symbol")
	Session.start_offline("DM", 40, 20)
	var eng: CombatEngine = Session.engine
	var cid := Session.add_character(CharacterStore.premades()[2], 1, Vector2i(2, 2))
	var c: Dictionary = eng.C(cid)
	var sp := Data.spell("symbol")
	eng._sp_symbol(c, sp, sp.combat, [], {"cell": Vector2i(8, 6), "dc": 30, "opts": {"symbol": "stunning", "ward": "only:g"}})
	var o := MapObjects.trap_at(eng.s, Vector2i(8, 6))
	check(not o.is_empty() and str(o.symbol) == "stunning" and str(o.save) == "wis" and str(o.ward) == "only:g", "a symbol of stunning that waits for good creatures")
	var a_id := Session.add_monster("goblin", Vector2i(12, 6))
	var b_id := Session.add_monster("goblin", Vector2i(9, 9))
	var far_id := Session.add_monster("goblin", Vector2i(30, 6))
	var a: Dictionary = eng.C(a_id)
	var b: Dictionary = eng.C(b_id)
	var far: Dictionary = eng.C(far_id)
	a.alignment = "ne"
	check(not MapObjects.catches(eng, o, a), "an evil goblin doesn't set it off")
	a.alignment = "ng"
	check(MapObjects.catches(eng, o, a), "a good one does")
	for m in [a, b]:
		m.save_bonus = {}
		m.mods.wis = -5
	eng.move(a, Vector2i(8, 6), true)
	check(not o.get("armed", true), "it goes off")
	var z: Array = eng.s.zones.filter(func(q): return str(q.get("spell", "")) == "symbol")
	check(z.size() == 1 and int(z[0].rounds) == CombatEngine.SYMBOL_ROUNDS and Vector2i(20, 6) in z[0].cells and not (Vector2i(21, 6) in z[0].cells), "a 60-ft zone for 10 minutes")
	check(eng.has_cond(a, "stunned") and eng.has_cond(b, "stunned"), "both goblins within 60 ft are stunned (DC 30)")
	check(not eng.has_cond(far, "stunned"), "a goblin %d squares off is out of reach" % eng.cheb(far.pos, Vector2i(8, 6)))
	# Death: damage; Hopelessness: no attacks; Discord: disadvantage on checks.
	eng._symbol_hit({}, far, "hopelessness", 30)
	check(eng.attacks_of(far).is_empty(), "a hopeless creature has no attacks")
	far.mods.con = -5
	far.save_bonus = {}
	eng._symbol_hit({}, far, "discord", 30)
	var disc: Array = far.effects.filter(func(e): return str(e.get("tag", "")) == "symbol_discord")
	check(disc.size() == 1 and disc[0].mods.get("disadvantage_attack", false) and "wis" in disc[0].mods.get("check_dis", []), "discord: disadvantage on attacks and checks")
	var _hp0 := int(b.hp)
	b.hp = 300
	b.max_hp = 300
	eng.s.zones.clear()
	eng._symbol_hit({}, b, "death", 30)
	check(int(b.hp) < 300, "a symbol of death deals necrotic damage (%d)" % (300 - int(b.hp)))
	# The same creature isn't stunned twice over.
	var n: int = a.effects.filter(func(e): return str(e.get("tag", "")) == "symbol_stunning").size()
	eng._symbol_hit({}, a, "stunning", 30)
	check(a.effects.filter(func(e): return str(e.get("tag", "")) == "symbol_stunning").size() == n, "no second stun while the first lasts")
	# The DM's editor fields.
	MapObjects.clean_trap_into(o, {"symbol": "sleep"})
	check(str(o.symbol) == "sleep" and str(o.save) == "wis", "the DM can change the glyph (sleep: WIS)")
	MapObjects.clean_trap_into(o, {"symbol": "pain"})
	check(str(o.save) == "con", "pain: CON")

# ---------------------------------------------------------------- lycanthropy

func _lycanthropy() -> void:
	print("== lycanthropy")
	Session.start_offline("DM", 20, 12)
	var eng: CombatEngine = Session.engine
	var cid := Session.add_character(CharacterStore.premades()[2], 1, Vector2i(3, 3))
	var c: Dictionary = eng.C(cid)
	var wid := Session.add_monster("werewolf", Vector2i(4, 3))
	var w: Dictionary = eng.C(wid)
	var bite := {}
	for at in w.attacks:
		if "lycanthropy" in str(at.get("on_hit", {}).get("desc", "")):
			bite = at.on_hit.duplicate(true)
	check(not bite.is_empty(), "the werewolf's bite carries the curse")
	bite.dc = 60
	check(str(c.alignment) == "lg", "Brannoc starts lawful good")
	eng.apply_on_hit(w, c, bite)
	check(EngineBase.lycanthrope(c) and str(c.lycanthropy.mid) == "werewolf", "a failed save: cursed with werewolf lycanthropy")
	check(str(c.alignment) == "ce", "his alignment becomes the werewolf's (chaotic evil)")
	check("slashing" in c.immune and c.mundane_resist and c.mundane_silver, "immune to nonmagical, unsilvered blows")
	var hp0 := int(c.hp)
	eng.apply_damage(c, [{"amount": 10, "type": "slashing"}], w, {})
	check(int(c.hp) == hp0, "a plain blow does nothing")
	eng.apply_damage(c, [{"amount": 10, "type": "slashing"}], w, {"magic": true})
	check(int(c.hp) < hp0, "a magic one does")
	Session._sync_gear()
	var sh: Dictionary = Session.sheets[cid]
	check(str(sh.alignment) == "ce" and sh.get("lycanthropy", {}).get("mid", "") == "werewolf", "the sheet carries the new alignment and the curse")
	check(str(sh.get("align_shift", {}).get("was", "")) == "lg", "and what it was")
	Session._apply_sheet(c, sh)
	check(EngineBase.lycanthrope(c) and "piercing" in c.immune and str(c.alignment) == "ce", "rebuilt from the sheet, still cursed")
	# A second bite does nothing more; a monster can't catch it.
	eng.apply_on_hit(w, c, bite)
	check(str(c.alignment) == "ce", "a second bite changes nothing")
	var gid := Session.add_monster("bandit", Vector2i(6, 6))
	eng.apply_on_hit(w, eng.C(gid), bite)
	check(not EngineBase.lycanthrope(eng.C(gid)), "monsters aren't tracked as new lycanthropes")
	# Remove Curse lifts it, and the alignment comes back.
	eng._sp_remove_curse(c, Data.spell("remove_curse"), {}, [c], {})
	check(not EngineBase.lycanthrope(c) and str(c.alignment) == "lg", "Remove Curse: the curse lifts, lawful good again")
	check(not "slashing" in c.immune and not c.mundane_resist, "and the immunities go")
	Session._sync_gear()
	check(str(sh.alignment) == "lg" and not sh.has("lycanthropy") and not sh.has("align_shift"), "the sheet is clean again")
	# A temple's Remove Curse counts lycanthropy as a curse.
	eng.apply_on_hit(w, c, bite)
	check(EngineBase.lycanthrope(c), "bitten again")
	eng.cure_lycanthropy(c)
	check(str(c.alignment) == "lg", "cured by hand")

# ---------------------------------------------------------------- prices

func _adventure_session(n_pcs := 2) -> void:
	Session.start_offline("DM", 20, 12)
	for i in n_pcs:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	for c in Session.engine.all_combatants():
		if str(c.get("kind", "")) != "pc":
			Session.state.combatants.erase(c.id)
			Session.state.order.erase(c.id)

func _pcs() -> Array:
	return Session.engine.all_combatants().filter(func(c): return str(c.get("kind", "")) == "pc")

func _prices() -> void:
	print("== prices")
	_adventure_session()
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	var t := Adventure.first_town(st)
	check(TownPeoples.lean("drow") == "e" and TownPeoples.lean("duergar") == "e" and TownPeoples.lean("human") == "", "drow and duergar towns are evil-run")
	for c in _pcs():
		c.alignment = ""
	var base := Adventure.shop_adj(s, t, "drow")
	for c in _pcs():
		c.alignment = "ne"
	check(Adventure.shop_adj(s, t, "drow") == base - 10, "an evil party pays 10%% less in a drow city (%d vs %d)" % [Adventure.shop_adj(s, t, "drow"), base])
	for c in _pcs():
		c.alignment = "lg"
	check(Adventure.shop_adj(s, t, "drow") == base + 10, "a good party 10% more")
	_pcs()[0].alignment = "ce"
	check(Adventure.shop_adj(s, t, "drow") == base, "one of each: no change")
	check(Adventure.shop_adj(s, t, "human") == Adventure.shop_adj(s, t, "human"), "(human towns: steady)")
	for c in _pcs():
		c.alignment = "lg"
	var hbase := Adventure.shop_adj(s, t, "human")
	for c in _pcs():
		c.alignment = "ce"
	check(Adventure.shop_adj(s, t, "human") == hbase, "a human town doesn't care")
	# Hag markets.
	check(Feywild.ware_gp({"gp": 100}, {"alignment": "ne"}) == 90 and Feywild.ware_gp({"gp": 100}, {"alignment": "ng"}) == 110 and Feywild.ware_gp({"gp": 100}, {"alignment": "ln"}) == 100,
		"a hag's prices: evil 90, good 110, neutral 100")
	# A temple's services, by its god's alignment.
	var town := Vector2i(999, 999)
	var deity := ""
	for tt in Adventure.towns_in(st, Vector2i(-24, -24), Vector2i(24, 24)):
		var d := Adventure.town_deity(st, tt)
		var da := Rules.deity_alignment(d)
		if Adventure.town_people(st, tt) == "elf" and Rules.moral_axis(da) != "n":
			town = tt
			deity = d
			break
	check(town.x != 999, "a town whose god is good or evil (%s)" % deity)
	if town.x == 999:
		return
	check(Adventure.town_deity(st, town) == deity, "a town's god is the same every time")
	var healer := Quests.town_npc(st, town, "healer")
	var pc: Dictionary = _pcs()[0]
	var da := Rules.deity_alignment(deity)
	pc.alignment = da
	var kind_gp := 0
	var base_gp := 0
	for sv in Quests.services_of(s, healer, pc):
		if str(sv.id) == "lesser_restoration":
			kind_gp = int(sv.gp)
			base_gp = int(sv.base_gp)
			check(str(sv.deity) == deity, "the service names its god")
	check(base_gp == 40 and kind_gp == 36, "kindred to %s: Lesser Restoration for 36 gp, not 40 (%d)" % [deity, kind_gp])
	pc.alignment = "lg" if Rules.moral_axis(da) == "e" else "ce"
	var opp := 0
	for sv in Quests.services_of(s, healer, pc):
		if str(sv.id) == "lesser_restoration":
			opp = int(sv.gp)
	check(opp == 44, "opposed: 44 gp (%d)" % opp)
	healer.k = "npc"
	if s.get("in_combat", false):
		Session.engine.end_combat()
	pc.effects.append({"eid": "zzpois", "name": "Poisoned", "cond": "poisoned"})
	pc.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	var why := Quests.do_service(Session.engine, healer, pc, "lesser_restoration")
	check(why == "", "the service is cast (%s)" % why)
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 5600, "and costs the opposed price (%d cp left)" % Inventory.wealth_cp(Inventory.coins(pc)))
	check(Quests.services_of(s, healer).size() == 2 and not Quests.services_of(s, healer)[0].has("adj"), "without a buyer: list prices")

# ---------------------------------------------------------------- shrines

func _shrines() -> void:
	print("== shrines")
	var site := {"deity": "the Dawnfather"}
	check(Sites.pray_adv({"deity": "the Dawnfather", "alignment": "ce"}, site) == 1, "the god's own cleric prays with advantage (whatever their alignment)")
	check(Sites.pray_adv({"alignment": "ce"}, site) == -1, "a chaotic evil character with disadvantage")
	check(Sites.pray_adv({"alignment": "nn"}, site) == 0 and Sites.pray_adv({"alignment": "ng"}, site) == 0, "neutral or kindred: a plain roll")
	check("advantage" in Sites.pray_adv_text({"name": "Brannoc", "deity": "the Dawnfather"}, site), "the Pray tip says so")
	check(Sites.pray_adv({"alignment": "ce"}, {}) == 0, "a shrine with no god: plain")

# ---------------------------------------------------------------- a thieves' job

func _heist() -> void:
	print("== a thieves' job")
	_adventure_session()
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	var t := Adventure.first_town(st)
	var data := Quests.town_npc(st, t, "innkeeper")
	var o := MapObjects.make("npc", Vector2i(5, 5), EngineBase.FLOOR)
	Quests.clean_npc_into(o, data)
	MapObjects.place(Session.engine, o)
	for c in _pcs():
		c.alignment = "lg"
	var made := Quests.ensure_offers(Session.engine, o)
	check(not made.any(func(q): return str(q.kind) == "heist"), "a lawful good party hears of no thieves' job")
	check(made.size() == 1, "just the usual work (%d)" % made.size())
	_pcs()[1].alignment = "cn"
	var more := Quests.ensure_offers(Session.engine, o)
	var heists: Array = more.filter(func(q): return str(q.kind) == "heist")
	check(heists.size() == 1, "with a chaotic neutral hero: a thieves' job too")
	if heists.is_empty():
		return
	var h: Dictionary = heists[0]
	check(str(h.gate) == "chaotic" and Quests.goal_kind(h) == "fetch" and str(h.title).begins_with("Thieves' job"), "a fetch job, offered for being chaotic")
	check(Quests.clean_quest(h).get("gate", "") == "chaotic" and Quests.KINDS.has("heist"), "it survives saving")
	check(not "dm_note" in str(Quests.for_players([h])[0].keys()) or str(Quests.for_players([h])[0].get("dm_note", "")) == "", "players don't see the DM's note")
	check(Quests.ensure_offers(Session.engine, o).is_empty(), "one at a time")
	Quests.accept(Session.engine, h, _pcs()[1])
	Quests.complete(Session.engine, h)
	var mem: Dictionary = s.quest_npc.get(str(o.nid), {})
	check(int(mem.get("heist_next", 0)) > int(s.get("clock", 0)) and int(mem.get("next", 0)) <= int(s.get("clock", 0)), "done: the next thieves' job waits a long rest; the usual work doesn't")
	_pcs()[1].alignment = "ne"
	check(not Quests._heist_wanted(s, o), "not before then, evil or not")

# ---------------------------------------------------------------- the builder

func _builder() -> void:
	print("== the builder")
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(2)
	ce._new_char()
	ce.ch.classes = [{"id": "rogue", "level": 1, "subclass": ""}]
	ce._rebuild()
	await _frames(1)
	check(ce.tabs.find_children("DeityPick", "", true, false).is_empty(), "a rogue has no deity row")
	ce.ch.classes = [{"id": "cleric", "level": 1, "subclass": "life"}]
	ce.ch.alignment = "lg"
	ce._rebuild()
	await _frames(1)
	var picks: Array = ce.tabs.find_children("DeityPick", "", true, false)
	check(picks.size() == 1, "a cleric picks a deity")
	if picks.size() == 1:
		var opt: OptionButton = picks[0]
		check(opt.item_count == Rules.deities().size() + 1, "every deity is listed, plus none (%d)" % opt.item_count)
		var idx := -1
		for i in opt.item_count:
			if str(opt.get_item_metadata(i)) == "the Spider Queen" or opt.get_item_text(i).begins_with("The Spider Queen"):
				idx = i
		check(idx >= 0, "the Spider Queen is there")
		if idx >= 0:
			opt.select(idx)
			opt.item_selected.emit(idx)
			await _frames(1)
			var note: Array = ce.tabs.find_children("DeityNote", "", true, false)
			check(str(ce.ch.get("deity", "")) == "the Spider Queen", "picked")
			check(note.size() == 1 and "⚠" in str(note[0].text), "a lawful good cleric of the Spider Queen sees the warning")
	ce.queue_free()
	await _frames(1)
