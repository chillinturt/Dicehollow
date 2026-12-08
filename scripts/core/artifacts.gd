extends RefCounted
## Armory chat 14 (part two): the alignment items and the artifacts (DMG chapter 7).
##   Talismans of Pure Good and Ultimate Evil (burn the wrong hands, a holy symbol at +2, a fissure that swallows the
##   other side), the Talisman of the Sphere and the Sphere of Annihilation (a map object anyone within 60 feet can
##   try to steer: DC 25 Arcana), the Deck of Many Things (all 22 cards; the DM is warned before a draw, user's poll),
##   and the artifacts: the Hand and Eye of Vecna, the Wand of Orcus, the Sword of Kas, the Axe of the Dwarvish
##   Lords, the Orb of Dragonkind and the Books of Exalted Deeds and Vile Darkness. Each artifact rolls its random
##   properties from the DMG's four tables when it is made (PROPS); its destruction is told, not done.
##   Artifacts are never random loot or stock (user's poll): the DM places them, and in Adventure mode each comes
##   only from a very high-level questline (SEATS) offered by someone in a fitting place: the leader of the
##   greatest human or dwarf city, the shade in a broken wizard's tower, or the god of a shrine of the right
##   alignment. One questline at a time per artifact, and each artifact once per world.
## Preloaded as Inventory.AF and EngineBase.AF (no class_name). Persistent card results live in c.legend (copied to
## the character sheet as "legend" by Session._sync_gear, read back by CombatantFactory and Rules).

const HOUR := 600
const DAY := 14400
const FISSURE_DC := 20
const FISSURE_RANGE := 120
const SPHERE_CTRL := 60
const SPHERE_DC := 25
const SPHERE_SAVE := 13
const BOOK_HOURS := 80
const BOOK_DAYS := 10
const BOOK_SESSION := 8

## The DMG's random artifact properties, here limited to what the game can run (or tell). k: what it does.
const MINOR_GOOD := [["resist", "Resistance to %s damage"], ["darkvision", "Darkvision out to 60 feet"], ["keen", "+2 to passive scores"],
	["warded", "+1 to saving throws"], ["cantrip", "A cantrip at will: %s"], ["spell1", "%s once each dawn"], ["spell2", "%s once each dawn"], ["spell3", "%s once each dawn"]]
const MAJOR_GOOD := [["score", "%s +2 (to 24 at most)"], ["regen", "Regain 1d6 hit points at the start of each of your turns (while you have at least 1)"],
	["strike", "Weapon hits deal an extra 1d6 damage of the weapon's type"], ["swift", "Walking speed +10 feet"], ["guard", "+1 to Armor Class"],
	["spell4", "%s once each dawn"], ["spell5", "%s once each dawn"], ["spell6", "%s once each dawn"], ["spell7", "%s once each dawn"]]
const MINOR_BAD := [["vuln", "Vulnerability to %s damage"], ["dull", "−1 to ability checks"], ["voice", "Your voice drops to a rasping whisper while you hold it"],
	["smell", "It smells of rot and brimstone, and so do you"], ["hair", "Your hair falls out or turns white"], ["wilt", "Plants wilt and milk sours near you"],
	["cold", "Your skin is cold to the touch, and animals shy from you"]]
const MAJOR_BAD := [["weak", "%s −2"], ["drain", "Hit point maximum −1 per level"], ["weary", "At the end of each long rest, a DC 15 Constitution save or a level of exhaustion"],
	["doomed", "−1 to saving throws"], ["exposed", "−1 to Armor Class"], ["lure", "Creatures of evil hunger sense it from afar"]]
const PROP_SPELLS := {
	0: ["fire_bolt", "sacred_flame", "light"],
	1: ["magic_missile", "cure_wounds", "thunderwave", "bless"],
	2: ["misty_step", "invisibility", "hold_person"],
	3: ["fireball", "fly", "lightning_bolt"],
	4: ["dimension_door", "greater_invisibility", "ice_storm", "banishment"],
	5: ["cone_of_cold", "hold_monster", "flame_strike"],
	6: ["chain_lightning", "disintegrate", "heal", "sunbeam"],
	7: ["finger_of_death", "fire_storm", "divine_word"],
}
const DTYPES := ["acid", "cold", "fire", "lightning", "necrotic", "poison", "psychic", "radiant", "thunder", "force"]
const ABILITIES := ["str", "dex", "con", "int", "wis", "cha"]
const AB_NAMES := {"str": "Strength", "dex": "Dexterity", "con": "Constitution", "int": "Intelligence", "wis": "Wisdom", "cha": "Charisma"}

## The Deck of Many Things: key -> [name, what it does].
const CARDS := {
	"balance": ["Balance", "Your mind twists: your alignment turns to its opposite (lawful to chaotic, good to evil)."],
	"comet": ["Comet", "If you single-handedly defeat the next hostile monster you face, you gain experience enough for a level."],
	"donjon": ["Donjon", "You disappear, entombed in an extradimensional sphere. Only a wish can find you."],
	"euryale": ["Euryale", "A curse: −2 to saving throws, until a god or the Fates lift it."],
	"fates": ["The Fates", "Reality bends once for you: the next blow that would drop you is unmade (or the Fates lift Euryale's curse)."],
	"flames": ["Flames", "A powerful devil becomes your enemy and seeks your ruin until one of you dies."],
	"fool": ["The Fool", "You lose 10,000 XP; discard this card and draw again. It leaves the deck."],
	"gem": ["Gem", "Fifty rare gems worth 1,000 gp each appear at your feet."],
	"idiot": ["Idiot", "Your Intelligence drops by 1d4 + 1, for good."],
	"jester": ["Jester", "You gain 10,000 XP. It leaves the deck."],
	"key": ["Key", "A rare or rarer magic weapon you are proficient with appears in your hands."],
	"knight": ["Knight", "A knight appears and pledges to serve you until death."],
	"moon": ["Moon", "You are granted 1d3 wishes (each copies a spell of 8th level or lower)."],
	"rogue": ["Rogue", "Someone of the DM's choice becomes hostile toward you, in secret."],
	"ruin": ["Ruin", "All your wealth but magic items is lost: coins, gems and art."],
	"skull": ["Skull", "An avatar of death appears and fights you alone. If it kills you, you can't be brought back."],
	"star": ["Star", "One of your ability scores rises by 2 (it can exceed 20, but not 24)."],
	"sun": ["Sun", "You gain 50,000 XP, and a wondrous item appears in your hands."],
	"talons": ["Talons", "Every magic item you wear or carry disintegrates (artifacts are spared)."],
	"throne": ["Throne", "You gain proficiency in Persuasion, doubled, and rightful ownership of a small keep somewhere in the world."],
	"vizier": ["Vizier", "At a time of your choosing within a year, you may ask one question and receive a true answer (the DM gives it)."],
	"void": ["The Void", "Your soul is drawn away and imprisoned; your body lies empty. Only a wish can bring it back."],
}

## Where each artifact's questline is offered in Adventure mode, and who guards it at the end.
##   seat: "tower" (the shade in a broken wizard's tower), "city" (the leader of a city of `people`), "shrine" (the god of
##   a shrine whose deity is `align`). min: the party's average level.
const SEATS := {
	"hand_of_vecna": {"seat": "tower", "min": 17, "boss": "mummy_lord", "keeper": "the Keeper of the Whispered One's Hand"},
	"eye_of_vecna": {"seat": "tower", "min": 17, "boss": "mummy_lord", "keeper": "the Keeper of the Whispered One's Eye"},
	"sword_of_kas": {"seat": "tower", "min": 17, "boss": "death_knight", "keeper": "the Betrayer's last champion"},
	"orb_of_dragonkind": {"seat": "city", "people": ["human", "northfolk"], "min": 15, "boss": "adult_red_dragon", "keeper": "the dragon that took the orb"},
	"axe_of_the_dwarvish_lords": {"seat": "city", "people": ["dwarf"], "min": 15, "boss": "adult_blue_dragon", "keeper": "the wyrm on the lost king's hoard"},
	"book_of_exalted_deeds": {"seat": "shrine", "align": "good", "min": 15, "boss": "mummy_lord", "keeper": "the defiler who stole the book"},
	"book_of_vile_darkness": {"seat": "shrine", "align": "evil", "min": 15, "boss": "death_knight", "keeper": "the fallen knight who guards the book"},
	"wand_of_orcus": {"seat": "shrine", "align": "evil", "min": 17, "boss": "death_knight", "keeper": "the death knight who bears the wand"},
}
const ART_STEPS := 3

# ================================================================ small helpers

static func _clock(eng) -> int:
	return int(eng.s.get("clock", 0))

static func _combat(eng) -> bool:
	return bool(eng.s.get("in_combat", false))

static func _off(a: Dictionary, why: String) -> Dictionary:
	a.enabled = false
	a.reason = why
	return a

