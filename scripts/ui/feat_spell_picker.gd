extends RefCounted
## Rows for picking the spells a feat grants (Rules.SPELL_FEATS): Magic Initiate's class and spells, Fey Touched's
## 1st-level spell, Ritual Caster's rituals... Shared by the character builder and the level-up wizard.
## `sheet` is the character the pools are read from; `store` ({class, ability, spells, rituals}) is edited in place
## and must be the sheet's feat_spells[fid]. `on_change.call(rebuild: bool)` runs after each change.

static func build(parent: Control, sheet: Dictionary, fid: String, store: Dictionary, on_change: Callable) -> void:
	var fd: Dictionary = Rules.SPELL_FEATS.get(fid, {})
	if fd.is_empty():
		return
	var fname: String = str(Data.feat(fid).get("name", fid))
	var head := UIKit.lbl("%s spells" % fname, 15, UIKit.GOLD)
	parent.add_child(head)
	if not store.get("spells", null) is Array:
		store.spells = []
	if not store.get("rituals", null) is Array:
		store.rituals = []
	var fixed: Array = fd.get("fixed", [])
	var note: PackedStringArray = []
	if not fixed.is_empty():
		note.append("You learn " + ", ".join(fixed.map(func(x): return str(Data.spell(x).get("name", x)))) + ".")
	if int(fd.get("first", 0)) > 0 or fixed.any(func(x): return int(Data.spell(x).get("level", 0)) > 0):
		note.append("Each leveled spell is free once per long rest" + (" and can also be cast with your spell slots." if fd.get("slots", false) else " (at its lowest level)."))
	if int(fd.get("rituals", 0)) > 0:
		note.append("Your ritual book holds two 1st-level rituals to start; rituals you find and copy may go up to half your level (rounded up). Cast only as rituals.")
	if not note.is_empty():
		parent.add_child(_wrap(" ".join(note), 13, UIKit.MUTED))
	# The class list (Magic Initiate, Spell Sniper, Ritual Caster): changing it clears the picks.
	if fd.has("classes"):
		var items: Array = []
		for cid in fd.classes:
			items.append([cid, "%s (%s)" % [str(Data.cls(cid).get("name", cid)), str(Rules.CLASS_SPELL_ABILITY.get(cid, "int")).to_upper()]])
		parent.add_child(_row("Class list", UIKit.option(items, Rules.feat_spell_class(sheet, fid), func(id):
			if str(id) != str(store.get("class", "")):
				store["class"] = str(id)
				store.spells = []
				store.rituals = []
				on_change.call(true))))
	if str(fd.get("ability", "")) == "pick":
		var ab: Array = [["int", "Intelligence"], ["wis", "Wisdom"], ["cha", "Charisma"]]
		parent.add_child(_row("Spellcasting ability", UIKit.option(ab, Rules.feat_spell_ability(sheet, fid), func(id):
			store["ability"] = str(id)
			on_change.call(false))))
	else:
		parent.add_child(_wrap("Spellcasting ability: %s" % Rules.feat_spell_ability(sheet, fid).to_upper(), 13, UIKit.MUTED))
	# Cantrips and the 1st-level spell share store.spells; each dropdown owns one slot of it.
	var groups: Array = []
	for i in int(fd.get("cantrips", 0)):
		groups.append(["cantrip", "Cantrip %d" % (i + 1) if int(fd.cantrips) > 1 else "Cantrip"])
	for i in int(fd.get("first", 0)):
		groups.append(["first", "1st-level spell" + (" (%s)" % " or ".join(fd.schools) if fd.has("schools") else "")])
	var pools := {}
	for g in groups:
		if not pools.has(g[0]):
			pools[g[0]] = Rules.feat_spell_pool(sheet, fid, g[0])
	var by_kind := {"cantrip": [], "first": []}
	for sid in store.spells:
		var lv := int(Data.spell(str(sid)).get("level", -1))
		if lv == 0:
			by_kind.cantrip.append(str(sid))
		elif lv == 1:
			by_kind.first.append(str(sid))
	var counters := {"cantrip": 0, "first": 0}
	for g in groups:
		var kind: String = g[0]
		var idx: int = counters[kind]
		counters[kind] = idx + 1
		var items: Array = [["", "— choose —"]]
		for s in pools[kind]:
			items.append([str(s.id), str(s.name)])
		var cur: String = str(by_kind[kind][idx]) if idx < by_kind[kind].size() else ""
		parent.add_child(_row(g[1], UIKit.option(items, cur, func(id):
			var arr: Array = by_kind[kind]
			while arr.size() <= idx:
				arr.append("")
			arr[idx] = str(id)
			store.spells = (by_kind.cantrip + by_kind.first).filter(func(x): return str(x) != "")
			on_change.call(false))))
	if int(fd.get("rituals", 0)) > 0:
		var ritems: Array = [["", "— none —"]]
		for s in Rules.feat_spell_pool(sheet, fid, "ritual"):
			ritems.append([str(s.id), "%s (level %d)" % [str(s.name), int(s.level)]])
		var rarr: Array = store.rituals
		for i in maxi(int(fd.rituals), rarr.size() + 1):
			var ridx := i
			parent.add_child(_row("Ritual %d" % (i + 1), UIKit.option(ritems, str(rarr[i]) if i < rarr.size() else "", func(id):
				var cur2: Array = store.rituals
				while cur2.size() <= ridx:
					cur2.append("")
				cur2[ridx] = str(id)
				store.rituals = cur2.filter(func(x): return str(x) != "")
				on_change.call(true))))

static func _row(label: String, ctrl: Control) -> Control:
	var h := UIKit.hbox(10)
	var l := UIKit.lbl("   " + label, 14, UIKit.MUTED)
	l.custom_minimum_size = Vector2(170, 0)
	h.add_child(l)
	UIKit.expand(ctrl)
	h.add_child(ctrl)
	return h

static func _wrap(text: String, fsize: int, color: Color) -> Label:
	var l := UIKit.lbl(text, fsize, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(80, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l
