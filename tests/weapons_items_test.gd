extends Node
## Magic weapons I (armory chat 6): the DMG and XGtE weapons that fit the hooks the game already has, Arrows of
## Slaying, and the DMG optional firearms and explosives behind the DM's "Firearms and gunpowder" switch.
## Run: Godot --headless --path . res://tests/weapons_items_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

## A sheet holding only `id` (with base `base`), equipped and attuned (or not).
func armed(id: String, base := "", att := true, who := "Grukka") -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
	if id != "":
		var extra := {"eq": true, "att": att}
		if base != "":
			extra["base"] = base
		Inventory.add(ch, id, 1, extra)
	Inventory.sync_equipment(ch)
	return ch

func _ready() -> void:
	Inventory.firearms_on = false
	_data()
	_sheet_effects()
	_hit_powers()
	_actions()
	_ammo()
	_firearms()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

func _data() -> void:
	print("== data")
	for id in ["berserker_axe", "dwarven_thrower", "frost_brand", "mace_of_smiting", "mace_of_terror", "scimitar_of_speed", "sword_of_life_stealing",
			"sword_of_sharpness", "sword_of_wounding", "trident_of_fish_command", "veterans_cane", "unbreakable_arrow", "walloping_ammunition",
			"pistol", "musket", "firearm_bullets", "bomb", "gunpowder_horn", "gunpowder_keg"]:
		check(not Data.item(id).is_empty(), "item exists: " + id)
	var types := ["aberration", "beast", "celestial", "construct", "dragon", "elemental", "fey", "fiend", "giant", "humanoid", "monstrosity", "ooze", "plant", "undead"]
	check(types.all(func(t): return not Data.item("arrow_of_%s_slaying" % t).is_empty()), "an Arrow of Slaying for each of the 14 creature types")
	check(Data.item("arrow_of_dragon_slaying").effects.slay.types == ["dragon"], "...and each names its own type")
	check(Inventory.base_ok(Data.item("frost_brand"), Data.item("longsword")) and not Inventory.base_ok(Data.item("frost_brand"), Data.item("mace")), "Frost Brand is a sword, not a mace")
	check(Inventory.base_ok(Data.item("berserker_axe"), Data.item("greataxe")) and Inventory.base_ok(Data.item("scimitar_of_speed"), Data.item("scimitar")), "Berserker Axe takes axes; the Scimitar of Speed is a scimitar")
	check(Inventory.base_ok(Data.item("arrow_of_dragon_slaying"), Data.item("arrows")) and not Inventory.base_ok(Data.item("arrow_of_dragon_slaying"), Data.item("crossbow_bolts")), "arrows of slaying are arrows")
	check(Inventory.is_firearm(Data.item("pistol")) and not Inventory.is_firearm(Data.item("longbow")), "firearms are marked")
	check(str(Data.item("pistol").damage) == "1d10" and str(Data.item("musket").damage) == "1d12" and int(Data.item("pistol").range) == 30 and int(Data.item("musket").long_range) == 120, "pistol 1d10 30/90, musket 1d12 40/120")

# ================================================================ what the sheet shows

