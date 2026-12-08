extends RefCounted
## Armory chat 14 (part one): cursed items and sentient items (DMG chapter 7).
##   Curses: an attuned cursed item can't be taken off, dropped, handed over, sold or packed away until Remove Curse
##   breaks the attunement (Inventory.break_curses); the curse shows itself the moment the item is attuned. Each
##   cursed item's own drawback: the Berserker Axe (disadvantage with other weapons, a DC 15 Wisdom save or go
##   berserk when a hostile creature hurts you), Demon Armor (clawed gauntlets; disadvantage against demons),
##   Armor of Vulnerability, the Shield of Missile Attraction (ranged attacks at anyone within 10 feet come to you),
##   the Bag of Devouring (pulls in those who reach inside, eats what it holds). The DMG's "curse a random item"
##   option: a DM switch (state.random_curses, off by default) makes 1 in 20 found items that need attunement
##   secretly cursed with one drawback (RANDOM_CURSES); the DM can also curse any item by hand.
##   Sentient items: Intelligence, Wisdom, Charisma, alignment, a way of speaking, senses and a special purpose,
##   rolled on the DMG tables (roll_sentient) or set by the item (the Sword of Kas, the Wand of Orcus). Conflict
##   (DMG p.216): when the wielder's alignment opposes the item's (checked at each long rest) or the wielder lets
##   the item's foes be in a fight (checked at the end of the wielder's turn), the item makes a Charisma check
##   against the wielder's. If it wins it makes a demand, then tries to take control: a Charisma save, DC 12 + its
##   Charisma modifier, or the wielder is charmed by the item for 1d12 hours (repeating the save when hurt) and
##   fights the item's foes. A wielder who resists leaves the item sulking: its powers are dark until the next dawn.
## Preloaded as Inventory.CS and EngineBase.CS (no class_name).

const HOUR := 600
const DAY := 14400
const RANDOM_CURSE_CHANCE := 0.05
const BERSERK_DC := 15
const BAG_ESCAPE_DC := 15
const BAG_PULL_DC := 20

## The DM's "curse a random item" switch (state.random_curses), mirrored here like Inventory.firearms_on.
static var random_curses_on := false

## Random curses: kind -> label (a few DMG-style drawbacks that ride on what magic items already change).
const RANDOM_CURSES := {
	"doom": "−2 to every saving throw",
	"dull": "−2 to ability checks and passive scores",
	"sickly": "hit point maximum −1 per level",
	"exposed": "−1 to Armor Class",
	"frail": "vulnerability to %s damage",
}
const FRAIL_TYPES := ["fire", "cold", "lightning", "necrotic", "radiant", "psychic", "acid", "thunder"]

## Things a Bag of Devouring eats (animal or vegetable matter).
const ORGANIC := ["rations", "ration", "food", "herb", "meat", "bread", "cheese", "wine", "ale", "fruit", "hide", "fur", "feather", "bone", "leather", "rope", "torch", "wood", "seed", "flower", "milk", "egg", "berry", "mushroom"]

## Sentient items (DMG p.214-216).
const ALIGN_ROLL := [[15, "lg"], [35, "ng"], [50, "cg"], [63, "ln"], [73, "nn"], [85, "cn"], [89, "le"], [96, "ne"], [100, "ce"]]
const COMM_ROLL := [[60, "empathy"], [90, "speech"], [100, "telepathy"]]
const SENSES := {"hear30": "hearing and normal vision out to 30 feet", "hear60": "hearing and normal vision out to 60 feet",
	"hear120": "hearing and normal vision out to 120 feet", "dark120": "hearing and darkvision out to 120 feet"}
const SENSE_ROLL := ["hear30", "hear60", "hear120", "dark120"]
const PURPOSES := {
	"aligned": "Aligned: it seeks to defeat or destroy those of a diametrically opposed alignment.",
	"bane": "Bane: it opposes creatures of one kind (%s) and seeks to defeat them.",
	"protector": "Protector: it seeks to defend a people or a place, and its wielder with it.",
	"crusader": "Crusader: it seeks to defeat or destroy the servants of a hostile god.",
	"templar": "Templar: it seeks to defend the servants and interests of a god.",
	"destroyer": "Destroyer: it craves destruction and goads its wielder into fight after fight.",
	"glory": "Glory seeker: it seeks renown as the greatest magic item in the world.",
	"lore": "Lore seeker: it craves knowledge, or is set on solving a mystery or learning a secret.",
	"destiny": "Destiny seeker: it is convinced that it and its wielder have a great part to play in the future.",
	"creator": "Creator seeker: it seeks its creator and wants to know why it was made.",
	"vecna": "Its purpose is to destroy Vecna, and everything of his.",
}
const PURPOSE_ROLL := ["aligned", "bane", "protector", "crusader", "templar", "destroyer", "glory", "lore", "destiny", "creator"]
const BANES := ["aberration", "beast", "celestial", "construct", "dragon", "elemental", "fey", "fiend", "giant", "monstrosity", "ooze", "plant", "undead"]
const DEMANDS := [
	"insists on being carried at all times, never set down or handed over",
	"demands that its wielder get rid of anything it finds repugnant",
	"demands that its wielder pursue its goals above all others",
	"demands to be given to someone it likes better",
]

# ================================================================ small helpers

static func _clock(eng) -> int:
	return int(eng.s.get("clock", 0))

