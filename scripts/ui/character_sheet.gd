class_name CharacterSheet
extends DialogPanel
## A read-through character sheet for any party member: overview (scores, saves, skills, attacks,
## spellcasting, resources), features, spells, the level plan and (for the owner) the sheet history.
## In a game it also shows live hit points, slots and conditions, and the Level Up button when the
## DM has granted a level.

signal level_up_requested
signal plan_changed(plan: Array)
signal restore_requested(index: int)

var sheet: Dictionary
var live: Dictionary = {}
var editable := false
var advancement := "milestone"
var history: Array = []
var tabs: TabContainer
var head_box: HBoxContainer
var pending := 0
var history_remote := false  # the backups live on the player's computer, not this one
var inv_page: ScrollContainer
var inv_panel: InventoryPanel   # the Inventory tab (wire its op_requested / give_requested to act on it)
var inv_holder: Callable        # () -> the holder the Inventory tab shows (default: live, else the sheet)
var inv_opts: Dictionary = {}   # InventoryPanel options for the tab (editable only when the sheet is too)
var print_root: VBoxContainer   # print mode: every page stacked in one column (not in the window), for SheetPng
var export_lbl: Label           # how the last "Save as picture" or copy went
var copy_btn: Button            # "Copy to my characters", on another player's sheet only

const SheetPng := preload("res://scripts/ui/sheet_png.gd")

## opts: live (combatant), editable (bool), advancement ("xp" | "milestone"), history (Array),
## pending (levels the DM has granted but not yet taken), inv_holder (Callable), inv_opts (InventoryPanel options),
## copyable (bool: another player's sheet, offer "Copy to my characters"),
## print (bool: build the pages one under another in print_root instead of the window, for SheetPng; the window itself is unused)
func _init(ch: Dictionary, opts := {}) -> void:
	super("Character sheet", Vector2(1080, 780))
	sheet = ch
	inv_holder = opts.get("inv_holder", Callable())
	inv_opts = opts.get("inv_opts", {})
	live = opts.get("live", {})
	editable = opts.get("editable", false)
	advancement = str(opts.get("advancement", "milestone"))
	history = opts.get("history", [])
	pending = int(opts.get("pending", 0))
	history_remote = opts.get("history_remote", false)
	head_box = UIKit.hbox(12)
	if opts.get("print", false):
		print_root = UIKit.vbox(14)
		print_root.add_child(head_box)
		_build_head()
		_tab_overview()
		_tab_features()
		_tab_spells()
		_print_gear()
		return
	body.add_child(head_box)
	var pic := UIKit.btn("🖼 Save as picture…", _save_picture_dialog, "Save the whole sheet (overview, features, spells and gear) as one PNG picture, to print or share")
	pic.custom_minimum_size = Vector2(0, 30)
	header_extra.add_child(pic)
	if opts.get("copyable", false):
		copy_btn = UIKit.btn("⧉ Copy to my characters", copy_to_mine, "Save your own copy of this character, with its gear, into your Characters list. Theirs isn't changed.")
		copy_btn.custom_minimum_size = Vector2(0, 30)
		header_extra.add_child(copy_btn)
	export_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	export_lbl.visible = false
	export_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(export_lbl)
	tabs = TabContainer.new()
	UIKit.expand(tabs, true, true)
	body.add_child(tabs)
	rebuild()