func _sheet_effects() -> void:
	print("== sheet effects")
	var lvl := Rules.total_level(armed("", ""))
	var hp_plain := int(Rules.derive(armed("", "")).max_hp)
	var hp_axe := int(Rules.derive(armed("berserker_axe", "greataxe")).max_hp)
	check(hp_axe == hp_plain + lvl, "Berserker Axe: +1 hit point per level (%d -> %d at level %d)" % [hp_plain, hp_axe, lvl])
	check(int(Rules.derive(armed("berserker_axe", "greataxe", false)).max_hp) == hp_plain, "...only while attuned")
	var fb := Rules.derive(armed("frost_brand", "longsword"))
	check("fire" in fb.resist, "Frost Brand: resistance to fire damage")
	check(not "fire" in Rules.derive(armed("frost_brand", "longsword", false)).resist, "...not unattuned")
	var fa: Dictionary = {}
	for a in fb.weapons:
		if str(a.weapon) == "longsword":
			fa = a
	check(not fa.is_empty() and fa.damage.any(func(d): return str(d.type) == "cold" and str(d.dice) == "1d6"), "Frost Brand: 1d6 cold on every hit")
	check(bool(fa.get("magic", false)), "...and it is a magic weapon")
	# Dwarven Thrower: a +3 warhammer you can throw.
	var dt := Rules.derive(armed("dwarven_thrower", "warhammer"))
	var tw: Dictionary = {}
	var mw: Dictionary = {}
	for a in dt.weapons:
		if str(a.id) == "wt_warhammer":
			tw = a
		if str(a.id) == "w_warhammer":
			mw = a
	check(not tw.is_empty() and bool(tw.thrown) and int(tw.range) == 20 and int(tw.long_range) == 60, "Dwarven Thrower: thrown 20/60 ft")
	check(not mw.is_empty() and int(mw.wb) == 3, "...a +3 warhammer")
	var plain_hammer := Rules.derive(armed("warhammer", "", false))
	check(not plain_hammer.weapons.any(func(a): return str(a.id) == "wt_warhammer"), "an ordinary warhammer can't be thrown")
	# Scimitar of Speed: its own bonus action attack.
	var ss := Rules.derive(armed("scimitar_of_speed", "scimitar"))
	check(ss.weapons.any(func(a): return str(a.id) == "speed_scimitar" and str(a.cost) == "bonus" and bool(a.free_bonus)), "Scimitar of Speed: a bonus action attack with no Attack action first")
	check(not Rules.derive(armed("scimitar_of_speed", "scimitar", false)).weapons.any(func(a): return str(a.id) == "speed_scimitar"), "...only attuned")
	check(not Rules.derive(armed("", "")).weapons.any(func(a): return str(a.id).begins_with("speed_")), "a plain character has none")
	# Veteran's Cane: only a cane until it is drawn.
	var vc := armed("veterans_cane", "longsword", false)
	check(not Rules.derive(vc).weapons.any(func(a): return str(a.weapon) == "longsword"), "Veteran's Cane: no blade while it is a cane")
	Inventory.find(vc, uid_of(vc, "veterans_cane")).lit = true
	check(Rules.derive(vc).weapons.any(func(a): return str(a.weapon) == "longsword" and bool(a.magic)), "...drawn, a magic longsword")

# ================================================================ riders on a hit

func _fight(item: String, base: String, att := true) -> Array:
	var state := EngineBase.new_state(20, 12)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(item, base, att), 1)
	hero.pos = Vector2i(4, 4)
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 4) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _sum(arr: Array) -> int:
	var n := 0
	for p in arr:
		n += int(p.amount)
	return n