static func _combat(eng) -> bool:
	return bool(eng.s.get("in_combat", false))

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _pick_row(table: Array, r: int) -> String:
	for row in table:
		if r <= int(row[0]):
			return str(row[1])
	return str(table[table.size() - 1][1])

static func _d(n: int, rng: RandomNumberGenerator = null) -> int:
	return rng.randi_range(1, n) if rng != null else Dice.d(n)

static func _cap(t: String) -> String:
	return t.substr(0, 1).to_upper() + t.substr(1) if t != "" else t

static func _fx_of(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

## The worn or held, attuned entries of `c` whose data id is `id`.
static func _held(c: Dictionary, id: String) -> Dictionary:
	for e in Inventory.list(c):
		if str(e.get("id", "")) == id and e.get("att", false) and str(e.get("in", "")) == "" and (e.get("eq", false) or not Inventory.equippable(e)):
			return e
	return {}

## Whether creature `t` is a demon (a fiend that isn't a devil, yugoloth or hag; or one its data names a demon).
static func is_demon(t: Dictionary) -> bool:
	var ty := str(t.get("type", "")).to_lower()
	var m: Dictionary = Data.monster(str(t.get("monster_id", t.get("mid", ""))))
	var sub := str(m.get("subtype", t.get("subtype", ""))).to_lower()
	if not ty.begins_with("fiend") and str(m.get("type", "")) != "fiend":
		return false
	if "demon" in sub or "demon" in ty:
		return true
	if "devil" in sub or "devil" in ty or "yugoloth" in sub:
		return false
	return str(m.get("id", "")) in ["dretch", "quasit", "vrock", "hezrou", "glabrezu", "nalfeshnee", "marilith", "balor", "barlgura", "chasme", "shadow_demon", "manes"]

# ================================================================ curses

## Whether item entry `e` is cursed (its data, or this one entry by a random or DM curse).
static func cursed(e: Dictionary) -> bool:
	return bool(Inventory.def(e).get("cursed", false)) or bool(e.get("cursed", false))

## Why `e` can't be let go of ("" when it can): an attuned cursed item, or a grafted artifact.
static func lock_reason(e: Dictionary) -> String:
	if not e.get("att", false):
		return ""
	var art = Inventory.def(e).get("art", null)
	if art is Dictionary and str(art.get("graft", "")) != "":
		return "The %s is grafted to you in place of your %s: it can't be removed while you live." % [Inventory.display_name(e), str(art.graft)]
	if cursed(e):
		return "The %s is cursed: you can't bring yourself to part with it. Remove Curse ends the attunement." % Inventory.display_name(e)
	return ""

## A fresh random curse.
static func roll_curse(rng: RandomNumberGenerator = null) -> Dictionary:
	var keys := RANDOM_CURSES.keys()
	var k: String = keys[(rng.randi() if rng != null else randi()) % keys.size()]
	var cv := {"k": k}
	if k == "frail":
		cv.dt = FRAIL_TYPES[(rng.randi() if rng != null else randi()) % FRAIL_TYPES.size()]
	return cv

static func curse_text(cv) -> String:
	if not cv is Dictionary:
		return ""
	var t := str(RANDOM_CURSES.get(str(cv.get("k", "")), ""))
	if "%s" in t:
		t = t % str(cv.get("dt", "fire"))
	return t

## The DMG's optional rule: a found item that needs attunement is now and then secretly cursed (DM switch).
static func maybe_curse(e: Dictionary, d: Dictionary, rng: RandomNumberGenerator) -> void:
	if not random_curses_on or rng == null or e.has("curse") or d.get("cursed", false) or d.get("artifact", false):
		return
	if not Inventory.needs_attunement(e) or str(d.get("rarity", "")) == "charm":
		return
	if rng.randf() < RANDOM_CURSE_CHANCE:
		curse_entry(e, rng)

## Curse entry `e` (the DM's hand, or the random rule).
static func curse_entry(e: Dictionary, rng: RandomNumberGenerator = null) -> void:
	e.cursed = true
	e.curse = roll_curse(rng)

static func uncurse_entry(e: Dictionary) -> void:
	e.erase("cursed")
	e.erase("curse")
	e.erase("curse_seen")

## What the item's active curse and an artifact's properties add (Inventory.magic_mods, for an attuned entry).
static func collect(e: Dictionary, out: Dictionary) -> void:
	if not e.get("att", false) or str(e.get("in", "")) != "":
		return
	var cv = e.get("curse", null)
	if cv is Dictionary:
		match str(cv.get("k", "")):
			"doom": out.saves = int(out.saves) - 2
			"dull":
				out.checks = int(out.checks) - 2
				out.passive = int(out.passive) - 2
			"sickly": out.hp_level = int(out.hp_level) - 1
			"exposed": out.ac = int(out.ac) - 1
			"frail":
				var dt := str(cv.get("dt", "fire"))
				if not dt in out.vulnerable:
					out.vulnerable.append(dt)
	Inventory.AF.collect(e, out)

## A line for the log when the item's curse wakes on attunement ("" when it isn't cursed).
static func curse_wakes(e: Dictionary) -> String:
	if not cursed(e):
		return ""
	e.curse_seen = true
	var id := str(e.get("id", ""))
	match id:
		"sword_of_vengeance":
			return "The sword's curse wakes: a vengeful spirit lives in it. It won't be parted from its wielder, other weapons feel clumsy in the hand, and whoever hurts its wielder becomes the spirit's quarry (a DC 15 Wisdom save or attack them until one of you falls)."
		"berserker_axe":
			return "The axe's curse wakes: it won't be parted from its wielder. Other weapons feel clumsy in the hand (disadvantage while foes are near), and when an enemy draws blood the axe calls for more (a DC 15 Wisdom save or go berserk)."
		"demon_armor":
			return "The armor's curse wakes: it won't come off, and its wearer flinches before demons (disadvantage on attacks against them and on saves against their powers)."
		"shield_of_missile_attraction":
			return "The shield's curse wakes: it won't be set down, and every ranged attack aimed at a creature within 10 feet of its bearer swerves to strike the bearer."
		"bag_of_devouring":
			return "Something in the bag stirs."
	if id.begins_with("armor_of_vulnerability"):
		return "The armor's curse wakes: it won't come off, and the blows it doesn't turn hurt twice as much."
	var cv = e.get("curse", null)
	if cv is Dictionary:
		return "A curse wakes in it: %s, and it won't be parted from you. Remove Curse can end the attunement." % curse_text(cv)
	return "A curse wakes in it: it won't be parted from you. Remove Curse can end the attunement."

## After `c` attunes to `e` (a rest, or the DM's say-so): curses wake, artifacts graft and turn, sentient items speak.
static func after_attune(eng, c: Dictionary, e: Dictionary) -> void:
	if str(e.get("att_by", "")) == str(c.get("id", "")):
		return
	e.att_by = str(c.get("id", ""))
	var wake := curse_wakes(e)
	if wake != "":
		eng.log_line("[color=#ff9c8f]☠ %s[/color]" % wake)
	Inventory.AF.after_attune(eng, c, e)
	if not e.get("att", false) or not eng.alive(c):
		return
	var sv := sentient_of(e)
	if not sv.is_empty():
		say(eng, c, e, "attune")
		if opposed(str(sv.get("align", "nn")), Rules.alignment_of(c)):
			conflict(eng, c, e, "its wielder's heart is not like its own")
		elif str(sv.get("purpose", "")) == "vecna" and Inventory.AF.vecna_bound(c):
			conflict(eng, c, e, "its wielder bears a relic of Vecna")
	c.gear_dirty = true

## Catch up on attunements that changed (a rest, the DM's say-so): new ones wake, ended ones let go.
static func sync_attune(eng, c: Dictionary) -> void:
	for e in Inventory.list(c).duplicate():
		if e.get("att", false) and str(e.get("att_by", "")) != str(c.get("id", "")):
			after_attune(eng, c, e)
		elif not e.get("att", false) and e.has("att_by"):
			after_unattune(eng, c, e)

## An attunement ended: anything tied to it lets go.
static func after_unattune(eng, c: Dictionary, e: Dictionary) -> void:
	e.erase("att_by")
	Inventory.AF.after_unattune(eng, c, e)

# ================================================================ curses in play

## Net advantage the curses and relics give `a` attacking `t` with `atk`: +1, -1 or 0.
static func attack_mods(eng, a: Dictionary, t: Dictionary, atk: Dictionary) -> int:
	var adv := false
	var dis := false
	if a.get("inventory", null) is Array and eng.is_weapon_attack(atk) and not atk.get("spell_attack", false):
		# Berserker Axe: other weapons at disadvantage unless no foe it can see or hear is within 60 feet.
		if not _held(a, "berserker_axe").is_empty() and str(atk.get("item", "")) != "berserker_axe":
			dis = true
		# Sword of Vengeance (armory chat 17): the same with any other weapon.
		var sv := _held(a, "sword_of_vengeance")
		if not sv.is_empty() and cursed(sv) and str(atk.get("item", "")) != "sword_of_vengeance":
			dis = true
	# Demon Armor: disadvantage on attacks against demons.
	if a.get("inventory", null) is Array and is_demon(t) and not _held(a, "demon_armor").is_empty():
		dis = true
	# The Book of Exalted Deeds' halo: fiends and undead in its bright light attack its bearer at disadvantage.
	if not _fx_of(t, "exalted_halo").is_empty() and str(a.get("type", "")).to_lower().begins_with("fiend") or \
			(not _fx_of(t, "exalted_halo").is_empty() and str(a.get("type", "")).to_lower().begins_with("undead")):
		if a.has("pos") and t.has("pos") and eng.dist(a, t) <= 10:
			dis = true
	return 1 if adv and not dis else (-1 if dis and not adv else 0)

## Save modifiers from curses and relics: {"adv", "dis", "bonus"}.
static func save_mods(eng, t: Dictionary, src: Dictionary, _ability: String, opts: Dictionary) -> Dictionary:
	var out := {"adv": false, "dis": false, "bonus": 0}
	var lg = t.get("legend", null)
	if lg is Dictionary and lg.get("euryale", false):
		out.bonus = int(out.bonus) - 2   # the Deck's Euryale card
	if not src.is_empty() and is_demon(src) and t.get("inventory", null) is Array and not _held(t, "demon_armor").is_empty() and (opts.get("spell", false) or opts.get("magic", false) or src.get("kind", "") == "monster"):
		out.dis = true
	return out

## The lowest natural roll that crits for `a` with `atk` (the Sword of Kas: 19).
static func crit_from(atk: Dictionary) -> int:
	var d := Data.item(str(atk.get("item", "")))
	return int(d.get("effects", {}).get("crit_from", 20)) if not d.is_empty() else 20

## Extra damage a weapon hit gets from what its wielder wears: the Hand of Vecna's cold, an artifact's +1d6.
static func hit_dice(c: Dictionary, _t: Dictionary, atk: Dictionary, res: Dictionary) -> Array:
	var out: Array = []
	if not c.get("inventory", null) is Array:
		return out
	var crit: bool = res.get("crit", false)
	var wtype := str(atk.get("damage", [{}])[0].get("type", "slashing")) if not atk.get("damage", []).is_empty() else "slashing"
	if atk.get("melee", true) and not _held(c, "hand_of_vecna").is_empty():
		out.append({"amount": int(Dice.roll("4d8" if crit else "2d8").total), "type": "cold"})
	for p in Inventory.AF.props_of(c):
		if str(p.get("k", "")) == "strike":
			out.append({"amount": int(Dice.roll("2d6" if crit else "1d6").total), "type": wtype})
	return out

## Shield of Missile Attraction: a ranged weapon attack aimed at a creature within 10 feet of a bearer (attuned,
## holding the shield) strikes the bearer instead. Returns the creature the attack now aims at.
static func missile_attraction(eng, a: Dictionary, t: Dictionary) -> Dictionary:
	if not t.has("pos"):
		return t
	for o in eng.all_combatants():
		if o.id == t.id or o.id == a.id or not eng.alive(o) or int(o.get("hp", 0)) <= 0 or not o.has("pos"):
			continue
		if not o.get("tags", {}).has("missile_attraction") or eng.dist(o, t) > 10:
			continue
		var sh := _held(o, "shield_of_missile_attraction")
		if sh.is_empty() or not cursed(sh):
			continue
		eng.log_line("  [color=#ff9c8f]The attack swerves toward %s's Shield of Missile Attraction![/color]" % eng.nm(o))
		return o
	return t

## Damage landed on `t` from `src` (after it is applied): the Berserker Axe's call, the avatar of death's rule.
static func on_damaged(eng, t: Dictionary, src: Dictionary, total: int) -> void:
	if total <= 0 or src.is_empty() or not src.has("id") or src.get("id", "") == t.get("id", ""):
		return
	if t.get("inventory", null) is Array and int(t.get("hp", 0)) > 0 and eng.hostile(src, t) and _fx_of(t, "berserk").is_empty():
		var axe := _held(t, "berserker_axe")
		if not axe.is_empty():
			eng.log_line("  The Berserker Axe drinks %s's pain..." % eng.nm(t))
			if not eng.saving_throw(t, "wis", BERSERK_DC, {}, {"magic": true}):
				eng.add_effect(t, {"name": "Berserk (Berserker Axe)", "tag": "berserk", "src": t.id, "rounds": 600})
				eng.log_line("[color=#ff6b5b]  %s goes berserk![/color]" % eng.nm(t))
	# Sword of Vengeance (armory chat 17): its spirit demands the attacker's blood.
	if t.get("inventory", null) is Array and int(t.get("hp", 0)) > 0 and eng.hostile(src, t) and _fx_of(t, "vengeance").is_empty() and _combat(eng):
		var sv := _held(t, "sword_of_vengeance")
		if not sv.is_empty() and cursed(sv):
			eng.log_line("  The spirit in the Sword of Vengeance howls for %s's blood..." % eng.nm(src))
			if not eng.saving_throw(t, "wis", BERSERK_DC, {}, {"magic": true}):
				eng.add_effect(t, {"name": "Vengeance (%s)" % eng.nm(src), "tag": "vengeance", "quarry": str(src.id), "src": t.id, "rounds": 600})
				eng.log_line("[color=#ff6b5b]  %s is driven to strike down %s![/color]" % [eng.nm(t), eng.nm(src)])
	Inventory.AF.on_damaged(eng, t, src, total)
	Inventory.FN.on_damaged(eng, t, src)

## A turn begins: the berserk and the item-charmed do what the curse wants.
static func turn_start(eng, c: Dictionary) -> void:
	if not eng.alive(c) or int(c.get("hp", 0)) <= 0:
		return
	if not _fx_of(c, "berserk").is_empty():
		_berserk_turn(eng, c)
	elif not _fx_of(c, "vengeance").is_empty():
		_vengeance_turn(eng, c)
	var ic := _fx_of(c, "item_charm")
	if not ic.is_empty() and _combat(eng):
		_charmed_turn(eng, c, ic)

static func _visible_near(eng, c: Dictionary, ft: int, foes_only: bool) -> Array:
	return eng.all_combatants().filter(func(o): return o.id != c.id and eng.alive(o) and int(o.get("hp", 0)) > 0 and o.has("pos") \
		and eng.dist(c, o) <= ft and eng.can_see(c, o) and (not foes_only or eng.hostile(c, o)) and not o.get("hidden", false))

## Vengeance (DMG Sword of Vengeance): the wielder spends the turn attacking the creature that hurt it, with the
## sword, until that creature drops to 0 hit points or is too far away to reach this turn.
static func _vengeance_turn(eng, c: Dictionary) -> void:
	var vx := _fx_of(c, "vengeance")
	var q: Dictionary = eng.C(str(vx.get("quarry", "")))
	if q.is_empty() or not eng.alive(q) or int(q.get("hp", 0)) <= 0 or not _combat(eng) or not q.has("pos") or eng.dist(c, q) > int(c.get("speed", 30)) + 5:
		eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "vengeance")
		eng.log_line("%s's sword falls quiet: its quarry is %s." % [eng.nm(c), "beyond reach" if not q.is_empty() and eng.alive(q) and int(q.get("hp", 0)) > 0 else "down"])
		return
	var atk: Dictionary = {}
	for a in c.get("attacks", []):
		if str(a.get("item", "")) == "sword_of_vengeance":
			atk = a
			break
	if atk.is_empty():
		atk = eng.best_melee(c)
	if atk.is_empty():
		return
	eng.log_line("[color=#ff6b5b]The Sword of Vengeance drags %s toward %s.[/color]" % [eng.nm(c), eng.nm(q)])
	if eng.dist(c, q) > int(atk.get("reach", 5)):
		_close_in(eng, c, q)
	if eng.dist(c, q) > int(atk.get("reach", 5)):
		return
	for i in maxi(1, int(c.get("vals", {}).get("attacks", 1))):
		if not eng.alive(q) or int(q.get("hp", 0)) <= 0:
			break
		eng._attack_with(c, q, atk, {})
	c.turn.action = 0

