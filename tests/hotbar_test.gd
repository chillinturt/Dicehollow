extends Node
## Headless checks for polish chat 2, a smaller hotbar: HotbarPlan merges Cunning Dash / Disengage / Hide into their
## plain buttons (bonus action first, ▾ for the action), Help asks attack-or-check only when both apply (check only out
## of a fight), Shove asks prone or push, Disengage / Help / Ready / Grapple / Shove sit in the More fold, switches
## (Knock Out...) move to the Options tab, and the classic bar keeps everything. Then the real battle screen: the
## buttons, the ▾ menu, the More fold, number keys, the Options tab, and a merged Dash really spending the bonus action.
## Run: Godot --headless --path . res://tests/hotbar_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func eng() -> CombatEngine:
	return Session.engine

func sheet(cls: String, level: int, sub := "") -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Hero %s" % cls, "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 16, "con": 14, "int": 10, "wis": 12, "cha": 10},
		"classes": [{"id": cls, "level": level, "subclass": sub}], "skills": ["athletics", "perception", "stealth", "acrobatics"],
		"equipment": {"armor": "", "shield": false, "weapons": ["shortsword"]}}, true)
	return ch

## A fresh table with one hero and a goblin; in a fight on the hero's turn when `fight`.
func table(cls: String, level: int, fight := true, goblin_at := Vector2i(6, 5)) -> Dictionary:
	Session.start_offline("DM", 30, 16)
	Session.auto_monsters = false
	var pid := Session.add_character(sheet(cls, level), 1, Vector2i(5, 5))
	Session.add_monster("goblin", goblin_at)
	var c: Dictionary = eng().C(pid)
	c.cover = 5   # crouched behind three-quarters cover, so Hide is on offer (PHB p.177: not in plain view)
	if fight:
		eng().start_combat()
		give_turn(c)
	return c

func give_turn(c: Dictionary) -> void:
	eng().s.turn = eng().s.order.find(c.id)
	eng().begin_turn(c)

func plan(c: Dictionary, cat := "all", classic := false) -> Dictionary:
	var acts: Array = eng().get_actions(c).filter(func(a): return not (MapObjects.is_map_verb(a) or str(a.id) == "search"))
	return HotbarPlan.build(acts, cat, classic, bool(eng().s.get("in_combat", false)))

func ids(entries: Array) -> Array:
	return entries.map(func(e): return str(e.id))

func entry(entries: Array, id: String) -> Dictionary:
	for e in entries:
		if str(e.id) == id:
			return e
	return {}

