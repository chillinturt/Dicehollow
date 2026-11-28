class_name CraftingPanel
extends VBoxContainer
## Downtime crafting for one character (PHB p.187, see Crafting): the downtime days the DM granted, projects
## under way (spend days on them, or give them up), party members' projects the character can help with, and
## everything the character's tools can make. Every change is asked of the server through request_made
## ({"type": "craft", "op": "start" | "work" | "abandon" | "fabricate", ...}). A character with the Fabricate spell
## prepared can also make one item or lot at once for a 4th-level slot (see Crafting.fab_problem).

signal request_made(req: Dictionary)

var holder_fn: Callable   # () -> the character (combatant)
var sheet_fn: Callable    # () -> its character sheet
var party_fn: Callable    # () -> [[combatant, sheet]] for the other party members
var _body: VBoxContainer
var _search := ""
var _qty := 1
var _days := 1
var _all := false
var _fab := false       # the character has Fabricate prepared
var _fab_slot := 0      # its lowest free slot of 4th level or higher (0: none)
var _fab_free := false  # the DM says raw materials are on hand

func _init(holder: Callable, sheet: Callable, party: Callable) -> void:
	holder_fn = holder
	sheet_fn = sheet
	party_fn = party
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Kept outside the rebuilt body so typing doesn't lose focus.
	var top := UIKit.hbox(6)
	var se := UIKit.line("", "Search what you can make…", func(t):
		_search = str(t).to_lower()
		refresh())
	top.add_child(UIKit.expand(se))
	top.add_child(UIKit.check("Show everything", _all, func(p):
		_all = p
		refresh()))
	add_child(top)
	_body = UIKit.vbox(6)
	add_child(_body)
	refresh()