static func _mk(eng, e: Dictionary, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:af:%s:%s" % [str(e.uid), kind], name, "object", cost, tgt, rng, desc, {"cat": "basic", "uid": str(e.uid)})

static func _gk(eng, kind: String, name: String, cost: String, tgt: String, rng: int, desc: String) -> Dictionary:
	return eng._act("inv:af:-:%s" % kind, name, "object", cost, tgt, rng, desc, {"cat": "basic"})

static func _fx_of(c: Dictionary, tag: String) -> Dictionary:
	for x in c.get("effects", []):
		if str(x.get("tag", "")) == tag:
			return x
	return {}

static func _cap(t: String) -> String:
	return t.substr(0, 1).to_upper() + t.substr(1) if t != "" else t

static func is_artifact(d: Dictionary) -> bool:
	return bool(d.get("artifact", false)) or str(d.get("rarity", "")) == "artifact"

## The legend record on a creature (Deck of Many Things results), made on first use.
static func legend(c: Dictionary) -> Dictionary:
	if not c.get("legend", null) is Dictionary:
		c.legend = {}
	return c.legend

## Queue XP for the server to write to the sheet (Session._sync_gear).
static func gain_xp(c: Dictionary, n: int) -> void:
	c.xp_gain = int(c.get("xp_gain", 0)) + n
	c.gear_dirty = true

static func _rngi(rng: RandomNumberGenerator, n: int) -> int:
	return (rng.randi() if rng != null else randi()) % maxi(1, n)

# ================================================================ artifact properties

## A new entry's own numbers: an artifact rolls its random properties; a Deck of Many Things holds all 22 cards.
static func init_entry(e: Dictionary, d: Dictionary, rng: RandomNumberGenerator = null) -> void:
	if str(d.get("id", "")) == "deck_of_many_things" and not e.has("cards"):
		e.cards = CARDS.keys()
	var art = d.get("art", null)
	if not art is Dictionary or e.has("art"):
		return
	var props: Array = []
	for pair in [["minor_good", MINOR_GOOD], ["major_good", MAJOR_GOOD], ["minor_bad", MINOR_BAD], ["major_bad", MAJOR_BAD]]:
		var taken: Array = []
		for i in int(art.get(pair[0], 0)):
			var table: Array = pair[1]
			var row: Array = table[_rngi(rng, table.size())]
			var guard := 0
			while str(row[0]) in taken and guard < 12:
				row = table[_rngi(rng, table.size())]
				guard += 1
			taken.append(str(row[0]))
			props.append(_make_prop(str(pair[0]), str(row[0]), rng))
	e.art = {"props": props}

static func _make_prop(table: String, k: String, rng: RandomNumberGenerator) -> Dictionary:
	var p := {"t": table, "k": k}
	match k:
		"resist", "vuln":
			p.dt = DTYPES[_rngi(rng, DTYPES.size())]
		"score", "weak":
			p.ab = ABILITIES[_rngi(rng, ABILITIES.size())]
		"cantrip", "spell1", "spell2", "spell3", "spell4", "spell5", "spell6", "spell7":
			var lv := 0 if k == "cantrip" else int(k.substr(5))
			var pool: Array = PROP_SPELLS.get(lv, ["light"])
			p.spell = str(pool[_rngi(rng, pool.size())])
	return p

static func prop_text(p: Dictionary) -> String:
	var table: Array = {"minor_good": MINOR_GOOD, "major_good": MAJOR_GOOD, "minor_bad": MINOR_BAD, "major_bad": MAJOR_BAD}.get(str(p.get("t", "")), [])
	for row in table:
		if str(row[0]) == str(p.get("k", "")):
			var t := str(row[1])
			if "%s" in t:
				var v := ""
				if p.has("dt"): v = str(p.dt)
				elif p.has("ab"): v = str(AB_NAMES.get(str(p.ab), p.ab))
				elif p.has("spell"): v = str(Data.spell(str(p.spell)).get("name", p.spell))
				t = t % v
			return t
	return ""

## What an artifact's properties add while it is attuned (CS.collect calls this for Inventory.magic_mods).
static func collect(e: Dictionary, out: Dictionary) -> void:
	var art = e.get("art", null)
	if not art is Dictionary:
		return
	for p in art.get("props", []):
		match str(p.get("k", "")):
			"resist":
				if not str(p.dt) in out.resist:
					out.resist.append(str(p.dt))
			"vuln":
				if not str(p.dt) in out.vulnerable:
					out.vulnerable.append(str(p.dt))
			"darkvision": out.darkvision = maxi(int(out.darkvision), 60)
			"keen": out.passive = int(out.passive) + 2
			"warded": out.saves = int(out.saves) + 1
			"doomed": out.saves = int(out.saves) - 1
			"guard": out.ac = int(out.ac) + 1
			"exposed": out.ac = int(out.ac) - 1
			"dull": out.checks = int(out.checks) - 1
			"drain": out.hp_level = int(out.hp_level) - 1
			"swift": out.speed_bonus = int(out.get("speed_bonus", 0)) + 10
			"score":
				if not out.has("add24"):
					out.add24 = {}
				out.add24[str(p.ab)] = int(out.add24.get(str(p.ab), 0)) + 2
			"weak":
				if not out.has("add_score"):
					out.add_score = {}
				out.add_score[str(p.ab)] = int(out.add_score.get(str(p.ab), 0)) - 2
	# A read Book: Wisdom +2 (Exalted Deeds) or the reader's best mind score +2 (Vile Darkness), to 24 at most.
	var bk = Inventory.def(e).get("art", {}).get("book", null)
	if bk is Dictionary and str(e.get("book_ab", "")) != "":
		if not out.has("add24"):
			out.add24 = {}
		out.add24[str(e.book_ab)] = int(out.add24.get(str(e.book_ab), 0)) + 2
	# The Hand and the Eye together: immune to poison.
	if str(e.get("id", "")) == "eye_of_vecna" and e.get("both_vecna", false):
		if not "poison" in out.immune:
			out.immune.append("poison")
		if not "vecna_both" in out.tags:
			out.tags.append("vecna_both")

## The properties of every artifact `c` is attuned to.
static func props_of(c: Dictionary) -> Array:
	var out: Array = []
	for e in Inventory.list(c):
		if e.get("art", null) is Dictionary and e.get("att", false) and str(e.get("in", "")) == "":
			out.append_array(e.art.get("props", []))
	return out

## The lines an artifact's card adds: its properties (once known) and how it can be destroyed.
static func describe(e: Dictionary, dm := false) -> String:
	var d := Inventory.def(e)
	var art = d.get("art", null)
	if not art is Dictionary:
		return ""
	var bits: PackedStringArray = []
	var props: Array = e.get("art", {}).get("props", []) if e.get("art", null) is Dictionary else []
	if not props.is_empty() and (dm or e.get("att", false) or e.get("art_known", false)):
		var lines: PackedStringArray = []
		for p in props:
			lines.append(prop_text(p))
		bits.append("Its properties: " + "; ".join(lines) + ".")
	elif not props.is_empty():
		bits.append("Its other properties show themselves once it is attuned.")
	if str(art.get("destroy", "")) != "":
		bits.append("Destroying it: " + str(art.destroy))
	return " ".join(bits)

static func vecna_bound(c: Dictionary) -> bool:
	for e in Inventory.list(c):
		if str(e.get("id", "")) in ["hand_of_vecna", "eye_of_vecna"] and e.get("att", false):
			return true
	return false

## After `c` attunes to `e`: an artifact grafts, turns its bearer, tests them, and shows its properties.
static func after_attune(eng, c: Dictionary, e: Dictionary) -> void:
	var d := Inventory.def(e)
	var art = d.get("art", null)
	var id := str(d.get("id", ""))
	if not art is Dictionary:
		return
	# The Wand of Orcus tests whoever reaches for it (DC 17 Constitution: 10d6 necrotic, or death and undeath).
	var asv = art.get("attune_save", null)
	if asv is Dictionary:
		eng.log_line("[color=#c9a0ff]%s closes a hand on the %s, and death looks back.[/color]" % [eng.nm(c), Inventory.display_name(e)])
		if eng.saving_throw(c, str(asv.get("ab", "con")), int(asv.get("dc", 17)), {}, {"magic": true}):
			eng.apply_damage(c, [{"amount": int(Dice.roll(str(asv.get("pass", "10d6"))).total), "type": str(asv.get("type", "necrotic"))}], {}, {"magic": true})
		else:
			e.erase("att")
			e.erase("att_by")
			eng.log_line("[color=#ff6b5b][b]☠ The wand's will snuffs %s out.[/b][/color]" % eng.nm(c))
			var at: Vector2i = c.get("pos", Vector2i.ZERO)
			c.hp = 0
			eng._kill(c, "slain by the Wand of Orcus")
			c.body_gone = true
			var z: Dictionary = Inventory.WM.foe(eng, "zombie", at, "%s (risen)" % str(c.name))
			if not z.is_empty():
				eng.log_line("  What was %s rises again as a zombie." % eng.nm(c))
			return
		if not eng.alive(c) or int(c.get("hp", 0)) <= 0:
			e.erase("att")
			return
	if str(art.get("graft", "")) != "":
		eng.log_line("[color=#c9a0ff]☠ %s gives up their %s, and the %s takes its place, living and terrible. It will not come off while they live.[/color]" % [eng.nm(c), str(art.graft), Inventory.display_name(e)])
	if str(art.get("align", "")) != "":
		eng.shift_alignment(c, str(art.align), "artifact:" + id, "the %s" % Inventory.display_name(e))
	if art.get("dwarf_curse", false) and not str(c.get("race", "")).to_lower().contains("dwarf"):
		eng.log_line("[color=#c9a0ff]The axe's curse settles on %s: a beard thickens, the voice deepens, and gold begins to call.[/color]" % eng.nm(c))
	# Both relics of Vecna: immune to poison and disease, never surprised.
	var hand := Inventory.CS._held(c, "hand_of_vecna")
	var eye := Inventory.CS._held(c, "eye_of_vecna")
	if not hand.is_empty() and not eye.is_empty():
		eye.both_vecna = true
		eng.log_line("[color=#c9a0ff]Hand and Eye are one again in %s: poison and disease can't touch them, and nothing takes them by surprise.[/color]" % eng.nm(c))
	var props: Array = e.get("art", {}).get("props", []) if e.get("art", null) is Dictionary else []
	if not props.is_empty():
		e.art_known = true
		var lines: PackedStringArray = []
		for p in props:
			lines.append(prop_text(p))
		eng.log_line("[color=#ffd166]The %s's powers wake in %s: %s.[/color]" % [Inventory.display_name(e), eng.nm(c), "; ".join(lines)])

static func after_unattune(eng, c: Dictionary, e: Dictionary) -> void:
	var art = Inventory.def(e).get("art", null)
	if art is Dictionary and str(art.get("align", "")) != "":
		eng.restore_alignment(c, "artifact:" + str(e.get("id", "")))
	e.erase("both_vecna")

## The start of `c`'s turn: an artifact's regeneration.
static func turn_start(eng, c: Dictionary) -> void:
	if int(c.get("hp", 0)) < 1 or not c.get("inventory", null) is Array:
		return
	for p in props_of(c):
		if str(p.get("k", "")) == "regen" and int(c.hp) < int(c.get("max_hp", c.hp)):
			eng.heal_creature(c, int(Dice.roll("1d6").total), c, "an artifact's power")
			break

## A long rest ends: an artifact's weariness.
static func long_rest(eng, c: Dictionary) -> void:
	for p in props_of(c):
		if str(p.get("k", "")) == "weary" and eng.alive(c):
			eng.log_line("The artifact drains %s as they rest (DC 15 Constitution)." % eng.nm(c))
			if not eng.saving_throw(c, "con", 15, {}, {"magic": true}):
				c.exhaustion = mini(6, int(c.get("exhaustion", 0)) + 1)
				eng.log_line("  %s wakes with a level of exhaustion (%d)." % [eng.nm(c), int(c.exhaustion)])

# ================================================================ actions

## The actions an item with "af" powers (or once-a-dawn spells) gives `c`.
static func actions(eng, c: Dictionary, e: Dictionary, fx: Dictionary, out: Array) -> void:
	var d := Inventory.def(e)
	var desc := str(d.get("desc", ""))
	var chg := int(e.get("charges", 0))
	for act in fx.get("af", []):
		var k := str(act.get("kind", ""))
		var label := str(act.get("name", Inventory.display_name(e)))
		var a: Dictionary = {}
		match k:
			"fissure":
				if not Inventory.active(e):
					continue
				a = _mk(eng, e, k, "%s (%d charge%s)" % [label, chg, "" if chg == 1 else "s"], "action", "enemy", FISSURE_RANGE, desc)
				a.target = "creature"
				if chg <= 0:
					_off(a, "No charges left")
			"set_sphere":
				a = _mk(eng, e, k, label, "action", "point", 5, desc)
			"deck":
				a = _mk(eng, e, k, label, "action", "self", 0, desc)
				var left: Array = e.get("cards", [])
				if not eng.alive(c) or int(c.get("hp", 0)) <= 0:
					continue
				if str(c.id) in e.get("drawn_by", []):
					_off(a, "You have already drawn from this deck")
				elif left.is_empty():
					_off(a, "The deck is empty")
				elif not eng.s.get("deck_wait", []).filter(func(w): return str(w.get("uid", "")) == str(e.uid)).is_empty():
					_off(a, "Waiting for the DM")
				a.choices = [["1", "Draw 1 card"], ["2", "Draw 2 cards"], ["3", "Draw 3 cards"], ["4", "Draw 4 cards"]]
				a.choice_key = "n"
				a.choice_title = "Deck of Many Things: declare how many cards you will draw. Some cards make a hero; some can imprison or kill you for good. (The DM is warned.)"
			"call_undead":
				if not Inventory.active(e):
					continue
				a = _mk(eng, e, k, label, "action", "point", 30, "Call up skeletons and zombies from the ground (up to twelve here) to serve you for an hour. Once each dawn.")
				if e.get("undead_used", false):
					_off(a, "Used: again at dawn")
			"control_dragons":
				if not Inventory.active(e):
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, "A DC 15 Charisma check: on a success every dragon on the map makes a DC 18 Wisdom save or is charmed by you for an hour and fights at your side; on a failure the orb charms you for an hour. Once each dawn.")
				if e.get("orb_used", false):
					_off(a, "Used: again at dawn")
			"call_dragons":
				if not Inventory.active(e):
					continue
				a = _mk(eng, e, k, label, "action", "self", 0, "Every dragon within 40 miles hears the orb's call, and comes. Not as a friend.")
			"read_book":
				a = _mk(eng, e, k, label, "action", "self", 0, "Eight hours of study (the calendar moves on). %d hours over no more than %d days attunes you to it." % [BOOK_HOURS, BOOK_DAYS])
				if e.get("att", false):
					continue
				var rd: Dictionary = e.get("reading", {}) if e.get("reading", null) is Dictionary else {}
				if not rd.is_empty() and str(rd.get("cid", "")) == str(c.id):
					a.name = "%s (%d of %d hours)" % [label, int(rd.get("h", 0)), BOOK_HOURS]
				if _combat(eng):
					_off(a, "Not in a fight")
				elif not eng.resting().is_empty():
					_off(a, "Finish the rest first")
			"halo":
				if not e.get("att", false):
					continue
				var on := not _fx_of(c, "exalted_halo").is_empty()
				a = _mk(eng, e, k, ("Dismiss the halo" if on else "Call up the halo"), "action", "self", 0, "A halo of bright light (10 feet, dim 10 more). While it shines, fiends and undead within its bright light attack you at disadvantage.")
			"wish":
				a = _mk(eng, e, k, "Wish (Moon card, %d left)" % chg, "action", "self", 0, "Speak a wish: it copies a spell of 8th level or lower, cast next with no slot and no components.")
				a.choices = eng.wish_choices(8)
				a.choice_key = "spell"
				a.choice_title = "Moon card: which spell does the wish copy?"
				if chg <= 0:
					_off(a, "No wishes left")
				elif str(c.get("wish_spell", "")) != "":
					_off(a, "A wish is already spoken: cast the spell")
		if not a.is_empty():
			out.append(a)
	# Spells an artifact (or its random properties) casts once each dawn.
	if Inventory.active(e):
		for cs in daily_casts(e):
			var sid := str(cs.get("spell", ""))
			var sp := Data.spell(sid)
			if sp.is_empty():
				continue
			var used: Array = e.get("daily_used", [])
			if sp.get("combat", null) is Dictionary:
				var cinfo := {"multi": true, "dc": int(cs.get("dc", 0)) if int(cs.get("dc", 0)) > 0 else null, "label": str(cs.get("label", "artifact")), "level": int(cs.get("level", 0))}
				var ca: Dictionary = Inventory._cast_action(eng, c, e, sid, maxi(int(sp.get("level", 0)), int(cs.get("level", 0))), cinfo)
				if ca.is_empty():
					continue
				ca.af_daily = sid
				ca.name = "%s (%s, %s)" % [str(sp.name), Inventory.display_name(e), "at will" if int(sp.get("level", 0)) == 0 else "once a dawn"]
				if int(sp.get("level", 0)) > 0 and sid in used:
					_off(ca, "Used: again at dawn")
				elif not ca.get("enabled", true) and (str(ca.get("reason", "")).contains("charge") or str(ca.get("reason", "")).contains("slot")):
					ca.enabled = true   # a once-a-dawn spell needs no charge and no slot
					ca.reason = ""
				out.append(ca)
			else:
				var na := _mk(eng, e, "n:" + sid, "%s (%s, once a dawn)" % [str(sp.name), Inventory.display_name(e)], "action", "self", 0, str(sp.get("summary", "")))
				if sid in used:
					_off(na, "Used: again at dawn")
				out.append(na)

