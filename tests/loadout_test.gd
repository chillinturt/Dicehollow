extends Node
## Armory rework chat 2, starting loadouts (scripts/core/loadout.gd Loadout): every class's PHB (a)/(b)/(c)
## starting equipment as data, the best pick for the character's scores, leftovers and junk sold at half price,
## the builder's pick lists, automatic re-picks until the player chooses by hand, and old sheets untouched.
## Run: Godot --headless --path . res://tests/loadout_test.tscn

var errors := 0

const SPREADS := {
	"strength": {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10},
	"dexterity": {"str": 8, "dex": 15, "con": 14, "int": 12, "wis": 13, "cha": 10},
	"balanced": {"str": 13, "dex": 13, "con": 14, "int": 12, "wis": 12, "cha": 12},
}

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	_data()
	_every_class()
	_rules()
	_leftovers()
	_auto_and_manual()
	_old_sheets()
	_starters()
	await _builder()
	print("loadout_test: %s" % ("all passed" if errors == 0 else "%d FAILED" % errors))
	get_tree().quit(1 if errors > 0 else 0)

static func _hero(cls: String, spread: String, race := "human", bg := "soldier") -> Dictionary:
	var ch := Rules.new_character()
	ch.classes = [{"id": cls, "level": 1, "subclass": ""}]
	ch.race = race
	ch.subrace = "lightfoot" if race == "halfling" else ""
	ch.background = bg
	ch.base_scores = SPREADS[spread].duplicate()
	return ch

# ---------------------------------------------------------------- the data

func _data() -> void:
	print("== PHB options as data")
	var missing: Array = []
	for cls in Data.classes:
		if Loadout.options_for(str(cls)).is_empty():
			missing.append(cls)
	check(missing.is_empty(), "every class has starting-equipment options (missing: %s)" % [missing])
	var bad: Array = []
	for cls in Loadout.OPTIONS:
		for tok in Loadout._all_tokens(Loadout.OPTIONS[cls]):
			var t := str(tok)
			if Loadout.is_any(t):
				if Loadout.any_pool(t).is_empty():
					bad.append(t)
			elif Data.item(str(Loadout.parse(t)[0])).is_empty():
				bad.append(t)
	check(bad.is_empty(), "every item and \"any\" token names something the game has (bad: %s)" % [bad])
	check(Loadout.option_label(["light_crossbow", "crossbow_bolts:20"]) == "Light crossbow and 20 crossbow bolts", "a label reads as English: %s" % Loadout.option_label(["light_crossbow", "crossbow_bolts:20"]))
	check(Loadout.option_label(["handaxe:2"]) == "Two handaxes", "two handaxes: %s" % Loadout.option_label(["handaxe:2"]))
	check(Loadout.option_label(["?martial", "shield"]) == "Any martial weapon and a shield", "any + shield: %s" % Loadout.option_label(["?martial", "shield"]))
	var pool := Loadout.any_pool("?simple_melee")
	check("quarterstaff" in pool and not "light_crossbow" in pool and not "longsword" in pool, "\"any simple melee weapon\" is simple and melee")
	check(Loadout.any_pool("?martial").size() >= 20 and "longbow" in Loadout.any_pool("?martial"), "\"any martial weapon\" includes bows")
	check("lute" in Loadout.any_pool("?instrument") and "flute" in Loadout.any_pool("?instrument"), "instruments for the bard")

# ---------------------------------------------------------------- every class, three spreads

## The best plan score over EVERY legal pick, filling "any" slots from the whole category (not the shortlist).
func _brute_best(ch: Dictionary, ctx: Dictionary) -> float:
	var opts := Loadout.options_for(Loadout.first_class(ch))
	var choices: Array = opts.get("choices", [])
	var axes: Array = []
	axes.append([-1, _all_fills(-1, 0, opts.get("fixed", [])).map(func(f): return [0, f])])
	for ci in choices.size():
		var combat := false
		for o in choices[ci]:
			if Loadout._combat(o):
				combat = true
		if not combat:
			continue
		var ways: Array = []
		for oi in choices[ci].size():
			if Loadout.option_ok(ctx, choices[ci][oi]):
				for f in _all_fills(ci, oi, choices[ci][oi]):
					ways.append([oi, f])
		axes.append([ci, ways])
	var best := -9999.0
	var idx: Array = []
	idx.resize(axes.size())
	idx.fill(0)
	while true:
		var picks := {}
		var any := {}
		for ai in axes.size():
			var way: Array = axes[ai][1][idx[ai]]
			if int(axes[ai][0]) >= 0:
				picks[str(axes[ai][0])] = int(way[0])
			for k in way[1]:
				any[k] = way[1][k]
		var items := Loadout._base_items(ch, opts, picks, any)
		best = maxf(best, float(Loadout.plan(ctx, items).score))
		var ai2 := 0
		while ai2 < axes.size():
			idx[ai2] += 1
			if idx[ai2] < axes[ai2][1].size():
				break
			idx[ai2] = 0
			ai2 += 1
		if ai2 >= axes.size():
			break
	return best

