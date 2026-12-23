class_name QuestPanel
extends HBoxContainer
## The quest log (Quests). Everyone sees the party's quests: under way, ready to hand in, done; with who gave
## each, what they said, how it stands, where its goal lies and the reward. The DM also sees quests still on
## offer, and writes and runs quests here: who gives it, what they say, the goal (the DM decides / defeat
## creatures / bring back an item / deliver an item to someone), the reward, a private note; then offers it,
## starts it, marks it ready, completes it (paying the reward) or fails it. Changes go out as requests
## (request_made) for battle.gd to send.

signal request_made(req: Dictionary)

var dm := false
var _get_c: Callable   # -> the viewer's selected character (for directions), or {}
var _list: ItemList
var _ids: Array = []
var _sel := ""
var _view: VBoxContainer
var _key := 0
var _show_done := true
## The NPC a new quest is from (battle: "Write a quest for them").
var new_giver := ""
# DM editor
var _ed: Dictionary = {}

func _init(for_dm: bool, get_c: Callable) -> void:
	dm = for_dm
	_get_c = get_c
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := UIKit.vbox(6)
	left.custom_minimum_size = Vector2(270, 0)
	add_child(left)
	_list = ItemList.new()
	UIKit.expand(_list, true, true)
	_list.item_selected.connect(func(i):
		_sel = str(_ids[i]) if i < _ids.size() else ""
		_key = 0
		refresh())
	left.add_child(_list)
	left.add_child(UIKit.check("Show finished quests", _show_done, func(p):
		_show_done = p
		_key = 0
		refresh()))
	if dm:
		left.add_child(UIKit.btn("＋ New quest", func():
			_sel = "+"
			_key = 0
			refresh(), "Write a quest of your own: who gives it, what they say, the goal and the reward"))
	_view = UIKit.vbox(8)
	var sc := UIKit.scroll(_view)
	UIKit.expand(sc, true, true)
	add_child(sc)

func _ready() -> void:
	refresh()

func _quests() -> Array:
	return Quests.list(Session.vstate).filter(func(q): return (dm or Quests.status_of(q) != "offered") and (_show_done or not Quests.status_of(q) in ["done", "failed"]))

func refresh() -> void:
	var qs := _quests()
	var c: Dictionary = _get_c.call()
	var k := hash([qs, _sel, c.get("pos", null), c.get("inventory", []), Session.vstate.get("stream", {}).get("ox", 0), Session.vstate.get("stream", {}).get("oy", 0)])
	if k == _key:
		return
	_key = k
	# Keep a half-typed edit: the DM's editor is rebuilt only when the quest picked changes.
	var editing: bool = dm and not _ed.is_empty() and str(_ed.get("qid", "")) == _sel and _sel != "" \
		and (_sel == "+" or str(_ed.get("status", "")) == Quests.status_of(Quests.by_id(Session.vstate, _sel)))
	_list.clear()
	_ids = []
	var order := ["ready", "active", "offered", "done", "failed"]
	qs.sort_custom(func(a, b): return order.find(Quests.status_of(a)) < order.find(Quests.status_of(b)))
	for q in qs:
		var icon: String = {"ready": "✔ ", "active": "▶ ", "offered": "✉ ", "done": "★ ", "failed": "✖ "}.get(Quests.status_of(q), "")
		var lv := ("  · Lv %d" % int(q.danger)) if bool(q.get("auto", false)) and q.has("danger") and Quests.status_of(q) in Quests.OPEN else ""
		_list.add_item(icon + str(q.get("title", "")) + lv)
		_list.set_item_tooltip(_list.item_count - 1, "%s · %s" % [Quests.STATUS_NAMES.get(Quests.status_of(q), ""), str(q.get("giver_name", ""))])
		if Quests.status_of(q) in ["done", "failed"]:
			_list.set_item_custom_fg_color(_list.item_count - 1, UIKit.MUTED)
		elif Quests.status_of(q) == "ready":
			_list.set_item_custom_fg_color(_list.item_count - 1, UIKit.GOLD)
		_ids.append(str(q.id))
		if str(q.id) == _sel:
			_list.select(_list.item_count - 1)
	if _sel != "+" and not _sel in _ids:
		_sel = str(_ids[0]) if not _ids.is_empty() else ""
		if _sel != "":
			_list.select(0)
		editing = false
	if editing:
		_fill_view(Quests.by_id(Session.vstate, _sel), true)
		return
	UIKit.clear(_view)
	_ed = {}
	if _sel == "+":
		_build_editor({})
		return
	if _sel == "":
		_view.add_child(UIKit.lbl("No quests yet." if not dm else "No quests yet. Talk to the townsfolk, or write one with ＋ New quest.", 15, UIKit.MUTED))
		if not dm:
			_view.add_child(UIKit.lbl("People with a [!] over their heads have work. Walk up to them and press 💬 Talk.", 13, UIKit.MUTED))
		return
	var q := Quests.by_id(Session.vstate, _sel)
	_fill_view(q, false)
	if dm:
		_build_editor(q)