## The once-a-dawn spells an entry casts: its data's "daily" list and its rolled properties.
static func daily_casts(e: Dictionary) -> Array:
	var out: Array = []
	for cs in Inventory.effects(e).get("daily", []):
		out.append(cs)
	if e.get("art", null) is Dictionary and e.get("att", false):
		for p in e.art.get("props", []):
			if str(p.get("spell", "")) != "":
				out.append({"spell": str(p.spell), "dc": 0, "label": "artifact"})
	return out

## A once-a-dawn spell was cast (Inventory.spend_for_cast).
static func spend_daily(_eng, _c: Dictionary, e: Dictionary, a: Dictionary) -> bool:
	var sid := str(a.get("af_daily", ""))
	if int(Data.spell(sid).get("level", 0)) == 0:
		return true
	var used: Array = e.get("daily_used", [])
	if sid in used:
		return false
	used.append(sid)
	e.daily_used = used
	return true

## Dawn: once-a-dawn powers come back.
static func dawn(e: Dictionary) -> void:
	e.erase("daily_used")
	e.erase("undead_used")
	e.erase("orb_used")

## Actions not tied to one carried item: steering a Sphere of Annihilation, reaching into a Bag of Devouring after
## someone.
static func global_actions(eng, c: Dictionary, out: Array) -> void:
	if not c.has("pos"):
		return
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) != "sphere" or not o.has("pos"):
			continue
		var d: int = eng.dist_to_cell(c, o.pos)
		var mine := str(o.get("ctrl", "")) == str(c.id)
		if mine and has_talisman(c):
			var lv := _gk(eng, "sphere_lift", "Levitate the Sphere (Talisman)", "action", "point", 60, "You control the sphere: the Talisman of the Sphere moves it %d feet with no check." % lift_ft(c))
			out.append(lv)
		var ca := _gk(eng, "sphere", "Control the Sphere of Annihilation", "action", "point", 60, "A DC %d Intelligence (Arcana) check%s: success moves it up to %d feet toward the point you choose; failure pulls it 10 feet toward you." % [SPHERE_DC, " (your talisman doubles your proficiency)" if has_talisman(c) else "", step_ft(c)])
		if d > SPHERE_CTRL:
			_off(ca, "Within 60 feet of it")
		out.append(ca)
		break
	for o in eng.all_combatants():
		if o.get("in_bag", null) is Dictionary and o.id != c.id and eng.alive(o):
			var holder: Dictionary = eng.C(str(o.in_bag.get("holder", "")))
			if not holder.is_empty() and holder.has("pos") and eng.dist(c, holder) <= 5:
				var pa := _gk(eng, "bag_pull", "Pull %s out of the bag" % str(o.name), "action", "self", 0, "Reach into the Bag of Devouring after them: a DC 20 Strength check, if the bag doesn't take you first.")
				pa.who = str(o.id)
				out.append(pa)