## Berserk (DMG Berserker Axe): the action goes on attacking the creature nearest, with the axe, until a turn starts
## with no creature within 60 feet it can see or hear.
static func _berserk_turn(eng, c: Dictionary) -> void:
	var near := _visible_near(eng, c, 60, false)
	if near.is_empty() or not _combat(eng):
		eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "berserk")
		eng.log_line("%s's rage gutters out: nobody is near." % eng.nm(c))
		return
	var atk: Dictionary = {}
	for a in c.get("attacks", []):
		if str(a.get("item", "")) == "berserker_axe":
			atk = a
			break
	if atk.is_empty():
		atk = eng.best_melee(c)
	if atk.is_empty():
		return
	eng.log_line("[color=#ff6b5b]%s is berserk, and turns on whoever is nearest.[/color]" % eng.nm(c))
	var n := maxi(1, int(c.get("vals", {}).get("attacks", 1)))
	for i in n:
		near = _visible_near(eng, c, 60, false)
		if near.is_empty():
			break
		near.sort_custom(func(x, y): return eng.dist(c, x) < eng.dist(c, y))
		var best: int = eng.dist(c, near[0])
		var ties := near.filter(func(o): return eng.dist(c, o) == best)
		var tgt: Dictionary = ties[randi() % ties.size()]
		if eng.dist(c, tgt) > int(atk.get("reach", 5)):
			_close_in(eng, c, tgt)
		if eng.dist(c, tgt) <= int(atk.get("reach", 5)):
			eng._attack_with(c, tgt, atk, {})
	c.turn.action = 0