## The quest as the party knows it (and its status line). `only_status`: just update the parts that change.
func _fill_view(q: Dictionary, only_status: bool) -> void:
	if only_status:
		var lbl = _ed.get("progress", null)
		if is_instance_valid(lbl):
			lbl.text = _status_line(q)
		return
	var box := UIKit.vbox(6)
	_view.add_child(box)
	box.add_child(UIKit.header(str(q.get("title", "")), 22))
	var who := str(q.get("giver_name", ""))
	box.add_child(UIKit.lbl("%s%s%s" % [Quests.KINDS.get(str(q.get("kind", "custom")), "Quest"), (" · from " + who) if who != "" else "",
		(" of " + str(q.town)) if str(q.get("town", "")) != "" else ""], 13, UIKit.MUTED))
	var st := UIKit.rich(_status_line(q), true)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(st)
	if dm:
		_ed["progress"] = st
	if str(q.get("intro", "")) != "":
		var t := UIKit.rich(str(q.intro).replace("[", "[lb]").replace("[lb]b]", "[b]").replace("[lb]/b]", "[/b]"), true)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(UIKit.panel(t, Color("#221b2c")))
	var lvt := Quests.level_text(q, GameCalendar.party_level(Session.vengine) if Session.vengine != null else 0)
	if lvt != "":
		box.add_child(UIKit.lbl(lvt, 14, _level_colour(q)))
	box.add_child(UIKit.lbl("Reward: " + Quests.reward_text(q), 14, UIKit.GOLD))
	if not dm and Quests.status_of(q) in ["active", "ready"]:
		var c: Dictionary = _get_c.call()
		var gb := UIKit.btn("Give up this quest", func(): request_made.emit({"type": "quest_abandon", "qid": str(q.id)}),
			"Drop it: it goes back on offer with whoever gave it%s" % (" (the parcel goes back too)" if Quests.goal_kind(q) == "deliver" else ""))
		gb.disabled = c.is_empty()
		box.add_child(gb)
	if dm and str(q.get("dm_note", "")) != "":
		box.add_child(UIKit.lbl("Your note: " + str(q.dm_note), 13, Color("#c8a0ff")))

func _status_line(q: Dictionary) -> String:
	var c: Dictionary = _get_c.call()
	var col: String = {"ready": "#ffd166", "active": "#8fd0ff", "offered": "#a59cb5", "done": "#5cc892", "failed": "#ff7a6a"}.get(Quests.status_of(q), "#ffffff")
	var line := "[color=%s][b]%s[/b][/color]" % [col, Quests.STATUS_NAMES.get(Quests.status_of(q), "")]
	if Quests.status_of(q) in ["active", "ready"]:
		line += "  ·  " + Quests.progress_text(Session.vengine, q).replace("[", "[lb]")
		var where := Quests.direction_text(Session.vstate, q, c)
		if where != "" and Quests.status_of(q) == "active":
			line += "\n[color=#a59cb5]%s: %s from %s.[/color]" % ["Goal" if Quests.goal_kind(q) != "deliver" else str(q.target.get("to_town", "The town")), where, str(c.get("name", "you"))]
	return line