static func has_talisman(c: Dictionary) -> bool:
	return not Inventory.CS._held(c, "talisman_of_the_sphere").is_empty()

static func step_ft(c: Dictionary) -> int:
	return maxi(5, 5 * int(c.get("mods", {}).get("int", 0)))

static func lift_ft(c: Dictionary) -> int:
	return maxi(10, 10 + 10 * int(c.get("mods", {}).get("int", 0)))

# ================================================================ running them

static func execute(eng, c: Dictionary, a: Dictionary, targets: Array, cell: Vector2i, parts: PackedStringArray) -> bool:
	var picked: Dictionary = a.get("picked", {}) if a.get("picked", null) is Dictionary else {}
	if parts[2] == "-":
		return _global(eng, c, parts[3], a, targets, cell)
	var e := Inventory.find(c, parts[2])
	if e.is_empty() or parts.size() < 4:
		return false
	var k := parts[3]
	if k == "n":
		var sid := parts[4] if parts.size() > 4 else ""
		var used: Array = e.get("daily_used", [])
		if sid in used:
			return false
		if _combat(eng):
			eng.pay(c, "action")
		used.append(sid)
		e.daily_used = used
		eng.log_line("%s calls on the %s: [b][color=#c8a0ff]%s[/color][/b]. [color=#999](The DM resolves it.)[/color]" % [eng.nm(c), Inventory.display_name(e), str(Data.spell(sid).get("name", sid))])
		return true
	match k:
		"fissure":
			return _fissure(eng, c, e, targets)
		"set_sphere":
			if cell.x < 0 or eng.dist_to_cell(c, cell) > 5:
				return false
			eng.pay(c, "action")
			Inventory.take(c, str(e.uid), 1)
			c.gear_dirty = true
			place_sphere(eng, cell)
			eng.log_line("[color=#c9a0ff]%s lets the Sphere of Annihilation go: it hangs in the air, a hole in the world.[/color]" % eng.nm(c))
			return true
		"deck":
			var n := clampi(int(str(picked.get("n", "1"))), 1, 4)
			return deck_declare(eng, c, e, n)
		"call_undead":
			if e.get("undead_used", false):
				return false
			eng.pay(c, "action")
			e.undead_used = true
			var at: Vector2i = cell if cell.x >= 0 else c.pos
			var made: Array = []
			for i in 12:
				var o: Dictionary = eng.summon_creature(c, "skeleton" if i % 2 == 0 else "zombie", at, {"own_init": false, "dismissable": true})
				if o.is_empty():
					break
				made.append(o)
			Inventory.WM._timer(eng, c, made, HOUR, "The Wand of Orcus's dead")
			if _combat(eng):
				eng.enter_initiative(c, made)
			eng.log_line("[color=#c9a0ff]%s raises the Wand of Orcus: the ground splits and %d of the dead claw their way out to serve for an hour.[/color]" % [eng.nm(c), made.size()])
			return true
		"control_dragons":
			return _control_dragons(eng, c, e)
		"call_dragons":
			eng.pay(c, "action")
			eng.log_line("[color=#c9a0ff]%s lifts the Orb of Dragonkind and calls. Far off, things with great wings turn toward it.[/color]" % eng.nm(c))
			var dragons: Array = Data.monsters_sorted().filter(func(m): return str(m.get("type", "")) == "dragon" and float(m.get("cr", 0)) >= 8 and float(m.get("cr", 0)) <= maxf(10.0, float(c.get("level", 10))))
			if not dragons.is_empty() and c.has("pos"):
				var mid := str(dragons[randi() % dragons.size()].id)
				var dragon: Dictionary = Inventory.WM.foe(eng, mid, c.pos + Vector2i(12, -8), "")
				if not dragon.is_empty():
					eng.log_line("[color=#ff6b5b]  %s answers the call, and it is not pleased.[/color]" % eng.nm(dragon))
			return true
		"read_book":
			return read_book(eng, c, e)
		"halo":
			eng.pay(c, "action")
			if not _fx_of(c, "exalted_halo").is_empty():
				eng.remove_effects_where(c, func(x): return str(x.get("tag", "")) == "exalted_halo")
				eng.log_line("%s's halo fades." % eng.nm(c))
			else:
				eng.add_effect(c, {"name": "Halo (Book of Exalted Deeds)", "tag": "exalted_halo", "src": c.id, "light": {"bright": 10, "dim": 10}})
				eng.log_line("[color=#fff2a8]A halo of soft light shines around %s.[/color]" % eng.nm(c))
			return true
		"wish":
			var wsp := str(picked.get("spell", ""))
			if wsp == "" or Data.spell(wsp).is_empty() or str(c.get("wish_spell", "")) != "" or int(e.get("charges", 0)) <= 0:
				return false
			c.wish_spell = wsp
			c.wish_src = str(e.uid)
			eng.log_line("%s speaks a wish granted by the Moon: %s is theirs to cast once, with its action, no slot and no components." % [eng.nm(c), str(Data.spell(wsp).get("name", wsp))])
			return true
	return false

## A Moon-card wish was cast (Inventory.spend_wish).
static func wish_spent(eng, c: Dictionary, e: Dictionary) -> void:
	e.charges = maxi(0, int(e.get("charges", 0)) - 1)
	eng.log_line("  The wish is granted (%d left)." % int(e.charges))
	if int(e.charges) <= 0:
		Inventory.take(c, str(e.uid), 1)
		c.gear_dirty = true

static func _global(eng, c: Dictionary, k: String, a: Dictionary, targets: Array, cell: Vector2i) -> bool:
	match k:
		"sphere", "sphere_lift":
			var o := sphere_near(eng, c)
			if o.is_empty() or cell.x < 0:
				return false
			eng.pay(c, "action")
			if k == "sphere_lift" and str(o.get("ctrl", "")) == str(c.id) and has_talisman(c):
				move_sphere(eng, o, cell, lift_ft(c))
				return true
			var bonus := 0
			if has_talisman(c):
				bonus = int(c.get("prof", 2))
			var r: Dictionary = eng.ability_check(c, {"skill": "arcana", "dc": SPHERE_DC, "label": "Arcana (control the sphere)", "mod": bonus})
			if bool(r.get("ok", false)):
				o.ctrl = str(c.id)
				eng.log_line("%s bends the sphere to their will." % eng.nm(c))
				move_sphere(eng, o, cell, step_ft(c))
			else:
				o.erase("ctrl")
				eng.log_line("[color=#ff9c8f]The sphere slips %s's grasp and drifts toward them![/color]" % eng.nm(c))
				move_sphere(eng, o, c.pos, 10)
			return true
		"bag_pull":
			var t: Dictionary = eng.C(str(a.get("who", "")))
			if t.is_empty():
				for o in eng.all_combatants():
					if o.get("in_bag", null) is Dictionary and o.id != c.id:
						t = o
						break
			if t.is_empty():
				return false
			eng.pay(c, "action")
			Inventory.CS.pull_out(eng, c, t)
			return true
	return false

# ================================================================ talismans

## The kind of creature a talisman spares: "good" / "evil" for the alignment code.
static func _kind_of(code: String) -> String:
	var m := Rules.moral_axis(Rules.alignment_code(code))
	if m == "g":
		return "good"
	if m == "e":
		return "evil"
	return "neutral"

## What touching talisman `e` does to `c` (an amount of damage and its type), or [] when it spares them.
static func talisman_burn(c: Dictionary, e: Dictionary) -> Array:
	var tl = Inventory.effects(e).get("talisman", null)
	if not tl is Dictionary:
		return []
	var k := _kind_of(Rules.alignment_of(c))
	if k == str(tl.get("keep", "")):
		return []
	var dice := str(tl.get("worse_dice", "8d6")) if k == str(tl.get("worse", "")) else str(tl.get("dice", "6d6"))
	return [{"amount": int(Dice.roll(dice).total), "type": str(tl.get("dtype", "radiant"))}]

## The end of a turn: a talisman sears the wrong hands that carry it.
static func end_turn(eng, c: Dictionary) -> void:
	if not c.get("inventory", null) is Array or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
		return
	for e in Inventory.list(c):
		var parts := talisman_burn(c, e)
		if not parts.is_empty():
			eng.log_line("[color=#ff9c8f]The %s sears %s.[/color]" % [Inventory.display_name(e), eng.nm(c)])
			eng.apply_damage(c, parts, {}, {"magic": true})
			return

## After every request: someone who has just picked up a talisman of the other side is burned for touching it.
static func touch_check(eng) -> void:
	for c in eng.all_combatants():
		if not c.get("inventory", null) is Array or not eng.alive(c) or int(c.get("hp", 0)) <= 0:
			continue
		for e in Inventory.list(c):
			if not Inventory.effects(e).has("talisman") or str(e.get("touched", "")) == str(c.id):
				continue
			e.touched = str(c.id)
			var parts := talisman_burn(c, e)
			if not parts.is_empty():
				eng.log_line("[color=#ff9c8f]%s touches the %s, and it burns!%s[/color]" % [eng.nm(c), Inventory.display_name(e), " (Identify or no, it's no ordinary trinket.)" if Inventory.unknown(e) else ""])
				eng.apply_damage(c, parts, {}, {"magic": true})

