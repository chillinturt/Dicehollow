class_name ItemPicker
extends VBoxContainer
## Pick any item to add or hand out: a category, the item, and when it applies the weapon or armor a magic
## item is made from, a scroll's spell, a damage type, and how many. Used by the character builder
## ("Add item") and the DM's Loot tab. current() returns {"id", "qty", "base", "spell", "dtype"}.

const CATS := [["weapon", "Weapons"], ["armor", "Armor & shields"], ["gear", "Adventuring gear"], ["consumable", "Consumables"],
	["tool", "Tools & focuses"], ["pack", "Equipment packs"], ["treasure", "Gems & art"], ["magic", "Magic items"]]

var cat := "magic"
var id := ""
var base := ""
var spell := ""
var dtype := "fire"
var qty := 1
var book_level := 1     # a spellbook with spells in it: random wizard spells up to this level...
var book_n := 0         # ...this many (0: a blank book)
var book_names := ""    # ...or these, by name, comma-separated
var _row2: HBoxContainer
var _book_box: VBoxContainer   # a spellbook's spells (shown only for the Spellbook)
var _items_opt: OptionButton
var _show_qty := true

func _init(start_cat := "magic", show_qty := true) -> void:
	cat = start_cat
	_show_qty = show_qty
	add_theme_constant_override("separation", 4)
	var r1 := UIKit.hbox(4)
	var co := UIKit.option(CATS, cat, func(k):
		cat = k
		id = ""
		_fill())
	co.fit_to_longest_item = false
	co.custom_minimum_size = Vector2(150, 0)
	r1.add_child(co)
	_items_opt = OptionButton.new()
	_items_opt.fit_to_longest_item = false
	# Long names ("Moon-Touched Sword (common)") shorten with … rather than widening the column; the tooltip has them whole.
	_items_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_items_opt.custom_minimum_size = Vector2(90, 0)
	UIKit.expand(_items_opt)
	_items_opt.item_selected.connect(func(i):
		id = str(_items_opt.get_item_metadata(i))
		base = ""
		spell = ""
		_fill_details())
	r1.add_child(_items_opt)
	add_child(r1)
	_row2 = UIKit.hbox(4)
	add_child(_row2)
	_book_box = UIKit.vbox(4)
	add_child(_book_box)
	_fill()

static func _in_cat(d: Dictionary, k: String) -> bool:
	var kind := str(d.get("kind", ""))
	var c := str(d.get("cat", ""))
	match k:
		"weapon": return kind == "weapon" or (kind == "special" and str(d.get("base_kind", "")) == "weapon")
		"armor": return kind in ["armor", "shield"]
		"gear": return (kind == "gear" and c in ["adventuring", "food", "light", "clothing", "ammo", "material"]) or (kind == "special" and str(d.get("base_kind", "")) == "ammo")
		"consumable": return kind == "gear" and c == "consumable"
		"tool": return kind == "gear" and c in ["tool", "focus", "component"]
		"pack": return kind == "gear" and c == "pack"
		"treasure": return kind == "gear" and c == "treasure"
		"magic": return kind == "magic"
	return false

func _fill() -> void:
	_items_opt.clear()
	var arr: Array = Data.items.values().filter(func(d): return _in_cat(d, cat))
	arr.sort_custom(func(a, b):
		var ra := Inventory.RARITIES.find(str(a.get("rarity", "")))
		var rb := Inventory.RARITIES.find(str(b.get("rarity", "")))
		return [ra, str(a.name)] < [rb, str(b.name)])
	for i in arr.size():
		var d: Dictionary = arr[i]
		var lbl := str(d.name)
		if str(d.get("rarity", "")) != "":
			lbl += "  (%s)" % str(d.rarity).replace("_", " ")
		_items_opt.add_item(lbl, i)
		_items_opt.set_item_metadata(i, str(d.id))
	if not arr.is_empty():
		var idx := 0
		for i in arr.size():
			if str(arr[i].id) == id:
				idx = i
		_items_opt.select(idx)
		id = str(arr[idx].id)
	_fill_details()

