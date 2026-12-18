extends Node
## Combat RAW test plan, chat 10: the CR 2-6 monsters the party meets at levels 4-8, each trait in a fight with exact
## numbers (2014 MM). Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_foes2_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - A werewolf keeps its hybrid statistics; it doesn't change into its humanoid or wolf form.
## - A humanoid slain by a wight doesn't rise as a zombie 24 hours later.
## - A banshee's Incorporeal Movement damage (ending a turn inside an object) isn't applied.
## - Engulf is used as a 10-ft cube beside the gelatinous cube, not as its move through other creatures' spaces. An
##   engulfed creature stays on its own square (dragged along when the cube moves), can still be attacked from outside,
##   doesn't suffocate, and there is no limit on how many the cube holds.
## - A phase spider the game plays comes back from the Ethereal Plane but doesn't choose to leave; the DM can send it.
## - Divine Eminence is the DM's to press; a priest the game plays doesn't use it.
## - A mimic's Adhesive acts on creatures it hits with a pseudopod, not on creatures or weapons that touch it.
## - A young dragon's bite reaches 10 ft and its claws 5 ft; a dragon the game plays may stand where only the bite lands.

const PF = preload("res://tests/helpers/party_fixture.gd")

var eng: CombatEngine
var fails := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	_multiattack()
	_ogre()
	_mundane_resistance()
	_wight()
	_werewolf()
	_ghast()
	_banshee_wail()
	_banshee_visage()
	_mage()
	_priest()
	_dragon()
	_phase_spider()
	_cube()
	_mimic()
	PF.real_dice()
	print("raw_foes2_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func pc(role: String, at: Vector2i, lv := 5, opts := {}) -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, lv, opts), at)
	c.max_hp = 200
	c.hp = 200
	c.ac = 10
	for a in Data.ABILITIES:
		c.save_bonus[a] = 0
	return c

func mon(mid: String, at: Vector2i, team := "enemy") -> Dictionary:
	return PF.add_mon(eng, mid, at, team)

func board() -> void:
	PF.real_dice()
	eng = PF.engine()

func atk(c: Dictionary, name: String) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.name) == name:
			return x
	return {}

## `c` swings `name` at `t`; the attack d20 is `d`, every other d20 `save`, every other die `die`.
func swing(c: Dictionary, t: Dictionary, name: String, d := 15, save := 2, die := 3) -> Dictionary:
	PF.all_dice(die)
	PF.d20([d], save)
	var r: Dictionary = eng._attack_with(c, t, atk(c, name))
	PF.real_dice()
	return r

func named(c: Dictionary, name: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.name) == name:
			return x
	return {}

func usable(c: Dictionary, name: String) -> bool:
	var x := named(c, name)
	return not x.is_empty() and bool(x.enabled)

## `c` takes the action called `name`. Every d20 is `d20v` and every other die `die`.
func use(c: Dictionary, name: String, params := {}, d20v := 15, die := 3) -> bool:
	var a := named(c, name)
	if a.is_empty():
		return false
	PF.all_dice(die)
	PF.d20([], d20v)
	var ok: bool = eng.execute(c.id, str(a.id), params)
	PF.real_dice()
	return ok

func turn_of(c: Dictionary, d20v := 10, die := 3) -> void:
	PF.all_dice(die)
	PF.d20([], d20v)
	PF.give_turn(eng, c)
	PF.real_dice()

func hurt(t: Dictionary, n: int, type: String, src: Dictionary, opts := {}) -> int:
	t.max_hp = 500
	t.hp = 500
	eng.apply_damage(t, [{"amount": n, "type": type}], src, opts)
	return 500 - int(t.hp)

# ---------------------------------------------------------------- multiattack

func _multiattack() -> void:
	print("== Multiattack")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var w := mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	check(use(w, "Multiattack", {"targets": [p.id]}), "the wight takes its Multiattack")
	check(p.hp == 200 - 10, "MM 300: a wight makes two longsword attacks (1d8 + 2 each, 3s: 5 + 5)")
	check(int(w.turn.action) <= 0, "MM 11: Multiattack is one action")

	board()
	p = pc("paladin", Vector2i(5, 5))
	w = mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	check(use(w, "Multiattack (Life Drain)", {"targets": [p.id]}, 12), "the wight drains in place of one sword stroke")
	check(p.hp == 200 - 10, "MM 300: Life Drain (1d6 + 2) and one longsword (1d8 + 2)")
	check(int(p.max_hp) == 195, "MM 300: only the Life Drain's damage comes off the hit point maximum")

	board()
	p = pc("paladin", Vector2i(15, 5))
	w = mon("wight", Vector2i(5, 5))
	PF.fight(eng, w)
	check(use(w, "Multiattack (Longbow)", {"targets": [p.id]}), "the wight shoots")
	check(p.hp == 200 - 10, "MM 300: or two longbow attacks (1d8 + 2 each)")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var wolf := mon("werewolf", Vector2i(6, 5))
	PF.fight(eng, wolf)
	check(use(wolf, "Multiattack", {"targets": [p.id]}, 15), "the werewolf takes its Multiattack")
	check(p.hp == 200 - 5 - 8, "MM 211: hybrid form makes one bite (1d8 + 2) and one claws attack (2d4 + 2)")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var d := mon("young_white_dragon", Vector2i(6, 5))
	PF.fight(eng, d)
	check(use(d, "Multiattack", {"targets": [p.id]}), "the dragon takes its Multiattack")
	check(p.hp == 200 - (10 + 3) - 10 - 10, "MM 100: one bite (2d10 + 4 and 1d8 cold) and two claws (2d6 + 4)")

	board()
	p = pc("paladin", Vector2i(5, 5))
	d = mon("young_white_dragon", Vector2i(7, 5))
	PF.fight(eng, d)
	check(eng.dist(d, p) == 10, "the dragon is 10 ft away")
	check(use(d, "Multiattack", {"targets": [p.id]}), "it takes its Multiattack from there")
	check(p.hp == 200 - 13, "MM 100: from 10 ft only the bite reaches; the 5-ft claws don't")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var q := pc("rogue", Vector2i(6, 4))
	q.features.erase("uncanny_dodge")
	w = mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	p.kind = "monster"
	p.hp = 4
	check(use(w, "Multiattack", {"targets": [p.id]}), "the wight attacks a creature with 4 hit points")
	check(q.hp == 195, "MM 11: the target drops to the first stroke, so the second goes to another creature in reach")

