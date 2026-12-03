extends Node
## Headless checks for the targeting tooltip's hit chance (EngineBase.attack_odds): it counts advantage and
## disadvantage, Inspiration, Sharpshooter / Great Weapon Master, Bless-style dice, Halfling Lucky, a wider
## critical range and a natural 1, and it agrees with thousands of real roll_attack rolls.
## Run: Godot --headless --path . res://tests/hit_odds_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func near(a: float, b: float, tol: float, what: String) -> void:
	check(absf(a - b) <= tol, "%s (got %.4f, want %.4f)" % [what, a, b])

func eng() -> CombatEngine:
	return Session.engine

func fresh(weapon: String) -> Dictionary:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var ch = Rules.new_character()
	ch.merge({"name": "Ari", "race": "human", "background": "soldier", "base_scores": {"str": 16, "dex": 16, "con": 12, "int": 10, "wis": 12, "cha": 10},
		"classes": [{"id": "fighter", "level": 1}], "skills": ["athletics", "perception"],
		"equipment": {"armor": "", "shield": false, "weapons": [weapon]}}, true)
	var pid := Session.add_character(ch, 1, Vector2i(5, 5))
	return eng().C(pid)

func monster(at: Vector2i, mid: String) -> Dictionary:
	Session.request({"type": "dm_place_monster", "mid": mid, "at": at})
	var ms: Array = eng().all_combatants().filter(func(o): return o.kind == "monster" and o.pos == at)
	return ms[0] if not ms.is_empty() else {}

func atk_of(c: Dictionary, wid: String) -> Dictionary:
	for a in eng().attacks_of(c):
		if str(a.get("id", "")).contains(wid) or str(a.get("name", "")).to_lower().contains(wid):
			return a
	return eng().attacks_of(c)[0]

## The share of real rolls that hit, with the same bonus the attack uses.
func real_rate(c: Dictionary, t: Dictionary, atk: Dictionary, n: int, bonus := 0) -> float:
	var hits := 0
	for i in n:
		var r: Dictionary = eng().roll_attack(c, t, atk, {"melee": atk.get("melee", true), "bonus": bonus})
		if r.hit:
			hits += 1
	return float(hits) / n

func _ready() -> void:
	var c := fresh("longbow")
	var t := monster(Vector2i(10, 5), "goblin")
	var atk := atk_of(c, "longbow")
	var ac: int = eng().eff_ac(t)
	var th: int = int(atk.to_hit)
	print("== plain (+%d vs AC %d)" % [th, ac])
	var base: Dictionary = eng().attack_odds(c, t, atk)
	near(base.p, eng().hit_chance(th, ac, int(base.adv)), 0.0001, "plain matches the old formula")
	check(base.notes.is_empty(), "no notes on a plain attack: %s" % str(base.notes))
	near(base.p, real_rate(c, t, atk, 4000), 0.03, "plain matches real rolls")

	print("== sharpshooter")
	c.feats = c.get("feats", []) + ["sharpshooter"]
	c.toggles["sharpshooter"] = true
	var ss: Dictionary = eng().attack_odds(c, t, atk)
	check(ss.power, "Sharpshooter switch counted")
	check(int(ss.to_hit) == th - 5, "to-hit drops by 5")
	near(ss.p, eng().hit_chance(th - 5, ac, int(ss.adv)), 0.0001, "Sharpshooter odds")
	check(" ".join(ss.notes).contains("Sharpshooter"), "Sharpshooter named in the notes")
	near(ss.p, real_rate(c, t, atk, 4000, -5), 0.03, "Sharpshooter matches real rolls")
	c.toggles.erase("sharpshooter")

	print("== advantage / disadvantage / inspiration")
	var adv: Dictionary = eng().attack_odds(c, t, atk, {"adv": 1})
	near(adv.p, eng().hit_chance(th, ac, 1), 0.0001, "advantage")
	var dis: Dictionary = eng().attack_odds(c, t, atk, {"adv": -1})
	near(dis.p, eng().hit_chance(th, ac, -1), 0.0001, "disadvantage")
	c.inspiration = true
	c.toggles["use_insp"] = true
	var ins: Dictionary = eng().attack_odds(c, t, atk)
	check(int(ins.adv) == 1, "Inspiration switched on gives advantage")
	c.inspiration = false
	c.toggles.erase("use_insp")

	print("== bless")
	eng().add_effect(c, {"name": "Bless", "src": "test", "mods": {"attack_dice": "1d4"}, "rounds": 10, "tick_cid": c.id})
	var bl: Dictionary = eng().attack_odds(c, t, atk)
	var want := 0.0
	for k in range(1, 5):
		want += eng().hit_chance(th + k, ac, 0) / 4.0
	near(bl.p, want, 0.0001, "Bless averages the four results")
	check(" ".join(bl.notes).contains("1d4"), "Bless die named")
	near(bl.p, real_rate(c, t, atk, 4000), 0.03, "Bless matches real rolls")
	eng().remove_effects_where(c, func(e): return e.get("src", "") == "test")

	print("== halfling lucky / crit range / natural 1")
	var hard := monster(Vector2i(12, 5), "goblin")
	hard.ac = 40
	var nope: Dictionary = eng().attack_odds(c, hard, atk)
	near(nope.p, 0.05, 0.0001, "only a natural 20 hits AC 40")
	c.vals["crit_range"] = 19
	near(eng().attack_odds(c, hard, atk).p, 0.10, 0.0001, "19-20 crit range hits AC 40 on 19 or 20")
	c.vals["crit_range"] = 20
	hard.ac = -100
	near(eng().attack_odds(c, hard, atk).p, 0.95, 0.0001, "a natural 1 still misses")
	c.tags["halfling_lucky"] = true
	near(eng().attack_odds(c, hard, atk).p, 1.0 - 1.0 / 400.0, 0.0001, "Halfling Lucky rerolls the 1")

	print("== great weapon master")
	var g := fresh("greatsword")
	var t2 := monster(Vector2i(6, 5), "goblin")
	var gs := atk_of(g, "greatsword")
	g.feats = g.get("feats", []) + ["great_weapon_master"]
	g.toggles["gwm"] = true
	var gw: Dictionary = eng().attack_odds(g, t2, gs)
	check(gw.power and int(gw.to_hit) == int(gs.to_hit) - 5, "GWM -5 with a heavy weapon")

	print("HIT ODDS DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