func _all_fills(ci: int, oi: int, toks: Array) -> Array:
	var fills: Array = [{}]
	for ti in toks.size():
		var tok := str(toks[ti])
		if not tok in ["?simple", "?simple_melee", "?martial", "?martial_melee"]:
			continue
		var nxt: Array = []
		for f in fills:
			for id in Loadout.any_pool(tok):
				if id == "lance":
					continue
				var g: Dictionary = f.duplicate()
				g[Loadout.slot_key(ci, oi, ti)] = id
				nxt.append(g)
		fills = nxt
	return fills

func _every_class() -> void:
	print("== every class, three score spreads: the best legal pick")
	for cls in Loadout.OPTIONS:
		for sp in SPREADS:
			var ch := _hero(str(cls), sp)
			var t0 := Time.get_ticks_msec()
			Loadout.apply(ch)
			var ms := Time.get_ticks_msec() - t0
			var ctx := Loadout.context(ch)
			var items := Loadout._base_items(ch, Loadout.options_for(str(cls)), ch.loadout.picks, ch.loadout.any)
			var mine := float(Loadout.plan(ctx, items).score)
			var best := _brute_best(ch, ctx)
			var st := Rules.derive(ch)
			var label := "%s (%s)" % [cls, sp]
			check(mine >= best - 0.0001, "%s: no legal pick beats it (%.2f vs best %.2f) — %s" % [label, mine, best, ch.loadout.why])
			check(not st.armor_unproficient, "%s: proficient with its armor and shield" % label)
			var unprof: Array = []
			for e in Inventory.held(ch, false):
				var w := Inventory.weapon_def(e)
				if not w.is_empty() and not Rules.is_proficient_weapon(w, st.weapon_prof):
					unprof.append(w.id)
			check(unprof.is_empty(), "%s: proficient with the weapons in hand %s" % [label, unprof])
			check(Inventory.hands_used(ch, false) <= 2 and Inventory.hands_used(ch, true) <= 2, "%s: at most two hands in each weapon set" % label)
			check(not st.weapons.is_empty() or str(cls) == "monk", "%s: has a weapon attack" % label)
			check(ms < 1800, "%s: picked in %d ms" % [label, ms])
			check(str(ch.loadout.why).contains("AC %d" % int(st.ac)), "%s: the one-line note gives the real AC: %s" % [label, ch.loadout.why])
			# A bow or crossbow kept comes with its ammunition.
			for e in Inventory.list(ch):
				var ammo := str(Inventory.weapon_def(e).get("ammo", ""))
				if ammo != "":
					check(Inventory.count(ch, ammo) > 0, "%s: ammunition for the %s" % [label, Inventory.weapon_def(e).name])

# ---------------------------------------------------------------- the rules the pick follows

