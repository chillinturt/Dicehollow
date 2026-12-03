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
	_body.add_child(UIKit.lbl("⏳ Downtime: %s   ·   Coins: %s" % [Crafting.fmt_halves(Crafting.half_days(sh)), Inventory.fmt_coins(Inventory.coins(c))], 15, UIKit.GOLD))
	if Crafting.half_days(sh) <= 0:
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
	_scroll_sections(c, sh)
	# Raw materials carried: they pay for materials at full value before any coin.
	var mats: PackedStringArray = []
	for mid in Crafting.MATERIAL_OF.values():
		var line := "%d gp of %s" % [Crafting.stock(c, str(mid)), str(Data.item(str(mid)).get("name", mid)).to_lower()]
		if Crafting.stock(c, str(mid)) > 0 and not line in mats:
			mats.append(line)
	if not mats.is_empty():
		_body.add_child(UIKit.header("Raw materials", 16))
		_body.add_child(_wl("You carry %s. Raw materials pay for crafting%s at full value before any coin (a shop pays only half for them)." % [", ".join(mats),
			", Fabricate" if _fab else ""], 12))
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
	var wb: Button
	var why := ""
	if Crafting.is_scroll(p):
		var h: int = mini(n * 2, Crafting.halves_left(p))
		wb = UIKit.btn("Work %s" % Crafting.fmt_halves(h), func(): _ask({"op": "work", "pid": str(p.pid), "owner": owner_id, "days": n}),
			"Spend %s of your downtime writing it. You must have the spell prepared on each day of the work." % Crafting.fmt_halves(h))
		if owner_id != str(c.id):
			why = "Only its scribe can write a spell scroll."
		elif not Session.engine.knows_spell(c, str(p.spell)):
			why = "Prepare %s first: you need it prepared on each day of the work." % str(Data.spell(str(p.spell)).get("name", p.spell))
	else:
		wb = UIKit.btn("Work %d day%s" % [n, "" if n == 1 else "s"], func(): _ask({"op": "work", "pid": str(p.pid), "owner": owner_id, "days": n}),
			"Spend %d of your downtime days on it (%s of progress)." % [n, Inventory.fmt_cp(n * Crafting.CP_PER_DAY)])
	if why == "":
		why = Crafting.work_problem(sh, c, profs, p, n)
	if why != "" or Session.state.get("in_combat", false):
		wb.disabled = true
		wb.tooltip_text = why if why != "" else "Not during a fight."
	row.add_child(wb)
	if owner_id == str(c.id):
		var ab := Crafting.abandon_back(p)
		row.add_child(UIKit.btn("Abandon", func(): _ask({"op": "abandon", "pid": str(p.pid)}),
			"Give it up. The share of the materials not yet worked comes back (%s)." % Crafting.split_text({"stock": int(ab.stock), "coins": int(ab.coins), "mat": str(p.get("mat", ""))})))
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
	var msp := Crafting.split_cost(c, str(r.id), Crafting.materials_cp(str(r.id), _qty))
	var cost_l := UIKit.lbl("%s%s · %d day%s" % [Inventory.fmt_cp(Crafting.materials_cp(str(r.id), _qty)), " ⛏" if int(msp.stock) > 0 else "", dl, "" if dl == 1 else "s"], 12, UIKit.GOLD)
	if int(msp.stock) > 0:
		cost_l.tooltip_text = "Paid with %s." % Crafting.split_text(msp)
		cost_l.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(cost_l)
	var b := UIKit.btn("Start", func(): _ask({"op": "start", "id": str(r.id), "qty": _qty}),
		"Pay %s for the raw materials (half its %s price): %s; %d day%s of work." % [Inventory.fmt_cp(Crafting.materials_cp(str(r.id), _qty)), Inventory.fmt_cp(need), Crafting.split_text(msp), dl, "" if dl == 1 else "s"])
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
				(" for %s of raw materials (%s)" % [Inventory.fmt_cp(cost), Crafting.split_text(Crafting.split_cost(c, str(r.id), cost))]) if cost > 0 else " from materials on hand"])
		var fwhy := Crafting.fab_problem(c, profs, str(r.id), _fab, _fab_slot, _fab_free, bool(Session.state.get("in_combat", false)))
		if fwhy != "":
			fb.disabled = true
			fb.tooltip_text = fwhy
		row.add_child(fb)
	# Artisan's Blessing (Forge Domain): Channel Divinity turns metal (coins) into a simple metal item.
	if c.get("features", {}).has("artisans_blessing") and Crafting.artisan_item(str(r.id)):
		var ab := UIKit.btn("⚒", func(): _ask({"op": "artisans_blessing", "id": str(r.id)}),
			"Artisan's Blessing: a 1-hour ritual (Channel Divinity) turns %s of metal (%s) into %s." % [Inventory.fmt_cp(Crafting.artisan_cost(str(r.id))),
				Crafting.split_text(Crafting.split_cost(c, str(r.id), Crafting.artisan_cost(str(r.id)))), str(r.name)])
		var awhy := Crafting.artisan_problem(c, str(r.id), bool(Session.state.get("in_combat", false)))
		if awhy != "":
			ab.disabled = true
			ab.tooltip_text = awhy
		row.add_child(ab)
	return row