static func _close_in(eng, c: Dictionary, tgt: Dictionary) -> void:
	var reach = eng.reachable(c, eng.move_left(c))
	var best: Vector2i = c.pos
	var bd: float = Vector2(c.pos).distance_to(Vector2(tgt.pos))
	for q in reach:
		if reach[q].get("occupied", false):
			continue
		var dd: float = Vector2(q).distance_to(Vector2(tgt.pos))
		if dd < bd - 0.01:
			bd = dd
			best = q
	if best != c.pos:
		eng.move(c, best)

## Charmed by a sentient item: it fights the item's foes.
static func _charmed_turn(eng, c: Dictionary, ic: Dictionary) -> void:
	var e := Inventory.find(c, str(ic.get("uid", "")))
	if e.is_empty():
		eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "item_charm")
		return
	var foes := _visible_near(eng, c, 120, true)
	var hated := foes.filter(func(o): return hates(e, o))
	var pool: Array = hated if not hated.is_empty() else foes
	if pool.is_empty():
		return
	pool.sort_custom(func(x, y): return eng.dist(c, x) < eng.dist(c, y))
	var tgt: Dictionary = pool[0]
	var atk: Dictionary = {}
	for a in c.get("attacks", []):
		if str(a.get("item", "")) == str(e.get("id", "")):
			atk = a
	if atk.is_empty():
		atk = eng.best_melee(c)
	if atk.is_empty():
		return
	eng.log_line("[color=#c9a0ff]%s, in the grip of %s, goes for %s.[/color]" % [eng.nm(c), item_name(e), eng.nm(tgt)])
	if eng.dist(c, tgt) > int(atk.get("reach", 5)):
		_close_in(eng, c, tgt)
	if eng.dist(c, tgt) <= int(atk.get("reach", 5)):
		eng._attack_with(c, tgt, atk, {})
		c.turn.action = 0