## Rebuild everything (after the sheet itself changed), keeping the open tab.
func rebuild(new_sheet: Dictionary = {}, opts := {}) -> void:
	if not new_sheet.is_empty():
		sheet = new_sheet
	for k in opts:
		match k:
			"live": live = opts.live
			"history": history = opts.history
			"pending": pending = int(opts.pending)
			"advancement": advancement = str(opts.advancement)
			"editable": editable = opts.editable
			"history_remote": history_remote = opts.history_remote
			"inv_holder": inv_holder = opts.inv_holder
			"inv_opts": inv_opts = opts.inv_opts
	var cur := tabs.current_tab
	set_title("%s — character sheet" % sheet.get("name", "?"))
	_build_head()
	# The inventory tab is kept (see _tab_inventory); everything else is rebuilt.
	if inv_page != null and is_instance_valid(inv_page) and inv_page.get_parent() == tabs:
		tabs.remove_child(inv_page)
	UIKit.clear(tabs)
	_tab_overview()
	_tab_features()
	_tab_spells()
	var pv = _page("Level Plan")
	var plan := LevelPlanView.new(sheet, editable)
	plan.changed.connect(func(p): plan_changed.emit(p))
	pv.add_child(plan)
	_tab_inventory()
	if editable:
		_tab_history()
	tabs.current_tab = clampi(cur, 0, tabs.get_tab_count() - 1)

## What the character carries: purse, load, hands, attunement and every item. In a game it shows the token's
## live inventory, and the character's player (or the DM) can use it just like the 🎒 window: equip, attune,
## swap weapons, pack into bags, give, drop, and store in a chest beside them. The panel is built once and
## kept across rebuilds, so the filter, search and scroll position survive changes.
func _tab_inventory() -> void:
	if not sheet.get("inventory", null) is Array and not live.get("inventory", null) is Array:
		if inv_page != null and is_instance_valid(inv_page) and inv_page.get_parent() == null:
			inv_page.queue_free()
		return
	if inv_page == null or not is_instance_valid(inv_page):
		var v = UIKit.vbox(10)
		inv_page = UIKit.scroll(UIKit.margin(v, 10))
		inv_page.name = "Inventory"
		var holder: Callable = inv_holder if inv_holder.is_valid() else func(): return live if live.get("inventory", null) is Array else sheet
		var po: Dictionary = inv_opts.duplicate() if not inv_opts.is_empty() else {"editable": false}
		if not editable:
			po.editable = false
		inv_panel = InventoryPanel.new(holder, po)
		v.add_child(inv_panel)
	else:
		for k in inv_opts:
			inv_panel.opts[k] = inv_opts[k]
		inv_panel.opts.editable = editable and inv_opts.get("editable", false)
		inv_panel.refresh()
	tabs.add_child(inv_page)

## Refresh only the live numbers at the top (hit points, slots, conditions).
func update_live(c: Dictionary, new_pending := -1) -> void:
	live = c
	if new_pending >= 0:
		pending = new_pending
	_build_head()

func _page(title: String) -> VBoxContainer:
	var v = UIKit.vbox(10)
	if print_root != null:
		print_root.add_child(HSeparator.new())
		print_root.add_child(UIKit.header(title, 22))
		print_root.add_child(v)
		return v
	var sc = UIKit.scroll(UIKit.margin(v, 10))
	sc.name = title
	tabs.add_child(sc)
	return v

# ---------------------------------------------------------------- header