func _hit_powers() -> void:
	print("== riders on a hit")
	var nat20 := {"crit": true, "nat": 20, "hit": true}
	var hit := {"hit": true, "nat": 12}
	# Mace of Smiting.
	var f := _fight("mace_of_smiting", "mace")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var armor := _foe(eng, "m1", "animated_armor")
	var gob := _foe(eng, "m2", "goblin", 6, 4)
	var atk := {"item": "mace_of_smiting", "damage": [{"dice": "1d6+4", "type": "bludgeoning"}]}
	check(_sum(Inventory.hit_extra(hero, armor, atk, hit)) == 2 and Inventory.hit_extra(hero, gob, atk, hit).is_empty(), "Mace of Smiting: +2 more damage to a construct (+3 in all), nothing extra on a goblin")
	check(_sum(Inventory.hit_extra(hero, gob, atk, nat20)) == 7, "...a 20: 7 extra bludgeoning")
	check(_sum(Inventory.hit_extra(hero, armor, atk, nat20)) == 2 + 14, "...14 extra on a construct")
	armor.hp = 20
	Inventory.on_weapon_hit(eng, hero, armor, atk, nat20)
	check(armor.hp <= 0 or not eng.alive(armor), "a construct left with 25 hit points or fewer by a 20 is destroyed")
	var armor2 := _foe(eng, "m3", "animated_armor", 7, 4)
	armor2.hp = armor2.max_hp
	Inventory.on_weapon_hit(eng, hero, armor2, atk, nat20)
	check(eng.alive(armor2), "...a healthy one is not")
	# Sword of Life Stealing.
	f = _fight("sword_of_life_stealing", "longsword")
	eng = f[0]
	hero = f[1]
	gob = _foe(eng, "m2", "goblin")
	var skel := _foe(eng, "m3", "skeleton", 6, 4)
	atk = {"item": "sword_of_life_stealing", "damage": [{"dice": "1d8+4", "type": "slashing"}]}
	var ls := Inventory.hit_extra(hero, gob, atk, nat20)
	check(ls.size() == 1 and int(ls[0].amount) == 10 and str(ls[0].type) == "necrotic", "Life Stealing: a 20 deals 10 extra necrotic damage")
	check(Inventory.hit_extra(hero, gob, atk, hit).is_empty(), "...only on a 20")
	check(Inventory.hit_extra(hero, skel, atk, nat20).is_empty(), "...never to undead (or constructs)")
	hero.temp_hp = 0
	Inventory.on_weapon_hit(eng, hero, gob, atk, nat20)
	check(int(hero.get("temp_hp", 0)) == 10, "...and the wielder gains 10 temporary hit points")
	hero.temp_hp = 0
	Inventory.on_weapon_hit(eng, hero, skel, atk, nat20)
	check(int(hero.get("temp_hp", 0)) == 0, "...none from an undead")
	# Sword of Sharpness.
	f = _fight("sword_of_sharpness", "longsword")
	eng = f[0]
	hero = f[1]
	gob = _foe(eng, "m2", "goblin")
	atk = {"item": "sword_of_sharpness", "damage": [{"dice": "1d8+6", "type": "slashing"}]}
	var sh := Inventory.hit_extra(hero, gob, atk, nat20)
	check(sh.size() == 1 and int(sh[0].amount) >= 4 and int(sh[0].amount) <= 24 and str(sh[0].type) == "slashing", "Sword of Sharpness: a 20 adds 4d6 slashing")
	check(Inventory.hit_extra(hero, gob, atk, hit).is_empty(), "...and nothing on an ordinary hit")
	check(bool(Data.item("sword_of_sharpness").effects.maximize_objects) and Rules.derive(armed("sword_of_sharpness", "longsword")).weapons.any(func(a): return int(a.wb) == 2), "...a +2 sword that maximizes damage to objects")
	# Sword of Wounding.
	f = _fight("sword_of_wounding", "longsword")
	eng = f[0]
	hero = f[1]
	gob = _foe(eng, "m2", "goblin")
	skel = _foe(eng, "m3", "skeleton", 6, 4)
	atk = {"item": "sword_of_wounding", "damage": [{"dice": "1d8+4", "type": "slashing"}]}
	gob.hp = 60
	gob.max_hp = 60
	Inventory.on_weapon_hit(eng, hero, gob, atk, hit)
	var wnd: Dictionary = {}
	for e in gob.effects:
		if str(e.get("tag", "")) == "wounded":
			wnd = e
	check(not wnd.is_empty() and int(wnd.wounds) == 1 and str(wnd.tick_damage.dice) == "1d4" and str(wnd.save_ends.ability) == "con" and int(wnd.save_ends.dc) == 15, "Sword of Wounding: a hit wounds (1d4 necrotic a turn, DC 15 Con save ends it)")
	Inventory.on_weapon_hit(eng, hero, gob, atk, hit)
	var wcount := 0
	for e in gob.effects:
		if str(e.get("tag", "")) == "wounded":
			wcount += 1
			wnd = e
	check(wcount == 1 and int(wnd.wounds) == 2 and str(wnd.tick_damage.dice) == "2d4", "...a second wound stacks on the first (2d4)")
	var hp_before: int = gob.hp
	eng._tick_damage(gob, "start")
	check(gob.hp < hp_before and hp_before - gob.hp <= 8, "...at the start of its turn the wounded creature takes it (%d)" % (hp_before - gob.hp))
	Inventory.on_weapon_hit(eng, hero, skel, atk, hit)
	check(not skel.effects.any(func(e): return str(e.get("tag", "")) == "wounded"), "...undead can't be wounded")
	# Giant Slayer's relatives: Dwarven Thrower thrown damage.
	f = _fight("dwarven_thrower", "warhammer")
	eng = f[0]
	hero = f[1]
	gob = _foe(eng, "m2", "goblin")
	var ogre := _foe(eng, "m3", "ogre", 6, 4)
	var thrown := {"item": "dwarven_thrower", "thrown": true, "damage": [{"dice": "1d8+6", "type": "bludgeoning"}]}
	var melee := {"item": "dwarven_thrower", "damage": [{"dice": "1d8+6", "type": "bludgeoning"}]}
	var lo := 99
	var hi := 0
	var ogre_hi := 0
	for i in 60:
		var n := _sum(Inventory.hit_extra(hero, gob, thrown, hit))
		lo = mini(lo, n)
		hi = maxi(hi, n)
		ogre_hi = maxi(ogre_hi, _sum(Inventory.hit_extra(hero, ogre, thrown, hit)))
	check(lo >= 1 and hi <= 8, "Dwarven Thrower: 1d8 more when thrown (%d-%d)" % [lo, hi])
	check(ogre_hi > 8 and ogre_hi <= 16, "...2d8 against a giant (up to %d)" % ogre_hi)
	check(Inventory.hit_extra(hero, gob, melee, hit).is_empty(), "...nothing extra swung in the hand")

