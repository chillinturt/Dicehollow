extends Node
## Headless checks for harvesting poison (DMG p.258): which creatures have venom to harvest, the 1d6 minutes and
## the DC 20 Intelligence (Nature) check, a poisoner's kit, a botched harvest, the DMG's named poisons (serpent
## venom, wyvern poison, crawler mucus), harvested venom on a weapon, and helpless living creatures.
## Run: Godot --headless --path . res://tests/venom_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func eng() -> CombatEngine:
	return Session.engine

func ids(c: Dictionary) -> Array:
	return eng().get_actions(c).map(func(a): return str(a.id))

func fresh() -> Dictionary:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var ch = Rules.new_character()
	ch.merge({"name": "Vesk", "race": "human", "background": "sage", "base_scores": {"str": 10, "dex": 14, "con": 12, "int": 14, "wis": 12, "cha": 10},
		"classes": [{"id": "rogue", "level": 3, "subclass": "assassin"}], "skills": ["stealth", "perception", "acrobatics", "investigation"],
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	var pid := Session.add_character(ch, 1, Vector2i(5, 5))
	return eng().C(pid)

func monster(at: Vector2i, mid: String) -> Dictionary:
	req({"type": "dm_place_monster", "mid": mid, "at": at})
	var ms: Array = eng().all_combatants().filter(func(o): return o.kind == "monster" and o.pos == at)
	return ms[0] if not ms.is_empty() else {}

func slay(m: Dictionary) -> void:
	m.hp = 0
	eng()._kill(m, "test")

func vials(c: Dictionary, id: String) -> Array:
	return Inventory.list(c).filter(func(e): return str(e.id) == id)

func _ready() -> void:
	_which_creatures()
	_harvest()
	_coat()
	_living()
	print("VENOM DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _which_creatures() -> void:
	print("== which creatures")
	fresh()
	var pd := monster(Vector2i(10, 2), "pseudodragon")
	var v := Inventory.venom_of(pd)
	check(str(v.get("entry", {}).get("id", "")) == "harvested_venom" and str(v.entry.label) == "Pseudodragon venom (vial)", "a pseudodragon's sting gives pseudodragon venom")
	check(int(v.entry.price) == 20000 and str(v.entry.venom.condition) == "poisoned" and int(v.entry.venom.dc) == 11, "worth 200 gp, DC 11 or poisoned")
	check(str(Inventory.venom_of(monster(Vector2i(12, 2), "giant_poisonous_snake")).get("entry", {}).get("id", "")) == "serpent_venom", "a giant poisonous snake gives the DMG's serpent venom")
	check(str(Inventory.venom_of(monster(Vector2i(14, 2), "wyvern")).get("entry", {}).get("id", "")) == "wyvern_poison", "a wyvern gives wyvern poison")
	check(str(Inventory.venom_of(monster(Vector2i(20, 3), "carrion_crawler")).get("entry", {}).get("id", "")) == "crawler_mucus", "a carrion crawler gives crawler mucus")
	check(Inventory.venom_of(monster(Vector2i(10, 8), "goblin")).is_empty(), "a goblin has no venom")
	check(Inventory.venom_of(monster(Vector2i(12, 8), "drow")).is_empty() and Inventory.venom_of(monster(Vector2i(14, 8), "assassin")).is_empty(), "drow and assassins only poison their weapons")
	check(Inventory.venom_of(monster(Vector2i(16, 8), "sprite")).is_empty(), "a sprite's poisoned arrows aren't venom")
	check(int(Inventory.venom_of(monster(Vector2i(18, 8), "phase_spider")).entry.price) == 50000, "a phase spider's 4d8 venom is worth more (500 gp)")
	check(int(Inventory.venom_of(monster(Vector2i(20, 8), "spider")).entry.price) == 5000, "a tiny spider's 1d4 venom is worth 50 gp")
	check(not Data.item("crawler_mucus").has("use"), "crawler mucus is a contact poison: no Poison Weapon button")

func _harvest() -> void:
	print("== harvesting")
	var c := fresh()
	var pd := monster(Vector2i(6, 5), "pseudodragon")
	check(not ids(c).has("obj_harvest"), "nothing to harvest while it's alive and awake")
	slay(pd)
	var ha := eng().find_action(c, "obj_harvest")
	check(not ha.is_empty() and ha.enabled and MapObjects.valid_targets(eng(), c, ha).size() == 1, "Harvest Poison on the body within 5 ft")
	c.skills.nature = 40
	var t0 := int(Session.state.get("clock", 0))
	eng().execute(c.id, "obj_harvest", {"cell": pd.pos})
	var dt := int(Session.state.get("clock", 0)) - t0
	check(dt >= 10 and dt <= 60 and dt % 10 == 0, "takes 1d6 minutes (%d rounds)" % dt)
	var got := vials(c, "harvested_venom")
	check(got.size() == 1 and Inventory.display_name(got[0]) == "Pseudodragon venom (vial)" and Inventory.unit_price(got[0]) == 20000, "a success gives one dose")
	check(pd.get("harvested", false) and not ids(c).has("obj_harvest"), "one harvest per body")
	check(ids(c).has("obj_search"), "the body can still be searched for coins")
	# A second pseudodragon's dose stacks with the first.
	var pd2 := monster(Vector2i(4, 5), "pseudodragon")
	slay(pd2)
	eng().execute(c.id, "obj_harvest", {"cell": pd2.pos})
	got = vials(c, "harvested_venom")
	check(got.size() == 1 and int(got[0].qty) == 2, "two pseudodragon doses stack")
	# A poisoner's kit: proficiency bonus on top of Nature (+18 + 2 = at least 21).
	var sn := monster(Vector2i(5, 4), "giant_poisonous_snake")
	slay(sn)
	c.skills.nature = 18
	c.tools = ["poisoners_kit"]
	Inventory.add(c, "poisoners_kit", 1)
	eng().execute(c.id, "obj_harvest", {"cell": sn.pos})
	check(vials(c, "serpent_venom").size() == 1, "a poisoner's kit's proficiency carries a +18 to DC 20")
	# Botched: failing by 5 or more, the poison gets the harvester.
	var sn2 := monster(Vector2i(6, 6), "giant_poisonous_snake")
	slay(sn2)
	c.tools = []
	c.skills.nature = -40
	var hp0 := int(c.hp)
	eng().execute(c.id, "obj_harvest", {"cell": sn2.pos})
	check(int(c.hp) < hp0 and int(vials(c, "serpent_venom")[0].qty) == 1, "a botched harvest: the snake's venom bites (3d6, half on a save), no dose")
	# Not in a fight.
	var sp := monster(Vector2i(9, 9), "giant_spider")
	slay(sp)
	monster(Vector2i(20, 12), "goblin")
	req({"type": "dm_start_combat"})
	if Session.state.get("in_combat", false):
		var ha2 := eng().find_action(c, "obj_harvest")
		check(not ha2.is_empty() and not ha2.enabled, "Harvest Poison is greyed out in a fight")
	else:
		print("  (couldn't start a fight; skipped)")

func _coat() -> void:
	print("== venom on a weapon")
	var c := fresh()
	Inventory.add(c, "harvested_venom", 1, Inventory.venom_of(monster(Vector2i(20, 12), "pseudodragon")).entry)
	Inventory.add(c, "serpent_venom", 1)
	var labels: Array = eng().get_actions(c).map(func(a): return str(a.name))
	check(labels.has("Poison Weapon: Pseudodragon venom") and labels.has("Poison Weapon: Serpent Venom"), "each poison has its own button")
	var pv: Dictionary = vials(c, "harvested_venom")[0]
	var pa := eng().find_action(c, "inv:coat:" + str(pv.uid))
	check("DC 11 Constitution" in str(pa.desc) and "poisoned for 1 hour" in str(pa.desc), "the button says what the venom does")
	eng().execute(c.id, "inv:coat:" + str(pv.uid), {})
	check(vials(c, "harvested_venom").is_empty() and c.effects.any(func(e): return e.get("coat", {}).get("oh", null) is Dictionary), "coating the dagger uses the dose")
	var gob := monster(Vector2i(6, 5), "goblin")
	gob.save_bonus.con = -40
	var atk: Dictionary = eng().attacks_of(c).filter(func(a): return str(a.get("damage", [{}])[0].get("type", "")) == "piercing")[0]
	Inventory.on_weapon_hit(eng(), c, gob, atk, {"hit": true})
	check(eng().has_cond(gob, "poisoned"), "the next hit poisons the goblin")
	check(not c.effects.any(func(e): return e.get("coat", null) is Dictionary), "and the coating is spent")
	var sv: Dictionary = vials(c, "serpent_venom")[0]
	eng().execute(c.id, "inv:coat:" + str(sv.uid), {})
	var ogre := monster(Vector2i(9, 9), "ogre")
	ogre.save_bonus.con = -40
	var hp0 := int(ogre.hp)
	Inventory.on_weapon_hit(eng(), c, ogre, atk, {"hit": true})
	check(hp0 - int(ogre.hp) >= 3, "serpent venom: 3d6 poison damage (%d)" % (hp0 - int(ogre.hp)))

func _living() -> void:
	print("== helpless living creatures")
	var c := fresh()
	var pd := monster(Vector2i(6, 5), "pseudodragon")
	eng().add_effect(pd, {"name": "Asleep", "cond": "unconscious", "src": c.id, "rounds": 99999, "tick_cid": "none"})
	check(ids(c).has("obj_harvest"), "an unconscious pseudodragon can be milked")
	c.skills.nature = 40
	eng().execute(c.id, "obj_harvest", {"cell": pd.pos})
	check(vials(c, "harvested_venom").size() == 1 and eng().alive(pd) and not pd.get("harvested", false), "a dose, and it lives")
	check(not ids(c).has("obj_harvest"), "its venom needs a day to build up again")
	eng().pass_time(14400)
	check(ids(c).has("obj_harvest"), "after a day it can be milked again")