func _build_head() -> void:
	UIKit.clear(head_box)
	var st := Rules.derive(sheet)
	var frame = UIKit.panel(null, Color("#0d0b12"), Color(sheet.get("color", "#7a5cff")))
	frame.custom_minimum_size = Vector2(84, 84)
	var tex = CharacterStore.portrait_texture(str(sheet.get("portrait", "")))
	if tex:
		var tr = TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(tr)
	else:
		var ini = UIKit.lbl(UIKit.initials(str(sheet.get("name", "?"))), 32, Color(sheet.get("color", "#7a5cff")))
		ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(ini)
	head_box.add_child(frame)
	var v = UIKit.vbox(2)
	UIKit.expand(v)
	head_box.add_child(v)
	v.add_child(UIKit.lbl(str(sheet.get("name", "")), 22, UIKit.GOLD))
	var who := "%s %s  ·  %s" % [CombatantFactory._race_name(sheet), Rules.class_summary(sheet), Crafting.bg_name(sheet)]
	var al := Rules.alignment_code(sheet.get("alignment", ""))
	who += "  ·  " + (Rules.alignment_name(al) if al != "" else "alignment not picked yet")
	if str(sheet.get("player", "")) != "":
		who += "  ·  played by " + str(sheet.player)
	v.add_child(DialogPanel.wrap_lbl(who, 14))
	var prog := "Level %d" % st.level
	if advancement == "xp":
		var xp: int = int(sheet.get("xp", 0))
		prog += "   ·   XP %s" % _thousands(xp)
		if st.level < Progression.MAX_LEVEL:
			prog += " / %s for level %d" % [_thousands(Progression.xp_for_level(st.level + 1)), st.level + 1]
	else:
		prog += "   ·   milestone levelling"
	v.add_child(UIKit.lbl(prog, 13, UIKit.MUTED))
	if advancement == "xp" and st.level < Progression.MAX_LEVEL:
		var lo := Progression.xp_for_level(st.level)
		var hi := Progression.xp_for_level(st.level + 1)
		v.add_child(UIKit.bar(clampi(int(sheet.get("xp", 0)) - lo, 0, hi - lo), hi - lo, UIKit.GOLD, 6))
	if not live.is_empty():
		var lv = UIKit.vbox(2)
		lv.custom_minimum_size = Vector2(250, 0)
		var hp_txt := "HP %d / %d" % [maxi(int(live.hp), 0), int(live.max_hp)]
		if int(live.get("temp_hp", 0)) > 0:
			hp_txt += "  +%d temp" % int(live.temp_hp)
		lv.add_child(UIKit.lbl(hp_txt, 16))
		lv.add_child(UIKit.bar(maxi(int(live.hp), 0), int(live.max_hp), UIKit.GOOD, 8))
		var conds: PackedStringArray = []
		for e in live.get("effects", []):
			if str(e.get("name", "")) != "":
				conds.append(str(e.name))
		if not conds.is_empty():
			lv.add_child(DialogPanel.wrap_lbl(", ".join(conds), 12, Color("#e0a0ff")))
		head_box.add_child(lv)
	if pending > 0:
		var lb = UIKit.btn("⬆ Level Up (%d)" % pending if pending > 1 else "⬆ Level Up", func(): level_up_requested.emit(),
			"The DM has granted a new level. Open the guided level-up.")
		lb.custom_minimum_size = Vector2(150, 44)
		lb.add_theme_font_size_override("font_size", 17)
		lb.add_theme_color_override("font_color", UIKit.GOLD)
		lb.add_theme_stylebox_override("normal", UIKit.sb(Color("#3a2c12"), UIKit.GOLD, 2))
		lb.disabled = not editable
		if not editable:
			lb.tooltip_text = "Only this character's player (or the DM) can level them up."
		head_box.add_child(lb)

# ---------------------------------------------------------------- copying another player's character

## Save this sheet as a character of our own (CharacterStore.copy_shared). Returns the name it got, or "".
func copy_to_mine() -> String:
	var nm := CharacterStore.copy_shared(sheet)
	if nm == "":
		_export_note("Couldn't save a copy of this character.", UIKit.BAD)
	else:
		_export_note("Saved to your Characters as \"%s\"." % nm, UIKit.GOOD)
		copy_btn.disabled = true
		copy_btn.text = "✓ Copied"
	return nm

# ---------------------------------------------------------------- picture export

## Pick where to save the sheet as a PNG, then draw it (SheetPng).
func _save_picture_dialog() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.filters = PackedStringArray(["*.png ; PNG picture"])
	fd.current_file = SheetPng.file_name(sheet)
	fd.file_selected.connect(func(path):
		fd.queue_free()
		save_picture(str(path)))
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered_ratio(0.6)

## Draw the sheet as it stands (live hit points and slots included) and write it to `path`. Returns "" or why not.
func save_picture(path: String) -> String:
	if not path.to_lower().ends_with(".png"):
		path += ".png"
	_export_note("Drawing the sheet…", UIKit.MUTED)
	var err: String = await SheetPng.save(sheet, {"live": live, "advancement": advancement}, path, self)
	if err == "":
		_export_note("Saved the sheet as a picture: %s" % path, UIKit.GOOD)
	else:
		_export_note("Couldn't save the picture: %s." % err, UIKit.BAD)
	return err

