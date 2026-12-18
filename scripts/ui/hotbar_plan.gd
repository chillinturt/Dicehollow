class_name HotbarPlan
extends RefCounted
## What the hotbar shows (polish chat 2, "a smaller hotbar"). Pure functions over CombatEngine.get_actions, so the
## rules engine and the AI keep every action exactly as before; only the buttons change:
##   * Dash, Disengage and Hide each show once. A bonus-action copy (Cunning Action, Vanish, Aggressive,
##     Expeditious Retreat) folds into the button, which spends the bonus action while it can; the ▾ beside it
##     lets the player spend the action instead.
##   * Help asks "with an attack or a check?" only when both apply (out of a fight only the check form exists);
##     Shove asks Knock prone or Push away.
##   * The main bar keeps attacks, spells, features and the everyday actions. Disengage, Help, Ready, Grapple,
##     Shove and most item uses (lights, Swap Weapons...) sit in the More fold (the Actions tab still lists everything).
##   * Switches (Knock Out, Great Weapon Master, Reckless Attack...) move to the Options tab. Use Inspiration stays.
## The classic bar ([ui] classic_bar) shows every action as it used to.

## The merged button each action belongs to.
const GROUPS := {
	"dash": "dash", "b_dash": "dash", "er_dash": "dash",
	"disengage": "disengage", "b_disengage": "disengage",
	"hide": "hide", "b_hide": "hide", "hide_careful": "hide",
	"help": "help", "help_check": "help",
	# Master of Tactics (Mastermind): the bonus-action Help is its own button on the main bar.
	"b_help": "help_bonus", "b_help_check": "help_bonus",
	"shove_prone": "shove", "shove_push": "shove",
	# Armory chat 26: digging, one Build entry (only for a character carrying a shovel or a miner's pick).
	"bld_dig": "build", "bld_shaft": "build", "bld_fill": "build", "bld_cover": "build", "bld_bury": "build",
	# Armory chat 27: building joins the same entry (carpenter's or mason's tools, a miner's pick, Fabricate).
	"bld_piece": "build", "bld_plan": "build", "bld_work": "build", "bld_finish": "build", "bld_fell": "build", "bld_quarry": "build",
	"bld_plot": "build", "bld_fab": "build", "bld_fortify": "build",
	# Armory chat 28: founding a chartered stronghold, claiming a building.
	"bld_hold": "build", "bld_claim": "build",
	# Armory chat 29: siege engines. Building one joins the Build entry; crewing one (only beside an engine) is its own.
	"sg_build": "build", "sg_work": "build", "sg_fab": "build", "sg_pack": "build", "sg_unpack": "build",
	"sg_load": "siege", "sg_aim": "siege", "sg_fire": "siege", "sg_ram": "siege", "sg_tip": "siege", "sg_climb": "siege", "sg_push": "siege",
}
const GROUP_NAMES := {"dash": "Dash", "disengage": "Disengage", "hide": "Hide", "help": "Help", "help_bonus": "Help (bonus)", "shove": "Shove", "build": "⛏ Build", "siege": "🎯 Siege Engine"}
## Groups whose press asks which of its actions (not a bonus/action split).
const ASK_GROUPS := ["help", "help_bonus", "shove", "build", "siege"]
## Buttons that sit in the More fold of the All tab.
const MORE := ["disengage", "help", "ready", "grapple", "shove", "build"]
## Item uses that stay on the main bar (healing and thrown flasks); every other item use (lights, Swap Weapons,
## scattering ball bearings, oils and coatings...) sits under More, beside the Pack button that lists them all.
const BAR_ITEMS := ["inv:drink:", "inv:kit:", "inv:throw:", "inv:bolt:", "inv:breath:", "inv:freenet:"]
## Switches that stay on the main bar.
const BAR_TOGGLES := ["use_insp"]
## Labels for the choice a press of Help or Shove asks.
const CHOICE_LABELS := {"help": "Help with an attack", "help_check": "Help with a check",
	"b_help": "Help with an attack (bonus action)", "b_help_check": "Help with a check (bonus action)",
	"hide_careful": "Hide carefully: the whole party takes a minute, every d20 counts as a 20",
	"shove_prone": "Knock prone", "shove_push": "Push away",
	"bld_dig": "Dig (a hole, deeper, a tunnel, or dig up a cache)", "bld_shaft": "Dig a shaft down to the Underdark", "bld_fill": "Fill in a hole (or bury a cache)",
	"bld_cover": "Cover a pit (a hidden trap)", "bld_bury": "Bury a cache",
	"bld_piece": "Build a piece (wall, door, floor, roof...)", "bld_plan": "Start a building from a blueprint", "bld_work": "Work on a building site (a day)",
	"bld_finish": "Work on a building site until it's done", "bld_fell": "Fell a tree (timber)", "bld_quarry": "Quarry stone", "bld_plot": "Buy a building plot here",
	"bld_fab": "Fabricate a structure (4th-level slot)", "bld_fortify": "Fortify a door or window (lock DC +5)",
	"bld_hold": "Found the stronghold (its gate on the square you pick)", "bld_claim": "Claim this building as a stronghold",
	"sg_load": "Load the engine (or fill the cauldron)", "sg_aim": "Aim the engine at a target", "sg_fire": "Fire the engine",
	"sg_ram": "Swing the battering ram", "sg_tip": "Tip the cauldron", "sg_climb": "Climb out of the siege tower over the wall", "sg_push": "Push or tow the engine (or let go)",
	"sg_build": "Build a siege engine (parts site)", "sg_work": "Work on siege engine parts", "sg_fab": "Fabricate a siege engine or vehicle (4th-level slot)",
	"sg_pack": "Take a siege engine apart and load it onto a wagon", "sg_unpack": "Unload a siege engine and set it up"}

