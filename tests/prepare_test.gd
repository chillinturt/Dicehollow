extends Node
## Preparing spells at the table (once after each long rest, one list per class, checked by the host), the
## size of a wizard's spellbook, the level-up wizard's spells step and the builder's multiclass prerequisites.
## Run: Godot --headless --path . res://tests/prepare_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
var told: Array = []

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String, id: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			var d: Dictionary = p.duplicate(true)
			# Never the id of a character the player may have saved: the game writes changed sheets back.
			d.id = "zz_prepare_test_" + id
			return d
	return {}

func _ready() -> void:
	Session.status.connect(func(t): told.append(str(t)))
	_rules()
	_spellbook()
	_session()
	_level_up()
	await _builder()
	await _screen()
	print("PREPARE DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _info(ch: Dictionary, cid: String) -> Dictionary:
	for i in Rules.prepare_info(ch):
		if i["class"] == cid:
			return i
	return {}

# ---------------------------------------------------------------- the rules
func _rules() -> void:
	print("== what can be prepared")
	var cleric := premade("Brannoc", "cleric")
	var info: Array = Rules.prepare_info(cleric)
	check(info.size() == 1 and info[0]["class"] == "cleric", "a cleric has one list to prepare")
	var ci: Dictionary = info[0]
	var st := Rules.derive(cleric)
	check(int(ci.limit) == int(st.mods.wis) + 5, "a 5th-level cleric prepares WIS modifier + 5 spells (%d)" % int(ci.limit))
	check("bless" in ci.prepared and not "sacred_flame" in ci.prepared, "the list holds the leveled spells, not the cantrips")
	check(not (ci.always as Array).is_empty() and not ci.always.any(func(x): return x in ci.pool or x in ci.prepared), "domain spells are always prepared and take no place")
	check("lesser_restoration" in ci.pool and "prayer_of_healing" in ci.pool and not "fireball" in ci.pool, "any cleric spell can be prepared, no wizard spells")
	check(not ci.pool.any(func(x): return int(Data.spell(x).level) > 3 or int(Data.spell(x).level) == 0), "nothing above 3rd level for a 5th-level cleric, and no cantrips")
	check(Rules.prepare_info(premade("Grukka", "fighter")).is_empty() and Rules.prepare_info(premade("Pip", "rogue")).is_empty(), "a fighter and a rogue prepare nothing")
	var pal := premade("Seraphine", "paladin")
	check(Rules.prepare_info(pal).size() == 1 and int(_info(pal, "paladin").limit) == maxi(1, int(Rules.derive(pal).mods.cha) + 2), "a 5th-level paladin prepares CHA modifier + 2")
	var bard := Rules.new_character()
	bard.classes = [{"id": "bard", "level": 5, "subclass": "lore"}]
	bard.spells = {"bard": ["vicious_mockery", "healing_word", "faerie_fire"]}
	check(Rules.prepare_info(bard).is_empty(), "a bard knows its spells: nothing to prepare")
	var quill := premade("Quill", "quill")
	info = Rules.prepare_info(quill)
	check(info.size() == 2 and _info(quill, "artificer").size() > 0 and _info(quill, "wizard").size() > 0, "an artificer / wizard has one list per class")
	var wi: Dictionary = _info(quill, "wizard")
	check("find_familiar" in wi.pool and "detect_magic" in wi.pool and not "burning_hands" in wi.pool, "a wizard prepares from the spellbook only")
	check(int(wi.limit) == int(Rules.derive(quill).mods.int) + 4 and int(_info(quill, "artificer").limit) == maxi(1, int(Rules.derive(quill).mods.int)), "each class has its own number (wizard INT + 4, artificer 1: INT + 0)")

	print("== checking a new list")
	var keep: Array = (ci.prepared as Array).duplicate()
	check(Rules.prepare_problem(cleric, {"cleric": keep}) == "", "the list as it stands is fine")
	var swapped: Array = keep.duplicate()
	swapped.erase("bless")
	swapped.append("lesser_restoration")
	check(Rules.prepare_problem(cleric, {"cleric": swapped}) == "", "swapping Bless for Lesser Restoration is fine")
	var many: Array = (ci.pool as Array).slice(0, int(ci.limit) + 1)
	check(Rules.prepare_problem(cleric, {"cleric": many}).contains("allowed"), "one spell too many is refused")
	check(Rules.prepare_problem(cleric, {"cleric": ["fireball"]}) != "", "a spell from another class's list is refused")
	check(Rules.prepare_problem(cleric, {"cleric": ["sacred_flame"]}).contains("cantrips"), "cantrips aren't prepared")
	check(Rules.prepare_problem(cleric, {"cleric": ["bless", "bless"]}).contains("twice"), "no spell twice")
	check(Rules.prepare_problem(cleric, {"cleric": [str(ci.always[0])]}).contains("always"), "an always-prepared spell takes no place")
	check(Rules.prepare_problem(cleric, {"cleric": ["banishment"]}) != "", "a spell above the cleric's highest level is refused")
	check(Rules.prepare_problem(cleric, {"wizard": ["shield"]}) != "", "a class the character doesn't have is refused")
	check(Rules.prepare_problem(cleric, {}) != "", "an empty request is refused")
	check(Rules.prepare_problem(bard, {"bard": ["healing_word"]}) != "", "a bard can't re-prepare")
	check(Rules.prepare_problem(quill, {"wizard": ["burning_hands"]}).contains("spellbook"), "a wizard can't prepare what isn't in the book")
	check(Rules.prepare_problem(quill, {"wizard": ["find_familiar", "detect_magic"], "artificer": ["cure_wounds"]}) == "", "two classes in one go")
	var after: Dictionary = Rules.with_prepared(cleric, {"cleric": swapped})
	check("sacred_flame" in after.spells.cleric and "guidance" in after.spells.cleric and "lesser_restoration" in after.spells.cleric and not "bless" in after.spells.cleric, "the new sheet keeps the cantrips and has the new list")
	check("bless" in cleric.spells.cleric, "the old sheet is left alone")

# ---------------------------------------------------------------- the spellbook's size
func _spellbook() -> void:
	print("== the spellbook's size")
	var w := Rules.new_character()
	w.classes = [{"id": "wizard", "level": 1, "subclass": ""}]
	w.base_scores.int = 16
	w.spells = {"wizard": []}
	w.spellbook = ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify"]
	check(Rules.spellbook_cap(w) == 6 and Rules.spellbook_problem(w) == "", "a 1st-level wizard's book holds six spells")
	w.classes[0].level = 3
	check(Rules.spellbook_cap(w) == 10, "two more for each wizard level")
	var old := w.duplicate(true)
	old.classes[0].level = 1
	old.spellbook = ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify", "burning_hands", "grease", "feather_fall"]
	check(Rules.spellbook_extra(old) == 3 and Rules.spellbook_problem(old) == "", "an older sheet's spells above the free number count as copied: nothing is lost")
	old.book_extra = 0
	check(Rules.spellbook_problem(old).contains("take 3 out"), "with nothing copied, nine spells at 1st level is three too many")
	old.book_extra = 3
	check(Rules.spellbook_problem(old) == "" and Rules.spellbook_cap(old) == 9, "three copied spells make room for them")
	var fighter := Rules.new_character()
	check(Rules.spellbook_cap(fighter) == 0 and Rules.spellbook_problem(fighter) == "", "no wizard levels, no spellbook to check")
	# Copying a scroll makes the book one bigger than the levels allow.
	var cw := w.duplicate(true)
	cw.classes[0].level = 1
	Inventory.ensure(cw)
	cw.coins = {"gp": 500}
	var scroll: Dictionary = {}
	for it in Data.items.values():
		if it.has("scroll"):
			scroll = Inventory.add(cw, str(it.id), 1, {"spell": "burning_hands"})
			break
	check(not scroll.is_empty() and Inventory.copy_problem(cw, cw, scroll, false) == "", "a 1st-level wizard with 500 gp can copy a scroll of Burning Hands")
	if not scroll.is_empty():
		var res: Dictionary = Inventory.copy_spell(cw, cw, scroll, 100)
		check(res.ok and "burning_hands" in cw.spellbook and Rules.spellbook_extra(cw) == 1 and Rules.spellbook_problem(cw) == "", "the copied spell is in the book and counted as copied (7 of 7)")
	for p in CharacterStore.premades():
		check(Rules.spellbook_problem(p) == "" and Progression.multiclass_problem(p) == "", "%s: a legal spellbook and class mix" % p.name)

# ---------------------------------------------------------------- the server
func _refused() -> bool:
	return not told.is_empty()

func _session() -> void:
	print("== preparing through the server")
	Session.start_offline("Tester", 24, 14)
	var cid: String = Session.add_character(premade("Brannoc", "s_cleric"), 7, Vector2i(3, 3))
	var fid: String = Session.add_character(premade("Grukka", "s_fighter"), 7, Vector2i(4, 3))
	var qid: String = Session.add_character(premade("Quill", "s_quill"), 8, Vector2i(5, 3))
	var eng: CombatEngine = Session.engine
	var c: Dictionary = eng.C(cid)
	check(eng.prepares_spells(c) and not eng.prepares_spells(eng.C(fid)) and eng.prepares_spells(eng.C(qid)), "the engine knows who prepares spells")
	var ci: Dictionary = _info(Session.sheets[cid], "cleric")
	var want: Array = (ci.prepared as Array).duplicate()
	want.erase("bless")
	want.append("lesser_restoration")
	# No long rest yet: the player is refused, the DM isn't.
	told.clear()
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": want}})
	check(_refused() and "bless" in Session.sheets[cid].spells.cleric, "before a long rest a player can't change the list")
	# A long rest with the restcasting pause: the change is open from the start of the pause.
	c.slots_used[0] = 2
	Session.request({"type": "dm_long_rest", "window": true})
	c = eng.C(cid)
	check(c.get("prep_open", false) and not eng.C(fid).get("prep_open", false) and eng.C(qid).get("prep_open", false), "a long rest opens the change for those who prepare spells, during the pause already")
	told.clear()
	Session._handle(8, {"type": "prepare", "cid": cid, "spells": {"cleric": want}})
	check("bless" in Session.sheets[cid].spells.cleric, "another player can't prepare for the cleric")
	var many: Array = (ci.pool as Array).slice(0, int(ci.limit) + 1)
	told.clear()
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": many}})
	check(_refused() and "bless" in Session.sheets[cid].spells.cleric and eng.C(cid).get("prep_open", false), "the host refuses too many spells, and the chance is still there")
	told.clear()
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": want}})
	c = eng.C(cid)
	check(not _refused() and "lesser_restoration" in Session.sheets[cid].spells.cleric and not "bless" in Session.sheets[cid].spells.cleric, "the player's new list is on the sheet")
	check(eng.knows_spell(c, "lesser_restoration") and not eng.knows_spell(c, "bless") and eng.knows_spell(c, "sacred_flame"), "and in play: the new spell can be cast, the dropped one can't, cantrips stay")
	check(int(c.slots_used[0]) == 2, "spent slots stay spent until the rest ends")
	check(not c.get("prep_open", false), "the one change is used")
	check(Session.state.log.any(func(l): return str(l).contains("prepares new spells") and str(l).contains("Lesser Restoration")), "the log says what was prepared")
	told.clear()
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": ci.prepared}})
	check(_refused() and "lesser_restoration" in Session.sheets[cid].spells.cleric, "a second change in the same rest is refused")
	Session.request({"type": "dm_finish_rest"})
	c = eng.C(cid)
	check(int(c.slots_used[0]) == 0 and not c.get("prep_open", false), "the rest ends: slots are back and the list stays locked")
	check(eng.C(qid).get("prep_open", false), "someone who didn't use the change during the pause still has it after the rest")
	# The multiclass character prepares both lists in one go.
	var qw: Dictionary = _info(Session.sheets[qid], "wizard")
	var qa: Dictionary = _info(Session.sheets[qid], "artificer")
	var wl: Array = (qw.prepared as Array).duplicate()
	wl.erase("sleep")
	wl.append("find_familiar")
	var al: Array = ["cure_wounds", "faerie_fire", "sanctuary"].slice(0, int(qa.limit))
	al[0] = "detect_magic"
	told.clear()
	Session._handle(8, {"type": "prepare", "cid": qid, "spells": {"wizard": wl, "artificer": al}})
	var qs: Dictionary = Session.sheets[qid]
	check(not _refused() and "find_familiar" in qs.spells.wizard and not "sleep" in qs.spells.wizard and "detect_magic" in qs.spells.artificer, "an artificer / wizard changes both lists with one request")
	check("guidance" in qs.spells.artificer and "fire_bolt" in qs.spells.wizard, "both classes keep their cantrips")
	check("sleep" in qs.spellbook, "the spellbook itself doesn't change")
	# The DM opens it again, and can also do it for a player.
	told.clear()
	Session._handle(7, {"type": "dm_prepare", "cids": [cid]})
	check(not eng.C(cid).get("prep_open", false), "a player can't open it for themselves")
	Session.request({"type": "dm_prepare", "cids": [cid, fid]})
	check(eng.C(cid).get("prep_open", false) and not eng.C(fid).get("prep_open", false), "the DM lets the cleric prepare again (the fighter has nothing to prepare)")
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": ci.prepared}})
	check("bless" in Session.sheets[cid].spells.cleric and not eng.C(cid).get("prep_open", false), "and the player takes the extra change")
	Session.request({"type": "prepare", "cid": cid, "spells": {"cleric": want}})
	check("lesser_restoration" in Session.sheets[cid].spells.cleric, "the DM can change a list at any time")
	# Not in a fight.
	Session.request({"type": "dm_prepare", "cids": [cid]})
	Session.add_monster("goblin", Vector2i(10, 10))
	Session.request({"type": "dm_start_combat"})
	told.clear()
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": ci.prepared}})
	check(_refused() and "lesser_restoration" in Session.sheets[cid].spells.cleric, "no preparing in a fight")
	Session.request({"type": "dm_end_combat"})
	Session._handle(7, {"type": "prepare", "cid": cid, "spells": {"cleric": ci.prepared}})
	check("bless" in Session.sheets[cid].spells.cleric, "after the fight the open change still works")
	# An interrupted rest gives no change; a plain long rest (no pause) does.
	Session.request({"type": "dm_long_rest", "window": true})
	check(eng.C(cid).get("prep_open", false), "a new long rest opens it again")
	Session.request({"type": "dm_interrupt_rest"})
	check(not eng.C(cid).get("prep_open", false), "an interrupted rest takes the chance back")
	Session.request({"type": "dm_long_rest"})
	check(eng.C(cid).get("prep_open", false) and not eng.C(cid).has("prep_new"), "a long rest without the pause leaves the change open afterwards")
	Session.request({"type": "dm_short_rest"})
	check(eng.C(cid).get("prep_open", false), "a short rest doesn't take it away")

	print("== the spellbook through the server")
	# A player's level-up may add two spells to the book, not three.
	var wsheet := Rules.new_character()
	wsheet.merge({"id": "zz_prepare_test_s_wiz", "name": "Booker", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 1, "subclass": ""}],
		"spells": {"wizard": ["fire_bolt", "light", "mage_hand", "shield", "sleep"]},
		"spellbook": ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify"]}, true)
	Inventory.ensure(wsheet)
	var wid: String = Session.add_character(wsheet, 7, Vector2i(6, 3))
	Session.request({"type": "dm_grant_level", "cids": [wid]})
	var base: Dictionary = Session.sheets[wid].duplicate(true)
	var greedy: Dictionary = Progression.apply_level(base, {"class": "wizard", "hp": 4,
		"spells": {"wizard": base.spells.wizard}, "spellbook": base.spellbook + ["burning_hands", "grease", "feather_fall"]})
	told.clear()
	Session._handle(7, {"type": "set_sheet", "cid": wid, "sheet": Progression.strip_history(greedy), "label": ""})
	check(_refused() and Rules.total_level(Session.sheets[wid]) == 1, "a level-up that writes three new spells into the book is refused")
	var fair: Dictionary = Progression.apply_level(base, {"class": "wizard", "hp": 4,
		"spells": {"wizard": base.spells.wizard}, "spellbook": base.spellbook + ["burning_hands", "grease"]})
	told.clear()
	Session._handle(7, {"type": "set_sheet", "cid": wid, "sheet": Progression.strip_history(fair), "label": ""})
	check(not _refused() and Rules.total_level(Session.sheets[wid]) == 2 and Rules.wizard_spellbook(Session.sheets[wid]).size() == 8, "two new spells are accepted")
	var sneaky: Dictionary = Session.sheets[wid].duplicate(true)
	sneaky.spellbook = sneaky.spellbook + ["feather_fall"]
	sneaky.book_extra = 5
	told.clear()
	Session._handle(7, {"type": "set_sheet", "cid": wid, "sheet": sneaky, "label": ""})
	check(_refused() and Rules.wizard_spellbook(Session.sheets[wid]).size() == 8, "a player can't claim copied spells to make room")
	told.clear()
	Session._handle(1, {"type": "set_sheet", "cid": wid, "sheet": sneaky, "label": ""})
	check(Rules.wizard_spellbook(Session.sheets[wid]).size() == 9, "the DM can (a spellbook found as treasure)")

# ---------------------------------------------------------------- the level-up wizard
func _level_up() -> void:
	print("== level-up: the spellbook and other classes' lists")
	var w := Rules.new_character()
	w.merge({"id": "zz_prepare_test_lw", "name": "Lvl", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 1, "subclass": ""}],
		"spells": {"wizard": ["fire_bolt", "light", "mage_hand", "shield", "sleep"]},
		"spellbook": ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify"]}, true)
	var lw := LevelUpWizard.new(w)
	add_child(lw)
	lw.pick_class("wizard")
	check(lw.book_free() == 2 and lw.book_added() == 0, "a wizard level writes two spells into the book")
	check("spells" in lw.steps and lw.spell_classes() == ["wizard"], "the spells step shows the wizard list")
	lw.step = "spells"
	lw._show()
	check(lw.set_book("burning_hands", true) and lw.set_book("grease", true) and lw.book_added() == 2, "two new spells go in")
	check(not lw.set_book("feather_fall", true) and lw.book_added() == 2 and lw.status_lbl.text != "", "a third is refused, with a reason")
	check(lw._validate() == "", "two new spells pass the step")
	lw.pick.spellbook.append("feather_fall")
	check(lw._validate().contains("Book"), "three don't, however they got there")
	lw.allow_unmet = true
	check(lw._validate() != "", "not even with the DM-approved box ticked")
	lw.allow_unmet = false
	lw.pick.spellbook.erase("feather_fall")
	check(not lw.set_book("shield", false) and "shield" in lw.pick.spellbook, "spells already in the book stay in it")
	check(lw.set_book("grease", false) and lw.book_added() == 1 and lw.set_book("feather_fall", true), "a spell chosen at this level can be swapped for another")
	# The tree: ticking Prepared on a spell outside the book writes it in only while there is room.
	var tree: Tree = null
	for t in lw.content.find_children("*", "Tree", true, false):
		tree = t
	check(tree != null and tree.columns == 4, "the wizard's list has a Book column")
	var after: Dictionary = lw._preview()
	check(Rules.wizard_spellbook(after).size() == 8 and Rules.spellbook_problem(after) == "", "the levelled sheet's book is exactly full (8 of 8)")
	lw.queue_free()
	# Another class levels, an ability goes up: the caster's list comes back for more spells.
	var mc := Rules.new_character()
	mc.merge({"id": "zz_prepare_test_mc", "name": "Mc", "race": "human", "background": "acolyte",
		"base_scores": {"str": 15, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 10},
		"classes": [{"id": "cleric", "level": 4, "subclass": "life"}, {"id": "fighter", "level": 3, "subclass": "champion"}],
		"asi": [{"class": "cleric", "level": 4, "type": "asi", "a": "str", "b": "str"}],
		"spells": {"cleric": ["sacred_flame", "guidance", "light", "thaumaturgy", "bless", "healing_word", "aid", "guiding_bolt", "lesser_restoration"]}}, true)
	var before_n: int = int(_info(mc, "cleric").limit)
	var lw2 := LevelUpWizard.new(mc)
	add_child(lw2)
	lw2.pick_class("fighter")
	check(lw2.spell_classes().is_empty() and not "spells" in lw2.steps, "a fighter level with no score change has no spells step")
	lw2.pick.asi = {"type": "asi2", "a": "wis", "b": "wis"}
	lw2._compute_steps()
	check(lw2.spell_classes() == ["cleric"] and "spells" in lw2.steps, "a fighter level that raises Wisdom brings the cleric list back")
	lw2.step = "spells"
	lw2._show()
	var heads: Array = []
	for l in lw2.content.find_children("*", "Label", true, false):
		heads.append(l.text)
	check(heads.any(func(t): return str(t).contains("Cleric spells")) and heads.any(func(t): return str(t).contains("WIS changed")), "the step shows the cleric list and says why")
	var mc_after: Dictionary = lw2._preview()
	check(int(_info(mc_after, "cleric").limit) == before_n + 1, "one more cleric spell can be prepared (%d -> %d)" % [before_n, int(_info(mc_after, "cleric").limit)])
	(lw2.pick.spells["cleric"] as Array).append("cure_wounds")
	check(lw2._validate() == "" and "cure_wounds" in lw2._preview().spells.cleric, "the extra cleric spell is picked at this level-up")
	for sid in ["command", "sanctuary", "shield_of_faith"]:
		(lw2.pick.spells["cleric"] as Array).append(sid)
	check(lw2._validate().contains("Cleric"), "too many cleric spells are refused, named by class")
	lw2.queue_free()
	# Quill: a wizard level with +2 INT touches the artificer list too.
	var quill := premade("Quill", "lw_quill")
	quill.classes[1].level = 7
	quill.spellbook = quill.spellbook + ["fireball", "counterspell", "haste", "fly", "slow", "blink"]
	var lw3 := LevelUpWizard.new(quill)
	add_child(lw3)
	lw3.pick_class("wizard")
	lw3.pick.asi = {"type": "asi2", "a": "int", "b": "int"}
	lw3._compute_steps()
	check(lw3.spell_classes() == ["wizard", "artificer"], "wizard 8 with +2 INT: both the wizard and the artificer lists (%s)" % str(lw3.spell_classes()))
	lw3.queue_free()

# ---------------------------------------------------------------- the builder
func _builder() -> void:
	print("== builder: multiclass prerequisites and the spellbook")
	var f := Rules.new_character()
	f.base_scores = {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10}
	f.classes = [{"id": "fighter", "level": 3, "subclass": ""}]
	check(Progression.multiclass_unmet_all(f).is_empty() and Progression.multiclass_problem(f) == "", "one class needs no prerequisite")
	var pickd: String = Progression.multiclass_default(f)
	check(pickd != "fighter" and Progression.prereq_unmet(pickd, Rules.final_scores(f)) == "", "\"Add a class\" starts on a class the scores allow (%s)" % pickd)
	f.classes.append({"id": "wizard", "level": 1, "subclass": ""})
	check(Progression.multiclass_unmet_all(f).size() == 1 and Progression.multiclass_problem(f).contains("INT"), "fighter / wizard with INT 8: the wizard's INT 13 is missing")
	f.mc_ok = true
	check(Progression.multiclass_problem(f) == "", "unless the DM approved it")
	f.erase("mc_ok")
	f.base_scores.int = 13
	check(Progression.multiclass_problem(f) == "", "INT 13 is enough")
	f.base_scores.str = 10
	f.base_scores.dex = 10
	check(Progression.multiclass_problem(f).contains("Fighter"), "the class you already have counts too (fighter: STR or DEX 13)")
	# In the builder: the warning, the tick box, and Save refusing.
	var ed = load("res://scripts/ui/character_editor.gd").new()
	add_child(ed)
	await get_tree().process_frame
	# The premade fighter (legal skills, INT 8) with a wizard level added.
	ed.ch = premade("Grukka", "builder")
	ed.ch.name = "zz prepare test (delete me)"
	ed.ch.classes = [{"id": "fighter", "level": 5, "subclass": "battle_master"}, {"id": "wizard", "level": 1, "subclass": ""}]
	check(Progression.proficiency_problem(ed.ch) == "", "the test character's skills are in order")
	ed._ensure_fields()
	ed._rebuild()
	await get_tree().process_frame
	var boxes: Array = ed.tabs.find_children("*", "CheckBox", true, false).filter(func(b): return str(b.text).contains("DM approved this multiclass"))
	check(boxes.size() == 1, "the builder shows the \"My DM approved this multiclass\" box when a prerequisite is missing")
	var n_before: int = CharacterStore.list_characters().size()
	ed._save()
	check(str(ed.title_lbl.text).begins_with("Not saved") and str(ed.title_lbl.text).contains("Multiclass") and CharacterStore.list_characters().size() == n_before, "Save refuses an unapproved multiclass")
	check(ed.tabs.get_tab_title(ed.tabs.current_tab) == "Classes & Feats", "and shows the Classes tab")
	# The spellbook in the builder: full means full.
	ed.ch.base_scores.int = 15
	ed.ch.spellbook = ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify", "grease"]
	ed.ch.book_extra = 0
	ed._rebuild()
	await get_tree().process_frame
	check(Progression.multiclass_problem(ed.ch) == "" and Rules.spellbook_problem(ed.ch) != "", "with INT 15 the class mix is fine; a seven-spell book at wizard 1 is not")
	ed._save()
	check(str(ed.title_lbl.text).begins_with("Not saved") and str(ed.title_lbl.text).contains("spellbook") and CharacterStore.list_characters().size() == n_before, "Save refuses a spellbook that is too big")
	check(ed.tabs.get_tab_title(ed.tabs.current_tab) == "Spells", "and shows the Spells tab")
	var spins: Array = ed.tabs.find_children("*", "SpinBox", true, false).filter(func(s): return str(s.tooltip_text).contains("copy or find"))
	check(spins.size() == 1, "the Spells tab has the \"copied or found\" number")
	if spins.size() == 1:
		spins[0].value = 1
		check(int(ed.ch.book_extra) == 1 and Rules.spellbook_problem(ed.ch) == "", "raising it makes room")
	ed.queue_free()
	await get_tree().process_frame
	# Nothing of this test may stay in the player's character list.
	for saved in CharacterStore.list_characters():
		if str(saved.get("id", "")).begins_with("zz_prepare_test_"):
			CharacterStore.delete_character(str(saved.id))
	check(CharacterStore.list_characters().size() == n_before, "the test left no character behind")

# ---------------------------------------------------------------- the battle screen
func _screen() -> void:
	print("== the Prepare spells window")
	Session.start_offline("Tester", 24, 14)
	var cid: String = Session.add_character(premade("Brannoc", "ui_cleric"), 1, Vector2i(3, 3))
	var qid: String = Session.add_character(premade("Quill", "ui_quill"), 1, Vector2i(4, 3))
	var bs = load("res://scenes/battle.tscn").instantiate()
	add_child(bs)
	await get_tree().process_frame
	bs.control_cid = cid
	bs.selected_cid = cid
	bs._refresh_ui()
	check(bs.prep_btn != null and not bs.prep_btn.visible, "no Prepare button before a long rest")
	Session.request({"type": "dm_long_rest", "window": true})
	await get_tree().process_frame
	bs._refresh_ui()
	check(bs.prep_btn.visible, "a long rest shows the 📖 Prepare button")
	check(is_instance_valid(bs.rest_win) and bs.rest_prep_btn != null and bs.rest_prep_btn.visible, "the Restcasting window offers it too")
	var win: PreparePanel = bs._open_prepare("")
	check(win != null and win.info.size() == 1 and win.info[0]["class"] == "cleric", "the window opens on the cleric's list")
	if win != null:
		await get_tree().process_frame
		var lim: int = int(win.info[0].limit)
		check(str(win.heads["cleric"].text).contains("%d of %d" % [(win.picks["cleric"] as Array).size(), lim]), "the heading counts the prepared spells (%s)" % win.heads["cleric"].text)
		check(win.set_prepared("cleric", "bless", false) and win.set_prepared("cleric", "lesser_restoration", true), "untick one, tick another")
		while (win.picks["cleric"] as Array).size() < lim:
			for sid in win.info[0].pool:
				if not sid in win.picks["cleric"]:
					win.set_prepared("cleric", str(sid), true)
					break
		var extra := ""
		for sid in win.info[0].pool:
			if not sid in win.picks["cleric"]:
				extra = str(sid)
				break
		check(not win.set_prepared("cleric", extra, true) and win.status_lbl.text != "", "a full list refuses another spell and says why")
		check(win.problem() == "", "the list is legal")
		win.confirm()
		await get_tree().process_frame
		check("lesser_restoration" in Session.sheets[cid].spells.cleric and not "bless" in Session.sheets[cid].spells.cleric, "Confirm sends the list and the sheet changes")
		check(not Session.engine.C(cid).get("prep_open", false), "and the change is used")
	bs._refresh_ui()
	check(bs.prep_btn.visible, "the button stays for the other character that may still prepare")
	var win2: PreparePanel = bs._open_prepare(qid)
	check(win2 != null and win2.info.size() == 2 and win2.trees.size() == 2, "the artificer / wizard gets two lists in one window")
	if win2 != null:
		win2.close()
	Session.request({"type": "dm_finish_rest"})
	await get_tree().process_frame
	# The DM's own tools: the Party tab can open any character's list.
	var win3: PreparePanel = bs._open_prepare(cid)
	check(win3 != null, "the DM can open the list again at any time")
	if win3 != null:
		win3.close()
	bs.queue_free()
	await get_tree().process_frame