func _export_note(t: String, col: Color) -> void:
	if export_lbl == null or not is_instance_valid(export_lbl):
		return
	export_lbl.text = t
	export_lbl.tooltip_text = t
	export_lbl.add_theme_color_override("font_color", col)
	export_lbl.visible = true

## Print mode's last page: everything carried, worn and attuned items marked (the window has the live Inventory tab instead).
func _print_gear() -> void:
	var holder: Dictionary = live if live.get("inventory", null) is Array else sheet
	if not holder.get("inventory", null) is Array or (holder.inventory as Array).is_empty():
		return
	var v := _page("Gear")
	var names := {}
	for e in holder.inventory:
		names[str(e.get("uid", ""))] = Inventory.display_name(e).replace("[", "(")
	var txt := ""
	for e in holder.inventory:
		var nm: String = Inventory.display_name(e).replace("[", "(")
		if Inventory.is_magic(Inventory.def(e)):
			nm = "[color=%s]%s[/color]" % [Inventory.rarity_color(e), nm]
		var tags: PackedStringArray = []
		if e.get("eq", false):
			tags.append("worn" if Inventory.weapon_def(e).is_empty() else "in hand")
		if e.get("att", false):
			tags.append("✦ attuned")
		if str(e.get("in", "")) != "" and names.has(str(e.in)):
			tags.append("in " + str(names[str(e.in)]))
		var qty := int(e.get("qty", 1))
		txt += "• %s%s%s\n" % [nm, " ×%d" % qty if qty > 1 else "", ("  [color=#8a7fa0](%s)[/color]" % ", ".join(tags)) if not tags.is_empty() else ""]
	if holder.get("coins", null) is Dictionary:
		txt += "\n[b]Coins:[/b] " + Inventory.fmt_coins(holder.coins)
	v.add_child(_section("Carried", txt.strip_edges()))

static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out

# ---------------------------------------------------------------- overview