# ---------------------------------------------------------------- ogre

func _ogre() -> void:
	print("== Ogre (MM 237)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var o := mon("ogre", Vector2i(6, 5))
	PF.fight(eng, o)
	check(int(o.sz) == 2 and eng.occupied_cells(o).size() == 4, "PHB 191: a Large ogre fills a 10-ft square")
	check(int(atk(o, "Greatclub").to_hit) == 6, "MM 237: the greatclub is +6 to hit")
	swing(o, p, "Greatclub")
	check(p.hp == 200 - 10, "MM 237: the greatclub deals 2d8 + 4 (3s: 10)")
	p.hp = 200
	check(bool(atk(o, "Javelin").get("melee", false)), "MM 237: the javelin is a melee weapon too")
	swing(o, p, "Javelin")
	check(p.hp == 200 - 10, "MM 237: stabbed with, the javelin deals 2d6 + 4 (3s: 10)")
	var t: Dictionary = atk(o, "Thrown Javelin")
	check(int(t.range) == 30 and int(t.long_range) == 120, "MM 237: thrown, it has range 30/120")
	p.pos = Vector2i(16, 5)
	check(eng.attack_advantage(o, p, false, t) == -1, "PHB 195: thrown beyond 30 ft, at disadvantage")

# ---------------------------------------------------------------- nonmagical weapon resistance

func _mundane_resistance() -> void:
	print("== Resistance and immunity to nonmagical weapons")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var w := mon("wight", Vector2i(6, 5))
	PF.fight(eng, p)
	for t in ["bludgeoning", "piercing", "slashing"]:
		check(hurt(w, 11, t, p, {"attack": true}) == 5, "MM 300: a wight takes half from a nonmagical %s attack" % t)
	check(hurt(w, 11, "slashing", p, {"attack": true, "magic": true}) == 11, "MM 300: full from a magic weapon")
	check(hurt(w, 11, "slashing", p, {"attack": true, "silver": true}) == 11, "MM 300: full from a silvered weapon")
	check(hurt(w, 11, "necrotic", p, {"spell": true}) == 5, "MM 300: a magical source doesn't get past its necrotic resistance")
	check(hurt(w, 11, "bludgeoning", {}, {"fall": true}) == 11, "MM 300: a fall is not an attack")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var wolf := mon("werewolf", Vector2i(6, 5))
	PF.fight(eng, p)
	for t in ["bludgeoning", "piercing", "slashing"]:
		check(hurt(wolf, 11, t, p, {"attack": true}) == 0, "MM 211: a werewolf takes nothing from a nonmagical %s attack" % t)
	check(hurt(wolf, 11, "slashing", p, {"attack": true, "silver": true}) == 11, "MM 211: full from a silvered weapon")
	check(hurt(wolf, 11, "slashing", p, {"attack": true, "magic": true}) == 11, "MM 211: full from a magic weapon")
	check(hurt(wolf, 11, "bludgeoning", p, {"spell": true}) == 11, "MM 211: full from a spell")
	check(hurt(wolf, 11, "fire", p) == 11, "MM 211: full from fire")
	check(hurt(wolf, 11, "bludgeoning", {}, {"fall": true}) == 11, "MM 211: full from a fall: the immunity is to attacks")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var b := mon("banshee", Vector2i(6, 5))
	PF.fight(eng, p)
	check(hurt(b, 11, "slashing", p, {"attack": true}) == 5, "MM 23: a banshee takes half from a nonmagical weapon")
	check(hurt(b, 11, "slashing", p, {"attack": true, "silver": true}) == 5, "MM 23: silver doesn't help against a banshee")
	check(hurt(b, 11, "slashing", p, {"attack": true, "magic": true}) == 11, "MM 23: a magic weapon does")

	print("-- Ki-Empowered Strikes (PHB 79)")
	for row in [[5, 0, "at 5th level, a werewolf takes nothing from the monk's fists"], [6, 1, "at 6th level, the monk's fists count as magical and hurt a werewolf"]]:
		board()
		var m := pc("monk", Vector2i(5, 5), int(row[0]))
		wolf = mon("werewolf", Vector2i(6, 5))
		PF.fight(eng, m)
		wolf.ac = 5
		var fist: Dictionary = {}
		for x in eng.attacks_of(m):
			if x.get("unarmed", false) and str(x.get("cost", "attack")) == "attack":
				fist = x
				break
		PF.all_dice(3)
		PF.d20([15], 2)
		eng._attack_with(m, wolf, fist)
		PF.real_dice()
		check((int(wolf.hp) < int(wolf.max_hp)) == (int(row[1]) == 1), "PHB 79: " + str(row[2]))

	print("-- a monster's own attacks")
	board()
	for mid in ["young_white_dragon", "banshee", "wight", "werewolf", "mage", "ogre"]:
		var m2 := mon(mid, Vector2i(10, 5))
		check(eng.attacks_of(m2).all(func(x): return not x.get("magic", false)), "MM 8: %s has no Magic Weapons trait, so its attacks are nonmagical" % mid)
		eng.s.combatants.erase(m2.id)
	var golem := mon("stone_golem", Vector2i(10, 5))
	check(eng.attacks_of(golem).all(func(x): return x.get("magic", false)), "MM 170: a stone golem's Magic Weapons make its attacks magical")
	board()
	p = pc("paladin", Vector2i(5, 5))
	var d := mon("young_white_dragon", Vector2i(6, 5))
	eng.add_effect(p, {"name": "Stoneskin test", "src": p.id, "rounds": 99, "tick_cid": "none", "mods": {}})
	p.tags["mundane_res"] = true
	PF.fight(eng, d)
	swing(d, p, "Claw")
	check(p.hp == 195, "MM 100: resistance to nonmagical weapons halves a young dragon's claw (10 to 5)")

# ---------------------------------------------------------------- wight

func _wight() -> void:
	print("== Wight: Life Drain (MM 300)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var w := mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	swing(w, p, "Life Drain", 15, 13)
	check(p.hp == 195, "MM 300: the touch deals 1d6 + 2 necrotic (a 3: 5)")
	check(int(p.max_hp) == 200, "MM 300: a CON save of 13 keeps the hit point maximum (DC 13)")
	p.hp = 200
	PF.give_turn(eng, w)
	swing(w, p, "Life Drain", 15, 12)
	check(int(p.max_hp) == 195 and int(p.hp) == 195, "MM 300: a save of 12 takes the 5 damage off the maximum")
	eng.heal_creature(p, 50, p)
	check(int(p.hp) == 195, "MM 300: healing stops at the lower maximum")
	PF.give_turn(eng, w)
	swing(w, p, "Life Drain", 15, 12)
	check(int(p.max_hp) == 190, "MM 300: a second drain adds up")
	eng.end_combat()
	eng._finish_long_rest([p.id])
	check(int(p.max_hp) == 200, "MM 300: a long rest brings the maximum back")

	board()
	p = pc("paladin", Vector2i(5, 5))
	w = mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	p.resist = ["necrotic"]
	swing(w, p, "Life Drain", 15, 12)
	check(int(p.max_hp) == 198, "MM 300: the reduction is the damage taken, so resistance shrinks it (5 halved: 2)")

	board()
	p = pc("paladin", Vector2i(5, 5))
	w = mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	p.immune = ["necrotic"]
	swing(w, p, "Life Drain", 15, 1)
	check(int(p.max_hp) == 200, "MM 300: no damage taken, no reduction")

	board()
	p = pc("paladin", Vector2i(5, 5))
	w = mon("wight", Vector2i(6, 5))
	PF.fight(eng, w)
	p.max_hp = 5
	p.hp = 5
	swing(w, p, "Life Drain", 15, 2)
	check(int(p.max_hp) == 0 and bool(p.death.dead), "MM 300: a maximum drained to 0 kills, with no death saves")

# ---------------------------------------------------------------- werewolf

func _werewolf() -> void:
	print("== Werewolf: the curse (MM 211)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var w := mon("werewolf", Vector2i(6, 5))
	PF.fight(eng, w)
	swing(w, p, "Bite", 15, 12)
	check(p.hp == 195, "MM 211: the bite deals 1d8 + 2 (a 3: 5)")
	check(not EngineBase.lycanthrope(p), "MM 211: a CON save of 12 keeps the curse off (DC 12)")
	PF.give_turn(eng, w)
	swing(w, p, "Claws", 15, 1)
	check(not EngineBase.lycanthrope(p), "MM 211: claws carry no curse")
	PF.give_turn(eng, w)
	swing(w, p, "Bite", 15, 11)
	check(EngineBase.lycanthrope(p), "MM 211: a humanoid with a save of 11 is cursed with lycanthropy")

	board()
	w = mon("werewolf", Vector2i(6, 5))
	var z := mon("skeleton", Vector2i(5, 5), "party")
	PF.fight(eng, w)
	z.max_hp = 200
	z.hp = 200
	z.immune = []
	z.ac = 5
	w.attacks[0].magic = true
	swing(w, z, "Bite", 15, 1)
	check(not EngineBase.lycanthrope(z), "MM 211: only a humanoid can be cursed")

# ---------------------------------------------------------------- ghast

func _ghast() -> void:
	print("== Ghast: Stench (MM 148)")
	board()
	var p := pc("paladin", Vector2i(15, 5))   # out of the Stench while initiative is rolled: winning it would save on a real die
	var g := mon("ghast", Vector2i(6, 5))
	PF.fight(eng, g)
	p.pos = Vector2i(5, 5)
	turn_of(p, 9)
	check(eng.has_cond(p, "poisoned"), "MM 148: starting its turn within 5 ft, a CON save of 9 is poisoned (DC 10)")
	turn_of(g)
	check(eng.has_cond(p, "poisoned"), "MM 148: the poison lasts through the other turns")
	p.pos = Vector2i(15, 5)
	turn_of(p, 1)
	check(not eng.has_cond(p, "poisoned"), "MM 148: and ends at the start of the creature's next turn")

	board()
	p = pc("paladin", Vector2i(5, 5))
	g = mon("ghast", Vector2i(6, 5))
	PF.fight(eng, g)
	turn_of(p, 10)
	check(not eng.has_cond(p, "poisoned"), "MM 148: a save of 10 resists")
	turn_of(g)
	turn_of(p, 1)
	check(not eng.has_cond(p, "poisoned"), "MM 148: and the creature is immune to that ghast's Stench from then on")
	var g2 := mon("ghast", Vector2i(4, 5))
	eng.s.order.append(g2.id)
	turn_of(p, 1)
	check(eng.has_cond(p, "poisoned"), "MM 148: immune to this ghast's Stench only: a second ghast still works")
	eng.remove_effects_where(p, func(e): return e.get("cond", "") == "poisoned")
	eng.s.combatants.erase(g2.id)
	eng.s.order.erase(g2.id)
	eng.s.clock = int(eng.s.get("clock", 0)) + 14400
	turn_of(p, 1)
	check(eng.has_cond(p, "poisoned"), "MM 148: the immunity lasts 24 hours")

	board()
	p = pc("paladin", Vector2i(4, 5))
	g = mon("ghast", Vector2i(6, 5))
	PF.fight(eng, g)
	turn_of(p, 1)
	check(not eng.has_cond(p, "poisoned"), "MM 148: no save from 10 ft away")
	var ghoul := mon("ghoul", Vector2i(7, 5))
	eng.s.order.append(ghoul.id)
	PF.clear_log(eng)
	turn_of(ghoul, 1)
	check(not eng.has_cond(ghoul, "poisoned") and not "stench" in PF.log_text(eng), "MM 148: a creature immune to poison doesn't save")

	print("== Ghast: claws")
	board()
	var elf := pc("monk", Vector2i(5, 5))
	g = mon("ghast", Vector2i(6, 5))
	PF.fight(eng, g)
	elf.tags.erase("fey_ancestry")
	swing(g, elf, "Claws", 15, 10)
	check(not eng.has_cond(elf, "paralyzed"), "MM 148: a CON save of 10 resists the claws (DC 10)")
	swing(g, elf, "Claws", 15, 9)
	check(eng.has_cond(elf, "paralyzed"), "MM 148: unlike a ghoul's, a ghast's claws paralyze an elf")
	board()
	g = mon("ghast", Vector2i(6, 5))
	var z := mon("zombie", Vector2i(5, 5), "party")
	PF.fight(eng, g)
	z.cond_immune = []
	z.max_hp = 200
	z.hp = 200
	z.ac = 5
	swing(g, z, "Claws", 15, 2)
	check(not eng.has_cond(z, "paralyzed"), "MM 148: but not an undead creature")

# ---------------------------------------------------------------- banshee

func _banshee_wail() -> void:
	print("== Banshee: Wail (MM 23)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var b := mon("banshee", Vector2i(8, 5))
	PF.fight(eng, b)
	check(usable(b, "Wail"), "MM 23: Wail is an action the banshee can take")
	check(use(b, "Wail", {}, 12), "the banshee wails")
	check(int(p.hp) == 0, "MM 23: a CON save of 12 drops the creature to 0 hit points (DC 13)")
	check(not bool(p.death.dead) and eng.alive(p), "MM 23: dropped, not killed: it makes death saves")
	turn_of(b)
	check(not usable(b, "Wail"), "MM 23: once a day")
	b.resources["mact_Wail"].cur = 1
	check(usable(b, "Wail"), "MM 23: and again once the day's use is back")

	board()
	p = pc("paladin", Vector2i(5, 5))
	b = mon("banshee", Vector2i(8, 5))
	PF.fight(eng, b)
	use(b, "Wail", {}, 13)
	check(p.hp == 200 - 9, "MM 23: a save of 13 takes the full 3d6 psychic instead (3s: 9)")

	board()
	p = pc("paladin", Vector2i(5, 5))
	var deaf := pc("cleric", Vector2i(5, 7))
	var far := pc("rogue", Vector2i(15, 5))
	b = mon("banshee", Vector2i(8, 5))
	var z := mon("zombie", Vector2i(8, 7), "party")
	var con := mon("goblin", Vector2i(9, 7), "party")
	con.type = "construct"
	var gob := mon("goblin", Vector2i(10, 5), "party")
	PF.fight(eng, b)
	eng.add_effect(deaf, {"name": "Deafened", "cond": "deafened", "rounds": 99, "tick_cid": "none"})
	use(b, "Wail", {}, 1)
	check(int(p.hp) == 0, "the paladin fails")
	check(int(deaf.hp) == 200, "MM 23: a deafened creature can't hear it")
	check(int(far.hp) == 200, "MM 23: nor can one beyond 30 ft count")
	check(int(z.hp) == int(z.max_hp), "MM 23: undead are unaffected")
	check(int(con.hp) == int(con.max_hp), "MM 23: constructs are unaffected")
	check(int(gob.hp) <= 0, "MM 23: a monster that fails drops too")

	board()
	p = pc("paladin", Vector2i(5, 5))
	b = mon("banshee", Vector2i(8, 5))
	PF.fight(eng, b)
	eng.s.light = "daylight"
	check(not usable(b, "Wail"), "MM 23: no Wail in sunlight")

func _banshee_visage() -> void:
	print("== Banshee: Horrifying Visage (MM 23)")
	board()
	var p := pc("paladin", Vector2i(5, 5), 5)
	var blind := pc("cleric", Vector2i(5, 8))
	var b := mon("banshee", Vector2i(12, 5))
	var z := mon("zombie", Vector2i(10, 8), "party")
	z.cond_immune = []
	PF.fight(eng, b)
	eng.add_effect(blind, {"name": "Blinded", "cond": "blinded", "rounds": 99, "tick_cid": "none"})
	check(use(b, "Horrifying Visage", {}, 12), "the banshee shows its face")
	check(eng.has_cond(p, "frightened"), "MM 23: a WIS save of 12 is frightened (DC 13), 35 ft away")
	check(not eng.has_cond(blind, "frightened"), "MM 23: a creature that can't see it isn't")
	check(not eng.has_cond(z, "frightened"), "MM 23: undead aren't")

	PF.give_turn(eng, p)
	PF.all_dice(3)
	PF.d20([18, 2], 2)
	eng.end_turn()
	PF.real_dice()
	check(eng.has_cond(p, "frightened"), "MM 23: with the banshee in sight the new save has disadvantage (18 and 2: fails)")
	for y in 16:
		eng.set_cell(Vector2i(9, y), EngineBase.WALL)
	PF.give_turn(eng, p)
	PF.all_dice(3)
	PF.d20([18, 2], 2)
	eng.end_turn()
	PF.real_dice()
	check(not eng.has_cond(p, "frightened"), "MM 23: out of its sight the save is a straight roll (18: it ends)")
	for y in 16:
		eng.set_cell(Vector2i(9, y), EngineBase.FLOOR)
	turn_of(b)
	use(b, "Horrifying Visage", {}, 1)
	check(not eng.has_cond(p, "frightened"), "MM 23: once the effect has ended for a creature, it is immune for 24 hours")

	board()
	p = pc("paladin", Vector2i(5, 5))
	b = mon("banshee", Vector2i(10, 5))
	PF.fight(eng, b)
	use(b, "Horrifying Visage", {}, 13)
	check(not eng.has_cond(p, "frightened"), "MM 23: a save of 13 isn't frightened")
	turn_of(b)
	use(b, "Horrifying Visage", {}, 1)
	check(not eng.has_cond(p, "frightened"), "MM 23: a creature that saved is immune for 24 hours")
	eng.s.clock = int(eng.s.get("clock", 0)) + 14400
	turn_of(b)
	use(b, "Horrifying Visage", {}, 1)
	check(eng.has_cond(p, "frightened"), "MM 23: a day later it can be frightened again")

# ---------------------------------------------------------------- spellcasters

const BLASTER := {"wizard": {"spells": {"wizard": ["fire_bolt", "fireball", "counterspell"], "artificer": []}}}

func _fireball(wiz: Dictionary, at: Vector2i, slot := 3) -> bool:
	PF.all_dice(3)
	PF.d20([], 2)
	var ok: bool = eng.execute(wiz.id, "sp:fireball", {"cell": at, "slot": slot})
	PF.real_dice()
	return ok

func _mage() -> void:
	print("== Mage: spellcasting (MM 347)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var m := mon("mage", Vector2i(12, 5))
	check(m.slots_max == [4, 3, 3, 3, 1], "MM 347: slots 4/3/3/3/1, a 9th-level caster")
	check(int(m.casting[0].dc) == 14 and int(m.casting[0].attack) == 6, "MM 347: save DC 14, +6 to hit with spells")
	PF.fight(eng, m)
	m.turn.reaction = true
	PF.all_dice(3)
	PF.d20([15], 2)
	check(eng.execute(m.id, "sp:fire_bolt", {"targets": [p.id]}), "the mage casts Fire Bolt")
	PF.real_dice()
	check(p.hp == 200 - 6, "PHB 242: a 9th-level caster's Fire Bolt deals 2d10 (3s: 6)")
	turn_of(m)
	p.hp = 200
	check(eng.execute(m.id, "sp:magic_missile", {"targets": [p.id], "slot": 1}), "the mage casts Magic Missile")
	check(int(m.slots_used[0]) == 1, "MM 347: a leveled spell spends one of its slots")

	print("== Mage: Counterspell against the party (PHB 228)")
	board()
	var wiz := pc("wizard", Vector2i(3, 3), 8, BLASTER)
	m = mon("mage", Vector2i(12, 3))
	var g := mon("goblin", Vector2i(16, 12))
	g.max_hp = 200
	g.hp = 200
	PF.fight(eng, wiz)
	m.turn.reaction = true
	wiz.turn.reaction = false
	check(_fireball(wiz, Vector2i(16, 12)), "the wizard casts Fireball within 60 ft of the mage")
	check(int(g.hp) == 200, "PHB 228: a 3rd-level spell is stopped outright by a 3rd-level Counterspell")
	check(int(m.slots_used[2]) == 1, "PHB 228: the mage spent a 3rd-level slot")
	check(not eng.can_react(m), "PHB 228: and its reaction")
	turn_of(wiz)
	wiz.turn.reaction = false
	_fireball(wiz, Vector2i(16, 12))
	check(int(g.hp) < 200, "PHB 190: with its reaction spent, the mage counters nothing more")

	board()
	wiz = pc("wizard", Vector2i(2, 3), 8, BLASTER)
	m = mon("mage", Vector2i(16, 3))
	g = mon("goblin", Vector2i(12, 13))
	g.max_hp = 200
	g.hp = 200
	PF.fight(eng, wiz)
	m.turn.reaction = true
	_fireball(wiz, Vector2i(12, 13))
	check(int(g.hp) < 200 and eng.can_react(m), "PHB 228: no Counterspell at a caster 70 ft away")

	board()
	wiz = pc("wizard", Vector2i(3, 3), 8, BLASTER)
	m = mon("mage", Vector2i(12, 3))
	PF.fight(eng, wiz)
	m.turn.reaction = true
	for y in 9:
		eng.set_cell(Vector2i(8, y), EngineBase.WALL)
	g = mon("goblin", Vector2i(5, 14))
	g.max_hp = 200
	g.hp = 200
	eng.s.order.append(g.id)
	_fireball(wiz, Vector2i(5, 14))
	check(int(g.hp) < 200 and eng.can_react(m), "PHB 228: no Counterspell at a caster the mage can't see")

	board()
	wiz = pc("wizard", Vector2i(3, 3), 8, BLASTER)
	m = mon("mage", Vector2i(12, 3))
	g = mon("goblin", Vector2i(16, 12))
	g.max_hp = 200
	g.hp = 200
	PF.fight(eng, wiz)
	m.turn.reaction = true
	wiz.turn.reaction = false
	_fireball(wiz, Vector2i(16, 12), 4)
	check(int(g.hp) == 200 and int(m.slots_used[3]) == 1, "PHB 228: against a 4th-level slot the mage answers with a 4th-level slot")

	board()
	wiz = pc("wizard", Vector2i(3, 3), 8, BLASTER)
	m = mon("mage", Vector2i(12, 3))
	PF.fight(eng, wiz)
	m.turn.reaction = true
	PF.all_dice(3)
	PF.d20([15], 2)
	eng.execute(wiz.id, "sp:fire_bolt", {"targets": [m.id]})
	PF.real_dice()
	check(eng.can_react(m) or int(m.slots_used[2]) == 0, "the game's mage doesn't spend Counterspell on a cantrip")

	board()
	p = pc("paladin", Vector2i(3, 3))
	m = mon("mage", Vector2i(12, 3))
	var ally := mon("mage", Vector2i(12, 6))
	PF.fight(eng, m)
	ally.turn.reaction = true
	PF.all_dice(3)
	PF.d20([], 2)
	eng.execute(m.id, "sp:fireball", {"cell": Vector2i(3, 3), "slot": 3})
	PF.real_dice()
	check(p.hp < 200 and int(ally.slots_used[2]) == 0, "a mage doesn't counter its own side's Fireball")

func _priest() -> void:
	print("== Priest: spellcasting and Divine Eminence (MM 348)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var c := mon("priest", Vector2i(6, 5))
	check(c.slots_max == [4, 3, 2], "MM 348: slots 4/3/2, a 5th-level caster")
	check(int(c.casting[0].dc) == 13 and int(c.casting[0].attack) == 5, "MM 348: save DC 13, +5 to hit with spells")
	PF.fight(eng, c)
	PF.all_dice(3)
	PF.d20([], 12)
	check(eng.execute(c.id, "sp:sacred_flame", {"targets": [p.id]}), "the priest casts Sacred Flame")
	PF.real_dice()
	check(p.hp == 200 - 6, "PHB 272: a 5th-level caster's Sacred Flame deals 2d8 on a failed save (3s: 6)")

	for row in [["1", 0, 9], ["2", 1, 12], ["3", 2, 15]]:
		board()
		p = pc("paladin", Vector2i(5, 5))
		c = mon("priest", Vector2i(6, 5))
		PF.fight(eng, c)
		check(use(c, "Divine Eminence", {"opts": {"slot": row[0]}}), "the priest calls on Divine Eminence with a level %s slot" % row[0])
		check(int(c.slots_used[int(row[1])]) == 1, "MM 348: it spends the level %s slot" % row[0])
		check(int(c.turn.bonus) <= 0 and int(c.turn.action) > 0, "MM 348: as a bonus action")
		swing(c, p, "Mace")
		check(p.hp == 200 - 3 - int(row[2]), "MM 348: the mace deals 1d6 + %dd6 radiant (3s: 3 + %d)" % [int(row[2]) / 3, int(row[2])])

	board()
	p = pc("paladin", Vector2i(5, 5))
	c = mon("priest", Vector2i(6, 5))
	PF.fight(eng, c)
	use(c, "Divine Eminence", {"opts": {"slot": "1"}})
	PF.clear_log(eng)
	swing(c, p, "Mace")
	p.hp = 200
	swing(c, p, "Mace")
	check(p.hp == 200 - 12, "MM 348: every melee hit that turn, not just the first")
	eng.end_turn()
	check(not c.effects.any(func(e): return str(e.get("name", "")) == "Divine Eminence"), "MM 348: it lasts until the end of the turn")
	turn_of(c)
	for i in c.slots_used.size():
		c.slots_used[i] = c.slots_max[i]
	check(not usable(c, "Divine Eminence"), "MM 348: nothing to spend, nothing to call on")

# ---------------------------------------------------------------- young dragon

func _dragon() -> void:
	print("== Young white dragon: Cold Breath (MM 101)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var q := pc("rogue", Vector2i(5, 6))
	var d := mon("young_white_dragon", Vector2i(8, 5))
	PF.fight(eng, d)
	p.save_bonus.con = 1
	PF.clear_log(eng)
	check(use(d, "Cold Breath", {"cell": Vector2i(5, 5)}, 14), "the dragon breathes")
	check(p.hp == 200 - 15, "MM 101: a CON save of 15 takes half of 10d8 (DC 15; 3s: 15)")
	check(q.hp == 200 - 30, "MM 101: a save of 14 takes all 30, from the same roll")
	turn_of(d, 10, 4)
	check(not usable(d, "Cold Breath"), "MM 11: Recharge 5-6: a 4 doesn't bring it back")
	turn_of(d, 10, 5)
	check(usable(d, "Cold Breath"), "MM 11: a 5 at the start of its turn does")
	use(d, "Cold Breath", {"cell": Vector2i(5, 5)}, 20)
	turn_of(d, 10, 6)
	check(usable(d, "Cold Breath"), "MM 11: so does a 6")

	board()
	p = pc("paladin", Vector2i(5, 5))
	d = mon("young_white_dragon", Vector2i(8, 5))
	PF.fight(eng, d)
	p.tags["magic_resistance"] = true
	var a := named(d, "Cold Breath")
	PF.all_dice(3)
	PF.d20([2, 19], 2)
	eng.execute(d.id, str(a.id), {"cell": Vector2i(5, 5)})
	PF.real_dice()
	check(p.hp == 170, "MM 101: breath is not a magical effect, so Magic Resistance gives no advantage")

# ---------------------------------------------------------------- spiders

func _phase_spider() -> void:
	print("== Phase spider (MM 334)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var sp := mon("phase_spider", Vector2i(6, 5))
	PF.fight(eng, sp)
	swing(sp, p, "Bite", 15, 10)
	check(p.hp == 200 - 5 - 12, "MM 334: 1d10 + 2, and 4d8 poison on a failed DC 11 CON save (3s: 5 + 12)")
	p.hp = 200
	swing(sp, p, "Bite", 15, 11)
	check(p.hp == 200 - 5 - 6, "MM 334: a successful save halves the poison (6)")

	PF.give_turn(eng, sp)
	check(use(sp, "Ethereal Jaunt"), "the spider takes its Ethereal Jaunt")
	check(int(sp.turn.bonus) <= 0 and int(sp.turn.action) > 0, "MM 334: as a bonus action")
	check(not eng.same_space(sp, p), "MM 334: it is on the Ethereal Plane")
	check(not eng.enemies_of(p).any(func(o): return o.id == sp.id), "MM 334: nobody on the Material Plane can target it")
	turn_of(p)
	check(not eng.same_space(sp, p), "MM 334: it stays there as long as it likes")
	turn_of(sp)
	check(use(sp, "Return from the Ethereal"), "the spider comes back")
	check(eng.same_space(sp, p), "MM 334: the same bonus action brings it back")
	check(eng.enemies_of(p).any(func(o): return o.id == sp.id), "MM 334: and it can be targeted again")

	board()
	p = pc("paladin", Vector2i(5, 5))
	sp = mon("phase_spider", Vector2i(6, 5))
	PF.fight(eng, sp)
	use(sp, "Ethereal Jaunt")
	turn_of(sp)
	PF.all_dice(3)
	PF.d20([], 15)
	CombatAI.new(eng).run_turn(sp)
	PF.real_dice()
	check(eng.same_space(sp, p), "a phase spider the game plays comes back to fight")

	for row in [["phase_spider", "MM 334"], ["giant_spider", "MM 328"]]:
		print("== %s: venom at 0 hit points" % row[0])
		board()
		p = pc("paladin", Vector2i(5, 5))
		sp = mon(str(row[0]), Vector2i(6, 5))
		PF.fight(eng, sp)
		p.hp = 10
		swing(sp, p, "Bite", 15, 2)
		check(int(p.hp) <= 0, "the poison drops the paladin")
		check(bool(p.death.stable) and int(p.death.f) == 0, "%s: dropped by the poison, the creature is stable" % row[1])
		check(eng.has_cond(p, "poisoned") and eng.has_cond(p, "paralyzed"), "%s: and poisoned and paralyzed" % row[1])
		eng.heal_creature(p, 20, p)
		check(int(p.hp) > 0 and eng.has_cond(p, "poisoned") and eng.has_cond(p, "paralyzed"), "%s: even after it regains hit points" % row[1])
		check(p.effects.any(func(e): return e.get("cond", "") == "paralyzed" and int(e.get("rounds", 0)) == 600), "%s: for 1 hour" % row[1])
		board()
		p = pc("paladin", Vector2i(5, 5))
		sp = mon(str(row[0]), Vector2i(6, 5))
		PF.fight(eng, sp)
		p.hp = 2
		swing(sp, p, "Bite", 15, 2)
		check(not bool(p.death.stable) and not eng.has_cond(p, "paralyzed"), "%s: dropped by the fangs instead, it is simply dying" % row[1])

# ---------------------------------------------------------------- gelatinous cube

func _cube() -> void:
	print("== Gelatinous cube: Engulf (MM 242)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var q := pc("rogue", Vector2i(5, 9))
	var cube := mon("gelatinous_cube", Vector2i(6, 5))
	PF.fight(eng, cube)
	check(use(cube, "Engulf", {"cell": Vector2i(5, 5)}, 11), "the cube engulfs")
	check(p.hp == 200 - 9, "MM 242: a DEX save of 11 takes 3d6 acid (DC 12; 3s: 9)")
	check(eng.has_cond(p, "restrained") and not eng.engulfed_by(p).is_empty(), "MM 242: and is engulfed and restrained")
	check(q.hp == 200, "a creature outside the area is left alone")
	for i in 12:
		eng.tick_effects(cube.id, "start")
	check(not eng.engulfed_by(p).is_empty(), "MM 242: it doesn't wear off with time")
	turn_of(cube)
	check(p.hp == 200 - 9 - 18, "MM 242: an engulfed creature takes 6d6 acid at the start of each of the cube's turns (3s: 18)")
	p.skills.athletics = 0
	p.skills.acrobatics = 30
	turn_of(p)
	check(usable(p, "Break Free"), "MM 242: the engulfed creature can spend its action to escape")
	use(p, "Break Free", {}, 11)
	check(not eng.engulfed_by(p).is_empty(), "MM 242: a Strength check of 11 fails (DC 12), whatever its Acrobatics")
	turn_of(p)
	use(p, "Break Free", {}, 12)
	check(eng.engulfed_by(p).is_empty() and not eng.has_cond(p, "restrained"), "MM 242: a 12 gets it out")

	board()
	p = pc("paladin", Vector2i(5, 5))
	cube = mon("gelatinous_cube", Vector2i(6, 5))
	PF.fight(eng, cube)
	var was: Vector2i = p.pos
	use(cube, "Engulf", {"cell": Vector2i(5, 5)}, 12)
	check(p.hp == 200, "MM 242: a DEX save of 12 takes no damage at all")
	check(eng.engulfed_by(p).is_empty(), "MM 242: and isn't engulfed")
	check(p.pos != was, "MM 242: it is pushed aside")

	board()
	p = pc("paladin", Vector2i(5, 5))
	q = pc("rogue", Vector2i(4, 5))
	q.features.erase("evasion")
	cube = mon("gelatinous_cube", Vector2i(6, 5))
	PF.fight(eng, cube)
	eng.add_effect(p, {"name": "Engulfed", "cond": "restrained", "tag": "engulfed", "src": cube.id, "rounds": 999999, "tick_cid": "none",
		"escape_dc": 12, "escape_with": ["str"], "acid": {"dice": "6d6", "type": "acid"}})
	q.skills.athletics = 0
	turn_of(q)
	check(usable(q, "Pull free"), "MM 242: a creature within 5 ft can try to pull the victim out")
	use(q, "Pull free", {"targets": [p.id]}, 11)
	check(q.hp == 200 - 9, "MM 242: reaching in costs 3d6 acid (3s: 9)")
	check(not eng.engulfed_by(p).is_empty(), "MM 242: a Strength check of 11 doesn't do it")
	check(int(q.turn.action) <= 0, "MM 242: it took the action")
	turn_of(q)
	use(q, "Pull free", {"targets": [p.id]}, 12)
	check(eng.engulfed_by(p).is_empty(), "MM 242: a 12 pulls the victim out")
	turn_of(q)
	check(named(q, "Pull free").is_empty(), "no Pull free with nobody engulfed")

	board()
	p = pc("paladin", Vector2i(5, 5))
	cube = mon("gelatinous_cube", Vector2i(6, 5))
	PF.fight(eng, cube)
	use(cube, "Engulf", {"cell": Vector2i(5, 5)}, 1)
	check(not eng.engulfed_by(p).is_empty(), "the paladin is engulfed")
	cube.hp = 0
	cube.dead = true
	eng.release_broken_grapples()
	check(eng.engulfed_by(p).is_empty() and not eng.has_cond(p, "restrained"), "MM 242: a destroyed cube holds nobody")

# ---------------------------------------------------------------- mimic

func _mimic() -> void:
	print("== Mimic: Adhesive and Grappler (MM 220)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var m := mon("mimic", Vector2i(6, 5))
	PF.fight(eng, m)
	check(eng.attack_advantage(m, p, true) == 0, "MM 220: a straight roll against a creature it isn't holding")
	swing(m, p, "Pseudopod")
	check(p.hp == 200 - 6, "MM 220: the pseudopod deals 1d8 + 3 (a 3: 6)")
	check(eng.has_cond(p, "grappled"), "MM 220: in object form, a creature it hits sticks and is grappled")
	check(p.effects.any(func(e): return e.get("cond", "") == "grappled" and int(e.get("escape_dc", 0)) == 13), "MM 220: escape DC 13")
	check(eng.attack_advantage(m, p, true) == 1, "MM 220: Grappler: advantage against the creature it is grappling")
	var other := mon("mimic", Vector2i(5, 6))
	check(eng.attack_advantage(other, p, true) == 0, "MM 220: another mimic's hold doesn't count")
	eng.s.combatants.erase(other.id)
	p.skills.athletics = 0
	p.skills.acrobatics = 0
	PF.give_turn(eng, p)
	var esc := named(p, "Escape Grapple")
	PF.all_dice(3)
	PF.d20([18, 5], 5)
	eng.execute(p.id, str(esc.id), {})
	PF.real_dice()
	check(eng.has_cond(p, "grappled"), "MM 220: the check to escape has disadvantage (18 and 5: fails)")
	PF.give_turn(eng, p)
	use(p, "Escape Grapple", {}, 13)
	check(not eng.has_cond(p, "grappled"), "MM 220: two 13s get free")

	PF.give_turn(eng, m)
	check(use(m, "Take true form"), "the mimic changes shape")
	check(bool(m.get("true_form", false)) and int(m.turn.action) <= 0, "MM 220: Shapechanger is an action")
	turn_of(m)
	p.hp = 200
	swing(m, p, "Pseudopod")
	check(p.hp == 194 and not eng.has_cond(p, "grappled"), "MM 220: in its true form the pseudopod doesn't stick")
	check(use(m, "Take object form"), "it turns back into an object")
	check(not bool(m.get("true_form", false)), "MM 220: and back again")