static func _fissure(eng, c: Dictionary, e: Dictionary, targets: Array) -> bool:
	if int(e.get("charges", 0)) <= 0 or targets.is_empty():
		return false
	var t: Dictionary = targets[0] if targets[0] is Dictionary else eng.C(str(targets[0]))
	if t.is_empty() or not eng.alive(t) or eng.dist(c, t) > FISSURE_RANGE or not eng.can_see(c, t):
		return false
	eng.pay(c, "action")
	e.charges = int(e.charges) - 1
	c.gear_dirty = true
	var tl: Dictionary = Inventory.effects(e).get("talisman", {})
	var want := str(tl.get("smite", "evil"))
	var tname := Inventory.display_name(e)
	if _kind_of(Rules.alignment_of(t)) == want and not t.get("flying", false) and int(t.get("fly", 0)) <= 0:
		eng.log_line("[color=#ffb070]%s raises the %s: a flaming fissure opens under %s![/color]" % [eng.nm(c), tname, eng.nm(t)])
		if not eng.saving_throw(t, "dex", FISSURE_DC, c, {"magic": true}):
			t.body_gone = true
			t.hp = 0
			eng.log_line("[color=#ff6b5b][b]%s falls into the fissure and is destroyed, leaving no remains.[/b][/color]" % eng.nm(t))
			eng._kill(t, "swallowed by the fissure")
		else:
			eng.log_line("  %s leaps clear as the fissure grinds shut." % eng.nm(t))
	else:
		eng.log_line("%s raises the %s toward %s, but nothing happens: the talisman doesn't judge them its foe." % [eng.nm(c), tname, eng.nm(t)])
	if int(e.charges) <= 0:
		Inventory.take(c, str(e.uid), 1)
		eng.log_line("  [color=#ffd166]Its last charge spent, the %s %s.[/color]" % [tname, "disperses into golden specks of light" if want == "evil" else "dissolves into foul-smelling slime"])
	return true

# ================================================================ the Sphere of Annihilation

static func place_sphere(eng, cell: Vector2i) -> Dictionary:
	var o := MapObjects.make("sphere", cell, eng.cell(cell), {"name": "Sphere of Annihilation"})
	return MapObjects.place(eng, o)

static func sphere_near(eng, c: Dictionary) -> Dictionary:
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) == "sphere" and o.has("pos") and eng.dist_to_cell(c, o.pos) <= SPHERE_CTRL + 60:
			return o
	return {}

## Move sphere `o` up to `ft` feet toward `to`, square by square. A creature whose square it enters makes a DC 13
## Dexterity save or takes 4d10 force damage; loose things it passes through are gone. It stops at a wall.
static func move_sphere(eng, o: Dictionary, to: Vector2i, ft: int) -> void:
	var steps := ft / 5
	var hit := {}
	for i in steps:
		var cur: Vector2i = o.pos
		if cur == to:
			break
		var dx := signi(to.x - cur.x)
		var dy := signi(to.y - cur.y)
		var nxt := cur + Vector2i(dx, dy)
		if eng.cell(nxt) == EngineBase.WALL:
			break
		o.pos = nxt
		for t in eng.all_combatants():
			if not eng.alive(t) or not t.has("pos") or hit.has(t.id) or t.pos != nxt:
				continue
			hit[t.id] = true
			if eng.saving_throw(t, "dex", SPHERE_SAVE, {}, {"magic": true}):
				eng.log_line("  %s twists away from the sphere." % eng.nm(t))
			else:
				eng.log_line("[color=#ff6b5b]  The sphere touches %s![/color]" % eng.nm(t))
				eng.apply_damage(t, [{"amount": int(Dice.roll("4d10").total), "type": "force"}], {}, {"magic": true})
		for x in MapObjects.list(eng.s).duplicate():
			if x != o and x.has("pos") and x.pos == nxt and str(x.get("k", "")) in ["pile", "item", "crate", "barrel", "chest", "rock", "bottle", "branch", "chair", "torch"]:
				MapObjects.remove(eng, x)
				eng.log_line("  The sphere swallows the %s." % str(MapObjects.KINDS.get(str(x.k), {}).get("name", "thing")).to_lower())
	eng.fx("burst", o.pos, o.pos, "#3a1a4a", [], "")

# ================================================================ the Books

## Eight hours with a Book. A reader of the wrong heart pays for it; 80 hours within ten days attunes a worthy one.
static func read_book(eng, c: Dictionary, e: Dictionary) -> bool:
	var d := Inventory.def(e)
	var bk: Dictionary = d.get("art", {}).get("book", {})
	if _combat(eng) or not eng.resting().is_empty() or e.get("att", false):
		return false
	var k := _kind_of(Rules.alignment_of(c))
	var name := str(d.get("name", "book"))
	if k != str(bk.get("keep", "good")):
		eng.pass_time(HOUR)
		if str(bk.get("bad_dice", "")) != "":
			eng.log_line("[color=#ff6b5b]%s opens the %s, and its words burn like the sun.[/color]" % [eng.nm(c), name])
			eng.apply_damage(c, [{"amount": int(Dice.roll(str(bk.bad_dice)).total), "type": str(bk.get("bad_type", "radiant"))}], {}, {"magic": true, "true": true})
		var turn = bk.get("turn", null)
		if turn is Dictionary:
			eng.log_line("[color=#c9a0ff]%s reads from the %s, and the words crawl into their mind.[/color]" % [eng.nm(c), name])
			if not eng.saving_throw(c, str(turn.get("ab", "cha")), int(turn.get("dc", 16)), {}, {"magic": true}):
				var code := str(turn.get("code", "ne"))
				c.alignment = code
				if c.get("align_shift", null) is Dictionary:
					c.align_shift.was = code
				c.align_dirty = true
				eng.log_line("[color=#c9a0ff]⚖ %s's alignment becomes %s, for good.[/color]" % [eng.nm(c), Rules.alignment_name(code).to_lower()])
		return true
	var info := Inventory.combatant_info(c)
	info.book = true
	var why := Inventory.attune_problem(c, e, info)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var now := _clock(eng)
	var rd: Dictionary = e.get("reading", {}) if e.get("reading", null) is Dictionary else {}
	if not rd.is_empty() and (str(rd.get("cid", "")) != str(c.id) or now - int(rd.get("t0", now)) > BOOK_DAYS * DAY):
		rd = {}
	if rd.is_empty():
		rd = {"h": 0, "t0": now, "cid": str(c.id)}
	rd.h = int(rd.h) + BOOK_SESSION
	e.reading = rd
	eng.pass_time(BOOK_SESSION * HOUR)
	c.gear_dirty = true
	if int(rd.h) < BOOK_HOURS:
		eng.log_line("%s studies the %s for eight hours (%d of %d)." % [eng.nm(c), name, int(rd.h), BOOK_HOURS])
		return true
	e.erase("reading")
	e.att = true
	var add = bk.get("add", null)
	if add is Dictionary and not add.is_empty():
		e.book_ab = str(add.keys()[0])
	elif bk.get("add_best", null) is Array:
		var best := "cha"
		for ab in bk.add_best:
			if int(c.get("scores", {}).get(str(ab), 10)) > int(c.get("scores", {}).get(best, 10)):
				best = str(ab)
		e.book_ab = best
	eng.log_line("[color=#ffd166]%s closes the %s after eighty hours: it is theirs now. Their %s rises by 2.[/color]" % [eng.nm(c), name, AB_NAMES.get(str(e.get("book_ab", "wis")), "Wisdom")])
	Inventory.CS.after_attune(eng, c, e)
	return true

# ================================================================ the Orb's dragons

static func _control_dragons(eng, c: Dictionary, e: Dictionary) -> bool:
	if e.get("orb_used", false):
		return false
	eng.pay(c, "action")
	e.orb_used = true
	var r: Dictionary = eng.ability_check(c, {"ability": "cha", "dc": 15, "label": "Charisma (master the orb)"})
	if not bool(r.get("ok", false)):
		eng.add_effect(c, {"name": "Charmed by the Orb of Dragonkind", "tag": "orb_charm", "src": c.id, "cond": "charmed", "rounds": HOUR})
		eng.log_line("[color=#c9a0ff]The orb's will is the stronger: %s is charmed by it for an hour.[/color]" % eng.nm(c))
		return true
	var n := 0
	for t in eng.all_combatants():
		if not eng.alive(t) or str(t.get("type", "")).to_lower() != "dragon" or not eng.hostile(c, t):
			continue
		if eng.saving_throw(t, "wis", 18, c, {"magic": true, "cond": "charmed"}):
			eng.log_line("  %s resists the orb." % eng.nm(t))
			continue
		t.orb_was = str(t.get("team", "enemy"))
		t.team = str(c.get("team", "party"))
		t.owner = int(c.get("owner", 1))
		eng.add_effect(t, {"name": "Charmed by the Orb", "tag": "orb_dragon", "src": c.id, "cond": "charmed", "rounds": HOUR, "tick_cid": t.id, "tick_on": "start"})
		n += 1
		eng.log_line("[color=#ffd166]  %s bows its great head to %s.[/color]" % [eng.nm(t), eng.nm(c)])
	if n == 0:
		eng.log_line("%s masters the orb. No dragon is near enough to feel it." % eng.nm(c))
	eng.refresh_teams()
	return true

# ================================================================ the Deck of Many Things

## `c` declares `n` draws from the deck. In a game the DM runs, the DM is warned first (Session "dm_deck").
static func deck_declare(eng, c: Dictionary, e: Dictionary, n: int) -> bool:
	if str(c.id) in e.get("drawn_by", []) or e.get("cards", []).is_empty():
		return false
	if Inventory.WM.dm_picks(eng):
		var w: Array = eng.s.get("deck_wait", [])
		if w.any(func(x): return str(x.get("uid", "")) == str(e.uid)):
			return false
		w.append({"id": eng.new_id("dk"), "cid": str(c.id), "uid": str(e.uid), "n": n})
		eng.s.deck_wait = w
		eng.log_line("[color=#c8b0ff]🂠 %s means to draw %d card%s from the Deck of Many Things. The DM is warned.[/color]" % [eng.nm(c), n, "" if n == 1 else "s"])
		return true
	deck_draw(eng, c, e, n)
	return true