func _rules() -> void:
	print("== rules the pick follows")
	# Small heroes never wield a heavy weapon.
	for cls in Loadout.OPTIONS:
		for sp in SPREADS:
			var ch := _hero(str(cls), sp, "halfling")
			Loadout.apply(ch)
			var heavy: Array = []
			for alt in [false, true]:
				for e in Inventory.held(ch, alt):
					if "heavy" in Inventory.weapon_def(e).get("props", []):
						heavy.append(Inventory.weapon_def(e).id)
			check(heavy.is_empty(), "halfling %s (%s): no heavy weapon %s" % [cls, sp, heavy])
	# Strength for heavy armor: a weak fighter takes leather and the longbow instead of chain mail.
	var weak := _hero("fighter", "dexterity")
	Loadout.apply(weak)
	check(str(Inventory.equipment_of(weak).armor) != "chain_mail", "a STR 8 fighter doesn't take chain mail (wears %s)" % Inventory.equipment_of(weak).armor)
	var strong := _hero("fighter", "strength")
	Loadout.apply(strong)
	check(str(Inventory.equipment_of(strong).armor) == "chain_mail", "a STR 15 fighter wears chain mail")
	check(Inventory.equipment_of(strong).shield == true, "...with a shield")
	var gwf := _hero("fighter", "strength")
	gwf.fighting_styles = ["great_weapon_fighting"]
	Loadout.apply(gwf)
	var gw: Array = Inventory.held(gwf, false).map(func(e): return Inventory.weapon_def(e).get("props", []))
	check(gw.any(func(p): return "two_handed" in p or "versatile" in p) and not Inventory.equipment_of(gwf).shield, "Great Weapon Fighting: a two-handed weapon, no shield")
	var duel := _hero("fighter", "strength")
	duel.fighting_styles = ["dueling"]
	Loadout.apply(duel)
	check(Inventory.equipment_of(duel).shield and Inventory.held(duel, false).size() == 2, "Dueling: one weapon and a shield")
	var arch := _hero("fighter", "dexterity")
	arch.fighting_styles = ["archery"]
	Loadout.apply(arch)
	var bow := false
	for e in Inventory.held(arch, false):
		var am := str(Inventory.weapon_def(e).get("ammo", ""))
		if am != "" and Inventory.count(arch, am) > 0:
			bow = true
	check(bow, "Archery with DEX: a bow or crossbow in hand, with ammunition — %s" % arch.loadout.why)
	# The cleric's warhammer and chain mail need the proficiency.
	var cl := _hero("cleric", "strength")
	cl.classes[0].subclass = ""
	var ctx := Loadout.context(cl)
	check(not Loadout.option_ok(ctx, ["warhammer!"]) and not Loadout.option_ok(ctx, ["chain_mail!"]), "a cleric without a domain can't take the warhammer or chain mail")
	var life := _hero("cleric", "strength")
	life.classes[0].subclass = "life"
	life.base_scores.dex = 10   # (with DEX 14, scale mail gives the same AC for less)
	check(Loadout.option_ok(Loadout.context(life), ["chain_mail!"]), "a Life cleric (heavy armor) can take chain mail")
	Loadout.apply(life)
	check(str(Inventory.equipment_of(life).armor) == "chain_mail", "...and does, with STR 15")
	Loadout.apply(cl)
	check(int(cl.loadout.picks.get("1", 0)) != 2 and int(cl.loadout.picks.get("0", 0)) != 1, "the plain cleric's picks avoid the gated options")
	check(Inventory.count(life, "holy_symbol_emblem") == 1, "a cleric keeps one holy symbol, the emblem on the shield")
	# Monks keep their hands and armor free.
	var monk := _hero("monk", "dexterity")
	Loadout.apply(monk)
	check(str(Inventory.equipment_of(monk).armor) == "" and not Inventory.equipment_of(monk).shield, "a monk wears no armor and no shield")
	check(Inventory.count(monk, "dart") == 10, "a monk keeps the ten darts")
	# A barbarian keeps Unarmored Defense.
	var barb := _hero("barbarian", "strength")
	Loadout.apply(barb)
	check(str(Rules.derive(barb).ac_note).contains("Unarmored Defense"), "a barbarian fights in Unarmored Defense")
	# Rogue: finesse and a bow, not two-weapon fighting (Cunning Action wants the bonus action).
	var rogue := _hero("rogue", "dexterity")
	Loadout.apply(rogue)
	check(Inventory.held(rogue, false).any(func(e): return str(e.id) == "rapier"), "a DEX rogue fights with a rapier")
	check(Inventory.held(rogue, true).any(func(e): return str(e.id) == "shortbow"), "...with the shortbow in the other set")

# ---------------------------------------------------------------- leftovers become gold

