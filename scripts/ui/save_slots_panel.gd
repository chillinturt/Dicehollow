class_name SaveSlotsPanel
extends VBoxContainer
## An adventure's save slots (CharacterStore save slots): the game's own save, which it writes as it goes,
## then one row per slot with when it was saved, where, the party, and Save / Load / Delete buttons.
## In a game (`can_save`) every slot can be saved into; on the main menu slots can only be loaded or deleted.
## The owner does the saving and loading: `save_pressed(n, label)` and `load_pressed(n)` (n = 0 for the
## game's own save).

signal save_pressed(slot: int, label: String)
signal load_pressed(slot: int)

var game := ""
var can_save := false
var save_blocked := ""   # why saving is off right now ("" when it isn't), shown above the slots
var label_edit: LineEdit

func _init(game_name: String, saving: bool, blocked := "") -> void:
	game = game_name
	can_save = saving
	save_blocked = blocked
	add_theme_constant_override("separation", 6)
	refresh()

## Rebuild the rows from the files on disk.
func refresh() -> void:
	UIKit.clear(self)
	label_edit = null
	if can_save:
		if save_blocked != "":
			var bl := UIKit.lbl("⚠ " + save_blocked, 13, UIKit.BAD)
			bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			add_child(bl)
		else:
			var lr := UIKit.hbox(6)
			lr.add_child(UIKit.lbl("Note for the save", 13, UIKit.MUTED))
			label_edit = UIKit.line("", "optional: \"before the goblin cave\"")
			label_edit.max_length = 60
			UIKit.expand(label_edit)
			lr.add_child(label_edit)
			add_child(lr)
	var own := CharacterStore.campaign_summary(game)
	if not own.is_empty():
		add_child(_row(0, "Autosave", own, "The game saves itself as you go: every minute out of a fight, after each fight and when you leave."))
	for s in CharacterStore.list_slots(game):
		add_child(_row(int(s.slot), "Slot %d" % int(s.slot), s, ""))

func _row(n: int, title: String, s: Dictionary, tip: String) -> Control:
	var row := UIKit.hbox(8)
	var v := UIKit.vbox(0)
	UIKit.expand(v)
	var head := UIKit.lbl(title, 15, UIKit.GOLD)
	head.tooltip_text = tip
	head.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(head)
	var empty: bool = s.get("empty", false)
	var detail := ""
	if empty:
		detail = "Empty"
	elif s.get("broken", false):
		detail = "This save can't be read."
	else:
		var bits: Array = []
		if str(s.get("label", "")) != "":
			bits.append("“%s”" % str(s.label))
		if int(s.get("saved", 0)) > 0:
			bits.append("saved %s" % UIKit.when_text(int(s.saved)))
		var names: Array = []
		for ch in s.get("characters", []):
			names.append("%s L%d" % [str(ch.name), int(ch.level)])
		if not names.is_empty():
			bits.append(", ".join(names))
		detail = " · ".join(bits)
	var dl := UIKit.lbl(detail, 12, UIKit.MUTED)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(dl)
	row.add_child(v)
	if n > 0 and can_save:
		# Saving over a save asks once more.
		var ask: bool = not empty and not s.get("broken", false)
		var sb := UIKit.btn("💾 Save", Callable(), "Save the game here" + ("" if empty else " (replaces what's in this slot: click twice)"))
		sb.pressed.connect(func():
			if ask and sb.text == "💾 Save":
				sb.text = "Replace?"
				return
			save_pressed.emit(n, label_edit.text if label_edit != null else "")
			refresh())
		sb.disabled = save_blocked != ""
		row.add_child(sb)
	if not empty and not s.get("broken", false):
		var lb := UIKit.btn("⟲ Load", func(): load_pressed.emit(n),
			"Carry on from this save" + (". What has happened since the last save is lost." if can_save else ""))
		lb.add_theme_color_override("font_color", UIKit.GOLD)
		row.add_child(lb)
	if n > 0 and not empty:
		var db := UIKit.btn("🗑", func(): pass, "Delete this save (click twice)")
		db.pressed.connect(func():
			if db.text == "🗑":
				db.text = "Delete?"
				return
			CharacterStore.delete_slot(game, n)
			refresh())
		row.add_child(db)
	return row