## The DM's answer (Session "dm_deck"): let the draw happen, or stop it.
static func dm_deck(eng, id: String, allow: bool) -> bool:
	var w: Array = eng.s.get("deck_wait", [])
	for i in w.size():
		if str(w[i].get("id", "")) != id:
			continue
		var x: Dictionary = w[i]
		w.remove_at(i)
		var c: Dictionary = eng.C(str(x.get("cid", "")))
		var e := Inventory.find(c, str(x.get("uid", ""))) if not c.is_empty() else {}
		if not allow or c.is_empty() or e.is_empty():
			eng.log_line("[color=#c8b0ff]The DM stays the hand: no cards are drawn.[/color]")
			return true
		eng.log_line("[color=#c8b0ff]The DM lets the cards fall.[/color]")
		deck_draw(eng, c, e, int(x.get("n", 1)))
		return true
	return false

## Draw `n` cards (each takes effect at once; the Fool adds a draw). `force` (tests): the keys to draw, in order.
static func deck_draw(eng, c: Dictionary, e: Dictionary, n: int, force: Array = []) -> void:
	var drawn: Array = e.get("drawn_by", [])
	drawn.append(str(c.id))
	e.drawn_by = drawn
	var left := n
	var guard := 0
	eng.log_line("[color=#c8b0ff][b]🂠 %s draws from the Deck of Many Things (%d card%s).[/b][/color]" % [eng.nm(c), n, "" if n == 1 else "s"])
	while left > 0 and guard < 12:
		guard += 1
		var cards: Array = e.get("cards", [])
		if cards.is_empty() or not eng.alive(c):
			break
		var key: String = str(force.pop_front()) if not force.is_empty() else str(cards[randi() % cards.size()])
		left -= 1
		if key == "fool":
			left += 1
		card(eng, c, e, key)
		if legend(c).get("donjon", false) or legend(c).get("void", false):
			break
	c.gear_dirty = true

static func _flip(code: String) -> String:
	return {"lg": "ce", "ce": "lg", "ng": "ne", "ne": "ng", "cg": "le", "le": "cg", "ln": "cn", "cn": "ln"}.get(Rules.alignment_code(code), Rules.alignment_code(code))

## One card's magic on `c`.
static func card(eng, c: Dictionary, e: Dictionary, key: String) -> void:
	var row: Array = CARDS.get(key, ["?", ""])
	eng.log_line("[color=#ffd166]🂠 [b]%s[/b]: %s[/color]" % [str(row[0]), str(row[1])])
	var lg := legend(c)
	if key in ["fool", "jester"]:
		var cards: Array = e.get("cards", [])
		cards.erase(key)   # these two leave the deck once drawn
		e.cards = cards
	match key:
		"balance":
			var to := _flip(str(c.get("alignment", "")))
			if to != "" and to != str(c.get("alignment", "")):
				c.alignment = to
				if c.get("align_shift", null) is Dictionary:
					c.align_shift.was = _flip(str(c.align_shift.get("was", to)))
				c.align_dirty = true
				eng.log_line("[color=#c9a0ff]⚖ %s's alignment becomes %s.[/color]" % [eng.nm(c), Rules.alignment_name(to).to_lower()])
		"comet":
			lg.comet = true
		"donjon":
			lg.donjon = true
			reapply(eng, c)
		"euryale":
			if int(lg.get("fates", 0)) > 0:
				lg.erase("fates")
				eng.log_line("  The Fates turn the curse aside.")
			else:
				lg.euryale = true
		"fates":
			if lg.get("euryale", false):
				lg.erase("euryale")
				eng.log_line("  The Fates lift Euryale's curse from %s." % eng.nm(c))
			else:
				lg.fates = 1
		"flames":
			lg.devil = true
			var hunt: Array = eng.s.get("devil_hunt", [])
			hunt.append({"cid": str(c.id), "at": _clock(eng) + DAY * Dice.d(4)})
			eng.s.devil_hunt = hunt
		"fool":
			gain_xp(c, -10000)
		"gem":
			Inventory.add(c, "gem_1000", 50)
		"idiot":
			var loss := Dice.d(4) + 1
			_score(c, "int", -loss)
			eng.log_line("  %s's Intelligence drops by %d." % [eng.nm(c), loss])
		"jester":
			gain_xp(c, 10000)
		"key":
			var w := _key_weapon(c)
			if w != "":
				var it: Dictionary = Inventory.make_magic(RandomNumberGenerator.new(), w, false)
				var got := Inventory.add_entry(c, it)
				eng.log_line("  %s appears in %s's hands." % [Inventory.display_name(got), eng.nm(c)])
		"knight":
			var k := _knight(eng, c)
			if not k.is_empty():
				eng.log_line("  %s steps out of thin air and kneels: \"My sword is yours.\"" % eng.nm(k))
		"moon":
			var wishes := Dice.d(3)
			var mw := Inventory.add(c, "moon_wishes", 1)
			if not mw.is_empty():
				mw.charges = wishes
			eng.log_line("  %s is granted %d wish%s." % [eng.nm(c), wishes, "" if wishes == 1 else "es"])
		"rogue":
			eng.log_line("  [color=#999](The DM chooses who, and keeps it secret.)[/color]")
		"ruin":
			var purse := Inventory.coins(c)
			for k2 in purse:
				purse[k2] = 0
			for x in Inventory.list(c).duplicate():
				if str(Inventory.def(x).get("cat", "")) == "treasure":
					Inventory.list(c).erase(x)
		"skull":
			_avatar(eng, c)
		"star":
			var best := ""
			var bv := -1
			for ab in ABILITIES:
				var v := int(c.get("scores", {}).get(ab, 10))
				if v < 24 and v > bv:
					bv = v
					best = ab
			if best != "":
				_score(c, best, 2)
				eng.log_line("  %s's %s rises by 2." % [eng.nm(c), AB_NAMES[best]])
		"sun":
			gain_xp(c, 50000)
			var pool: Array = Data.items.values().filter(func(d): return Inventory.lootable(d) and str(d.get("type", "")) == "wondrous" and not d.get("cursed", false) and not is_artifact(d) and str(d.get("rarity", "")) in ["rare", "very_rare", "legendary"])
			if not pool.is_empty():
				var got2 := Inventory.add_entry(c, Inventory.make_magic(RandomNumberGenerator.new(), str(pool[randi() % pool.size()].id), false))
				eng.log_line("  %s appears in %s's hands." % [Inventory.display_name(got2), eng.nm(c)])
		"talons":
			var gone := 0
			for x in Inventory.list(c).duplicate():
				var d := Inventory.def(x)
				if Inventory.is_magic(d) and not is_artifact(d) and x != e:
					Inventory.list(c).erase(x)
					gone += 1
			eng.log_line("  %d magic item%s crumble%s to dust." % [gone, "" if gone == 1 else "s", "s" if gone == 1 else ""])
		"throne":
			lg.throne = true
		"vizier":
			lg.vizier = true
		"void":
			lg.void = true
			reapply(eng, c)
	c.gear_dirty = true

static func _score(c: Dictionary, ab: String, n: int) -> void:
	var lg := legend(c)
	if not lg.get("scores", null) is Dictionary:
		lg.scores = {}
	lg.scores[ab] = int(lg.scores.get(ab, 0)) + n
	if c.get("scores", null) is Dictionary:
		c.scores[ab] = clampi(int(c.scores.get(ab, 10)) + n, 1, 30)
		if c.get("mods", null) is Dictionary:
			c.mods[ab] = Rules.mod(int(c.scores[ab]))

static func _key_weapon(c: Dictionary) -> String:
	var pool: Array = Data.items.values().filter(func(d): return Inventory.lootable(d) and str(d.get("type", "")) == "weapon" and str(d.get("rarity", "")) in ["rare", "very_rare", "legendary"] \
		and not d.get("cursed", false) and not is_artifact(d) and not d.get("no_shop", false))
	pool.sort_custom(func(a, b): return str(a.id) < str(b.id))
	var fits: Array = pool.filter(func(d): return d.get("base_ids", []).any(func(b): return Inventory.WM.proficient_with(c, str(b))) or d.get("base_ids", []).is_empty())
	var use: Array = fits if not fits.is_empty() else pool
	return str(use[randi() % use.size()].id) if not use.is_empty() else ""

static func _knight(eng, c: Dictionary) -> Dictionary:
	if Data.monster("knight").is_empty() or not c.has("pos"):
		return {}
	var o: Dictionary = CombatantFactory.summoned(eng.new_id("s"), c, "knight")
	var spot: Vector2i = eng._free_spot_near(c.pos, 1)
	if spot.x < 0:
		return {}
	o.pos = spot
	o.vanishes = false
	o.owned = true
	o.own_init = true
	o.summary = "Knight, sworn to %s (Deck of Many Things)" % str(c.name)
	eng.s.combatants[o.id] = o
	if _combat(eng):
		eng.enter_initiative(c, [o])
	return o

## Skull: an avatar of death that fights the drawer alone (half the drawer's hit point maximum; AC 20).
static func _avatar(eng, c: Dictionary, for_who: Dictionary = {}) -> Dictionary:
	var who: Dictionary = c if for_who.is_empty() else for_who
	var o: Dictionary = Inventory.WM.foe(eng, "avatar_of_death", who.get("pos", Vector2i.ZERO), "Avatar of Death")
	if o.is_empty():
		return {}
	o.max_hp = maxi(1, int(who.get("max_hp", 20)) / 2)
	o.hp = o.max_hp
	o.avatar_of = str(who.id)
	o.bout_vs = str(who.id)
	o.no_loot = true
	eng.log_line("[color=#ff6b5b]☠ A skeletal figure in a tattered black robe rises beside %s, a spectral scythe in its hands. It has come for %s alone.[/color]" % [eng.nm(who), eng.nm(who)])
	if not _combat(eng):
		eng.start_combat([], [str(who.id), str(o.id)])
	return o