## True for a switch that lives on the Options tab (unless the classic bar is on).
static func is_option(a: Dictionary) -> bool:
	return str(a.get("kind", "")) == "toggle" and not str(a.get("key", "")) in BAR_TOGGLES

## Buttons for tab `cat` ("all", "attack", "spell", "feature", "basic", "toggle"). Returns {main: [entry], more: [entry]};
## an entry is {id, a, variants, pick, choose, split}: `a` is what the button shows (its name may be the merged one),
## `variants` the real actions behind it, `pick` the one a press spends ({} when none can), `choose` true when a
## press asks which variant (Help, Shove), `split` true when the ▾ can pick another variant (bonus or action).
static func build(actions: Array, cat: String, classic: bool, in_combat: bool) -> Dictionary:
	var order := {"attack": 0, "spell": 1, "feature": 2, "toggle": 3, "basic": 4}
	var list: Array = actions.duplicate()
	list.sort_custom(func(x, y): return [order.get(x.cat, 9), int(x.get("level", 0)), str(x.name)] < [order.get(y.cat, 9), int(y.get("level", 0)), str(y.name)])
	var main: Array = []
	var more: Array = []
	if classic:
		for a in list:
			if _in_tab(a, cat, true):
				main.append(_single(a))
		return {"main": main, "more": more}
	var groups: Dictionary = {}
	var entries: Array = []
	for a in list:
		var g: String = str(GROUPS.get(str(a.id), ""))
		# Out of a fight there is no attack to help with: only the check form is left.
		if str(a.id) in ["help", "b_help"] and not in_combat:
			continue
		if g == "":
			if _in_tab(a, cat, false):
				entries.append(_single(a))
			continue
		if not _in_tab(a, cat, false):
			continue
		if not groups.has(g):
			groups[g] = {"id": g, "variants": []}
			entries.append(groups[g])
		groups[g].variants.append(a)
	for e in entries:
		if e.has("a"):
			continue
		_merge(e)
	for e in entries:
		if cat == "all" and _in_more(e):
			more.append(e)
		else:
			main.append(e)
	return {"main": main, "more": more}

## How many switches are on (shown on the Options tab).
static func options_on(actions: Array) -> int:
	return actions.filter(func(a): return is_option(a) and a.get("on", false)).size()

## True when `a` has an Options-tab switch at all.
static func has_options(actions: Array) -> bool:
	return actions.any(func(a): return is_option(a))