func _fill_details() -> void:
	UIKit.clear(_row2)
	UIKit.clear(_book_box)
	if id == "spellbook":
		_fill_book()
	var d := Data.item(id)
	_items_opt.tooltip_text = Inventory.plain(Inventory.describe({"id": id})) if not d.is_empty() else ""
	if str(d.get("base_kind", "")) != "":
		var opts: Array = []
		for b in Inventory.bases_for(d):
			opts.append([str(b.id), str(b.name)])
		if base == "" or not opts.any(func(o): return o[0] == base):
			base = str(opts[0][0]) if not opts.is_empty() else ""
		var bo := UIKit.option(opts, base, func(v): base = str(v))
		bo.fit_to_longest_item = false
		bo.tooltip_text = "Which %s it is" % str(d.base_kind)
		UIKit.expand(bo)
		_row2.add_child(bo)
	if d.has("scroll"):
		var lv := int(d.scroll.level)
		var opts: Array = [["", "Random spell"]]
		var sps: Array = Data.spells.values().filter(func(s): return int(s.get("level", -1)) == lv and s.get("combat", null) is Dictionary)
		sps.sort_custom(func(a, b): return str(a.name) < str(b.name))
		for s in sps:
			opts.append([str(s.id), str(s.name)])
		var so := UIKit.option(opts, spell, func(v): spell = str(v))
		so.fit_to_longest_item = false
		UIKit.expand(so)
		_row2.add_child(so)
	if d.get("choose_dtype", false):
		var opts: Array = []
		for t in Inventory.DAMAGE_CHOICES:
			opts.append([t, t.capitalize()])
		_row2.add_child(UIKit.option(opts, dtype, func(v): dtype = str(v)))
	if _show_qty:
		var qs := UIKit.spin(1, 100, qty, func(v): qty = int(v))
		qs.prefix = "×"
		qs.custom_minimum_size = Vector2(80, 0)
		_row2.add_child(qs)

func current() -> Dictionary:
	var r := {"id": id, "qty": qty, "base": base, "spell": spell, "dtype": dtype if Data.item(id).get("choose_dtype", false) else ""}
	if id == "spellbook" and (book_n > 0 or book_names.strip_edges() != ""):
		r.book = named_spells(book_names)
		r.book_level = book_level
		r.book_n = maxi(1, book_n)
	return r

## Spell ids for a comma-separated list of names or ids ("Shield, sleep, magic_missile"); unknown names are skipped.
static func named_spells(txt: String) -> Array:
	var out: Array = []
	for part in txt.split(",", false):
		var key := part.strip_edges().to_lower()
		if key == "":
			continue
		for sp in Data.spells.values():
			if str(sp.id) == key.replace(" ", "_").replace("'", "") or str(sp.name).to_lower() == key:
				out.append(str(sp.id))
				break
	return out

## A spellbook's contents: blank, a few random wizard spells, or the ones the DM names.
func _fill_book() -> void:
	var r := UIKit.hbox(4)
	var n := UIKit.spin(0, 40, book_n, func(v): book_n = int(v))
	n.prefix = "Spells"
	n.tooltip_text = "How many random wizard spells are written in it (0: a blank book)"
	UIKit.expand(n)
	r.add_child(n)
	var lv := UIKit.spin(1, 9, book_level, func(v): book_level = int(v))
	lv.prefix = "up to level"
	lv.tooltip_text = "The highest level of the random spells"
	UIKit.expand(lv)
	r.add_child(lv)
	_book_box.add_child(r)
	var names := UIKit.line(book_names, "…or name them: Shield, Sleep, Fireball")
	names.tooltip_text = "Wizard spells to write in it, by name, separated by commas. Named spells replace the random ones."
	names.text_changed.connect(func(t): book_names = t)
	_book_box.add_child(names)