func _leftovers() -> void:
	print("== leftovers and junk sold at half price")
	for cls in Loadout.OPTIONS:
		var ch := _hero(str(cls), "balanced")
		Loadout.apply(ch)
		var junk: Array = []
		for e in Inventory.list(ch):
			if str(e.id) in Loadout.JUNK and not (str(e.id) == "robes" and cls == "artificer"):
				junk.append(e.id)
		check(junk.is_empty(), "%s: no junk carried %s" % [cls, junk])
		var expect := 100 * int(Inventory.BACKGROUND_GOLD.get("soldier", 10)) + int(ch.loadout.sold_cp)
		check(Inventory.wealth_cp(Inventory.coins(ch)) == expect, "%s: purse = background gold + half the sold gear's price (%d cp)" % [cls, expect])
		var cp := 0
		for pair in ch.loadout.sold:
			cp += Inventory.lot_price({"id": str(pair[0])}, int(pair[1])) / 2
		check(cp == int(ch.loadout.sold_cp), "%s: sold at half price" % cls)
		check(Inventory.count(ch, "pouch") == 0 and Inventory.count(ch, "backpack") == 0, "%s: pouch and backpack sold" % cls)
	var rogue := _hero("rogue", "dexterity", "human", "criminal")
	Loadout.apply(rogue)
	check(Inventory.count(rogue, "thieves_tools") == 1 and Inventory.count(rogue, "crowbar") >= 1, "useful gear stays: thieves' tools, crowbar")
	check(Inventory.count(rogue, "rations") > 0 and Inventory.count(rogue, "rope_hempen") > 0, "...rations and rope")
	check(rogue.loadout.sold.any(func(p): return str(p[0]) == "dagger"), "a rogue with a rapier and shortbow sells the spare daggers")
	check(Loadout.sold_line(rogue).begins_with("Sold before setting out (half price"), "the builder line: %s" % Loadout.sold_line(rogue))
	var art := _hero("artificer", "balanced", "human", "acolyte")
	Loadout.apply(art)
	check(Inventory.count(art, "robes") == 1, "an artificer keeps robes (Mind Sharpener)")

# ---------------------------------------------------------------- automatic re-picks and hand-made changes

func _auto_and_manual() -> void:
	print("== picks again until the player chooses by hand")
	var ch := _hero("fighter", "strength")
	Loadout.apply(ch)
	check(Loadout.untouched(ch) and not Loadout.repick_due(ch), "freshly picked: untouched, nothing to redo")
	ch.base_scores = SPREADS.dexterity.duplicate()
	check(Loadout.repick_due(ch), "new scores: due for a new pick")
	Loadout.apply(ch, true)
	check(str(Inventory.equipment_of(ch).armor) != "chain_mail", "the new pick follows DEX (%s)" % Inventory.equipment_of(ch).armor)
	# A hand-made pick sticks.
	ch.loadout.picks["0"] = 0
	ch.loadout.auto = false
	Loadout.apply(ch, false)
	check(str(Inventory.equipment_of(ch).armor) == "chain_mail", "picking chain mail by hand wears it")
	ch.base_scores = SPREADS.balanced.duplicate()
	check(not Loadout.repick_due(ch), "after a hand-made pick, a score change doesn't re-pick")
	# Gear changed by hand freezes it too.
	var b := _hero("wizard", "balanced")
	Loadout.apply(b)
	Inventory.add(b, "torch", 1)
	b.base_scores = SPREADS.strength.duplicate()
	check(not Loadout.untouched(b) and not Loadout.repick_due(b), "a bought torch freezes the pick")
	# The signature survives a save (JSON turns ints into floats).
	var c := _hero("cleric", "balanced")
	Loadout.apply(c)
	var round_trip = JSON.parse_string(JSON.stringify(c))
	check(round_trip is Dictionary and Loadout.untouched(round_trip) and not Loadout.repick_due(round_trip), "a saved and loaded sheet is still untouched")
	# Another class starts the picks over.
	c.classes[0].id = "rogue"
	check(Loadout.repick_due(c), "a new first class picks again")
	Loadout.apply(c, true)
	check(c.loadout.cls == "rogue" and Inventory.count(c, "thieves_tools") == 1, "...from the rogue's options")

# ---------------------------------------------------------------- old sheets

func _old_sheets() -> void:
	print("== old sheets and premades load unchanged")
	for p in CharacterStore.premades():
		var before: Array = p.inventory.duplicate(true) if p.get("inventory", null) is Array else []
		var coins: Dictionary = p.get("coins", {}).duplicate()
		check(not p.has("loadout"), "%s: no loadout record" % p.name)
		check(not Loadout.repick_due(p), "%s: never re-picked" % p.name)
		Inventory.ensure(p)
		check(p.inventory == before and p.coins == coins, "%s: inventory unchanged by loading" % p.name)
	var old := _hero("fighter", "strength")
	Inventory.starting_inventory(old)
	var inv: Array = old.inventory.duplicate(true)
	old.base_scores = SPREADS.dexterity.duplicate()
	check(not Loadout.repick_due(old) and old.inventory == inv, "a sheet made before loadouts keeps its gear when scores change")

# ---------------------------------------------------------------- starter heroes