## Damage landed on `t` from `src`: an ally who strikes another's avatar of death calls up one of its own.
static func on_damaged(eng, t: Dictionary, src: Dictionary, _total: int) -> void:
	if str(t.get("avatar_of", "")) != "" and str(src.get("id", "")) != str(t.avatar_of) and src.get("kind", "") == "pc":
		var already: bool = eng.all_combatants().any(func(o): return str(o.get("avatar_of", "")) == str(src.id) and eng.alive(o))
		if not already:
			eng.log_line("[color=#ff6b5b]  %s meddles in another's doom...[/color]" % eng.nm(src))
			_avatar(eng, src, src)

## A creature dropped to 0 hit points: an avatar of death goes when it or its quarry falls (a quarry it dropped can't
## be brought back if they die of it); a devil of the Flames that falls frees its prey; the Comet.
static func on_zero(eng, t: Dictionary, src: Dictionary) -> void:
	for o in eng.all_combatants():
		if str(o.get("avatar_of", "")) == str(t.get("id", "")) and eng.alive(o):
			if str(src.get("id", "")) == str(o.id):
				t.avatar_doom = true
			eng._vanish(o, "The avatar of death lowers its scythe and fades: its work is done.")
	if str(t.get("avatar_of", "")) != "":
		eng._vanish(t, "The avatar of death comes apart into dust and shadow.")
	if str(t.get("devil_for", "")) != "":
		var prey: Dictionary = eng.C(str(t.devil_for))
		if not prey.is_empty():
			legend(prey).erase("devil")
			eng.log_line("[color=#ffd166]The devil that hunted %s is slain. The Flames are quenched.[/color]" % eng.nm(prey))
		var hunt: Array = eng.s.get("devil_hunt", [])
		eng.s.devil_hunt = hunt.filter(func(h): return str(h.get("cid", "")) != str(t.devil_for))
	var slg = src.get("legend", null)
	if slg is Dictionary and slg.get("comet", false) and t.get("kind", "") == "monster" and eng.hostile(src, t) and not t.get("vanishes", false):
		slg.erase("comet")
		src.xp_level = int(src.get("xp_level", 0)) + 1   # Session tops the sheet up to the next level
		src.gear_dirty = true
		eng.log_line("[color=#ffd166]☄ The Comet's promise: %s's victory over %s is worth a whole level of experience.[/color]" % [eng.nm(src), eng.nm(t)])

## Put back what the deck left on a creature rebuilt from its sheet (Donjon, the Void).
static func reapply(eng, c: Dictionary) -> void:
	var lg = c.get("legend", null)
	if not lg is Dictionary:
		return
	if lg.get("donjon", false) and _fx_of(c, "donjon").is_empty():
		var add := {"name": "Entombed (Donjon)", "tag": "donjon", "src": str(c.get("id", "")), "cond": "banished"}
		if eng != null:
			eng.add_effect(c, add)
		else:
			c.effects.append(add)
		c.hidden = true
	if lg.get("void", false) and _fx_of(c, "void").is_empty():
		var add2 := {"name": "Soul imprisoned (the Void)", "tag": "void", "src": str(c.get("id", "")), "cond": "incapacitated"}
		if eng != null:
			eng.add_effect(c, add2)
		else:
			c.effects.append(add2)

## The Fates: the blow that would drop `t` to 0 is unmade. True when it was.
static func fates_save(eng, t: Dictionary, total: int) -> bool:
	var lg = t.get("legend", null)
	if not lg is Dictionary or int(lg.get("fates", 0)) <= 0 or t.get("kind", "") != "pc":
		return false
	if int(t.get("hp", 0)) - total > 0:
		return false
	lg.erase("fates")
	eng.log_line("[color=#ffd166]✦ The Fates unmake the blow: for %s it never happened.[/color]" % eng.nm(t))
	return true

## Time passes: a devil of the Flames comes for its prey.
static func tick(eng) -> void:
	var hunt: Array = eng.s.get("devil_hunt", [])
	if hunt.is_empty() or _combat(eng):
		return
	var now := _clock(eng)
	for h in hunt:
		if int(h.get("at", 0)) > now or str(h.get("out", "")) != "" and not eng.C(str(h.out)).is_empty():
			continue
		var prey: Dictionary = eng.C(str(h.get("cid", "")))
		if prey.is_empty() or not prey.has("pos") or not eng.alive(prey):
			continue
		var dv: Dictionary = Inventory.WM.foe(eng, "bone_devil", prey.pos + Vector2i(6, 4), "")
		if dv.is_empty():
			h.at = now + DAY
			continue
		dv.devil_for = str(prey.id)
		h.out = str(dv.id)
		h.at = now + DAY * Dice.d(4)
		eng.log_line("[color=#ff6b5b]🔥 Brimstone on the wind: a bone devil has come for %s, as the Flames foretold.[/color]" % eng.nm(prey))

# ================================================================ artifact questlines (Adventure)

## The party's average level (Adventure: the heroes on the map).
static func party_level(s: Dictionary) -> int:
	var tot := 0
	var n := 0
	for c in s.get("combatants", {}).values():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and not c.get("dead", false):
			tot += int(c.get("level", 1))
			n += 1
	return tot / n if n > 0 else 1

## Artifacts already given out, or with a questline under way, in this world.
static func _claimed(s: Dictionary) -> Array:
	var out: Array = []
	var rec = s.get("stream", {}).get("artifacts", {})
	if rec is Dictionary:
		out.append_array(rec.keys())
	for q in Quests.list(s):
		var ch = q.get("art_chain", null)
		if ch is Dictionary and Quests.status_of(q) in Quests.OPEN:
			out.append(str(ch.get("art", "")))
	return out

## The artifact the seat `seat` (and `filter`) would offer now, or "".
static func offer_for(s: Dictionary, seat: String, filter: Dictionary) -> String:
	if not Adventure.on(s):
		return ""
	var lvl := party_level(s)
	var claimed := _claimed(s)
	for id in SEATS:
		var row: Dictionary = SEATS[id]
		if str(row.seat) != seat or id in claimed or lvl < int(row.min):
			continue
		if seat == "city" and not str(filter.get("people", "")) in row.get("people", []):
			continue
		if seat == "shrine" and str(filter.get("align", "")) != str(row.get("align", "")):
			continue
		# Armory chat 18: a finite world (World Painter) gives each artifact one seat (WorldSpec.seats): only there.
		if filter.has("where") and not WorldSpec.seat_ok(s.stream, id, str(filter.where)):
			continue
		return id
	return ""

## Whether Adventure NPC `o` has an artifact questline to offer (a city's leader, a tower's shade).
static func npc_offer(s: Dictionary, o: Dictionary) -> String:
	if not Adventure.on(s):
		return ""
	var role := str(o.get("role", ""))
	if role == "sage":
		return offer_for(s, "tower", {"where": "l:%s" % str(o.get("nid", "")).trim_prefix("a:tower:")})
	if role != "leader":
		return ""
	var nid := str(o.get("nid", ""))
	if not nid.begins_with("t"):
		return ""
	var town := Quests._town_of_npc(o)
	var st: Dictionary = s.stream
	if town == Adventure.NO_TOWN or Adventure.town_size(st, town) != "city":
		return ""
	return offer_for(s, "city", {"people": Adventure.town_people(st, town), "where": "t:%d,%d" % [town.x, town.y]})

## The artifact questline NPC (or shrine) `giver` offers: its first step, as a quest on offer. {} when nothing fits.
static func begin(s: Dictionary, art: String, giver: Dictionary, wp: Vector2) -> Dictionary:
	var chain := {"art": art, "step": 1, "n": ART_STEPS, "giver": str(giver.get("nid", "")), "giver_name": str(giver.get("name", "")), "wp": [int(wp.x), int(wp.y)],
		"town": str(giver.get("town", ""))}
	return step(s, chain)

