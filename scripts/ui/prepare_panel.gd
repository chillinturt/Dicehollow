class_name PreparePanel
extends DialogPanel
## "Prepare spells": the day's spells for a character that prepares them (cleric, druid, paladin, artificer,
## wizard), one list per class. The lists and their limits come from Rules.prepare_info; the host checks the
## result again (Session request "prepare"). Cantrips and the spells of classes that learn theirs don't change.

signal confirmed(lists: Dictionary)

var sheet: Dictionary
var info: Array = []
var picks: Dictionary = {}    # class id -> [spell ids] as ticked now
var heads: Dictionary = {}    # class id -> Label
var trees: Dictionary = {}    # class id -> Tree
var status_lbl: Label
var confirm_btn: Button
var filter := ""

func _init(sh: Dictionary, who: String, note := "") -> void:
	super("📖 Prepare spells: %s" % who, Vector2(860, 700))
	sheet = sh
	info = Rules.prepare_info(sh)
	body.add_child(DialogPanel.wrap_lbl("Choose the spells you have ready until your next long rest. Tick a spell to prepare it and untick one to make room. Cantrips and always-prepared spells don't take a place." + ((" " + note) if note != "" else ""), 13))
	var search = UIKit.line("", "Filter spells by name or text…")
	search.text_changed.connect(func(t):
		filter = str(t).to_lower()
		_apply_filter())
	body.add_child(search)
	var col = UIKit.vbox(8)
	UIKit.expand(col, true, false)
	var sc = UIKit.scroll(col)
	UIKit.expand(sc, true, true)
	body.add_child(sc)
	for i in info:
		var cid: String = i["class"]
		picks[cid] = (i.prepared as Array).duplicate()
		var head = UIKit.lbl("", 16, UIKit.GOLD)
		heads[cid] = head
		col.add_child(head)
		if not (i.always as Array).is_empty():
			col.add_child(DialogPanel.wrap_lbl("Always prepared: " + ", ".join((i.always as Array).map(func(x): return str(Data.spell(x).get("name", x)))), 13, UIKit.GOOD))
		if cid == "wizard":
			col.add_child(DialogPanel.wrap_lbl("A wizard prepares from the spellbook: only the spells written in it are listed.", 13))
		var tree = Tree.new()
		tree.columns = 3
		tree.hide_root = true
		tree.column_titles_visible = true
		tree.set_column_title(0, "Prepared")
		tree.set_column_title(1, "Lvl")
		tree.set_column_title(2, "Summary")
		tree.set_column_expand(0, false)
		tree.set_column_custom_minimum_width(0, 240)
		tree.set_column_expand(1, false)
		tree.set_column_custom_minimum_width(1, 40)
		tree.custom_minimum_size = Vector2(0, clampi(60 + 28 * (i.pool as Array).size(), 140, 420 if info.size() == 1 else 300))
		UIKit.expand(tree, true, false)
		var root = tree.create_item()
		var listed: Array = (i.pool as Array).duplicate()
		# A spell prepared by a DM's leave that the list doesn't offer can still be kept (or dropped).
		for sid in i.prepared:
			if not sid in listed:
				listed.append(sid)
		for sid in listed:
			var sp: Dictionary = Data.spell(sid)
			var it = tree.create_item(root)
			it.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
			it.set_editable(0, true)
			it.set_text(0, str(sp.get("name", sid)))
			it.set_checked(0, sid in picks[cid])
			it.set_text(1, str(int(sp.get("level", 0))))
			it.set_text(2, str(sp.get("summary", "")))
			it.set_tooltip_text(2, str(sp.get("summary", "")))
			it.set_metadata(0, sid)
		tree.item_edited.connect(func():
			var it: TreeItem = tree.get_edited()
			if it == null:
				return
			if not set_prepared(cid, str(it.get_metadata(0)), it.is_checked(0)):
				it.set_checked(0, false))
		trees[cid] = tree
		col.add_child(tree)
	if info.is_empty():
		col.add_child(UIKit.lbl("This character has no spells to prepare.", 15, UIKit.MUTED))
	status_lbl = UIKit.lbl("", 14, UIKit.BAD)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(status_lbl)
	var row = UIKit.hbox(8)
	confirm_btn = UIKit.btn("✔ Prepare these spells", confirm, "Make this the list until the next long rest. You can do this once after each long rest.")
	row.add_child(UIKit.expand(confirm_btn))
	row.add_child(UIKit.btn("Cancel", close))
	body.add_child(row)
	_update()

## Tick or untick spell `sid` on class `cid`'s list. False when the list is full (nothing changes).
func set_prepared(cid: String, sid: String, on: bool) -> bool:
	var arr: Array = picks.get(cid, [])
	var lim: int = _limit(cid)
	status_lbl.text = ""
	if on:
		if sid in arr:
			return true
		if arr.size() >= lim:
			status_lbl.text = "%s: all %d places are taken. Untick a spell first." % [str(Data.cls(cid).get("name", cid)), lim]
			return false
		arr.append(sid)
	else:
		arr.erase(sid)
	picks[cid] = arr
	_update()
	return true

func _limit(cid: String) -> int:
	for i in info:
		if i["class"] == cid:
			return int(i.limit)
	return 0

## The lists as they would be sent, and what is wrong with them ("" when fine).
func lists() -> Dictionary:
	var out: Dictionary = {}
	for cid in picks:
		out[cid] = (picks[cid] as Array).duplicate()
	return out

func problem() -> String:
	return Rules.prepare_problem(sheet, lists()) if not info.is_empty() else "nothing to prepare."

func confirm() -> void:
	var why := problem()
	if why != "":
		status_lbl.text = "Can't prepare these: " + why
		return
	confirmed.emit(lists())
	close()

func _update() -> void:
	for i in info:
		var cid: String = i["class"]
		var n: int = (picks[cid] as Array).size()
		var left: int = int(i.limit) - n
		heads[cid].text = "%s: %d of %d prepared%s  (spells up to level %d)" % [str(i.name), n, int(i.limit),
			(", %d free" % left) if left > 0 else "", int(i.max_level)]
	if confirm_btn != null:
		confirm_btn.disabled = info.is_empty()

func _apply_filter() -> void:
	for cid in trees:
		var it: TreeItem = (trees[cid] as Tree).get_root().get_first_child()
		while it:
			it.visible = filter == "" or filter in it.get_text(0).to_lower() or filter in it.get_text(2).to_lower()
			it = it.get_next()