# ---------------------------------------------------------------- the DM's editor

## The DM's controls for quest `q` ({} = a new one).
func _build_editor(q: Dictionary) -> void:
	var new := q.is_empty()
	var qid := str(q.get("id", ""))
	_ed = {"qid": "+" if new else qid, "status": Quests.status_of(q) if not new else "offered"}
	var sec := UIKit.vbox(6)
	_view.add_child(UIKit.panel(sec, Color("#1c1626")))
	sec.add_child(UIKit.lbl("New quest" if new else "Edit (only you see this)", 16, UIKit.GOLD))
	# Running it.
	if not new:
		var row := UIKit.hbox(4)
		var stq := Quests.status_of(q)
		for e in [["offered", "Offer", "Back on offer: players take it on by talking to whoever gives it"], ["active", "Start", "Under way, as if the party had accepted it"],
				["ready", "Mark ready", "The goal is met: the party hands it in to whoever gave it"], ["failed", "Fail", "It failed: it stays in the log, crossed out"]]:
			var b := UIKit.btn(e[1], func(): request_made.emit({"type": "dm_quest", "op": "status", "qid": qid, "status": e[0]}), e[2])
			b.disabled = stq == e[0]
			row.add_child(UIKit.expand(b))
		sec.add_child(row)
		var cb := UIKit.btn("🏆 Complete and pay the reward", func(): request_made.emit({"type": "dm_quest", "op": "complete", "qid": qid}),
			"Hand it in for the party now: gold shared among the characters on the map, items to the first, bonus XP shared")
		cb.disabled = stq == "done"
		sec.add_child(cb)
	_ed.title = UIKit.line(str(q.get("title", "")), "Title (Wolves at the mill)")
	sec.add_child(_ed.title)
	# Who gives it: any NPC on the map.
	var npcs: Array = [["", "(nobody on the map)"]]
	for o in MapObjects.list(Session.vstate):
		if Quests.is_npc(o):
			npcs.append([str(o.get("nid", "")), Quests.npc_heading(o)])
	var gr := UIKit.hbox(4)
	gr.add_child(UIKit.lbl("Given by", 13, UIKit.MUTED))
	_ed.giver = UIKit.option(npcs, str(q.get("giver", new_giver if new else "")))
	_ed.giver.fit_to_longest_item = false
	gr.add_child(UIKit.expand(_ed.giver))
	sec.add_child(gr)
	sec.add_child(UIKit.lbl("What they say when they offer it", 13, UIKit.MUTED))
	_ed.intro = _text(str(q.get("intro", "")), 110)
	sec.add_child(_ed.intro)
	_ed.goal = UIKit.line(str(q.get("goal", "")), "The goal in a line (Kill the wolves at the mill)")
	sec.add_child(_ed.goal)
	# The goal.
	var t: Dictionary = q.get("target", {"kind": "manual"})
	var kr := UIKit.hbox(4)
	kr.add_child(UIKit.lbl("Goal", 13, UIKit.MUTED))
	var goals: Array = []
	for g in Quests.GOALS:
		goals.append([g, Quests.GOALS[g]])
	var gbox := UIKit.vbox(4)
	_ed.kind = UIKit.option(goals, str(t.get("kind", "manual")), func(_id): _fill_goal(gbox, q))
	_ed.kind.fit_to_longest_item = false
	kr.add_child(UIKit.expand(_ed.kind))
	sec.add_child(kr)
	sec.add_child(gbox)
	_fill_goal(gbox, q)
	# The reward.
	var r: Dictionary = q.get("reward", {})
	var rr := UIKit.hbox(4)
	rr.add_child(UIKit.lbl("Reward: gp", 13, UIKit.MUTED))
	_ed.gp = UIKit.spin(0, 100000, int(r.get("gp", 0)))
	rr.add_child(_ed.gp)
	rr.add_child(UIKit.lbl("bonus XP", 13, UIKit.MUTED))
	_ed.xp = UIKit.spin(0, 1000000, int(r.get("xp", 0)))
	rr.add_child(_ed.xp)
	sec.add_child(rr)
	_ed.items = (r.get("items", []) as Array).duplicate(true)
	_ed.ibox = UIKit.vbox(2)
	sec.add_child(_ed.ibox)
	var picker := ItemPicker.new("magic", true)
	_fill_items()
	var isec := UIKit.section(sec, "Add an item to the reward", "dm.quest.items", false)
	isec.add_child(picker)
	isec.add_child(UIKit.btn("Add to the reward", func():
		var e: Dictionary = picker.current()
		if not Data.item(str(e.get("id", ""))).is_empty() and _ed.items.size() < 8:
			_ed.items.append(e)
			_fill_items()))
	sec.add_child(UIKit.lbl("What they say when it's handed in", 13, UIKit.MUTED))
	_ed.done = _text(str(q.get("done_text", "")), 60)
	sec.add_child(_ed.done)
	sec.add_child(UIKit.lbl("Your private note (players never see it)", 13, Color("#c8a0ff")))
	_ed.note = _text(str(q.get("dm_note", "")), 50)
	sec.add_child(_ed.note)
	var br := UIKit.hbox(4)
	br.add_child(UIKit.expand(UIKit.btn("💾 Save" if not new else "💾 Write it (on offer)", func(): _save())))
	if not new:
		br.add_child(UIKit.btn("🗑 Delete", func():
			request_made.emit({"type": "dm_quest", "op": "delete", "qid": qid})
			_sel = ""
			_key = 0, "Delete this quest for good"))
	sec.add_child(br)