## Task `chain.step` of an artifact questline, as a quest on offer.
static func step(s: Dictionary, chain: Dictionary) -> Dictionary:
	var st: Dictionary = s.stream
	var art := str(chain.art)
	var row: Dictionary = SEATS.get(art, {})
	var d := Data.item(art)
	var n := int(chain.get("n", ART_STEPS))
	var k := int(chain.get("step", 1))
	var last := k >= n
	var qid := Quests.next_id(s)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), art, k, qid, "artifact"])
	for i in 3:
		rng.randi()
	var c := Vector2(chain.wp[0], chain.wp[1])
	var lvl := maxi(int(row.get("min", 15)), party_level(s))
	var wp := Quests._wild_spot_at(st, c, rng, 70.0 + 30.0 * k, 140.0 + 40.0 * k)
	var group := _deadly(st, wp, rng, lvl, 2 if not last else 3)
	var mids: Array = group.get("mids", [])
	var aname := str(d.get("name", art))
	var q := {"id": qid, "kind": "artifact", "status": "offered", "giver": str(chain.giver), "giver_name": str(chain.giver_name), "town": str(chain.get("town", "")),
		"auto": true, "danger": lvl, "art_chain": chain.duplicate(true)}
	var wd := Vector2(wp) - c
	var where := "%s, about %s ft %s of here" % [Quests._terrain_word(st, wp), Inventory._thousands(int(round(wd.length() * 5.0 / 50.0)) * 50), Quests.compass(wd)]
	if last:
		var boss_mid := str(row.get("boss", "mummy_lord"))
		if Data.monster(boss_mid).is_empty():
			boss_mid = str(mids[0][0]) if not mids.is_empty() else "mummy_lord"
		var all: Array = [[boss_mid, 1]]
		for m in mids.slice(0, 2):
			all.append(m)
		var boss := "%s, %s" % [str(Data.monster(boss_mid).get("name", "the guardian")), str(row.get("keeper", "its keeper"))]
		q.target = {"kind": "kill", "wpos": [wp.x, wp.y], "mids": all, "boss": boss, "boss_mid": boss_mid}
		q.title = "The %s (%d of %d): its keeper" % [aname, k, n]
		q.goal = "Defeat %s in %s, and take the %s." % [boss, where, aname]
		q.intro = "\"It is there, in %s. %s holds it. Take it, if you can: and think hard, before you do, about what it will ask of you.\"" % [where, _cap(boss)]
		q.reward = {"gp": 0, "xp": Quests.reward_xp("grand", lvl, maxi(1, int(st.get("psize", 4)))), "items": [Inventory.make_magic(rng, art, false)]}
		q.done_text = "The %s is yours. Whatever it was made for, it has found new hands." % aname
	elif k == 1:
		if mids.is_empty():
			return {}
		q.target = {"kind": "fetch", "wpos": [wp.x, wp.y], "mids": mids, "item": "a fragment of the %s's legend" % aname}
		q.title = "The %s (%d of %d): the first sign" % [aname, k, n]
		q.goal = "Recover the lore of the %s from %s in %s." % [aname, Quests._group_text(mids), where]
		q.intro = _intro(art, str(chain.giver_name)) + " \"The first trace of it lies in %s, and %s keep it.\"" % [where, Quests._group_text(mids)]
		q.reward = {"gp": Quests.reward_gp("grand", lvl, rng), "xp": Quests.reward_xp("lair", lvl, maxi(1, int(st.get("psize", 4)))), "items": []}
		q.done_text = "\"So the stories are true.\" The trail leads on."
	else:
		if mids.is_empty():
			return {}
		q.target = {"kind": "kill", "wpos": [wp.x, wp.y], "mids": mids}
		q.title = "The %s (%d of %d): the road to it" % [aname, k, n]
		q.goal = "Break %s in %s: they bar the way." % [Quests._group_text(mids), where]
		q.intro = "\"%s stand between you and it, in %s. They must fall.\"" % [_cap(Quests._group_text(mids)), where]
		q.reward = {"gp": Quests.reward_gp("grand", lvl, rng), "xp": Quests.reward_xp("lair", lvl, maxi(1, int(st.get("psize", 4)))), "items": []}
		q.done_text = "\"The way is open. One thing more.\""
	q.art_chain.step = k
	return q

static func _intro(art: String, giver: String) -> String:
	match art:
		"hand_of_vecna", "eye_of_vecna":
			return "\"I was the last to study the Whispered One's relics, and they killed me for it. Find what is left of him, before worse hands do. Or take it yourself, if you are fool enough.\""
		"sword_of_kas":
			return "\"Kas's blade still hungers for its maker. Find it, and you will hold the one thing Vecna fears.\""
		"orb_of_dragonkind":
			return "\"The orb was ours, until a dragon took it from the old keep. %s will pay any price to have it back where no dragon can use it.\"" % _cap(giver)
		"axe_of_the_dwarvish_lords":
			return "\"The Axe of the first king. Our hold has waited a thousand years for someone worthy to bring it home.\""
		"book_of_exalted_deeds":
			return "\"The Book was stolen from the faithful. Bring it back into the light.\""
		"book_of_vile_darkness":
			return "\"There is a book that holds every evil ever done. The god wants it found: by you.\""
		"wand_of_orcus":
			return "\"The Prince of the Undead lost his wand in this world. The god would see it in your hand, and death with it.\""
	return "\"There is a thing of legend to be found.\""

## A monster group for an artifact quest at level `lvl` (difficulty 2 hard, 3 deadly), wherever it is.
static func _deadly(st: Dictionary, wp: Vector2i, rng: RandomNumberGenerator, lvl: int, diff: int) -> Dictionary:
	var ck := Vector2i(floori(float(wp.x) / MapStream.CHUNK), floori(float(wp.y) / MapStream.CHUNK))
	var cfg := Adventure.foe_config(st, ck, rng)
	var party: Array = []
	for p in cfg.party:
		var q: Dictionary = (p as Dictionary).duplicate(true)
		q.level = lvl
		party.append(q)
	cfg.party = party
	cfg.level = lvl
	cfg.difficulty = mini(diff, 2)
	cfg.composition = "boss"
	cfg.match_habitat = false
	cfg.no_aquatic = true
	cfg.max_monsters = 6
	var enc := EncounterBuilder.build(cfg, rng)
	var mids: Array = []
	for p in enc.get("picks", []):
		mids.append([str(p.mid), int(p.count)])
	mids.sort_custom(func(a, b): return EncounterBuilder.monster_xp(Data.monster(a[0])) > EncounterBuilder.monster_xp(Data.monster(b[0])))
	return {"mids": mids, "level": lvl}

## A step of an artifact questline was handed in: the next starts at once; the last gives the artifact and marks it
## taken for this world.
static func advance(eng, q: Dictionary) -> void:
	var s: Dictionary = eng.s
	var chain: Dictionary = q.art_chain
	var k := int(chain.get("step", 1))
	if k < int(chain.get("n", ART_STEPS)):
		var nc: Dictionary = chain.duplicate(true)
		nc.step = k + 1
		var nq := step(s, nc)
		if not nq.is_empty():
			nq.status = "active"
			if q.has("by"):
				nq.by = str(q.by)
			Quests.list(s).append(nq)
			eng.log_line("[color=#ffd166]📜 [b]%s[/b][/color]" % str(nq.title).replace("[", "[lb]"))
			eng.log_line("[color=#e8dcc0][i]%s[/i][/color]" % str(nq.intro).replace("[", "[lb]"))
			return
	var st: Dictionary = s.stream
	if not st.get("artifacts", null) is Dictionary:
		st.artifacts = {}
	st.artifacts[str(chain.art)] = "given"
	eng.log_line("[color=#ffe9a8]✨ [b]The %s has been found.[/b] The world will not be the same.[/color]" % str(Data.item(str(chain.art)).get("name", chain.art)))

## A shrine whose god is of the right alignment calls a worthy party to an artifact (Sites "seek"). "" when none.
static func shrine_offer(s: Dictionary, site: Dictionary) -> String:
	var code := str(NameGen.DEITY_ALIGN.get(str(site.get("deity", "")), ""))
	var k := _kind_of(code)
	if k == "neutral":
		return ""
	return offer_for(s, "shrine", {"align": k, "where": "s:%s" % str(site.get("key", ""))})

## Server: `c` seeks the god's charge at shrine `site`: the artifact questline starts at once (the god speaks).
static func shrine_seek(eng, c: Dictionary, site: Dictionary) -> bool:
	var art := shrine_offer(eng.s, site)
	if art == "":
		return false
	var giver := {"nid": Sites.nid_of(site, "shrine"), "name": "the shrine of %s" % str(site.deity)}
	var q := begin(eng.s, art, giver, Sites.center(site))
	if q.is_empty():
		return false
	q.status = "active"
	q.by = str(c.get("name", ""))
	Quests.list(eng.s).append(q)
	eng.log_line("[color=#ffe9a8]✨ [b]%s kneels, and %s answers.[/b] Not with a sign this time, but a charge: the %s, a thing of legend, is to be found.[/color]" % [eng.nm(c), _cap(str(site.deity)), str(Data.item(art).get("name", art))])
	eng.log_line("[color=#ffd166]📜 [b]%s[/b][/color]" % str(q.title).replace("[", "[lb]"))
	eng.log_line("[color=#e8dcc0][i]%s[/i][/color]" % str(q.intro).replace("[", "[lb]"))
	return true

## Adventure: the shade in a broken wizard's tower shows itself to a party great enough to be worth its while.
static func spawn_shades(eng) -> void:
	var s: Dictionary = eng.s
	if not Adventure.on(s) or offer_for(s, "tower", {}) == "":
		return
	var st: Dictionary = s.stream
	if not Landmarks.on(st):
		return
	var ox := int(st.get("ox", 0))
	var oy := int(st.get("oy", 0))
	var party: Array = s.combatants.values().filter(func(c): return str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos"))
	if party.is_empty():
		return
	var p0: Vector2i = party[0].pos
	var ck := Vector2i(floori(float(p0.x + ox) / MapStream.CHUNK), floori(float(p0.y + oy) / MapStream.CHUNK))
	for l in Landmarks.near(st, ck, 2):
		if str(l.get("kind", "")) != "broken_tower":
			continue
		var nid := "a:tower:%s" % str(l.key)
		if MapObjects.list(s).any(func(o): return str(o.get("nid", "")) == nid):
			continue
		if offer_for(s, "tower", {"where": "l:%s" % str(l.key)}) == "":
			continue   # armory chat 18: a finite world's tower artifacts wait in one tower only
		var wc: Vector2i = Landmarks.center(l)
		var local := wc - Vector2i(ox, oy)
		if local.x < 1 or local.y < 1 or local.x >= int(s.get("w", 0)) - 1 or local.y >= int(s.get("h", 0)) - 1:
			continue
		var spot: Vector2i = eng._free_spot_near(local + Vector2i(0, 3), 1)
		if spot.x < 0:
			continue
		var wizard: String = Landmarks.WIZARDS[absi(hash(str(l.key))) % Landmarks.WIZARDS.size()]
		var o := MapObjects.make("npc", spot, EngineBase.FLOOR, {"name": "The shade of %s" % wizard, "title": "Shade", "role": "sage", "nid": nid, "icon": "skull", "color": "#9fa8c8",
			"greet": "A cold light gathers into the shape of a robed figure. \"Few come this far who are worth speaking to. You... may be.\""})
		MapObjects.place(eng, o)
		eng.log_line("[color=#9fa8c8]👻 Among the ruins of %s's tower, a pale figure is waiting.[/color]" % wizard)
