extends Node
## Dunamancy spells (EGtW): only Chronurgy and Graviturgy wizards pick them; any other wizard learns one only by
## copying it from a spell scroll or another wizard's spellbook, and can then prepare it.
## Run: Godot --headless --path . res://tests/dunamancy_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _sheet(classes: Array) -> Dictionary:
	var w := Rules.new_character()
	w.merge({"name": "Dunamancy Test", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 10, "cha": 10}, "classes": classes}, true)
	w.spells = {"wizard": []}
	w.spellbook = ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify"]
	Inventory.ensure(w)
	w.coins = {"gp": 1000}
	return w

func _ids(pool: Array) -> Array:
	return pool.map(func(s): return str(s.id))

func _scroll(sheet: Dictionary, spell: String) -> Dictionary:
	for it in Data.items.values():
		if it.has("scroll"):
			return Inventory.add(sheet, str(it.id), 1, {"spell": spell})
	return {}

func _ready() -> void:
	print("== picking")
	for sid in Rules.DUNAMANCY:
		check(Data.spells.has(sid), "%s exists" % sid)
	var cases := {"": "no subclass yet", "scribes": "Order of Scribes", "evocation": "School of Evocation"}
	for sub in cases:
		var w := _sheet([{"id": "wizard", "level": 5, "subclass": sub}])
		var ids := _ids(Rules.class_spell_pool(w, w.classes[0], 3))
		check(not ids.any(func(x): return Rules.is_dunamancy(x)), "a wizard with %s can't pick dunamancy spells" % cases[sub])
		check("fireball" in ids and "shield" in ids, "but still has the rest of the wizard list (%s)" % cases[sub])
	for sub in ["chronurgy", "graviturgy"]:
		var w := _sheet([{"id": "wizard", "level": 5, "subclass": sub}])
		var ids := _ids(Rules.class_spell_pool(w, w.classes[0], 3))
		check("gift_of_alacrity" in ids and "pulse_wave" in ids and "sapping_sting" in ids, "a %s wizard picks dunamancy spells" % sub)
	var ek := _sheet([{"id": "fighter", "level": 7, "subclass": "eldritch_knight"}])
	check(not _ids(Rules.class_spell_pool(ek, ek.classes[0], 2)).any(func(x): return Rules.is_dunamancy(x)), "an Eldritch Knight's borrowed wizard list has none")
	var fighter := _sheet([{"id": "fighter", "level": 4, "subclass": ""}])
	fighter.feats = ["magic_initiate"]
	fighter.feat_spells = {"magic_initiate": {"class": "wizard"}}
	var mi := _ids(Rules.feat_spell_pool(fighter, "magic_initiate", "first")) + _ids(Rules.feat_spell_pool(fighter, "magic_initiate", "cantrip"))
	check(not mi.any(func(x): return Rules.is_dunamancy(x)), "Magic Initiate (wizard) offers none to a non-dunamancer")

	print("== copying")
	var w := _sheet([{"id": "wizard", "level": 5, "subclass": "scribes"}])
	var sc := _scroll(w, "gift_of_alacrity")
	check(Inventory.copy_problem(w, w, sc, false) == "", "an Order of Scribes wizard may copy Gift of Alacrity from a scroll")
	var res: Dictionary = Inventory.copy_spell(w, w, sc, 100)
	check(res.ok and "gift_of_alacrity" in Rules.wizard_spellbook(w), "and it goes into the spellbook (%s)" % str(res.text).substr(0, 60))
	check("gift_of_alacrity" in _ids(Rules.class_spell_pool(w, w.classes[0], 3)), "the copied spell shows on their list now")
	check(not "pulse_wave" in _ids(Rules.class_spell_pool(w, w.classes[0], 3)), "other dunamancy spells still don't")
	var info: Dictionary = {}
	for i in Rules.prepare_info(w):
		if i["class"] == "wizard":
			info = i
	check("gift_of_alacrity" in info.get("pool", []), "and it can be prepared")
	var book := {"uid": "zz_book", "id": "spellbook", "book": ["pulse_wave", "fireball"]}
	check(Inventory.copy_problem(w, w, book, false, "pulse_wave") == "", "a non-dunamancer can copy one from another wizard's book too")
	var chrono := _sheet([{"id": "wizard", "level": 5, "subclass": "chronurgy"}])
	check(Inventory.copy_problem(chrono, chrono, book, false, "pulse_wave") == "", "a Chronurgist can copy it from a book")

	print("DUNAMANCY DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