# ================================================================ actions

func _actions() -> void:
	print("== actions")
	# Frost Brand puts out nonmagical flames.
	var f := _fight("frost_brand", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var gob := _foe(eng, "m2", "goblin", 8, 4)
	var far := _foe(eng, "m3", "goblin", 18, 4)
	for g in [gob, far]:
		eng.add_effect(g, {"name": "Torch (lit)", "src": g.id, "light_uid": "t" + str(g.id), "light_ft": 20, "light_bright": 10, "light_id": "torch", "rounds": 600, "tick_cid": g.id})
	var acts := eng.get_actions(hero)
	check(acts.any(func(a): return str(a.id) == "inv:power:" + uid_of(hero, "frost_brand")), "Frost Brand: a Douse Flames action")
	eng.execute(hero.id, "inv:power:" + uid_of(hero, "frost_brand"), {})
	check(not gob.effects.any(func(e): return e.has("light_uid")), "...a torch within 30 ft goes out")
	check(far.effects.any(func(e): return e.has("light_uid")), "...one 65 ft away does not")
	check(int(Inventory.find(hero, uid_of(hero, "frost_brand")).charges) == 0, "...once until dawn")
	Inventory.dawn(hero)
	check(int(Inventory.find(hero, uid_of(hero, "frost_brand")).charges) == 1, "...dawn gives it back")
	# Mace of Terror.
	f = _fight("mace_of_terror", "mace")
	eng = f[0]
	hero = f[1]
	var foes: Array = []
	for i in 8:
		foes.append(_foe(eng, "m%d" % (i + 10), "goblin", 6 + i % 3, 2 + i / 3))
	var wall := _foe(eng, "m30", "goblin", 18, 9)
	var mace := Inventory.find(hero, uid_of(hero, "mace_of_terror"))
	check(int(mace.charges) == 3, "Mace of Terror: 3 charges")
	check(eng.get_actions(hero).any(func(a): return str(a.id) == "inv:power:" + str(mace.uid)), "...a Frighten action")
	eng.execute(hero.id, "inv:power:" + str(mace.uid), {})
	var scared := foes.filter(func(g): return eng.has_cond(g, "frightened")).size()
	check(scared >= 1, "...goblins that fail the DC 15 Wisdom save are frightened (%d of 8)" % scared)
	check(not eng.has_cond(wall, "frightened"), "...one beyond 30 ft is not")
	check(int(Inventory.find(hero, str(mace.uid)).charges) == 2, "...a charge is spent")
	# Scimitar of Speed shows its bonus action attack from the start of the turn.
	f = _fight("scimitar_of_speed", "scimitar")
	eng = f[0]
	hero = f[1]
	gob = _foe(eng, "m2", "goblin")
	var sa: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "atk:speed_scimitar":
			sa = a
	check(not sa.is_empty() and str(sa.cost) == "bonus", "Scimitar of Speed: its bonus action attack is on the list")
	eng.start_combat()
	var guard := 0
	while str(eng.current().get("id", "")) != str(hero.id) and guard < 10:
		eng.end_turn()
		guard += 1
	sa = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "atk:speed_scimitar":
			sa = a
	check(not sa.is_empty() and bool(sa.enabled), "...and works without the Attack action first (%s)" % str(sa.get("reason", "")))
	eng.s.in_combat = false
	# Trident of Fish Command casts dominate beast with its charges.
	f = _fight("trident_of_fish_command", "trident")
	eng = f[0]
	hero = f[1]
	var tri := Inventory.find(hero, uid_of(hero, "trident_of_fish_command"))
	check(int(tri.charges) == 3, "Trident of Fish Command: 3 charges")
	check(eng.get_actions(hero).any(func(a): return str(a.get("id", "")).begins_with("inv:cast:") and str(a.id).ends_with("dominate_beast")), "...a dominate beast cast")
	# Veteran's Cane is drawn with a bonus action.
	f = _fight("veterans_cane", "longsword", false)
	eng = f[0]
	hero = f[1]
	var cane := uid_of(hero, "veterans_cane")
	var ia: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:ignite:" + cane:
			ia = a
	check(not ia.is_empty() and str(ia.name) == "Draw the blade" and str(ia.cost) == "bonus", "Veteran's Cane: Draw the blade (a bonus action)")
	eng.execute(hero.id, "inv:ignite:" + cane, {})
	check(bool(Inventory.find(hero, cane).get("lit", false)) and bool(hero.get("gear_dirty", false)), "...which marks the blade drawn (the sheet rebuilds its attacks)")

# ================================================================ ammunition

func _ammo() -> void:
	print("== ammunition")
	var ch := armed("", "")
	Inventory.add(ch, "longbow", 1, {"eq": true})
	Inventory.add(ch, "arrow_of_dragon_slaying", 3, {"base": "arrows"})
	Inventory.add(ch, "arrow_of_giant_slaying", 2, {"base": "arrows"})
	Inventory.add(ch, "unbreakable_arrow", 3, {"base": "arrows"})
	Inventory.add(ch, "walloping_ammunition", 4, {"base": "arrows"})
	Inventory.sync_equipment(ch)
	var state := EngineBase.new_state(20, 12)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", ch, 1)
	hero.pos = Vector2i(2, 4)
	state.combatants[hero.id] = hero
	var names: Array = eng.get_actions(hero).filter(func(a): return str(a.id).begins_with("atk:w_longbow")).map(func(a): return str(a.name))
	check(names.size() == 5, "a longbow gets the plain shot and one action per kind of special arrow (%d: %s)" % [names.size(), ", ".join(names)])
	check(names.any(func(n): return n.contains("Dragon Slaying")), "...Arrows of Dragon Slaying among them")
	var dragon := _foe(eng, "m1", "red_dragon_wyrmling", 5, 4)
	dragon.hp = 200
	dragon.max_hp = 200
	var hit := {"hit": true, "nat": 12}
	var atk := {"ammo_item": "arrow_of_dragon_slaying", "damage": [{"dice": "1d8+3", "type": "piercing"}], "weapon": "longbow"}
	var hp0: int = dragon.hp
	var lowest := 999
	var highest := 0
	for i in 12:
		dragon.hp = 200
		Inventory.on_weapon_hit(eng, hero, dragon, atk, hit)
		var lost: int = 200 - dragon.hp
		lowest = mini(lowest, lost)
		highest = maxi(highest, lost)
	check(lowest >= 3 and highest <= 60 and highest >= 10, "Arrow of Dragon Slaying: 6d10 more piercing to a dragon, half on a save (%d-%d)" % [lowest, highest])
	var gob := _foe(eng, "m2", "goblin", 6, 4)
	gob.hp = 50
	Inventory.on_weapon_hit(eng, hero, gob, atk, hit)
	check(gob.hp == 50, "...nothing to a goblin")
	var ogre := _foe(eng, "m3", "ogre", 7, 4)
	ogre.hp = 200
	Inventory.on_weapon_hit(eng, hero, ogre, {"ammo_item": "arrow_of_giant_slaying", "damage": atk.damage, "weapon": "longbow"}, hit)
	check(ogre.hp < 200, "...an Arrow of Giant Slaying hurts an ogre")
	# Walloping Ammunition.
	var tipped := 0
	for i in 16:
		var g := _foe(eng, "w%d" % i, "goblin", 8, 1 + i % 8)
		Inventory.on_weapon_hit(eng, hero, g, {"ammo_item": "walloping_ammunition", "damage": atk.damage, "weapon": "longbow"}, hit)
		if eng.has_cond(g, "prone"):
			tipped += 1
	check(tipped >= 2 and tipped < 16, "Walloping Ammunition: a DC 10 Strength save or prone (%d of 16 fell)" % tipped)
	# Spent pieces: slaying arrows lose their magic on a hit, unbreakable ones all come back, walloping ones are destroyed.
	var piece_slay := {"id": "arrow_of_dragon_slaying", "base": "arrows", "qty": 1}
	var piece_unb := {"id": "unbreakable_arrow", "base": "arrows", "qty": 1}
	var piece_wal := {"id": "walloping_ammunition", "base": "arrows", "qty": 1}
	for i in 4:
		Inventory.note_spent(hero, piece_slay.duplicate(), true)
		Inventory.note_spent(hero, piece_unb.duplicate(), true)
		Inventory.note_spent(hero, piece_wal.duplicate(), true)
	Inventory.note_spent(hero, piece_wal.duplicate(), false)
	Inventory.note_spent(hero, piece_wal.duplicate(), false)
	Inventory.combat_over(eng)
	var back: Array = hero.get("ammo_recover", [])
	var got := {}
	for r in back:
		got[str(r.id)] = int(r.qty)
	check(got.get("arrows", 0) == 2, "after the fight: half the slaying arrows come back, as plain arrows (%s)" % str(got))
	check(got.get("unbreakable_arrow", 0) == 4, "...every Unbreakable Arrow comes back, still magic")
	check(got.get("walloping_ammunition", 0) == 1, "...Walloping Ammunition that hit is gone, the two that missed come back by halves")

# ================================================================ firearms

func _firearms() -> void:
	print("== firearms and gunpowder")
	var all_kinds := ["general", "smith", "alchemist", "magic", "everything", "runesmith", "bowyer", "tinker", "trophy", "trader", "night", "gunsmith"]
	Inventory.firearms_on = false
	var off_leak := false
	for k in all_kinds:
		for id in Inventory.shop_stock(k, "rare"):
			if Inventory.is_firearm(Data.item(str(id))):
				off_leak = true
	check(not off_leak, "switch off: no shop of any kind stocks a firearm")
	check(Inventory.shop_stock("gunsmith").is_empty(), "...and a gunsmith has nothing")
	check(Crafting.tool_for("pistol") == "" and Crafting.tool_for("bomb") == "" and not Crafting.fabricable("musket"), "...they can't be crafted or fabricated")
	check(not Loadout.any_pool("?martial").has("pistol") and not Loadout.any_pool("?martial").has("musket"), "...and never show up as a starting-gear choice (even on)")
	var off_loot := 0
	for i in 400:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + i
		var loot := MapObjects.roll_loot(rng, 3, true)
		for g in loot.get("gear", []):
			if Inventory.is_firearm(Data.item(str(g.id))):
				off_loot += 1
	check(off_loot == 0, "...none turn up in 400 chests")
	Inventory.firearms_on = true
	var on_ids := {}
	for k in all_kinds:
		var ids: Array = Inventory.shop_stock(k, "rare").filter(func(id): return Inventory.is_firearm(Data.item(str(id))))
		on_ids[k] = ids
	check(on_ids["gunsmith"].size() == 6, "switch on: a gunsmith stocks all six (%s)" % str(on_ids["gunsmith"]))
	check(on_ids["tinker"].size() == 6, "...a gnome tinker's workshop too")
	check(["general", "smith", "alchemist", "magic", "everything", "runesmith", "bowyer", "trophy", "trader", "night"].all(func(k): return on_ids[k].is_empty()), "...no other shop does, not even the grand bazaar")
	check(Crafting.tool_for("pistol") == "smiths_tools" and Crafting.tool_for("bomb") == "alchemists_supplies", "...smiths make pistols, alchemists bombs")
	check(Crafting.fabricable("musket"), "...and Fabricate can make a musket")
	var on_loot := 0
	var kinds := {}
	for i in 400:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + i
		var loot := MapObjects.roll_loot(rng, 3, true)
		for g in loot.get("gear", []):
			if Inventory.is_firearm(Data.item(str(g.id))):
				on_loot += 1
				kinds[str(g.id)] = true
	check(on_loot >= 20 and on_loot <= 120 and kinds.size() >= 4, "...they turn up in chests (%d firearm lots in 400, %d kinds)" % [on_loot, kinds.size()])
	var plain_a := {}
	var plain_b := {}
	for i in 60:
		var r1 := RandomNumberGenerator.new()
		r1.seed = 77 + i
		Inventory.firearms_on = false
		plain_a[i] = MapObjects.roll_loot(r1, 2, true)
		var r2 := RandomNumberGenerator.new()
		r2.seed = 77 + i
		Inventory.firearms_on = true
		plain_b[i] = MapObjects.roll_loot(r2, 2, true)
	var same := 0
	for i in 60:
		var ga: Array = plain_a[i].get("gear", []).filter(func(g): return not Inventory.is_firearm(Data.item(str(g.id))))
		var gb: Array = plain_b[i].get("gear", []).filter(func(g): return not Inventory.is_firearm(Data.item(str(g.id))))
		if str(ga) == str(gb) and plain_a[i].get("gp", 0) == plain_b[i].get("gp", 0):
			same += 1
	check(same == 60, "...and the rest of each chest rolls exactly as it did without the switch (%d of 60)" % same)
	# A pistol in a fight.
	var ch := armed("", "")
	Inventory.add(ch, "pistol", 1, {"eq": true})
	Inventory.add(ch, "firearm_bullets", 10)
	Inventory.sync_equipment(ch)
	var state := EngineBase.new_state(20, 12)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", ch, 1)
	hero.pos = Vector2i(2, 4)
	state.combatants[hero.id] = hero
	var pa: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id).begins_with("atk:w_pistol") and not "@" in str(a.id):
			pa = a
	check(not pa.is_empty() and int(pa.range) >= 90 and str(pa.name).contains("(10)"), "a pistol shoots at 30/90 ft and counts its bullets (%s)" % str(pa.get("name", "")))
	var gob := _foe(eng, "m1", "goblin", 6, 4)
	gob.hp = 500
	gob.max_hp = 500
	for i in 6:
		eng.execute(hero.id, "atk:w_pistol", {"targets": [gob.id]})
	check(Inventory.count(hero, "firearm_bullets") == 4, "...each shot uses one bullet (%d left)" % Inventory.count(hero, "firearm_bullets"))
	check(gob.hp < 500, "...and the pistol hurts")
	# Bombs and gunpowder.
	var bh := armed("", "")
	Inventory.add(bh, "bomb", 2)
	Inventory.add(bh, "gunpowder_keg", 1)
	Inventory.sync_equipment(bh)
	var s2 := EngineBase.new_state(24, 14)
	var e2 := CombatEngine.new(s2)
	var th := CombatantFactory.from_character("p2", bh, 1)
	th.pos = Vector2i(11, 6)
	s2.combatants[th.id] = th
	var near: Array = []
	for i in 3:
		var g := _foe(e2, "n%d" % i, "goblin", 12, 6 + i - 1)
		g.hp = 100
		g.max_hp = 100
		near.append(g)
	var away := _foe(e2, "far", "goblin", 12, 10)
	away.hp = 100
	away.max_hp = 100
	var acts := e2.get_actions(th)
	check(acts.any(func(a): return str(a.id) == "inv:burst:" + uid_of(th, "bomb")), "a bomb is thrown at a point")
	e2.execute(th.id, "inv:burst:" + uid_of(th, "bomb"), {"cell": Vector2i(12, 6)})
	var hurt := near.filter(func(g): return g.hp < 100).size()
	check(hurt >= 2 and away.hp == 100, "a bomb burns what's within 5 ft of where it lands (%d of 3), not one 5 squares off" % hurt)
	check(Inventory.count(th, "bomb") == 1, "...and is used up")
	var lost: int = 100 - int(near[1].hp)
	check(lost >= 1 and lost <= 18, "...3d6 fire, half on a save (%d)" % lost)   # a save halves as little as 3 to 1
	for g in near:
		g.hp = 100
	away.hp = 100
	e2.execute(th.id, "inv:burst:" + uid_of(th, "gunpowder_keg"), {"cell": Vector2i(12, 6)})
	check(near.all(func(g): return g.hp < 100) and away.hp < 100, "a gunpowder keg reaches 20 ft: the far goblin burns too")
	var klost: int = 100 - int(near[1].hp)
	check(klost >= 3 and klost <= 42, "...7d6, half on a save (%d)" % klost)   # DC 12 DEX: a save halves as little as 7 to 3
	# Gunsmiths in towns.
	_towns()
	Inventory.firearms_on = false