func _starters() -> void:
	print("== the four starter heroes")
	for p in CharacterStore.starters():
		check(p.get("loadout", null) is Dictionary and str(p.loadout.why) != "", "%s: picked loadout — %s" % [p.name, p.get("loadout", {}).get("why", "")])
		check(str(p.get("id", "x")) == "", "%s: still never saved (id \"\")" % p.name)
	var f: Dictionary = CharacterStore.starters()[0]
	check(Inventory.held(f, false).any(func(e): return str(e.id) == "longsword") and Inventory.equipment_of(f).shield, "Torva keeps a sword and a shield (the card says so)")

# ---------------------------------------------------------------- the builder

func _find(root: Node, nm: String) -> Node:
	return root.find_child(nm, true, false)

func _pick(o: OptionButton, meta) -> void:
	for i in o.item_count:
		if o.get_item_metadata(i) == meta:
			o.select(i)
			o.item_selected.emit(i)
			return

func _builder() -> void:
	print("== the builder")
	var ed = load("res://scripts/ui/character_editor.gd").new()
	add_child(ed)
	await _frames(2)
	ed.ch = _hero("fighter", "strength")
	ed._ensure_fields()
	ed._apply_class_defaults("fighter")
	ed._rebuild()
	await _frames(2)
	check(_find(ed.tabs, "StartingEquipment") != null, "the Inventory tab has a Starting equipment section")
	var why: Label = _find(ed.tabs, "LoadoutWhy")
	check(why != null and why.text.contains("AC 18") and why.tooltip_text != "", "a one-line note with a tooltip: %s" % (why.text if why else "none"))
	var c0: OptionButton = _find(ed.tabs, "LoadoutChoice0")
	check(c0 != null and c0.item_count == 2 and c0.get_item_text(0).begins_with("(a) Chain mail"), "choice 1 lists (a) chain mail / (b) leather, longbow and arrows")
	check(_find(ed.tabs, "LoadoutAny_c1_0_0") != null, "an \"any martial weapon\" pick list")
	# A score change re-picks.
	ed.ch.base_scores = SPREADS.dexterity.duplicate()
	ed._changed(true)
	await _frames(2)
	check(str(Inventory.equipment_of(ed.ch).armor) != "chain_mail", "the builder re-picks when DEX beats STR (%s)" % Inventory.equipment_of(ed.ch).armor)
	# A hand-made pick.
	c0 = _find(ed.tabs, "LoadoutChoice0")
	_pick(c0, 0)
	await _frames(2)
	check(str(Inventory.equipment_of(ed.ch).armor) == "chain_mail" and ed.ch.loadout.auto == false, "picking (a) by hand wears chain mail and stops the automatic pick")
	ed.ch.base_scores = SPREADS.strength.duplicate()
	ed._changed(true)
	check(int(ed.ch.loadout.picks["0"]) == 0 and ed.ch.loadout.auto == false, "...and a score change keeps it")
	var any: OptionButton = _find(ed.tabs, "LoadoutAny_c1_0_0")
	if any:
		_pick(any, "warhammer")
		await _frames(2)
	check(Inventory.held(ed.ch, false).any(func(e): return str(e.id) == "warhammer"), "an \"any weapon\" pick puts that weapon in hand")
	# The button goes back to the automatic pick.
	ed._pick_best_loadout()
	await _frames(2)
	check(ed.ch.loadout.auto == true and Inventory.held(ed.ch, false).any(func(e): return str(e.id) == "longsword"), "✨ Pick best loadout goes back to the automatic pick")
	# Shopping freezes it; the section says so.
	Inventory.add(ed.ch, "torch", 1)
	ed.ch.base_scores = SPREADS.dexterity.duplicate()
	ed._changed(true)
	await _frames(2)
	check(str(Inventory.equipment_of(ed.ch).armor) == "chain_mail", "gear changed by hand: no re-pick")
	check(_find(ed.tabs, "LoadoutWhy") == null and _find(ed.tabs, "StartingEquipment") != null, "the section explains how to start over instead")
	# A new character in the builder gets the automatic pick.
	ed.ch = _hero("wizard", "balanced")
	ed._ensure_fields()
	ed._apply_class_defaults("wizard")
	check(ed.ch.get("loadout", null) is Dictionary and Inventory.count(ed.ch, "spellbook") == 1, "a new wizard gets a spellbook and a picked loadout")
	# The sheet shows AC.
	var sheet_text := ""
	ed._rebuild()
	await _frames(2)
	for l in ed.find_children("*", "RichTextLabel", true, false):
		sheet_text += l.text
	check(sheet_text.contains("[b]AC[/b]"), "the builder's summary shows AC")
	ed.queue_free()
	await _frames(1)