## An attack was made (after the roll): what sentient items and the Sword of Kas want to know.
static func on_attack(_eng, c: Dictionary, t: Dictionary, atk: Dictionary, res: Dictionary) -> void:
	if not c.get("turn", null) is Dictionary:
		return
	if not c.turn.get("struck", null) is Array:
		c.turn.struck = []
	if not str(t.get("id", "")) in c.turn.struck:
		c.turn.struck.append(str(t.get("id", "")))
	if res.get("hit", false) and str(atk.get("item", "")) == "sword_of_kas":
		var kas := _held(c, "sword_of_kas")
		if not kas.is_empty():
			kas.kas_fed = true

## The end of `c`'s turn in a fight: talismans burn the wrong hands, sentient items count what their wielder let be.
static func end_turn(eng, c: Dictionary) -> void:
	Inventory.AF.end_turn(eng, c)
	if not c.get("inventory", null) is Array or not eng.alive(c) or int(c.get("hp", 0)) <= 0 or not _combat(eng):
		return
	for e in Inventory.list(c):
		var sv := sentient_of(e)
		if sv.is_empty() or not e.get("att", false) or e.get("sulk", false) or not _fx_of(c, "item_charm").is_empty():
			continue
		if int(e.get("conflict_round", -99)) == int(eng.s.get("round", 0)) and str(e.get("conflict_fight", "")) == str(eng.s.get("fight_id", eng.s.get("round_start", ""))):
			continue
		var struck: Array = c.get("turn", {}).get("struck", [])
		var foes := _visible_near(eng, c, 30, true).filter(func(o): return hates(e, o))
		if foes.is_empty() or foes.any(func(o): return str(o.id) in struck):
			continue
		if e.get("conflict_fight_done", false):
			continue
		e.conflict_fight_done = true   # once a fight (cleared when the fight ends)
		conflict(eng, c, e, "%s let %s stand untouched" % [eng.nm(c), eng.nm(foes[0])])

