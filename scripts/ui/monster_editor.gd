class_name MonsterEditor
extends PanelContainer
## DM tool: build or edit a custom monster. Saved under user://monsters and added to the bestiary.
## Starting from an existing monster copies its stats (and keeps its special abilities, which are not editable here).

signal saved(id: String)
signal deleted(id: String)
signal closed

const SIZES := ["tiny", "small", "medium", "large", "huge", "gargantuan"]
const CRS := [0, 0.125, 0.25, 0.5, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30]
const XP := {0: 10, 0.125: 25, 0.25: 50, 0.5: 100, 1: 200, 2: 450, 3: 700, 4: 1100, 5: 1800, 6: 2300, 7: 2900, 8: 3900, 9: 5000, 10: 5900,
	11: 7200, 12: 8400, 13: 10000, 14: 11500, 15: 13000, 16: 15000, 17: 18000, 18: 20000, 19: 22000, 20: 25000, 21: 33000, 22: 41000,
	23: 50000, 24: 62000, 25: 75000, 26: 90000, 27: 105000, 28: 120000, 29: 135000, 30: 155000}

var d: Dictionary = {}          # the monster being edited
var attacks: Array = []         # editable melee/ranged actions
var save_acts: Array = []       # editable save-based abilities (breath, gaze, spores...)
var extras: Array = []          # other actions kept from the template
var multi_count := 1
var multi_orig: Dictionary = {}
var editing_id := ""            # id of an existing custom monster being edited ("" = save as new)
var skills_txt := ""            # the Skills line as typed ("Stealth +6, Perception +4"), parsed on save
var body: VBoxContainer
var attack_box: VBoxContainer
var save_box: VBoxContainer
var trait_box: VBoxContainer
var react_box: VBoxContainer
var legend_box: VBoxContainer
var spell_on := false            # "Casts spells" ticked
var spell_txt := {"at_will": "", "spells": ""}   # spell names as typed, checked on save
var msg: Label

const AREAS := [["", "One creature"], ["cone", "Cone"], ["line", "Line"], ["cube", "Cube"], ["emanation", "Around itself"]]
const RECHARGES := [[0, "No recharge"], [4, "Recharge 4-6"], [5, "Recharge 5-6"], [6, "Recharge 6"]]
const DICE_RX := "^\\d+d\\d+([+-]\\d+)?$"

func _init(template: Dictionary = {}) -> void:
	_load(template)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(760, 640)
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -380
	offset_right = 380
	offset_top = -330
	offset_bottom = 330
	add_theme_stylebox_override("panel", UIKit.sb(Color("#1b1626"), UIKit.GOLD, 2, 8, 12))
	_build()

# ---------------------------------------------------------------- data

func _load(t: Dictionary) -> void:
	d = t.duplicate(true) if not t.is_empty() else {
		"name": "New Monster", "size": "medium", "type": "humanoid", "cr": 1, "ac": 12, "hp": 20, "speed": 30, "fly": 0,
		"scores": {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}, "token_color": "#a33a3a", "icon": "",
		"resist": [], "immune": [], "vulnerable": [], "condition_immune": []}
	if not d.get("traits", null) is Array:
		d.traits = []
	if not d.get("saves", null) is Dictionary:
		d.saves = {}
	if not d.get("skills", null) is Dictionary:
		d.skills = {}
	for k in ["reactions", "legendary_actions"]:
		if not d.get(k, null) is Array:
			d[k] = []
	var sc = d.get("spellcasting", null)
	spell_on = sc is Dictionary and not sc.is_empty()
	if not spell_on:
		d.spellcasting = {"ability": "int", "dc": 13, "attack": 5, "slots": [], "at_will": [], "spells": []}
	spell_txt = {"at_will": spell_names(d.spellcasting.get("at_will", [])), "spells": spell_names(d.spellcasting.get("spells", []))}
	skills_txt = skills_text(d.skills)
	editing_id = str(d.id) if Data.custom_monsters.has(d.get("id", "")) else ""
	attacks = []
	save_acts = []
	extras = []
	multi_count = 1
	multi_orig = {}
	for a in d.get("actions", []):
		var k = a.get("kind", "special")
		if k == "melee" or k == "ranged":
			attacks.append(a.duplicate(true))
		elif k == "save":
			save_acts.append(a.duplicate(true))
		elif k == "multiattack":
			multi_orig = a
			multi_count = maxi(1, a.get("sequence", []).size())
		else:
			extras.append(a)
	if attacks.is_empty() and t.is_empty():
		attacks.append(_new_attack())

func _new_attack() -> Dictionary:
	return {"name": "Strike", "kind": "melee", "to_hit": 4, "reach": 5, "damage": [{"dice": "1d8+2", "type": "slashing"}]}

static func _prof(cr: float) -> int:
	return 2 + maxi(0, (int(ceil(cr)) - 1) / 4)

## XP for a CR. The table's keys are ints for whole CRs, and a float 2.0 doesn't find the key 2.
static func xp_for(cr: float) -> int:
	if cr == floorf(cr):
		return int(XP.get(int(cr), 0))
	return int(XP.get(cr, 0))

static func _list(txt: String) -> Array:
	var out: Array = []
	for p in txt.split(",", false):
		var s = p.strip_edges().to_lower()
		if s != "":
			out.append(s)
	return out

# ---------------------------------------------------------------- ui