## The label for one variant in the ▾ menu or the Help / Shove question.
static func variant_label(e: Dictionary, a: Dictionary) -> String:
	if CHOICE_LABELS.has(str(a.id)):
		return str(CHOICE_LABELS[str(a.id)])
	var base: String = str(GROUP_NAMES.get(str(e.id), a.name))
	match str(a.cost):
		"bonus":
			return "%s: bonus action (%s)" % [base, str(a.name)] if str(a.name) != base else "%s: bonus action" % base
		"haste":
			return "%s: Haste action" % base
	return "%s: action" % base

## Does this button sit in the More fold of the All tab?
static func _in_more(e: Dictionary) -> bool:
	if str(e.a.get("cat", "")) != "basic":
		return false
	var id: String = str(e.id)
	if id in MORE or e.a.get("more", false):
		return true
	return id.begins_with("inv:") and not BAR_ITEMS.any(func(p): return id.begins_with(p))

static func _in_tab(a: Dictionary, cat: String, classic: bool) -> bool:
	var ac: String = str(a.get("cat", ""))
	if ac == "toggle" and (classic or not is_option(a)):
		# The old places: All, Features (and the Options tab, which lists every switch).
		return cat in ["all", "feature", "toggle"]
	if ac == "toggle":
		return cat == "toggle"
	return cat == "all" or cat == ac

static func _single(a: Dictionary) -> Dictionary:
	return {"id": str(a.id), "a": a, "variants": [a], "pick": a if a.get("enabled", true) or str(a.kind) == "toggle" else {}, "choose": false, "split": false}

## Fill in a merged entry: Dash / Disengage / Hide pick the bonus action first; Help and Shove ask.
static func _merge(e: Dictionary) -> void:
	var vs: Array = e.variants
	var g: String = str(e.id)
	if g in ASK_GROUPS:
		var on: Array = vs.filter(func(v): return v.enabled)
		e.choose = on.size() > 1
		e.pick = on[0] if on.size() >= 1 else {}
		e.split = false
	else:
		# Bonus copies first, then the action (or Haste's action). Out of a fight Hide carefully comes before both:
		# a press takes the minute and counts the d20 as a 20, the ▾ still rolls a quick Hide.
		vs.sort_custom(func(x, y): return _rank(x) < _rank(y))
		var on2: Array = vs.filter(func(v): return v.enabled)
		e.pick = on2[0] if not on2.is_empty() else {}
		e.choose = false
		e.split = on2.size() > 1
	var shown: Dictionary = (e.pick if not e.pick.is_empty() else vs[0]).duplicate()
	if vs.size() > 1 or g in ["help", "help_bonus", "build", "siege"]:
		shown.name = str(GROUP_NAMES.get(g, shown.name))
		if g in ASK_GROUPS and e.choose:
			shown.cost = "action" if g in ["help", "siege"] else ("bonus" if g == "help_bonus" else ("free" if g == "build" else "attack"))
		shown.desc = _merged_desc(e)
	if e.pick.is_empty():
		shown.enabled = false
	e.a = shown

static func _rank(a: Dictionary) -> int:
	if str(a.id) == "hide_careful":
		return 0
	return 1 if str(a.cost) == "bonus" else 2

static func _merged_desc(e: Dictionary) -> String:
	var vs: Array = e.variants
	var g: String = str(e.id)
	if g in ASK_GROUPS:
		var parts: PackedStringArray = []
		for v in vs:
			parts.append("%s: %s" % [str(CHOICE_LABELS.get(str(v.id), v.name)), str(v.desc)])
		return "\n".join(parts)
	var base: Array = vs.filter(func(v): return str(v.cost) != "bonus" and str(v.id) != "hide_careful")
	var desc: String = str((base[0] if not base.is_empty() else vs[0]).desc)
	var careful: Array = vs.filter(func(v): return str(v.id) == "hide_careful")
	if not careful.is_empty() and careful[0].enabled:
		return str(careful[0].desc) + "
Press ▾ to roll a quick Hide instead."
	var bonus: Array = vs.filter(func(v): return str(v.cost) == "bonus")
	if not bonus.is_empty():
		desc += "\nUses your bonus action (%s) while it is free, so your action stays for an attack; then your action. Press ▾ to spend your action instead." % str(bonus[0].name)
	return desc