func _tab_overview() -> void:
	var v = _page("Overview")
	var st := Rules.derive(sheet)
	var cols = UIKit.hbox(18)
	v.add_child(cols)
	var left = UIKit.vbox(10)
	left.custom_minimum_size = Vector2(380, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.9
	cols.add_child(left)
	var right = UIKit.vbox(10)
	right.custom_minimum_size = Vector2(380, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	# Core numbers.
	var core := "[table=4]"
	var cells := [["Armor Class", "%d [color=#8a7fa0](%s)[/color]" % [st.ac, st.ac_note]], ["Hit Points", str(st.max_hp)],
		["Speed", "%d ft" % st.speed], ["Initiative", Rules.fmt_mod(st.initiative) + (" (adv)" if st.init_advantage else "")],
		["Proficiency", "+%d" % st.prof], ["Passive Perception", str(st.passive_perception)],
		["Passive Investigation", str(st.passive_investigation)], ["Passive Insight", str(st.passive_insight)],
		["Hit Dice", st.hit_dice], ["Darkvision", ("%d ft" % st.darkvision) if st.darkvision > 0 else "—"]]
	for c in cells:
		core += "[cell][color=#a59cb5]%s[/color]  [/cell][cell][b]%s[/b]    [/cell]" % [c[0], c[1]]
	core += "[/table]"
	left.add_child(_section("Core", core))
	# Abilities and saves.
	var ab := "[table=5][cell][color=#a59cb5]Ability   [/color][/cell][cell][color=#a59cb5]Score  [/color][/cell][cell][color=#a59cb5]Mod  [/color][/cell][cell][color=#a59cb5]Save  [/color][/cell][cell][/cell]"
	for a in Data.ABILITIES:
		var prof: bool = a in st.saves
		ab += "[cell]%s[/cell][cell][b]%d[/b][/cell][cell]%s[/cell][cell]%s%s[/cell][cell][/cell]" % [Data.ABILITY_NAMES[a], st.scores[a], Rules.fmt_mod(st.mods[a]), "● " if prof else "○ ", Rules.fmt_mod(st.save_bonus[a])]
	ab += "[/table]"
	left.add_child(_section("Abilities & saving throws", ab))
	# Skills.
	var sk := "[table=2]"
	var exp: Array = sheet.get("expertise", [])
	for s in Data.SKILLS:
		var mark := "◆ " if s in exp else ("● " if s in st.skill_prof else "○ ")
		var col := "#ece6d8" if s in st.skill_prof else "#a59cb5"
		sk += "[cell][color=%s]%s%s (%s)[/color]   [/cell][cell][b]%s[/b][/cell]" % [col, mark, Data.pretty(s), str(Data.SKILLS[s]).to_upper(), Rules.fmt_mod(int(st.skills[s]))]
	sk += "[/table]\n[color=#8a7fa0]● proficient   ◆ expertise[/color]"
	left.add_child(_section("Skills", sk))
	# Attacks.
	var at := ""
	for w in st.weapons:
		var dmg: PackedStringArray = []
		for d in w.damage:
			dmg.append("%s %s" % [d.dice, d.type])
		var rng := ""
		if not w.melee:
			rng = "  [color=#8a7fa0]%d/%d ft[/color]" % [int(w.range), int(w.long_range)] if int(w.get("range", 0)) > 0 else ""
		elif int(w.get("reach", 5)) > 5:
			rng = "  [color=#8a7fa0]reach %d ft[/color]" % int(w.reach)
		at += "• [b]%s[/b]  %s to hit, %s%s%s\n" % [w.name, Rules.fmt_mod(int(w.to_hit)), " + ".join(dmg), rng, "  [color=#8a7fa0](bonus action)[/color]" if w.get("cost", "") == "bonus" else ""]
	at += "[color=#8a7fa0]Attacks per Attack action: %d   ·   Critical on %d+[/color]" % [int(st.vals.attacks), int(st.vals.crit_range)]
	right.add_child(_section("Attacks", at))
	# Spellcasting.
	if not st.casting.is_empty() or st.pact.count > 0:
		var sc := ""
		for e in st.casting:
			sc += "• [b]%s[/b] (%s): save DC %d, spell attack %s, %d spells\n" % [e.name, str(e.ability).to_upper(), e.dc, Rules.fmt_mod(e.attack), e.spells.size()]
		var slots := PackedStringArray()
		for i in st.slots.size():
			var used := 0
			if not live.is_empty() and i < live.get("slots_used", []).size():
				used = int(live.slots_used[i])
			slots.append("L%d %s" % [i + 1, "●".repeat(int(st.slots[i]) - used) + "○".repeat(used)])
		if not slots.is_empty():
			sc += "Slots: " + "   ".join(slots) + "\n"
		if st.pact.count > 0:
			var pu: int = int(live.get("pact_used", 0)) if not live.is_empty() else 0
			sc += "Pact slots (level %d): %s\n" % [st.pact.level, "●".repeat(st.pact.count - pu) + "○".repeat(pu)]
		right.add_child(_section("Spellcasting", sc.strip_edges()))
	# Resources.
	if not st.resources.is_empty():
		var rs := ""
		for k in st.resources:
			var r: Dictionary = st.resources[k]
			var cur := int(r.max)
			if not live.is_empty() and live.get("resources", {}).has(k):
				cur = int(live.resources[k].cur)
			rs += "• %s: [b]%d / %d[/b]  [color=#8a7fa0](%s rest)[/color]\n" % [r.name, cur, int(r.max), r.reset]
		right.add_child(_section("Limited-use features", rs.strip_edges()))
	# Proficiencies and choices.
	var pr := "[b]Armor:[/b] %s\n[b]Weapons:[/b] %s" % [", ".join(st.armor_prof.map(func(x): return Data.pretty(x))) if not st.armor_prof.is_empty() else "none", ", ".join(st.weapon_prof.map(func(x): return Data.pretty(x)))]
	var tl: Array = st.get("tools", [])
	var tx: Array = st.get("tool_exp", [])
	pr += "\n[b]Tools:[/b] %s" % (", ".join(tl.map(func(x): return Crafting.tool_name(str(x)) + (" (expertise)" if x in tx else ""))) if not tl.is_empty() else "none")
	var langs := Crafting.bg_languages(sheet)
	if not langs.is_empty():
		pr += "\n[b]Languages (background):[/b] " + ", ".join(langs)
	# Languages from class features: Dragon Ancestor (Draconic), Wind Speaker (Primordial and its dialects).
	var flangs: Array = []
	if st.get("features", {}).has("dragon_ancestor"):
		flangs.append("Draconic (proficiency counts twice on Charisma checks with dragons)")
	if st.get("features", {}).has("wind_speaker"):
		flangs.append("Primordial, with Aquan, Auran, Ignan and Terran")
	# Druidic, Speech of the Woods (Shepherd 2nd), Tongue of the Sun and Moon (monk 13th).
	if st.get("features", {}).has("druidic"):
		flangs.append("Druidic (the druids' secret language)")
	if st.get("features", {}).has("speech_of_the_woods"):
		flangs.append("Sylvan (beasts understand your speech, and you understand them)")
	if st.get("features", {}).has("tongue_of_sun_and_moon"):
		flangs.append("every spoken language (and anyone who knows a language understands you)")
	# Thieves' Cant (rogue 1st); Awakened Mind (Great Old One 1st) is telepathy rather than a language.
	if st.get("features", {}).has("thieves_cant"):
		flangs.append("Thieves' cant (jargon and secret signs)")
	if st.get("features", {}).has("awakened_mind"):
		flangs.append("telepathy with any creature you can see within 30 ft that understands a language")
	if not flangs.is_empty():
		pr += "\n[b]Languages (class features):[/b] " + "; ".join(flangs)
	var bgf := Crafting.bg_feature(sheet)
	if not bgf.is_empty():
		pr += "\n[b]Background feature — %s:[/b] %s" % [bgf[0], bgf[1]]
	# Downtime and crafting (PHB p.187): days the DM granted, and projects under way.
	var dt := Crafting.downtime(sheet)
	var projs := Crafting.projects(sheet)
	if dt > 0 or not projs.is_empty():
		pr += "\n[b]Downtime:[/b] %d day%s" % [dt, "" if dt == 1 else "s"]
		for p in projs:
			pr += "\n  🔨 " + Crafting.describe(p)
	if not st.resist.is_empty():
		pr += "\n[b]Resistances:[/b] " + ", ".join(st.resist)
	for key in ["fighting_styles", "maneuvers", "metamagic", "invocations", "infusions"]:
		var arr: Array = sheet.get(key, [])
		if not arr.is_empty():
			pr += "\n[b]%s:[/b] %s" % [Data.pretty(key), ", ".join(arr.map(func(x): return Data.pretty(x)))]
	if not st.feats.is_empty():
		pr += "\n[b]Feats:[/b] " + ", ".join(st.feats.map(func(x): return Data.feat(x).get("name", x)))
	var gear: PackedStringArray = []
	if sheet.get("inventory", null) is Array:
		# Worn and wielded items from the inventory (magic ones in their rarity's colour, ✦ = attuned).
		for e in sheet.inventory:
			if e.get("eq", false) and str(e.get("in", "")) == "":
				var nm: String = Inventory.display_name(e).replace("[", "(")
				gear.append(("[color=%s]%s%s[/color]" % [Inventory.rarity_color(e), "✦ " if e.get("att", false) else "", nm]) if Inventory.is_magic(Inventory.def(e)) else nm)
		for e in sheet.inventory:
			if not e.get("eq", false) and e.get("att", false):
				gear.append("[color=%s]✦ %s[/color]" % [Inventory.rarity_color(e), Inventory.display_name(e).replace("[", "(")])
	else:
		var eq: Dictionary = sheet.get("equipment", {})
		if str(eq.get("armor", "")) != "":
			gear.append(Data.item(eq.armor).get("name", eq.armor) + (" +%d" % int(eq.armor_bonus) if int(eq.get("armor_bonus", 0)) > 0 else ""))
		if eq.get("shield", false):
			gear.append("Shield")
		for wid in eq.get("weapons", []):
			gear.append(Data.item(wid).get("name", wid))
	if not gear.is_empty():
		pr += "\n[b]Equipment:[/b] " + ", ".join(gear)
	if sheet.get("coins", null) is Dictionary:
		pr += "\n[b]Coins:[/b] %s   [b]Load:[/b] %s / %d lb" % [Inventory.fmt_coins(sheet.coins), Inventory._lb_txt(snappedf(float(st.get("load_lb", 0.0)), 0.1)), int(st.get("capacity", 0))]
	right.add_child(_section("Proficiencies & choices", pr))
	if str(sheet.get("notes", "")).strip_edges() != "":
		right.add_child(_section("Notes", str(sheet.notes).replace("[", "(")))

func _section(title: String, bb: String) -> Control:
	var v = UIKit.vbox(4)
	v.add_child(UIKit.lbl(title, 16, UIKit.GOLD))
	var r = UIKit.rich(bb)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(r)
	return v

# ---------------------------------------------------------------- features

func _tab_features() -> void:
	var v = _page("Features")
	var st := Rules.derive(sheet)
	var by_src: Dictionary = {}
	var order: Array = []
	for fi in st.feature_info:
		# "Fighter 3" groups under "Fighter"; race and feat sources have no level.
		var src: String = str(fi.src)
		if src.get_slice(" ", src.get_slice_count(" ") - 1).is_valid_int():
			src = src.substr(0, src.rfind(" "))
		if not by_src.has(src):
			by_src[src] = []
			order.append(src)
		by_src[src].append(fi)
	for src in order:
		var txt := ""
		for fi in by_src[src]:
			var lvl := ""
			var tail: String = str(fi.src).get_slice(" ", str(fi.src).get_slice_count(" ") - 1)
			if tail.is_valid_int():
				lvl = "  [color=#8a7fa0]level %s[/color]" % tail
			txt += "[b]%s[/b]%s%s\n%s\n\n" % [fi.name, lvl, "  [color=#5cc892]⚙ automated[/color]" if fi.auto else "", fi.desc]
		v.add_child(_section(src, txt.strip_edges()))

# ---------------------------------------------------------------- spells

func _tab_spells() -> void:
	var v = _page("Spells")
	var st := Rules.derive(sheet)
	if st.casting.is_empty():
		v.add_child(UIKit.lbl("This character doesn't cast spells.", 15, UIKit.MUTED))
		return
	for e in st.casting:
		var head := "%s — DC %d, attack %s" % [e.name, e.dc, Rules.fmt_mod(e.attack)]
		var counts: Dictionary = e.get("counts", {})
		if not counts.is_empty():
			head += ", %s %d cantrips and %d spells" % ["knows" if counts.get("prepare", "") == "known" and e["class"] != "wizard" else "prepares", int(counts.cantrips), int(counts.spells)]
		var txt := ""
		var by_lv: Dictionary = {}
		for sid in e.spells:
			var lv: int = int(Data.spell(sid).get("level", 0))
			if not by_lv.has(lv):
				by_lv[lv] = []
			by_lv[lv].append(sid)
		var lvls: Array = by_lv.keys()
		lvls.sort()
		for lv in lvls:
			txt += "[color=#c8a0ff]%s[/color]\n" % ("Cantrips" if lv == 0 else "Level %d" % lv)
			for sid in by_lv[lv]:
				var sp := Data.spell(sid)
				var always: bool = sid in e.get("bonus_spells", [])
				var tag: String = "  [color=#5cc892](always prepared)[/color]" if always else ""
				if e.has("feat"):
					tag = ("  [color=#5cc892](%s%s)[/color]" % [str(e.get("free_text", "free once per long rest")), ", or with a slot" if e.get("slot_cast", false) else ""]) if lv > 0 else ""
				# A monk's ki spells (Shadow Arts, Searing Arc Strike).
				if int(e.get("ki", 0)) > 0 and lv > 0:
					tag = "  [color=#5cc892](%s)[/color]" % str(e.get("free_text", "%d ki" % int(e.ki)))
				txt += "• [b]%s[/b]%s  [color=#a59cb5]%s[/color]\n" % [sp.get("name", sid), tag, str(sp.get("summary", "")).replace("[", "(")]
		# Spells cast at will that aren't in the list above (Thousand Forms, Eldritch Invocations).
		var at_will: Array = (e.get("at_will", []) as Array).filter(func(x): return not x in e.spells)
		if not at_will.is_empty():
			txt += "[color=#c8a0ff]At will (no slot)[/color]\n"
			for sid in at_will:
				txt += "• [b]%s[/b]  [color=#a59cb5]%s[/color]\n" % [Data.spell(sid).get("name", sid), str(Data.spell(sid).get("summary", "")).replace("[", "(")]
		if not (e.get("rituals", []) as Array).is_empty():
			txt += "[color=#c8a0ff]Rituals (cast only as rituals)[/color]\n" + ", ".join((e.rituals as Array).map(func(x): return Data.spell(x).get("name", x))) + "\n"
		if e.has("spellbook"):
			var extra: Array = (e.spellbook as Array).filter(func(x): return not x in e.spells)
			if not extra.is_empty():
				txt += "[color=#c8a0ff]Also in the spellbook (not prepared)[/color]\n" + ", ".join(extra.map(func(x): return Data.spell(x).get("name", x))) + "\n"
		v.add_child(_section(head, txt.strip_edges()))

# ---------------------------------------------------------------- history

func _tab_history() -> void:
	var v = _page("History")
	v.add_child(DialogPanel.wrap_lbl("A backup is saved before every level-up, restore and rebuild in the character builder. Restoring puts that version back as the current sheet; the version you replace is backed up too, so a restore can be undone. XP and levels granted by the DM are kept.", 13))
	if history_remote:
		v.add_child(DialogPanel.wrap_lbl("This character's backups are kept on their player's computer. Level-ups and restores you make here are saved there, with a backup of the version they replace.", 14, UIKit.INK))
		return
	if history.is_empty():
		v.add_child(UIKit.lbl("No backups yet. One is made the first time this character levels up.", 14, UIKit.MUTED))
		return
	for i in range(history.size() - 1, -1, -1):
		var h: Dictionary = history[i]
		var row = UIKit.hbox(10)
		var info = UIKit.vbox(2)
		UIKit.expand(info)
		var when := Time.get_datetime_string_from_unix_time(int(h.get("t", 0)) + _tz_offset(), true)
		info.add_child(UIKit.lbl(str(h.get("label", "Backup")), 15, UIKit.INK))
		info.add_child(DialogPanel.wrap_lbl("%s   ·   level %d: %s" % [when, int(h.get("level", 0)), str(h.get("summary", ""))], 12))
		var diffs := Progression.diff_lines(h.get("data", {}), sheet)
		if not diffs.is_empty():
			var dl = DialogPanel.wrap_lbl("Differs from the current sheet: " + "; ".join(diffs.slice(0, 4)) + (" …" if diffs.size() > 4 else ""), 12, Color("#c8b48a"))
			info.add_child(dl)
		row.add_child(info)
		var idx := i
		var rb = UIKit.btn("Restore", func(): restore_requested.emit(idx), "Make this version the current sheet (the current one is backed up first)")
		rb.custom_minimum_size = Vector2(96, 34)
		row.add_child(rb)
		v.add_child(row)
		v.add_child(HSeparator.new())

static func _tz_offset() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60