## A fight ended: the Sword of Kas wants its blood; sentient items may grumble again next fight.
static func fight_over(eng) -> void:
	for c in eng.all_combatants():
		if c.get("avatar_doom", false) and not c.get("death", {}).get("dead", false):
			c.erase("avatar_doom")   # they lived through the Skull
		if not c.get("inventory", null) is Array:
			continue
		for e in Inventory.list(c):
			e.erase("conflict_fight_done")
		var kas := _held(c, "sword_of_kas")
		if kas.is_empty():
			continue
		if kas.get("kas_fed", false):
			kas.erase("kas_fed")
			continue
		if not kas.get("eq", false) or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
			continue
		eng.log_line("[color=#c9a0ff]Kas was drawn, and tasted no blood. Its fury turns on %s.[/color]" % eng.nm(c))
		if not eng.saving_throw(c, "cha", 15, {}, {"magic": true}):
			eng.apply_damage(c, [{"amount": int(Dice.roll("5d10").total), "type": "psychic"}], {}, {"magic": true})

## A long rest ends: a sentient item whose alignment opposes its wielder's tries its luck again.
static func long_rest(eng, c: Dictionary) -> void:
	if not c.get("inventory", null) is Array or not eng.alive(c):
		return
	for e in Inventory.list(c):
		var sv := sentient_of(e)
		if sv.is_empty() or not e.get("att", false):
			continue
		if opposed(str(sv.get("align", "nn")), Rules.alignment_of(c)):
			conflict(eng, c, e, "its wielder's ways are not its own")
		elif str(sv.get("purpose", "")) == "vecna" and Inventory.AF.vecna_bound(c):
			conflict(eng, c, e, "its wielder bears a relic of Vecna")

## Dawn: a sulking item comes back to itself; a Bag of Devouring spits out what it holds, somewhere else.
static func dawn_entry(c: Dictionary, e: Dictionary) -> void:
	e.erase("sulk")
	if Inventory.effects(e).get("devouring", false):
		var gone := 0
		for o in Inventory.list(c).duplicate():
			if str(o.get("in", "")) == str(e.get("uid", "")):
				Inventory.list(c).erase(o)
				gone += 1
		if gone > 0:
			c.bag_swallowed = int(c.get("bag_swallowed", 0)) + gone
			c.gear_dirty = true

# ================================================================ Bag of Devouring

static func is_devouring(bag: Dictionary) -> bool:
	return not bag.is_empty() and bool(Inventory.effects(bag).get("devouring", false))

## Whether item `e` is animal or vegetable matter (a Bag of Devouring eats it).
static func organic(e: Dictionary) -> bool:
	var d := Inventory.def(e)
	if str(d.get("cat", "")) in ["food", "herb", "material"] and not str(d.get("id", "")).contains("ingot"):
		return true
	var id := str(d.get("id", ""))
	for w in ORGANIC:
		if id.contains(w):
			return true
	return false

## Someone reaches into a Bag of Devouring (to take something out): half the time it pulls them in. Returns true
## when it did.
static func reach_in(eng, c: Dictionary, bag: Dictionary, why := "reaches into") -> bool:
	if not is_devouring(bag):
		return false
	if randf() >= 0.5:
		return false
	bag.revealed = true
	bag.erase("unid")
	eng.log_line("[color=#ff6b5b]☠ %s %s the bag, and the bag takes hold! %s is dragged inside: it is a Bag of Devouring.[/color]" % [eng.nm(c), why, eng.nm(c)])
	pull_in(eng, c, bag)
	return true

static func pull_in(eng, c: Dictionary, bag: Dictionary) -> void:
	var holder := _holder_of(eng, bag)
	c.in_bag = {"bag": str(bag.get("uid", "")), "holder": str(holder.get("id", ""))}
	_bag_fx(eng, c, str(holder.get("id", c.id)))
	if not _combat(eng):
		# Out of a fight there is a moment to act: a try to climb out, then the strongest friend at hand pulls.
		eng.log_line("  %s claws at the dark (DC %d Strength)." % [eng.nm(c), BAG_ESCAPE_DC])
		if int(eng.ability_check(c, {"ability": "str", "dc": BAG_ESCAPE_DC, "label": "Strength (escape the bag)"}).get("ok", false)):
			bag_out(eng, c, "%s hauls free of the bag's maw." % eng.nm(c))
			return
		var helpers: Array = eng.all_combatants().filter(func(o): return o.id != c.id and eng.alive(o) and int(o.get("hp", 0)) > 0 and not o.has("in_bag") \
			and o.get("team", "") == c.get("team", "") and o.has("pos") and c.has("pos") and eng.dist(o, c) <= 30 and o.get("kind", "") == "pc")
		helpers.sort_custom(func(a, b): return int(a.get("scores", {}).get("str", 10)) > int(b.get("scores", {}).get("str", 10)))
		if not helpers.is_empty():
			if pull_out(eng, helpers[0], c):
				return
		devour(eng, c)