func _wl(text: String, fsize := 13, color := UIKit.MUTED) -> Label:
	var l := UIKit.lbl(text, fsize, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func refresh() -> void:
	UIKit.clear(_body)
	var c: Dictionary = holder_fn.call()
	var sh: Dictionary = sheet_fn.call()
	if c.is_empty() or sh.is_empty():
		_body.add_child(UIKit.lbl("That character isn't here any more.", 14, UIKit.MUTED))
		return
	var profs: Array = c.get("tools", [])
	var days := Crafting.downtime(sh)
	_body.add_child(_wl("Pay half an item's price in raw materials to start; each day of downtime you spend adds 5 gp of its price, and when the work reaches the price the item is yours. You need proficiency with the tool it's made with, and the tool. Party members proficient with the same tool can help.", 12))
	_body.add_child(UIKit.lbl("⏳ Downtime: %d day%s   ·   Coins: %s" % [days, "" if days == 1 else "s", Inventory.fmt_coins(Inventory.coins(c))], 15, UIKit.GOLD))
	if days <= 0:
		_body.add_child(_wl("No downtime yet: the DM grants days between adventures (DM toolbox → Party).", 12, Color("#e8b84a")))
	if Session.state.get("in_combat", false):
		_body.add_child(_wl("Crafting is downtime work: wait until the fight is over.", 12, Color("#e8b84a")))
	_body.add_child(_wl("Your tools: " + (", ".join(profs.map(func(t): return Crafting.tool_name(str(t)) + ("" if Crafting.VEHICLES.has(str(t)) or Inventory.has_item(c, str(t)) else " (not carried)"))) if not profs.is_empty() else "no tool proficiencies"), 12, UIKit.INK))
	var dr := UIKit.hbox(6)
	dr.add_child(UIKit.lbl("Days per work order:", 13, UIKit.MUTED))
	var ds := UIKit.spin(1, 365, _days, func(v): _days = int(v))
	ds.custom_minimum_size = Vector2(90, 0)
	dr.add_child(ds)
	_body.add_child(dr)
	# Projects under way.
	_body.add_child(UIKit.header("Projects", 16))
	var mine := Crafting.projects(sh)
	if mine.is_empty():
		_body.add_child(UIKit.lbl("None yet: start one below.", 13, UIKit.MUTED))
	for p in mine:
		_body.add_child(_project_row(c, sh, p, str(c.id), profs, days))
	# Party members' projects this character could help with.
	var helps: Array = []
	for pair in party_fn.call():
		for p in Crafting.projects(pair[1]):
			if str(p.tool) in profs:
				helps.append([pair[0], p])
	if not helps.is_empty():
		_body.add_child(UIKit.header("Help the party", 16))
		for hp in helps:
			var row := _project_row(c, sh, hp[1], str(hp[0].id), profs, days)
			row.get_child(0).text = "%s's  %s" % [str(hp[0].name), row.get_child(0).text]
			_body.add_child(row)
	# Fabricate (PHB p.239): one item or lot at once for a 4th-level slot, no downtime.
	_fab = Session.engine.knows_spell(c, Crafting.FAB_SPELL)
	_fab_slot = Session.engine.lowest_slot(c, Crafting.FAB_LEVEL) if _fab else 0
	_fab_free = bool(Session.state.get("fabricate_free", false))
	if _fab:
		_body.add_child(UIKit.header("✨ Fabricate", 16))
		_body.add_child(_wl("Cast it (10 minutes, a 4th-level slot or higher) to turn raw materials into one finished item, or one lot of ammunition, with no downtime. It reshapes materials, so it can't make potions, alchemy, poison or food. Weapons, armor, glass, jewelry and fine mechanisms need proficiency with the artisan's tools they're made with; you don't have to carry them. Use the ✨ button on an item below.", 12))
		var free_slots := 0
		for lv in range(Crafting.FAB_LEVEL, 10):
			free_slots += Session.engine.slots_free(c, lv)
		_body.add_child(UIKit.lbl("Slots of 4th level or higher left: %d   ·   Materials: %s" % [free_slots,
			"on hand, free (DM)" if _fab_free else "half the item's price"], 13, UIKit.GOLD if _fab_slot > 0 else UIKit.MUTED))
	# Everything this character can make.
	_body.add_child(UIKit.header("Start a project", 16))
	var qr := UIKit.hbox(6)
	qr.add_child(UIKit.lbl("How many:", 13, UIKit.MUTED))
	var qs := UIKit.spin(1, 100, _qty, func(v): _qty = int(v))
	qs.custom_minimum_size = Vector2(90, 0)
	qs.tooltip_text = "Ammunition comes in its usual lots (20 arrows...)."
	qr.add_child(qs)
	_body.add_child(qr)
	var list: Array = Crafting.recipes() if _all else Crafting.recipes_for(profs)
	if _fab and not _all:
		# A caster can also fabricate plain things without the tool (rope, a chest...).
		var ids := list.map(func(r): return str(r.id))
		list.append_array(Crafting.fab_recipes(profs).filter(func(r): return not str(r.id) in ids))
		list.sort_custom(func(a, b): return str(a.name) < str(b.name))
	if _search != "":
		list = list.filter(func(r): return str(r.name).to_lower().contains(_search) or Crafting.tool_name(str(r.tool)).to_lower().contains(_search))
	if list.is_empty():
		_body.add_child(_wl("Nothing to make with your tools%s. Tick \"Show everything\" to see what each tool makes." % (" that matches" if _search != "" else ""), 13))
	var shown := 0
	for r in list:
		if shown >= 80:
			_body.add_child(UIKit.lbl("… and %d more: search to narrow it down." % (list.size() - shown), 12, UIKit.MUTED))
			break
		_body.add_child(_recipe_row(c, sh, profs, r))
		shown += 1

func _project_row(c: Dictionary, sh: Dictionary, p: Dictionary, owner_id: String, profs: Array, days: int) -> HBoxContainer:
	var row := UIKit.hbox(6)
	var l := UIKit.lbl(Crafting.describe(p), 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIKit.expand(l)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(90, 0)
	bar.max_value = maxf(1.0, float(p.need))
	bar.value = float(p.done)
	bar.show_percentage = false
	row.add_child(bar)
	var n := mini(_days, Crafting.days_left(p))
	var wb := UIKit.btn("Work %d day%s" % [n, "" if n == 1 else "s"], func(): _ask({"op": "work", "pid": str(p.pid), "owner": owner_id, "days": n}),
		"Spend %d of your downtime days on it (%s of progress)." % [n, Inventory.fmt_cp(n * Crafting.CP_PER_DAY)])
	var why := Crafting.work_problem(sh, c, profs, p, n)
	if why != "" or Session.state.get("in_combat", false):
		wb.disabled = true
		wb.tooltip_text = why if why != "" else "Not during a fight."
	row.add_child(wb)
	if owner_id == str(c.id):
		row.add_child(UIKit.btn("Abandon", func(): _ask({"op": "abandon", "pid": str(p.pid)}),
			"Give it up. The share of the materials not yet worked is sold back (%s)." % Inventory.fmt_cp(int(floor(int(p.paid) * (1.0 - float(p.done) / maxf(1.0, float(p.need))))))))
	return row

func _recipe_row(c: Dictionary, sh: Dictionary, profs: Array, r: Dictionary) -> HBoxContainer:
	var row := UIKit.hbox(6)
	var pieces: int = int(r.bundle) * _qty
	var need: int = int(r.price) * _qty
	var dl := int(ceil(need / float(Crafting.CP_PER_DAY)))
	var l := UIKit.lbl("%s%s" % [("%d× " % pieces) if pieces > 1 else "", str(r.name)], 14, UIKit.INK if str(r.tool) in profs else UIKit.MUTED)
	UIKit.expand(l)
	row.add_child(l)
	row.add_child(UIKit.lbl(Crafting.tool_name(str(r.tool)), 12, UIKit.MUTED))
	row.add_child(UIKit.lbl("%s · %d day%s" % [Inventory.fmt_cp(Crafting.materials_cp(str(r.id), _qty)), dl, "" if dl == 1 else "s"], 12, UIKit.GOLD))
	var b := UIKit.btn("Start", func(): _ask({"op": "start", "id": str(r.id), "qty": _qty}),
		"Pay %s for the raw materials (half its %s price); %d day%s of work." % [Inventory.fmt_cp(Crafting.materials_cp(str(r.id), _qty)), Inventory.fmt_cp(need), dl, "" if dl == 1 else "s"])
	var why := Crafting.start_problem(sh, c, profs, str(r.id), _qty)
	if why != "" or Session.state.get("in_combat", false):
		b.disabled = true
		b.tooltip_text = why if why != "" else "Not during a fight."
	row.add_child(b)
	if _fab and Crafting.fabricable(str(r.id)):
		var one := maxi(1, int(r.bundle))
		var cost := Crafting.fab_cost(str(r.id), _fab_free)
		var fb := UIKit.btn("✨", func(): _ask({"op": "fabricate", "id": str(r.id)}),
			"Cast Fabricate (level %d slot) to make %s now%s." % [_fab_slot, ("%d× %s" % [one, r.name]) if one > 1 else str(r.name),
				(" for %s of raw materials" % Inventory.fmt_cp(cost)) if cost > 0 else " from materials on hand"])
		var fwhy := Crafting.fab_problem(c, profs, str(r.id), _fab, _fab_slot, _fab_free, bool(Session.state.get("in_combat", false)))
		if fwhy != "":
			fb.disabled = true
			fb.tooltip_text = fwhy
		row.add_child(fb)
	return row

func _ask(r: Dictionary) -> void:
	var q: Dictionary = r.duplicate()
	q.type = "craft"
	request_made.emit(q)