## The reward's items, each with ✕ to take it out.
func _fill_items() -> void:
	var ibox: VBoxContainer = _ed.ibox
	UIKit.clear(ibox)
	for i in _ed.items.size():
		var e: Dictionary = _ed.items[i]
		var row := UIKit.hbox(4)
		row.add_child(UIKit.expand(UIKit.lbl("🎁 " + Inventory.display_name(e) + (" ×%d" % int(e.qty) if int(e.get("qty", 1)) > 1 else ""), 13)))
		row.add_child(UIKit.btn("✕", func():
			_ed.items.erase(e)
			_fill_items(), "Take it out of the reward"))
		ibox.add_child(row)

func _text(s: String, h: int) -> TextEdit:
	var te := TextEdit.new()
	te.text = s
	te.custom_minimum_size = Vector2(0, h)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	return te

## The goal's own fields: creatures to defeat, the item to bring back (and a container to hide it in), or the
## item to deliver and to whom.
func _fill_goal(box: VBoxContainer, q: Dictionary) -> void:
	UIKit.clear(box)
	var kind := _opt_id(_ed.kind)
	var t: Dictionary = q.get("target", {})
	_ed.cids = (t.get("cids", []) as Array).duplicate()
	match kind:
		"kill":
			var auto_mids: Array = t.get("mids", [])
			if not auto_mids.is_empty():
				box.add_child(UIKit.lbl("Its monsters are placed by Adventure mode when the party gets near.", 12, UIKit.MUTED))
			box.add_child(UIKit.lbl("Defeat these (ready when every one is dead):", 13, UIKit.MUTED))
			var any := false
			for c in Session.vengine.all_combatants():
				if str(c.get("team", "")) == "party" or c.get("dead", false):
					continue
				any = true
				var cid := str(c.id)
				box.add_child(UIKit.check(str(c.name), cid in _ed.cids, func(p):
					if p and not cid in _ed.cids:
						_ed.cids.append(cid)
					elif not p:
						_ed.cids.erase(cid)))
			if not any:
				box.add_child(UIKit.lbl("No enemies on the map: place them first (Monsters tab).", 12, UIKit.MUTED))
		"fetch", "deliver":
			_ed.item = UIKit.line(str(t.get("item", "")), "The item (Grandmother's locket)" if kind == "fetch" else "The parcel (A sealed letter)")
			box.add_child(_ed.item)
			if kind == "fetch":
				var conts: Array = [["", "(put it somewhere)"]]
				for o in MapObjects.list(Session.vstate):
					if MapObjects.kind(o).get("container", false):
						conts.append([str(o.id), "%s at %d, %d" % [MapObjects.name_of(o), o.pos.x, o.pos.y]])
				var row := UIKit.hbox(4)
				var copt := UIKit.option(conts, "")
				copt.fit_to_longest_item = false
				row.add_child(UIKit.expand(copt))
				var qid := str(q.get("id", ""))
				var pb := UIKit.btn("Hide it there", func():
					if _opt_id(copt) != "" and qid != "":
						request_made.emit({"type": "dm_quest", "op": "place", "qid": qid, "obj": _opt_id(copt)}),
					"Put the item in this chest, crate or barrel: the party finds it when they open it (save the quest first)")
				pb.disabled = qid == ""
				row.add_child(pb)
				box.add_child(row)
				box.add_child(UIKit.lbl("Ready while someone in the party carries it; handed in to whoever gave the quest.", 12, UIKit.MUTED))
			else:
				var npcs: Array = [["", "(pick who receives it)"]]
				for o in MapObjects.list(Session.vstate):
					if Quests.is_npc(o) and str(o.get("k", "")) == "npc":
						npcs.append([str(o.get("nid", "")), Quests.npc_heading(o)])
				var row2 := UIKit.hbox(4)
				row2.add_child(UIKit.lbl("Deliver to", 13, UIKit.MUTED))
				_ed.to = UIKit.option(npcs, str(t.get("to", "")))
				_ed.to.fit_to_longest_item = false
				row2.add_child(UIKit.expand(_ed.to))
				box.add_child(row2)
				box.add_child(UIKit.lbl("Whoever takes it on carries the parcel; the person it's for pays the reward.", 12, UIKit.MUTED))
		_:
			box.add_child(UIKit.lbl("You decide: press Mark ready (or Complete) when the party has done it.", 12, UIKit.MUTED))