## A creature reaches into the bag to pull `t` out (DC 20 Strength, if the bag doesn't take it first).
static func pull_out(eng, helper: Dictionary, t: Dictionary) -> bool:
	var ib = t.get("in_bag", null)
	if not ib is Dictionary:
		return false
	var holder: Dictionary = eng.C(str(ib.get("holder", "")))
	var bag := Inventory.find(holder, str(ib.get("bag", ""))) if not holder.is_empty() else {}
	eng.log_line("%s reaches into the bag after %s." % [eng.nm(helper), eng.nm(t)])
	if not bag.is_empty() and randf() < 0.5:
		eng.log_line("[color=#ff6b5b]  The bag takes hold of %s too![/color]" % eng.nm(helper))
		helper.in_bag = {"bag": str(bag.get("uid", "")), "holder": str(holder.get("id", ""))}
		_bag_fx(eng, helper, str(holder.get("id", "")))
		if not _combat(eng):
			devour(eng, helper)
		return false
	if int(eng.ability_check(helper, {"ability": "str", "dc": BAG_PULL_DC, "label": "Strength (pull them out)"}).get("ok", false)):
		bag_out(eng, t, "%s drags %s back out of the bag!" % [eng.nm(helper), eng.nm(t)])
		return true
	return false

static func _bag_fx(eng, c: Dictionary, src: String) -> void:
	eng.add_effect(c, {"name": "Inside a Bag of Devouring", "tag": "in_bag", "src": src, "cond": "restrained"})
	eng.add_effect(c, {"name": "In the dark of the bag", "tag": "in_bag", "src": src, "cond": "blinded"})
	c.hidden = true

static func bag_out(eng, c: Dictionary, line: String) -> void:
	c.erase("in_bag")
	c.erase("hidden")
	eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "in_bag")
	eng.log_line("[color=#a8e6a1]  %s[/color]" % line)

## A creature starts its turn inside the bag (or nobody got it out in time): it is devoured, body and all.
static func devour(eng, c: Dictionary) -> void:
	c.erase("in_bag")
	eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "in_bag")
	c.body_gone = true
	eng.log_line("[color=#ff6b5b][b]☠ The Bag of Devouring devours %s.[/b] Nothing is left to bury.[/color]" % eng.nm(c))
	c.hp = 0
	eng._kill(c, "devoured by a Bag of Devouring")

static func _holder_of(eng, bag: Dictionary) -> Dictionary:
	for o in eng.all_combatants():
		if o.get("inventory", null) is Array and Inventory.list(o).has(bag):
			return o
	return {}

## The start of a turn inside the bag.
static func bag_turn(eng, c: Dictionary) -> bool:
	if not c.get("in_bag", null) is Dictionary:
		return false
	devour(eng, c)
	return true

# ================================================================ sentient items

static func sentient_of(e: Dictionary) -> Dictionary:
	var sv = e.get("sentient", null)
	if sv is Dictionary and not sv.is_empty():
		return sv
	var dv = Inventory.def(e).get("sentient", null)
	return dv if dv is Dictionary else {}

static func item_name(e: Dictionary) -> String:
	var sv := sentient_of(e)
	return str(sv.get("name", "the " + Inventory.display_name(e).to_lower()))

## The DMG's tables (p.214-216): 4d6-drop-lowest mental scores, alignment, communication, senses and purpose.
static func roll_sentient(rng: RandomNumberGenerator = null) -> Dictionary:
	var sv := {}
	for ab in ["int", "wis", "cha"]:
		var r: Array = [_d(6, rng), _d(6, rng), _d(6, rng), _d(6, rng)]
		r.sort()
		sv[ab] = int(r[1]) + int(r[2]) + int(r[3])
	sv.align = _pick_row(ALIGN_ROLL, _d(100, rng))
	sv.comm = _pick_row(COMM_ROLL, _d(100, rng))
	sv.senses = SENSE_ROLL[_d(4, rng) - 1]
	sv.purpose = PURPOSE_ROLL[_d(10, rng) - 1]
	if sv.purpose == "bane":
		sv.bane = BANES[_d(BANES.size(), rng) - 1]
	return sv

## The DM wakes item `e` (or puts it back to sleep, on false).
static func awaken(e: Dictionary, on: bool, rng: RandomNumberGenerator = null) -> void:
	if on:
		e.sentient = roll_sentient(rng)
	else:
		e.erase("sentient")

static func purpose_text(sv: Dictionary) -> String:
	var t := str(PURPOSES.get(str(sv.get("purpose", "")), ""))
	if "%s" in t:
		t = t % str(sv.get("bane", "monstrosities"))
	return t