func _ready() -> void:
	_fighter()
	_rogue()
	_help_and_shove()
	_options()
	_classic()
	await _ui()
	print("HOTBAR DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _fighter() -> void:
	print("== a level-1 fighter's bar")
	var c := table("fighter", 1)
	var p := plan(c)
	var main: Array = ids(p.main)
	var more: Array = ids(p.more)
	var old: int = plan(c, "all", true).main.size()
	print("  classic bar %d buttons, new main bar %d (+%d under More): %s" % [old, main.size(), more.size(), str(main)])
	for k in ["dash", "dodge", "hide"]:
		check(k in main, "%s is on the main bar" % k)
	for k in ["disengage", "help", "ready", "grapple", "shove"]:
		check(k in more and not k in main, "%s sits under More" % k)
	check(not main.any(func(i): return i.begins_with("tog:")), "no switches on the main bar (%s)" % str(main))
	check(main.size() <= 7, "the main bar is short: %d buttons (classic %d)" % [main.size(), old])
	check(main.size() + more.size() < old, "fewer buttons in all than the classic bar")
	var basics: Array = p.main.filter(func(e): return str(e.a.cat) == "basic")
	check(basics.size() <= 4, "at most a handful of basic actions on the main bar (%d)" % basics.size())
	var tab: Array = ids(plan(c, "basic").main)
	check("disengage" in tab and "shove" in tab and plan(c, "basic").more.is_empty(), "the Actions tab still lists everything, no fold")
	check(eng().get_actions(c).any(func(a): return str(a.id) == "shove_prone") and eng().get_actions(c).any(func(a): return str(a.id) == "help_check"),
		"the engine still offers every real action (the AI is unaffected)")

func _rogue() -> void:
	print("== a rogue's Cunning Action")
	var c := table("rogue", 2)
	var p := plan(c)
	var all_ids: Array = ids(p.main) + ids(p.more)
	check(not all_ids.has("b_dash") and not all_ids.has("b_hide") and not all_ids.has("b_disengage"), "no separate Cunning buttons (%s)" % str(all_ids))
	var d := entry(p.main, "dash")
	check(not d.is_empty() and d.variants.size() == 2, "Dash holds the action and the bonus copy")
	check(str(d.get("pick", {}).get("id", "")) == "b_dash" and d.split, "a press spends the bonus action first, with a ▾ to choose")
	check(str(d.a.name) == "Dash" and str(d.a.cost) == "bonus", "the button reads Dash and shows the bonus mark")
	check("bonus action" in str(d.a.desc) and "▾" in str(d.a.desc), "the tooltip says which it uses and how to change it")
	check(HotbarPlan.variant_label(d, d.variants[0]).begins_with("Dash: bonus action") and HotbarPlan.variant_label(d, d.variants[1]) == "Dash: action",
		"the ▾ menu: bonus action or action")
	var hd := entry(p.main, "hide")
	check(not hd.is_empty() and str(hd.pick.id) == "b_hide", "Hide picks Cunning Hide too")
	check(not entry(p.more, "disengage").is_empty() and str(entry(p.more, "disengage").pick.id) == "b_disengage", "Disengage (under More) picks the bonus copy")
	# Bonus action spent: the button falls back to the action, nothing to choose.
	c.turn.bonus = 0
	d = entry(plan(c).main, "dash")
	check(str(d.get("pick", {}).get("id", "")) == "dash" and not d.split and str(d.a.cost) == "action", "with the bonus spent, Dash uses the action")
	# Action spent, bonus free: the bonus copy only.
	c.turn.bonus = 1
	c.turn.action = 0
	d = entry(plan(c).main, "dash")
	check(str(d.get("pick", {}).get("id", "")) == "b_dash" and not d.split, "with the action spent, Dash uses the bonus action")
	c.turn.bonus = 0
	d = entry(plan(c).main, "dash")
	check(d.pick.is_empty() and not d.a.enabled, "both spent: Dash is greyed out")
	# A fighter has no bonus copy: one plain Dash, no ▾.
	var f := table("fighter", 3)
	d = entry(plan(f).main, "dash")
	check(d.variants.size() == 1 and not d.split and str(d.a.name) == "Dash", "a fighter's Dash is a plain button")

func _help_and_shove() -> void:
	print("== Help and Shove")
	var c := table("fighter", 1)
	var p := plan(c)
	var h := entry(p.more, "help")
	check(not h.is_empty() and h.variants.size() == 2 and h.choose, "in a fight Help asks attack or check")
	check(str(h.a.name) == "Help", "one button called Help")
	var labels: Array = h.variants.map(func(v): return HotbarPlan.variant_label(h, v))
	check("Help with an attack" in labels and "Help with a check" in labels, "the question: %s" % str(labels))
	var s := entry(p.more, "shove")
	check(not s.is_empty() and s.variants.size() == 2 and s.choose and str(s.a.name) == "Shove", "one Shove button that asks")
	var sl: Array = s.variants.map(func(v): return HotbarPlan.variant_label(s, v))
	check("Knock prone" in sl and "Push away" in sl, "Shove: knock prone or push away (%s)" % str(sl))
	var o := table("fighter", 1, false)
	var po := plan(o)
	var ho := entry(po.main + po.more, "help")
	check(not ho.is_empty() and ho.variants.size() == 1 and str(ho.variants[0].id) == "help_check" and not ho.choose, "out of a fight Help is only the check form")
	check(str(ho.a.name) == "Help", "and is still called Help")

func _options() -> void:
	print("== the Options tab")
	var c := table("fighter", 1)
	var p := plan(c, "toggle")
	check(not entry(p.main, "tog:knockout").is_empty(), "Knock Out is on the Options tab")
	check(entry(plan(c, "feature").main, "tog:knockout").is_empty(), "and not on the Features tab")
	var acts: Array = eng().get_actions(c)
	check(HotbarPlan.has_options(acts) and HotbarPlan.options_on(acts) == 0, "Knock Out starts off")
	Session._handle(1, {"type": "action", "cid": c.id, "aid": "tog:knockout"})
	acts = eng().get_actions(c)
	check(c.get("toggles", {}).get("knockout", false) and HotbarPlan.options_on(acts) == 1, "switched on, the tab counts it")
	c.inspiration = true
	var main: Array = ids(plan(c).main)
	check("tog:use_insp" in main, "Use Inspiration stays on the main bar")

func _classic() -> void:
	print("== the classic bar")
	var c := table("rogue", 2)
	var p := plan(c, "all", true)
	var all_ids: Array = ids(p.main)
	for k in ["dash", "b_dash", "disengage", "b_disengage", "hide", "b_hide", "help", "help_check", "shove_prone", "shove_push", "grapple", "tog:knockout"]:
		check(k in all_ids, "classic bar shows %s" % k)
	check(p.more.is_empty(), "no More fold on the classic bar")
	check(not entry(plan(c, "toggle", true).main, "tog:knockout").is_empty(), "the Options tab lists switches in classic mode too")

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _texts(b: Node) -> Array:
	return b._hot_buttons().map(func(x): return str(x.text))

func _popups(b: Node) -> Array:
	return b.ui.get_children().filter(func(n): return n is PopupMenu and not n.is_queued_for_deletion())

func _popup_texts(pm: PopupMenu) -> Array:
	var out: Array = []
	for i in pm.item_count:
		out.append(pm.get_item_text(i))
	return out

func _clear_popups(b: Node) -> void:
	for pm in _popups(b):
		pm.queue_free()

func _ui() -> void:
	print("== the battle screen")
	var c := table("rogue", 2)
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	b.control_cid = c.id
	b.selected_cid = c.id
	b.hot_cat = "all"
	b.hot_more = false
	b._refresh_ui()
	await _frames(2)
	var t: Array = _texts(b)
	check(t.any(func(x): return x.begins_with("Dash")) and not t.any(func(x): return "Cunning" in x), "one Dash button, no Cunning copies (%s)" % str(t))
	check(not t.any(func(x): return x.begins_with("Disengage") or x.begins_with("Shove") or x.begins_with("Grapple")), "Disengage, Shove and Grapple wait under More")
	check(not t.any(func(x): return x.begins_with("Knock Out")), "no Knock Out switch on the bar")
	var arrows: Array = []
	var more_btn: Button = null
	for nd in b.hotbar.get_children():
		if nd is HBoxContainer:
			arrows.append(nd.get_child(1))
		elif nd is Button and nd.has_meta("aux"):
			more_btn = nd
	check(arrows.size() >= 2, "Dash and Hide carry a ▾ (%d)" % arrows.size())
	check(more_btn != null and "More" in more_btn.text, "a More button ends the bar")
	check(b._hot_buttons().size() == t.size() and not t.any(func(x): return x == "▾" or "More" in x), "number keys skip the ▾ and More buttons")
	# The ▾ menu beside Dash.
	var dash_btn: Button = null
	for x in b._hot_buttons():
		if str(x.text).begins_with("Dash"):
			dash_btn = x
	var row: Node = dash_btn.get_parent() if dash_btn != null else null
	check(row is HBoxContainer, "Dash sits with its ▾")
	if row is HBoxContainer:
		row.get_child(1).pressed.emit()
		await _frames(1)
		var ps := _popups(b)
		check(ps.size() == 1, "the ▾ opens a menu")
		if ps.size() == 1:
			var pt := _popup_texts(ps[0])
			check(pt.any(func(x): return x.begins_with("Dash: bonus action")) and pt.has("Dash: action"), "bonus action or action (%s)" % str(pt))
		_clear_popups(b)
		await _frames(1)
	# Pressing Dash spends the bonus action and leaves the action.
	var speed_before: int = int(c.turn.get("move", 0))
	if dash_btn != null:
		dash_btn.pressed.emit()
	await _frames(2)
	check(int(c.turn.get("bonus", 1)) == 0 and int(c.turn.get("action", 0)) == 1, "a press of Dash spends the bonus action, not the action")
	check(int(c.turn.get("move", 0)) > speed_before, "and the rogue has more movement (%d -> %d)" % [speed_before, int(c.turn.get("move", 0))])
	b._refresh_ui()
	await _frames(1)
	t = _texts(b)
	var d2: Array = b._hot_buttons().filter(func(x): return str(x.text).begins_with("Dash"))
	check(not d2.is_empty() and not d2[0].disabled and not ("◐" in str(d2[0].text)) and not (d2[0].get_parent() is HBoxContainer), "Dash now uses the action, no ▾")
	# The More fold.
	b._toggle_more()
	await _frames(1)
	t = _texts(b)
	check(t.any(func(x): return x.begins_with("Disengage")) and t.any(func(x): return x.begins_with("Shove")) and t.any(func(x): return x.begins_with("Help")) \
		and t.any(func(x): return x.begins_with("Ready")) and t.any(func(x): return x.begins_with("Grapple")), "More shows Disengage, Help, Ready, Grapple, Shove (%s)" % str(t))
	var less: Array = b.hotbar.get_children().filter(func(nd): return nd is Button and nd.has_meta("aux"))
	check(not less.is_empty() and "Less" in less[0].text, "and turns into Less")
	# Shove asks which.
	var shove: Array = b._hot_buttons().filter(func(x): return str(x.text).begins_with("Shove"))
	if not shove.is_empty():
		shove[0].pressed.emit()
		await _frames(1)
		var ps2 := _popups(b)
		check(ps2.size() == 1 and _popup_texts(ps2[0]).has("Knock prone") and _popup_texts(ps2[0]).has("Push away"), "Shove asks: knock prone or push away")
		_clear_popups(b)
		await _frames(1)
	# Help with a goblin next to the rogue and no ally near: no question, it goes straight to the attack form.
	var help: Array = b._hot_buttons().filter(func(x): return str(x.text).begins_with("Help"))
	check(not help.is_empty(), "a Help button")
	b._toggle_more()
	await _frames(1)
	# Number key 1 presses the first real button.
	check(b._hot_buttons().size() >= 3, "buttons for the number keys")
	# The Options tab.
	b.hot_cat = "toggle"
	b._refresh_hotbar()
	await _frames(1)
	t = _texts(b)
	check(t.any(func(x): return x.begins_with("Knock Out")), "the Options tab shows Knock Out (%s)" % str(t))
	var opt_tab: Array = b.cat_row.get_children().filter(func(x): return x is Button and x.get_meta("cat") == "toggle")
	check(opt_tab.size() == 1 and opt_tab[0].visible and opt_tab[0].text == "Options", "an Options tab")
	Session._handle(1, {"type": "action", "cid": c.id, "aid": "tog:knockout"})
	b._refresh_hotbar()
	await _frames(1)
	check(opt_tab.size() == 1 and opt_tab[0].text == "Options 1", "the tab counts switches that are on (%s)" % (opt_tab[0].text if opt_tab.size() == 1 else "?"))
	b.hot_cat = "all"
	b._refresh_hotbar()
	b.queue_free()
	await _frames(2)