static func _opt_id(o: OptionButton) -> String:
	if o == null or o.selected < 0:
		return ""
	var m = o.get_item_metadata(o.selected)
	return str(m) if m != null else o.get_item_text(o.selected)

func _save() -> void:
	var kind := _opt_id(_ed.kind)
	var target := {"kind": kind}
	match kind:
		"kill":
			target.cids = _ed.cids
		"fetch", "deliver":
			if is_instance_valid(_ed.get("item", null)):
				target.item = _ed.item.text.strip_edges()
			if kind == "deliver" and is_instance_valid(_ed.get("to", null)):
				target.to = _opt_id(_ed.to)
	var giver := _opt_id(_ed.giver)
	var gname := ""
	var g := Quests.npc_by_nid(Session.vstate, giver)
	if not g.is_empty():
		gname = Quests.npc_name(g)
	var params := {"title": _ed.title.text, "giver": giver, "giver_name": gname, "intro": _ed.intro.text, "goal": _ed.goal.text,
		"done_text": _ed.done.text, "dm_note": _ed.note.text, "target": target,
		"reward": {"gp": int(_ed.gp.value), "xp": int(_ed.xp.value), "items": _ed.items}}
	var qid := "" if str(_ed.qid) == "+" else str(_ed.qid)
	request_made.emit({"type": "dm_quest", "op": "save", "qid": qid, "params": params})
	if qid == "":
		_sel = ""   # picks the new quest once it arrives (the last one)
		_pick_newest.call_deferred()
	_key = 0

func _pick_newest() -> void:
	var qs := Quests.list(Session.vstate)
	if not qs.is_empty():
		_sel = str(qs[-1].id)
	_key = 0
	refresh()

## The colour a quest's recommended level shows in: red when it is beyond the party, amber when a stretch.
static func _level_colour(q: Dictionary) -> Color:
	var pl: int = GameCalendar.party_level(Session.vengine) if Session.vengine != null else 0
	var lvl := int(q.get("danger", 1))
	if pl > 0 and pl < lvl - 1:
		return Color("#ff9c8f")
	if pl > 0 and pl < lvl:
		return Color("#ffd166")
	return UIKit.MUTED
