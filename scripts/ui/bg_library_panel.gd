class_name BgLibraryPanel
extends DialogPanel
## The background library: every picture imported on this machine, as thumbnails. Use one on the map (it keeps
## its lining-up if it was this map's picture before), import a new one, or delete one (with its full-size
## original and every copy made from it; maps that use it lose their background).

var battle
var grid: GridContainer
var empty_lbl: Label
var _confirm_id := ""

func _init(b) -> void:
	super("🖼 Background library", Vector2(820, 620))
	battle = b
	var top := UIKit.hbox(8)
	top.add_child(UIKit.btn("Import a picture…", func(): battle.bg_dialog.popup_centered_ratio(0.7)))
	var hint := DialogPanel.wrap_lbl("Or drop an image (or a .dd2vtt / .uvtt export) on the game window.", 13)
	UIKit.expand(hint)
	top.add_child(hint)
	body.add_child(top)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(sc, true, true)
	body.add_child(sc)
	var v := UIKit.vbox(6)
	UIKit.expand(v)
	sc.add_child(v)
	empty_lbl = DialogPanel.wrap_lbl("No pictures yet. Import one to start.", 14)
	v.add_child(empty_lbl)
	grid = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	UIKit.expand(grid)
	v.add_child(grid)
	refill()

func refill() -> void:
	UIKit.clear(grid)
	var rows := CharacterStore.bg_library()
	empty_lbl.visible = rows.is_empty()
	var cur := CharacterStore.bg_original_of(str(Session.vstate.get("bg", "")))
	for row in rows:
		grid.add_child(_tile(row, row.id == cur))

func _tile(row: Dictionary, in_use: bool) -> Control:
	var v := UIKit.vbox(4)
	var tr := TextureRect.new()
	tr.texture = row.thumb
	tr.custom_minimum_size = Vector2(230, 140)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	v.add_child(UIKit.panel(tr, Color("#0b0910"), UIKit.GOLD if in_use else UIKit.GOLD_SOFT))
	var nm := UIKit.lbl(str(row.name), 13, UIKit.GOLD if in_use else UIKit.INK)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.custom_minimum_size = Vector2(230, 0)
	nm.tooltip_text = str(row.name)
	v.add_child(nm)
	var cnt := BgAlign.parse_count(str(row.name))
	v.add_child(UIKit.lbl("%d × %d px%s%s" % [row.w, row.h, ("  ·  %d × %d squares" % [cnt.x, cnt.y]) if cnt != Vector2i.ZERO else "",
		"  ·  on this map" if in_use else ""], 12, UIKit.MUTED))
	var h := UIKit.hbox(4)
	var use := UIKit.btn("Use on this map", func(): _use(str(row.id)))
	use.disabled = in_use
	h.add_child(UIKit.expand(use))
	var del := UIKit.btn("Delete?" if _confirm_id == row.id else "Delete", func(): _delete(str(row.id)), "Removes the picture from this computer. Maps that use it lose their background.")
	if _confirm_id == row.id:
		del.add_theme_color_override("font_color", Color("#ff8a7a"))
		del.text = "Sure? Delete"
	h.add_child(del)
	v.add_child(h)
	return v

func _use(id: String) -> void:
	var k := CharacterStore.bg_key_for(id)
	if k == "":
		battle._flash("That picture couldn't be loaded.")
		return
	Session.request({"type": "dm_background", "key": k})
	refill()

func _delete(id: String) -> void:
	if _confirm_id != id:
		_confirm_id = id
		refill()
		return
	_confirm_id = ""
	if CharacterStore.bg_original_of(str(Session.vstate.get("bg", ""))) == id:
		Session.request({"type": "dm_background", "key": ""})
	CharacterStore.delete_bg(id)
	refill()