## The Monster Manual's alignment wordings: the nine, unaligned and the "any …" kinds (rolled per creature at
## spawn, Rules.monster_alignment). A custom monster's own older text stays in the list too.
const ALIGN_TEXTS := ["lawful good", "neutral good", "chaotic good", "lawful neutral", "neutral", "chaotic neutral",
	"lawful evil", "neutral evil", "chaotic evil", "unaligned", "any alignment", "any good alignment", "any evil alignment",
	"any lawful alignment", "any chaotic alignment", "any non-good alignment", "any non-evil alignment",
	"any non-lawful alignment", "any non-chaotic alignment"]

func _alignment_option() -> OptionButton:
	var cur := str(d.get("alignment", "")).strip_edges().to_lower()
	if cur == "":
		cur = "unaligned" if str(d.get("type", "")) in ["beast", "plant", "ooze"] else "neutral"
		d.alignment = cur
	var items: Array = []
	for t in ALIGN_TEXTS:
		items.append([t, t.capitalize() if not t.begins_with("any") else t.substr(0, 1).to_upper() + t.substr(1)])
	if not cur in ALIGN_TEXTS:
		items.append([cur, cur])
	var o := UIKit.option(items, cur, func(id): d.alignment = id)
	o.name = "AlignmentOption"
	o.tooltip_text = "\"Any …\" alignments are rolled for each creature when it appears."
	return o

func _row(label: String, w: Control) -> HBoxContainer:
	var h = UIKit.hbox()
	var l = UIKit.lbl(label, 14, UIKit.MUTED)
	l.custom_minimum_size = Vector2(110, 0)
	h.add_child(l)
	UIKit.expand(w)
	h.add_child(w)
	return h