## Master Scrivener's free scroll and scribing spell scrolls (Xanathar's), for a character who casts spells.
func _scroll_sections(c: Dictionary, sh: Dictionary) -> void:
	var fighting: bool = Session.state.get("in_combat", false)
	if Crafting.is_master_scrivener(sh):
		_body.add_child(UIKit.header("🪶 Master Scrivener", 16))
		var can_make: bool = c.get("scriv_ready", false)
		_body.add_child(_wl("After each long rest, copy one 1st- or 2nd-level spell (casting time 1 action) from your spellbook onto blank parchment with your Wizardly Quill. It's cast one level higher, with your own save DC; only you can read it, and the spell fades when you cast it or finish your next long rest." +
			("" if can_make else "  You've made this rest's scroll (or haven't finished a long rest since reaching 10th level)."), 12))
		if can_make:
			var sr := UIKit.hbox(4)
			for sid in Crafting.scrivener_spells(sh):
				var sp := Data.spell(str(sid))
				var b := UIKit.btn("%s (→ %d)" % [str(sp.name), int(sp.level) + 1], func(): _ask({"op": "scrivener", "spell": str(sid)}),
					"Write a scrivener's scroll of %s, cast as a level %d spell." % [str(sp.name), int(sp.level) + 1])
				b.disabled = fighting
				sr.add_child(b)
				if sr.get_child_count() >= 4:
					_body.add_child(sr)
					sr = UIKit.hbox(4)
			if sr.get_child_count() > 0:
				_body.add_child(sr)
	var spells: Array = Crafting.scribable(c)
	if spells.is_empty():
		return
	var arcana: bool = "arcana" in Rules.derive(sh).get("skill_prof", [])
	var scriv: bool = Crafting.is_master_scrivener(sh)
	var adept: bool = Crafting.is_item_adept(sh)
	_body.add_child(UIKit.header("📜 Scribe a spell scroll", 16))
	_body.add_child(_wl("Xanathar's Guide: you need proficiency in Arcana and the spell prepared (or known) on each day of the work. The gold pays for inks and parchment when you start. 1st level: 1 day, 25 gp · 2nd: 3 days, 250 gp · 3rd: 5 days, 500 gp · 4th: 10 days, 2,500 gp · 5th: 20 days, 5,000 gp…" +
		(" Your Wizardly Quill halves the gold and the time (Master Scrivener)." if scriv else "") +
		(" Magic Item Adept: scrolls up to 3rd level (common and uncommon) take a quarter of the time and half the gold." if adept else ""), 12))
	if not arcana:
		_body.add_child(_wl("You aren't proficient in Arcana, so you can't scribe scrolls.", 12, Color("#e8b84a")))
		return
	var shown := 0
	for sid in spells:
		var sp := Data.spell(str(sid))
		if _search != "" and not str(sp.name).to_lower().contains(_search):
			continue
		if shown >= 30:
			_body.add_child(UIKit.lbl("… search to narrow the list down.", 12, UIKit.MUTED))
			break
		shown += 1
		var lv := int(sp.get("level", 0))
		var row := UIKit.hbox(6)
		row.add_child(UIKit.expand(UIKit.lbl("Scroll of %s" % str(sp.name), 14, UIKit.INK)))
		row.add_child(UIKit.lbl("cantrip" if lv == 0 else "level %d" % lv, 12, UIKit.MUTED))
		var cost: int = Crafting.scribe_cost(lv, scriv, adept)
		var h: int = Crafting.scribe_halves(lv, scriv, adept)
		row.add_child(UIKit.lbl("%s · %s" % [Inventory.fmt_cp(cost), Crafting.fmt_halves(h)], 12, UIKit.GOLD))
		var b := UIKit.btn("Scribe", func(): _ask({"op": "scribe", "spell": str(sid)}),
			"Pay %s for inks and parchment; %s of work." % [Inventory.fmt_cp(cost), Crafting.fmt_halves(h)])
		var why: String = Crafting.scribe_problem(sh, c, str(sid), true, arcana)
		if why != "" or fighting:
			b.disabled = true
			b.tooltip_text = why if why != "" else "Not during a fight."
		row.add_child(b)
		_body.add_child(row)

func _ask(r: Dictionary) -> void:
	var q: Dictionary = r.duplicate()
	q.type = "craft"
	request_made.emit(q)