func _towns() -> void:
	print("== gunsmiths")
	var s := {"terrain": "forest", "seed": 3, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "style": "human"}
	var st: Dictionary = MapGenerator.generate(s).stream
	var towns: Array = Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18))
	var rels := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	var counts := {"village": 0, "town": 0, "city": 0}
	var with := {"village": 0, "town": 0, "city": 0}
	Inventory.firearms_on = false
	var off := 0
	for t in towns:
		for rel in rels:
			if "gunsmith" in Adventure.town_blocks(st, t, rel):
				off += 1
	check(off == 0, "switch off: no town has a gunsmith")
	Inventory.firearms_on = true
	for t in towns:
		var size := Adventure.town_size(st, t)
		counts[size] += 1
		if Adventure.town_has(st, t, "gunsmith"):
			with[size] += 1
	check(with["village"] == 0, "switch on: no village has one")
	check(with["city"] + with["town"] > 0, "...some towns and cities do (%d of %d towns, %d of %d cities)" % [with["town"], counts["town"], with["city"], counts["city"]])
	check(counts["city"] == 0 or float(with["city"]) / counts["city"] >= float(with["town"]) / maxf(1.0, counts["town"]) - 0.05, "...cities more often than towns")
	check(with["city"] + with["town"] < counts["city"] + counts["town"], "...but not every one")
	check(Adventure.SHOP_OF.get("gunsmith", "") == "gunsmith", "a gunsmith site opens a gunsmith shop")
	check(NameGen.place(RandomNumberGenerator.new(), "gunsmith", "human") != "", "...with its own name")