func _build() -> void:
	for c in get_children():
		c.queue_free()
	var outer = UIKit.vbox(8)
	add_child(outer)
	outer.add_child(UIKit.header("Custom Monster" + ("  (editing)" if editing_id != "" else ""), 22))
	# Template picker.
	var tl = UIKit.hbox()
	var items: Array = [["", "— blank monster —"]]
	for m in Data.monsters_sorted():
		items.append([m.id, "%s%s (CR %s)" % ["★ " if Data.custom_monsters.has(m.id) else "", m.name, Data.cr_text(m.cr)]])
	var pick = [""]
	tl.add_child(UIKit.lbl("Start from:", 14, UIKit.MUTED))
	tl.add_child(UIKit.expand(UIKit.option(items, d.get("id", ""), func(id): pick[0] = id)))
	tl.add_child(UIKit.btn("Load", func():
		var src: Dictionary = Data.monster(pick[0]).duplicate(true)
		if pick[0] != "" and not Data.custom_monsters.has(pick[0]):
			src.erase("id")   # copying a built-in makes a new custom monster
			src.name = str(src.name) + " (custom)"
		_load(src)
		_build()))
	outer.add_child(tl)
	var sc = ScrollContainer.new()
	UIKit.expand(sc, true, true)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)
	body = UIKit.vbox(8)
	UIKit.expand(body)
	sc.add_child(body)
	# Basics.
	body.add_child(_row("Name", UIKit.line(str(d.name), "Monster name", func(t): d.name = t)))
	var sz = UIKit.option(SIZES.map(func(s): return [s, s.capitalize()]), d.get("size", "medium"), func(v): d.size = v)
	body.add_child(_row("Size", sz))
	body.add_child(_row("Creature type", UIKit.line(str(d.get("type", "")), "beast, undead, fiend…", func(t): d.type = t.strip_edges().to_lower())))
	body.add_child(_row("Challenge", UIKit.option(CRS.map(func(c): return [c, "CR " + Data.cr_text(c)]), float(d.get("cr", 1)), func(v): d.cr = v)))
	var nums = UIKit.hbox(10)
	for f in [["hp", "HP", 1, 3000], ["ac", "AC", 1, 40], ["speed", "Speed", 0, 200], ["fly", "Fly", 0, 200]]:
		var key: String = f[0]
		nums.add_child(UIKit.lbl(f[1], 14, UIKit.MUTED))
		nums.add_child(UIKit.spin(f[2], f[3], int(d.get(key, 0)), func(v): d[key] = int(v)))
	body.add_child(nums)
	var nums2 = UIKit.hbox(10)
	for f in [["swim", "Swim"], ["climb", "Climb"]]:
		var key: String = f[0]
		nums2.add_child(UIKit.lbl(f[1], 14, UIKit.MUTED))
		nums2.add_child(UIKit.spin(0, 200, int(d.get(key, 0)), func(v): d[key] = int(v)))
	body.add_child(nums2)
	body.add_child(_row("Alignment", _alignment_option()))
	body.add_child(_row("Senses", UIKit.line(str(d.get("senses", "")), "darkvision 60 ft., passive Perception 12", func(t): d.senses = t)))
	body.add_child(_row("Languages", UIKit.line(str(d.get("languages", "")), "Common, Goblin", func(t): d.languages = t)))
	# Ability scores.
	var ab = UIKit.hbox(6)
	var scores: Dictionary = d.get("scores", {})
	d.scores = scores
	for a in Data.ABILITIES:
		var key: String = a
		ab.add_child(UIKit.lbl(key.to_upper(), 14, UIKit.MUTED))
		ab.add_child(UIKit.spin(1, 30, int(scores.get(key, 10)), func(v): scores[key] = int(v)))
	body.add_child(ab)
	# Token look.
	var look = UIKit.hbox(8)
	var cp = ColorPickerButton.new()
	cp.custom_minimum_size = Vector2(60, 30)
	cp.color = Color(str(d.get("token_color", "#a33a3a")))
	cp.edit_alpha = false
	cp.color_changed.connect(func(c): d.token_color = "#" + c.to_html(false))
	look.add_child(UIKit.lbl("Token colour", 14, UIKit.MUTED))
	look.add_child(cp)
	look.add_child(UIKit.lbl("Icon", 14, UIKit.MUTED))
	var icons: Array = [["", "(none)"]]
	for k in MonsterIcons.SVG:
		icons.append([k, str(k).capitalize()])
	look.add_child(UIKit.option(icons, str(d.get("icon", "")), func(v): d.icon = v))
	body.add_child(look)
	# Defences.
	for f in [["resist", "Resistances"], ["immune", "Immunities"], ["vulnerable", "Vulnerabilities"], ["condition_immune", "Condition immunities"]]:
		var key: String = f[0]
		body.add_child(_row(f[1], UIKit.line(", ".join(PackedStringArray(d.get(key, []))), "comma separated, e.g. fire, poison", func(t): d[key] = _list(t))))
	# Saving throws and skills.
	_build_prof(UIKit.section(body, "Saving throws and skills", "monster_ed_prof", true))
	# Attacks.
	body.add_child(HSeparator.new())
	body.add_child(UIKit.lbl("Attacks", 16, UIKit.GOLD))
	attack_box = UIKit.vbox(6)
	body.add_child(attack_box)
	_fill_attacks()
	body.add_child(UIKit.btn("＋ Add attack", func():
		attacks.append(_new_attack())
		_fill_attacks()))
	var mh = UIKit.hbox()
	mh.add_child(UIKit.lbl("Attacks per Attack action", 14, UIKit.MUTED))
	mh.add_child(UIKit.spin(1, 8, multi_count, func(v): multi_count = int(v)))
	body.add_child(mh)
	if not extras.is_empty():
		var names: Array = extras.map(func(a): return str(a.get("name", "?")))
		var l = UIKit.lbl("Keeps special abilities from the template: " + ", ".join(PackedStringArray(names)), 13, UIKit.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		body.add_child(l)
	# Save-based abilities (breath, gaze, spores, a frightening roar...).
	var ss := UIKit.section(body, "Save abilities (breath, gaze, spores...)", "monster_ed_saves", true,
		"Abilities that make creatures roll a saving throw: damage, a condition, an area, a recharge")
	save_box = UIKit.vbox(6)
	ss.add_child(save_box)
	_fill_saves()
	ss.add_child(UIKit.btn("＋ Add save ability", func():
		save_acts.append(_new_save())
		_fill_saves()))
	# Free-text traits.
	var ts := UIKit.section(body, "Traits", "monster_ed_traits", true,
		"Descriptive text shown on the monster's card. Traits copied from a bestiary monster keep the tag the game uses.")
	trait_box = UIKit.vbox(6)
	ts.add_child(trait_box)
	_fill_traits()
	ts.add_child(UIKit.btn("＋ Add trait", func():
		d.traits.append({"name": "New trait", "desc": ""})
		_fill_traits()))
	# Spellcasting, reactions, legendary actions.
	_build_spellcasting(UIKit.section(body, "Spellcasting", "monster_ed_spells", false, "Spell slots, at-will spells and the spells it knows"))
	var rs := UIKit.section(body, "Reactions", "monster_ed_reactions", false, "Parry (+AC against a melee hit), striking back when hit, or text for you to run")
	react_box = UIKit.vbox(6)
	rs.add_child(react_box)
	_fill_reactions()
	rs.add_child(UIKit.btn("＋ Add reaction", func():
		d.reactions.append({"name": "Parry", "kind": "parry", "ac": 2})
		_fill_reactions()))
	var ls := UIKit.section(body, "Legendary actions", "monster_ed_legendary", false, "Taken at the end of other creatures' turns; the points come back at the start of its turn")
	var lc := UIKit.hbox(8)
	lc.add_child(UIKit.lbl("Legendary actions per round", 13, UIKit.MUTED))
	lc.add_child(UIKit.spin(1, 5, int(d.get("legendary_count", 3)), func(v): d.legendary_count = int(v)))
	ls.add_child(lc)
	legend_box = UIKit.vbox(6)
	ls.add_child(legend_box)
	_fill_legendary()
	ls.add_child(UIKit.btn("＋ Add legendary action", func():
		d.legendary_actions.append({"name": "Attack", "kind": "use", "cost": 1, "action": attacks[0].name if not attacks.is_empty() else ""})
		_fill_legendary()))
	# Footer.
	msg = UIKit.lbl("", 14, UIKit.BAD)
	outer.add_child(msg)
	var fh = UIKit.hbox(8)
	fh.add_child(UIKit.btn("Save to bestiary", _save))
	if editing_id != "":
		fh.add_child(UIKit.btn("Delete", func():
			CharacterStore.delete_custom_monster(editing_id)
			deleted.emit(editing_id)
			closed.emit()
			queue_free()))
	fh.add_child(UIKit.btn("Cancel", func():
		closed.emit()
		queue_free()))
	outer.add_child(fh)

func _fill_attacks() -> void:
	UIKit.clear(attack_box)
	for i in attacks.size():
		var a: Dictionary = attacks[i]
		if not a.has("damage") or a.damage.is_empty():
			a.damage = [{"dice": "1d6", "type": "bludgeoning"}]
		var dmg: Dictionary = a.damage[0]
		var p = UIKit.panel(null, Color("#241d31"))
		var v = UIKit.vbox(4)
		p.add_child(v)
		var r1 = UIKit.hbox()
		r1.add_child(UIKit.expand(UIKit.line(str(a.name), "Attack name", func(t): a.name = t)))
		r1.add_child(UIKit.option([["melee", "Melee"], ["ranged", "Ranged"]], a.get("kind", "melee"), func(k):
			a.kind = k
			if k == "ranged" and not a.has("range"):
				a.range = 60
				a.long_range = 240
			_fill_attacks()))
		r1.add_child(UIKit.btn("✕", func():
			attacks.remove_at(i)
			_fill_attacks()))
		v.add_child(r1)
		var r2 = UIKit.hbox(8)
		r2.add_child(UIKit.lbl("To hit +", 13, UIKit.MUTED))
		r2.add_child(UIKit.spin(-5, 30, int(a.get("to_hit", 0)), func(x): a.to_hit = int(x)))
		if a.get("kind", "melee") == "melee":
			r2.add_child(UIKit.lbl("Reach", 13, UIKit.MUTED))
			r2.add_child(UIKit.spin(5, 30, int(a.get("reach", 5)), func(x): a.reach = int(x), 5))
		else:
			r2.add_child(UIKit.lbl("Range", 13, UIKit.MUTED))
			r2.add_child(UIKit.spin(5, 600, int(a.get("range", 60)), func(x): a.range = int(x), 5))
			r2.add_child(UIKit.lbl("Long", 13, UIKit.MUTED))
			r2.add_child(UIKit.spin(5, 1200, int(a.get("long_range", 240)), func(x): a.long_range = int(x), 5))
		v.add_child(r2)
		var r3 = UIKit.hbox(8)
		r3.add_child(UIKit.lbl("Damage", 13, UIKit.MUTED))
		var dl = UIKit.line(str(dmg.get("dice", "1d6")), "e.g. 2d6+3", func(t): dmg.dice = t.strip_edges())
		dl.custom_minimum_size = Vector2(110, 0)
		r3.add_child(dl)
		r3.add_child(UIKit.expand(UIKit.option(Data.DAMAGE_TYPES.map(func(t): return [t, t.capitalize()]), dmg.get("type", "slashing"), func(t): dmg.type = t)))
		v.add_child(r3)
		# What a hit does besides its damage: a condition (maybe after a saving throw) and extra damage.
		var oh: Dictionary = a.get("on_hit", {})
		var r4 = UIKit.hbox(8)
		r4.add_child(UIKit.lbl("On hit", 13, UIKit.MUTED))
		r4.add_child(UIKit.option(_condition_items(), str(oh.get("condition", "")), func(c): _oh(a).condition = c))
		r4.add_child(UIKit.lbl("save", 13, UIKit.MUTED))
		r4.add_child(UIKit.option(_save_items(), str(oh.get("save", "")), func(s): _oh(a).save = s))
		r4.add_child(UIKit.lbl("DC", 13, UIKit.MUTED))
		r4.add_child(UIKit.spin(1, 30, int(oh.get("dc", 10)), func(x): _oh(a).dc = int(x)))
		r4.add_child(UIKit.lbl("rounds", 13, UIKit.MUTED))
		r4.add_child(UIKit.spin(0, 600, int(oh.get("duration_rounds", 0)), func(x): _oh(a).duration_rounds = int(x)))
		r4.add_child(UIKit.check("Save ends", bool(oh.get("save_ends", false)), func(on): _oh(a).save_ends = on))
		v.add_child(r4)
		var r5 = UIKit.hbox(8)
		var first: Dictionary = oh.get("damage", [{}])[0] if not oh.get("damage", []).is_empty() else {}
		var ex_type := [str(first.get("type", "poison"))]
		var ex_dice := [str(first.get("dice", ""))]
		r5.add_child(UIKit.lbl("Plus damage", 13, UIKit.MUTED))
		var xl = UIKit.line(ex_dice[0], "e.g. 2d6 (blank = none)", func(t):
			ex_dice[0] = t.strip_edges()
			_apply_damage(_oh(a), ex_dice[0], ex_type[0]))
		xl.custom_minimum_size = Vector2(110, 0)
		r5.add_child(xl)
		r5.add_child(UIKit.expand(UIKit.option(Data.DAMAGE_TYPES.map(func(t): return [t, t.capitalize()]), ex_type[0], func(t):
			ex_type[0] = t
			_apply_damage(_oh(a), ex_dice[0], ex_type[0]))))
		r5.add_child(UIKit.check("Half on a save", bool(oh.get("half_on_save", false)), func(on): _oh(a).half_on_save = on))
		v.add_child(r5)
		attack_box.add_child(p)

# ---------------------------------------------------------------- saves, skills, traits, save abilities

static func _condition_items() -> Array:
	var out: Array = [["", "no condition"]]
	for c in Data.CONDITIONS:
		out.append([c, str(c).capitalize()])
	return out

static func _save_items() -> Array:
	var out: Array = [["", "none"]]
	for k in Data.ABILITIES:
		out.append([k, str(k).to_upper()])
	return out

## The on_hit record of attack `a`, made on first use. save_acts/attacks are tidied up by _clean_on_hit when saving.
func _oh(a: Dictionary) -> Dictionary:
	if not a.get("on_hit", null) is Dictionary:
		a.on_hit = {}
	return a.on_hit

## Sets, replaces or removes the first damage part of `holder` (an action or its on_hit), keeping any later parts.
static func _apply_damage(holder: Dictionary, dice: String, typ: String) -> void:
	var arr: Array = holder.get("damage", [])
	holder.damage = arr
	if dice == "":
		if not arr.is_empty():
			arr.remove_at(0)
	elif arr.is_empty():
		arr.append({"dice": dice, "type": typ})
	else:
		arr[0].dice = dice
		arr[0].type = typ

static func skills_text(sk: Dictionary) -> String:
	var out: PackedStringArray = []
	for k in sk:
		out.append("%s %+d" % [str(k).replace("_", " ").capitalize(), int(sk[k])])
	return ", ".join(out)

## "Stealth +6, Sleight of Hand +4" -> {"ok": true, "skills": {"stealth": 6, "sleight_of_hand": 4}} or {"ok": false, "error"}.
static func parse_skills(txt: String) -> Dictionary:
	var out := {}
	for part in txt.split(",", false):
		var p := part.strip_edges()
		if p == "":
			continue
		var words := p.split(" ", false)
		if words.size() < 2:
			return {"ok": false, "error": "Skills look like \"Stealth +6, Perception +4\" (\"%s\" has no bonus)." % p}
		var bonus := str(words[words.size() - 1])
		words.remove_at(words.size() - 1)
		var key := " ".join(words).to_lower().replace(" ", "_")
		if not Data.SKILLS.has(key):
			return {"ok": false, "error": "\"%s\" isn't a skill." % " ".join(words)}
		if not bonus.is_valid_int():
			return {"ok": false, "error": "The bonus for %s must be a number, like +4." % " ".join(words)}
		out[key] = int(bonus)
	return {"ok": true, "skills": out}

func _save_bonus(key: String) -> int:
	return Rules.mod(int(d.get("scores", {}).get(key, 10))) + _prof(float(d.get("cr", 1)))

func _build_prof(sec: VBoxContainer) -> void:
	var saves: Dictionary = d.saves
	var orig: Dictionary = saves.duplicate()
	var h = UIKit.hbox(8)
	var l = UIKit.lbl("Proficient saves", 14, UIKit.MUTED)
	l.custom_minimum_size = Vector2(110, 0)
	h.add_child(l)
	for a in Data.ABILITIES:
		var key: String = a
		var cb := UIKit.check("", saves.has(key))
		cb.text = "%s %+d" % [key.to_upper(), int(saves.get(key, _save_bonus(key)))]
		cb.tooltip_text = "Tick to add proficiency (ability modifier + the CR's proficiency bonus)"
		cb.toggled.connect(func(on):
			if on:
				saves[key] = int(orig.get(key, _save_bonus(key)))
			else:
				saves.erase(key)
			cb.text = "%s %+d" % [key.to_upper(), int(saves.get(key, _save_bonus(key)))])
		h.add_child(cb)
	sec.add_child(h)
	sec.add_child(_row("Skills", UIKit.line(skills_txt, "e.g. Stealth +6, Perception +4", func(t): skills_txt = t)))

func _fill_traits() -> void:
	UIKit.clear(trait_box)
	var traits: Array = d.traits
	for i in traits.size():
		var t: Dictionary = traits[i]
		var p = UIKit.panel(null, Color("#241d31"))
		var v = UIKit.vbox(4)
		p.add_child(v)
		var r1 = UIKit.hbox()
		r1.add_child(UIKit.expand(UIKit.line(str(t.get("name", "")), "Trait name", func(x): t.name = x)))
		r1.add_child(UIKit.btn("✕", func():
			traits.remove_at(i)
			_fill_traits()))
		v.add_child(r1)
		var te := TextEdit.new()
		te.text = str(t.get("desc", ""))
		te.placeholder_text = "What it does…"
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.scroll_fit_content_height = true
		te.custom_minimum_size = Vector2(0, 56)
		te.text_changed.connect(func(): t.desc = te.text)
		v.add_child(te)
		trait_box.add_child(p)

## "Fire Bolt, Mage Hand" for a list of spell ids.
static func spell_names(ids: Array) -> String:
	return ", ".join(PackedStringArray(ids.map(func(s): return str(Data.spell(str(s)).get("name", s)))))

## Spell ids for typed names; {"ids": [...], "bad": [names not found]}.
static func parse_spells(txt: String) -> Dictionary:
	var ids: Array = []
	var bad: Array = []
	for part in txt.split(",", false):
		var nm := part.strip_edges()
		if nm == "":
			continue
		var got := ItemPicker.named_spells(nm)
		if got.is_empty():
			bad.append(nm)
		elif not got[0] in ids:
			ids.append(got[0])
	return {"ids": ids, "bad": bad}

func _build_spellcasting(sec: VBoxContainer) -> void:
	var sc: Dictionary = d.spellcasting
	sec.add_child(UIKit.check("Casts spells", spell_on, func(on): spell_on = on))
	var r1 := UIKit.hbox(8)
	r1.add_child(UIKit.lbl("Ability", 13, UIKit.MUTED))
	r1.add_child(UIKit.option([["int", "INT"], ["wis", "WIS"], ["cha", "CHA"]], str(sc.get("ability", "int")), func(v): sc.ability = v))
	r1.add_child(UIKit.lbl("Save DC", 13, UIKit.MUTED))
	r1.add_child(UIKit.spin(5, 30, int(sc.get("dc", 13)), func(v): sc.dc = int(v)))
	r1.add_child(UIKit.lbl("Spell attack +", 13, UIKit.MUTED))
	r1.add_child(UIKit.spin(0, 20, int(sc.get("attack", 5)), func(v): sc.attack = int(v)))
	sec.add_child(r1)
	var r2 := UIKit.hbox(4)
	r2.add_child(UIKit.lbl("Slots by level", 13, UIKit.MUTED))
	var slots: Array = sc.get("slots", []).duplicate()
	while slots.size() < 9:
		slots.append(0)
	sc.slots = slots
	for i in 9:
		var idx := i
		var sp := UIKit.spin(0, 4, int(slots[i]), func(v): sc.slots[idx] = int(v))
		sp.tooltip_text = "Level %d slots" % (i + 1)
		r2.add_child(sp)
	sec.add_child(r2)
	sec.add_child(_row("At will", UIKit.line(str(spell_txt.at_will), "e.g. Fire Bolt, Mage Hand (cast without a slot)", func(t): spell_txt.at_will = t)))
	sec.add_child(_row("Spells", UIKit.line(str(spell_txt.spells), "e.g. Shield, Magic Missile, Fireball", func(t): spell_txt.spells = t)))
	var note := UIKit.lbl("With no slots, each listed spell can be cast once a day.", 12, UIKit.MUTED)
	sec.add_child(note)

func _fill_reactions() -> void:
	UIKit.clear(react_box)
	var list: Array = d.reactions
	for i in list.size():
		var r: Dictionary = list[i]
		var p = UIKit.panel(null, Color("#241d31"))
		var v = UIKit.vbox(4)
		p.add_child(v)
		var r1 = UIKit.hbox()
		r1.add_child(UIKit.expand(UIKit.line(str(r.get("name", "")), "Reaction name", func(x): r.name = x)))
		r1.add_child(UIKit.option([["parry", "Parry (+AC)"], ["retaliate", "Strike back"], ["special", "Text only"]], str(r.get("kind", "special")), func(k):
			r.kind = k
			_fill_reactions()))
		r1.add_child(UIKit.btn("✕", func():
			list.remove_at(i)
			_fill_reactions()))
		v.add_child(r1)
		match str(r.get("kind", "special")):
			"parry":
				var h := UIKit.hbox(8)
				h.add_child(UIKit.lbl("Adds to AC against one melee hit", 13, UIKit.MUTED))
				h.add_child(UIKit.spin(1, 10, int(r.get("ac", 2)), func(x): r.ac = int(x)))
				v.add_child(h)
			"retaliate":
				var names: Array = attacks.filter(func(a): return a.kind == "melee").map(func(a): return [str(a.name), str(a.name)])
				if names.is_empty():
					v.add_child(UIKit.lbl("Add a melee attack first.", 13, UIKit.BAD))
				else:
					if str(r.get("action", "")) == "":
						r.action = names[0][0]
					v.add_child(_row("When hit in melee", UIKit.option(names, str(r.action), func(x): r.action = x)))
			_:
				v.add_child(UIKit.line(str(r.get("desc", "")), "What it does (you run it)", func(x): r.desc = x))
		react_box.add_child(p)

func _fill_legendary() -> void:
	UIKit.clear(legend_box)
	var list: Array = d.legendary_actions
	var names: Array = attacks.map(func(a): return [str(a.name), str(a.name)]) + save_acts.map(func(a): return [str(a.name), str(a.name)])
	for i in list.size():
		var la: Dictionary = list[i]
		var p = UIKit.panel(null, Color("#241d31"))
		var v = UIKit.vbox(4)
		p.add_child(v)
		var r1 = UIKit.hbox()
		r1.add_child(UIKit.expand(UIKit.line(str(la.get("name", "")), "Legendary action name", func(x): la.name = x)))
		r1.add_child(UIKit.lbl("Costs", 13, UIKit.MUTED))
		r1.add_child(UIKit.spin(1, 3, int(la.get("cost", 1)), func(x): la.cost = int(x)))
		r1.add_child(UIKit.btn("✕", func():
			list.remove_at(i)
			_fill_legendary()))
		v.add_child(r1)
		var r2 = UIKit.hbox(8)
		r2.add_child(UIKit.option([["use", "Uses an attack / ability"], ["move", "Moves half its speed"], ["special", "Text only"]], str(la.get("kind", "use")), func(k):
			la.kind = k
			_fill_legendary()))
		if str(la.get("kind", "use")) == "use":
			if names.is_empty():
				r2.add_child(UIKit.lbl("Add an attack first.", 13, UIKit.BAD))
			else:
				if str(la.get("action", "")) == "" or not names.any(func(n): return n[0] == str(la.action)):
					la.action = names[0][0]
				r2.add_child(UIKit.expand(UIKit.option(names, str(la.action), func(x): la.action = x)))
		v.add_child(r2)
		if str(la.get("kind", "use")) == "special":
			v.add_child(UIKit.line(str(la.get("desc", "")), "What it does (you run it)", func(x): la.desc = x))
		legend_box.add_child(p)

func _new_save() -> Dictionary:
	return {"name": "Breath", "kind": "save", "save": "dex", "dc": 12, "area": {"shape": "cone", "size": 15},
		"damage": [{"dice": "4d6", "type": "fire"}], "half_on_save": true}

func _fill_saves() -> void:
	UIKit.clear(save_box)
	for i in save_acts.size():
		var a: Dictionary = save_acts[i]
		var p = UIKit.panel(null, Color("#241d31"))
		var v = UIKit.vbox(4)
		p.add_child(v)
		var r1 = UIKit.hbox()
		r1.add_child(UIKit.expand(UIKit.line(str(a.name), "Ability name", func(t): a.name = t)))
		r1.add_child(UIKit.btn("✕", func():
			save_acts.remove_at(i)
			_fill_saves()))
		v.add_child(r1)
		var r2 = UIKit.hbox(8)
		r2.add_child(UIKit.lbl("Save", 13, UIKit.MUTED))
		r2.add_child(UIKit.option(_save_items().slice(1), str(a.get("save", "dex")), func(s): a.save = s))
		r2.add_child(UIKit.lbl("DC", 13, UIKit.MUTED))
		r2.add_child(UIKit.spin(1, 30, int(a.get("dc", 12)), func(x): a.dc = int(x)))
		r2.add_child(UIKit.expand(UIKit.option(RECHARGES, int(a.get("recharge", 0)), func(r):
			if int(r) == 0:
				a.erase("recharge")
			else:
				a.recharge = int(r))))
		v.add_child(r2)
		var first: Dictionary = a.get("damage", [{}])[0] if not a.get("damage", []).is_empty() else {}
		var dtype := [str(first.get("type", "fire"))]
		var ddice := [str(first.get("dice", ""))]
		var r3 = UIKit.hbox(8)
		r3.add_child(UIKit.lbl("Damage", 13, UIKit.MUTED))
		var dl = UIKit.line(ddice[0], "e.g. 6d6 (blank = none)", func(t):
			ddice[0] = t.strip_edges()
			_apply_damage(a, ddice[0], dtype[0]))
		dl.custom_minimum_size = Vector2(110, 0)
		r3.add_child(dl)
		r3.add_child(UIKit.expand(UIKit.option(Data.DAMAGE_TYPES.map(func(t): return [t, t.capitalize()]), dtype[0], func(t):
			dtype[0] = t
			_apply_damage(a, ddice[0], dtype[0]))))
		r3.add_child(UIKit.check("Half on a save", bool(a.get("half_on_save", false)), func(on): a.half_on_save = on))
		v.add_child(r3)
		var r4 = UIKit.hbox(8)
		var area: Dictionary = a.get("area", {}) if a.get("area", null) is Dictionary else {}
		r4.add_child(UIKit.lbl("Area", 13, UIKit.MUTED))
		r4.add_child(UIKit.option(AREAS, str(area.get("shape", "")), func(sh):
			if sh == "":
				a.erase("area")
			else:
				a.area = {"shape": sh, "size": int(area.get("size", 15 if sh != "emanation" else 30))}
			_fill_saves()))
		if area.is_empty():
			r4.add_child(UIKit.lbl("Range", 13, UIKit.MUTED))
			r4.add_child(UIKit.spin(5, 600, int(a.get("range", 30)), func(x): a.range = int(x), 5))
		else:
			r4.add_child(UIKit.lbl("Size (ft)", 13, UIKit.MUTED))
			r4.add_child(UIKit.spin(5, 300, int(area.get("size", 15)), func(x): a.area.size = int(x), 5))
		v.add_child(r4)
		var r5 = UIKit.hbox(8)
		r5.add_child(UIKit.lbl("Condition", 13, UIKit.MUTED))
		r5.add_child(UIKit.option(_condition_items(), str(a.get("condition", "")), func(c): a.condition = c))
		r5.add_child(UIKit.lbl("rounds", 13, UIKit.MUTED))
		r5.add_child(UIKit.spin(0, 600, int(a.get("duration_rounds", 0)), func(x): a.duration_rounds = int(x)))
		r5.add_child(UIKit.check("Save ends", bool(a.get("save_ends", false)), func(on): a.save_ends = on))
		v.add_child(r5)
		save_box.add_child(p)

## Removes unused keys from an attack's on_hit; returns an error message or "".
static func _clean_on_hit(a: Dictionary) -> String:
	if not a.get("on_hit", null) is Dictionary:
		a.erase("on_hit")
		return ""
	var oh: Dictionary = a.on_hit
	if str(oh.get("condition", "")) == "":
		oh.erase("condition")
		oh.erase("duration_rounds")
		oh.erase("save_ends")
	if int(oh.get("duration_rounds", 0)) <= 0:
		oh.erase("duration_rounds")
	if not bool(oh.get("save_ends", false)):
		oh.erase("save_ends")
	if str(oh.get("save", "")) == "":
		oh.erase("save")
		oh.erase("dc")
		oh.erase("half_on_save")
	if not bool(oh.get("half_on_save", false)):
		oh.erase("half_on_save")
	var rx = RegEx.create_from_string(DICE_RX)
	for part in oh.get("damage", []):
		part.dice = str(part.dice).replace(" ", "")
		if rx.search(part.dice) == null:
			return "The extra damage on \"%s\" must look like 2d6 or 1d6+2." % a.name
	if oh.get("damage", []).is_empty():
		oh.erase("damage")
		oh.erase("half_on_save")
	if oh.is_empty():
		a.erase("on_hit")
	return ""

func _error(t: String) -> void:
	msg.text = t

func _save() -> void:
	var nm := str(d.get("name", "")).strip_edges()
	if nm == "":
		_error("Give the monster a name.")
		return
	if attacks.is_empty() and save_acts.is_empty() and extras.is_empty():
		_error("Add at least one attack.")
		return
	var rx = RegEx.create_from_string(DICE_RX)
	var names := {}
	for a in attacks:
		a.damage[0].dice = str(a.damage[0].dice).replace(" ", "")
		if rx.search(a.damage[0].dice) == null:
			_error("Damage for \"%s\" must look like 2d6+3." % a.name)
			return
		if str(a.name).strip_edges() == "" or names.has(a.name):
			_error("Every attack needs a unique name.")
			return
		names[a.name] = true
		var oh_err := _clean_on_hit(a)
		if oh_err != "":
			_error(oh_err)
			return
	for a in save_acts:
		if str(a.name).strip_edges() == "" or names.has(a.name):
			_error("Every attack and save ability needs a unique name.")
			return
		names[a.name] = true
		for part in a.get("damage", []):
			part.dice = str(part.dice).replace(" ", "")
			if rx.search(part.dice) == null:
				_error("Damage for \"%s\" must look like 6d6 or 2d8+3." % a.name)
				return
		if a.get("damage", []).is_empty() and str(a.get("condition", "")) == "":
			_error("\"%s\" needs damage or a condition." % a.name)
			return
		if not a.get("damage", []).is_empty() and not bool(a.get("half_on_save", false)):
			a.erase("half_on_save")
		if str(a.get("condition", "")) == "":
			a.erase("condition")
			a.erase("duration_rounds")
			a.erase("save_ends")
		else:
			if int(a.get("duration_rounds", 0)) <= 0:
				a.erase("duration_rounds")
			if not bool(a.get("save_ends", false)):
				a.erase("save_ends")
		if a.get("damage", []).is_empty():
			a.erase("damage")
			a.erase("half_on_save")
		if not a.get("area", null) is Dictionary:
			a.erase("area")
	var skill_res := parse_skills(skills_txt)
	if not bool(skill_res.ok):
		_error(str(skill_res.error))
		return
	for t in d.traits:
		if str(t.get("name", "")).strip_edges() == "":
			_error("Every trait needs a name.")
			return
	var cr := float(d.get("cr", 1))
	var m: Dictionary = d.duplicate(true)
	m.name = nm
	m.id = editing_id if editing_id != "" else "custom_%s_%s" % [nm.to_lower().validate_filename().replace(" ", "_"), CharacterStore.new_id().substr(0, 6)]
	m.cr = cr
	m.xp = xp_for(cr)
	m.prof = _prof(cr)
	m.hit_dice = m.get("hit_dice", "")
	for k in ["alignment", "senses", "languages", "ac_note"]:
		m[k] = m.get(k, "")
	if str(m.senses) == "":
		m.senses = "passive Perception %d" % (10 + Rules.mod(int(m.scores.get("wis", 10))))
	m.saves = d.saves.duplicate(true)
	m.skills = skill_res.skills
	for k in ["swim", "climb"]:
		m[k] = int(m.get(k, 0))
	for k in ["traits", "bonus_actions", "reactions", "legendary_actions"]:
		m[k] = m.get(k, [])
	# Spellcasting: slots trimmed after the highest level used; names checked.
	if spell_on:
		var aw := parse_spells(str(spell_txt.at_will))
		var kn := parse_spells(str(spell_txt.spells))
		if not aw.bad.is_empty() or not kn.bad.is_empty():
			_error("Unknown spell: %s." % ", ".join(PackedStringArray(aw.bad + kn.bad)))
			return
		if aw.ids.is_empty() and kn.ids.is_empty():
			_error("A spellcaster needs at least one spell (or untick Casts spells).")
			return
		var sl: Array = m.spellcasting.get("slots", []).duplicate()
		while not sl.is_empty() and int(sl[-1]) <= 0:
			sl.pop_back()
		m.spellcasting = {"ability": str(m.spellcasting.get("ability", "int")), "dc": int(m.spellcasting.get("dc", 13)), "attack": int(m.spellcasting.get("attack", 5)),
			"slots": sl, "at_will": aw.ids, "spells": kn.ids}
	else:
		m.erase("spellcasting")
	for r in m.reactions:
		if str(r.get("name", "")).strip_edges() == "":
			_error("Every reaction needs a name.")
			return
		if str(r.get("kind", "")) != "parry":
			r.erase("ac")
		if str(r.get("kind", "")) != "retaliate":
			r.erase("action")
		if str(r.get("kind", "")) == "parry" and str(r.get("desc", "")) == "":
			r.desc = "Adds %d to AC against one melee attack that would hit, if it can see the attacker and holds a melee weapon." % int(r.get("ac", 2))
	for la in m.legendary_actions:
		if str(la.get("name", "")).strip_edges() == "":
			_error("Every legendary action needs a name.")
			return
		if str(la.get("kind", "use")) == "use" and not names.has(str(la.get("action", ""))):
			_error("Legendary action \"%s\" uses an attack that isn't there." % str(la.name))
			return
		la.cost = clampi(int(la.get("cost", 1)), 1, 3)
	if m.legendary_actions.is_empty():
		m.erase("legendary_count")
	else:
		m.legendary_count = clampi(int(m.get("legendary_count", 3)), 1, 5)
	var acts: Array = []
	if multi_count > 1 and not attacks.is_empty():
		if not multi_orig.is_empty() and multi_orig.get("sequence", []).size() == multi_count and _seq_valid(multi_orig, names):
			acts.append(multi_orig)
		else:
			var seq: Array = []
			for i in multi_count:
				seq.append(attacks[i % attacks.size()].name)
			acts.append({"name": "Multiattack", "kind": "multiattack", "sequence": seq, "desc": "Makes %d attacks." % multi_count})
	acts.append_array(attacks)
	acts.append_array(save_acts)
	acts.append_array(extras)
	m.actions = acts
	CharacterStore.save_custom_monster(m)
	saved.emit(m.id)
	closed.emit()
	queue_free()

static func _seq_valid(multi: Dictionary, names: Dictionary) -> bool:
	for n in multi.get("sequence", []):
		if not names.has(n):
			return false
	return true