## A description of sentient item `e` for its card.
static func describe(e: Dictionary) -> String:
	var sv := sentient_of(e)
	if sv.is_empty():
		return ""
	var comm := {"empathy": "It communicates by empathy: its wielder feels its emotions.", "speech": "It speaks, reads and understands Common and a few other languages.",
		"telepathy": "It speaks, and can communicate telepathically with its wielder and anyone within 120 feet."}
	return "Sentient (%s): Intelligence %d, Wisdom %d, Charisma %d. %s It perceives with %s. %s" % [Rules.alignment_name(str(sv.get("align", "nn"))).to_lower(),
		int(sv.get("int", 10)), int(sv.get("wis", 10)), int(sv.get("cha", 10)), comm.get(str(sv.get("comm", "empathy")), ""),
		SENSES.get(str(sv.get("senses", "hear30")), "hearing and normal vision out to 30 feet"), purpose_text(sv)]

## Whether alignments `a` (the item's) and `b` (the wielder's) are diametrically at odds on either axis.
static func opposed(a: String, b: String) -> bool:
	a = Rules.alignment_code(a)
	b = Rules.alignment_code(b)
	if a == "" or b == "" or a == "u" or b == "u":
		return false
	var ma := Rules.moral_axis(a)
	var mb := Rules.moral_axis(b)
	var la := Rules.law_axis(a)
	var lb := Rules.law_axis(b)
	return (ma == "g" and mb == "e") or (ma == "e" and mb == "g") or (la == "l" and lb == "c") or (la == "c" and lb == "l")

## Whether sentient item `e` counts creature `o` among its foes.
static func hates(e: Dictionary, o: Dictionary) -> bool:
	var sv := sentient_of(e)
	var ty := str(o.get("type", "")).to_lower()
	match str(sv.get("purpose", "")):
		"aligned": return opposed(str(sv.get("align", "nn")), Rules.alignment_of(o))
		"bane": return ty.begins_with(str(sv.get("bane", "-")))
		"crusader": return ty.begins_with("fiend") or ty.begins_with("undead")
		"destroyer": return true
		"vecna": return ty.begins_with("undead")
	return false

static func _cha_mod(sv: Dictionary) -> int:
	return Rules.mod(int(sv.get("cha", 10)))

## The item speaks (or makes itself felt) at moment `when`.
static func say(eng, c: Dictionary, e: Dictionary, when: String) -> void:
	var sv := sentient_of(e)
	if sv.is_empty():
		return
	var nm := _cap(item_name(e))
	var comm := str(sv.get("comm", "empathy"))
	var lines := {
		"attune": ["\"At last. A hand worth guiding.\"", "\"You will do. For now.\"", "\"We will do great things, you and I.\""],
		"demand": ["\"Listen to me.\"", "\"You will do as I say.\"", "\"Do not test me.\""],
		"won": ["\"Good. Now, do what I ask.\"", "\"You are mine.\""],
		"lost": ["\"...Very well. For now.\"", "\"You will regret this.\""],
	}
	var feel := {"attune": "a surge of satisfaction", "demand": "a hard, insistent pull", "won": "cold triumph", "lost": "a sullen, simmering anger"}
	if comm == "empathy":
		eng.log_line("[color=#c9a0ff]✦ %s feels %s from %s.[/color]" % [eng.nm(c), feel.get(when, "something"), item_name(e)])
	else:
		var pool: Array = lines.get(when, ["\"...\""])
		var how := "whispers in %s's mind" % eng.nm(c) if comm == "telepathy" else "says"
		eng.log_line("[color=#c9a0ff]✦ %s %s: %s[/color]" % [nm, how, str(pool[randi() % pool.size()])])

## Conflict (DMG p.216): a Charisma contest; the item that wins demands, then tries to take control.
static func conflict(eng, c: Dictionary, e: Dictionary, why: String) -> void:
	var sv := sentient_of(e)
	if sv.is_empty() or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
		return
	var nm := _cap(item_name(e))
	eng.log_line("[color=#c9a0ff]⚔ %s and %s are at odds: %s.[/color]" % [nm, eng.nm(c), why])
	var item_roll := Dice.d(20) + _cha_mod(sv)
	var r: Dictionary = eng.ability_check(c, {"ability": "cha", "vs": item_roll, "label": "Charisma (against %s)" % item_name(e)})
	if int(r.get("total", 0)) >= item_roll:
		eng.log_line("  %s holds firm (%d against the item's %d)." % [eng.nm(c), int(r.get("total", 0)), item_roll])
		return
	say(eng, c, e, "demand")
	eng.log_line("  %s wins the contest (%d against %d) and %s." % [nm, item_roll, int(r.get("total", 0)), DEMANDS[randi() % DEMANDS.size()]])
	var dc := 12 + _cha_mod(sv)
	eng.log_line("  It reaches for control (a DC %d Charisma save)." % dc)
	if eng.saving_throw(c, "cha", dc, {}, {"magic": true, "cond": "charmed"}):
		e.sulk = true
		say(eng, c, e, "lost")
		eng.log_line("  %s refuses it. The item sulks: its powers go dark until the next dawn." % eng.nm(c))
		c.gear_dirty = true
		return
	var hours := Dice.d(12)
	eng.add_effect(c, {"name": "Charmed by %s" % item_name(e), "tag": "item_charm", "uid": str(e.get("uid", "")), "src": c.id, "rounds": hours * HOUR,
		"cond": "charmed", "save_on_damage": {"ability": "cha", "dc": dc}})
	say(eng, c, e, "won")
	eng.log_line("[color=#c9a0ff]  %s is charmed by %s for %d hour%s, and must do as it commands. (Taking damage gives another save.)[/color]" % [eng.nm(c), item_name(e), hours, "" if hours == 1 else "s"])
