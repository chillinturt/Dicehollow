extends Node
## Headless checks for the second round of deferred items (2026-11-29): costly material components (used up from
## the purse, or carried as items), found spellbooks, warlock pact boons, and the monster editor's spellcasting,
## reactions and legendary actions (with their engine side).
## (Familiar water forms are in companion_test; lights from VTT files in bg_align_test.)
## Run: Godot --headless --path . res://tests/deferred2_test.tscn   (exit code 1 on failure)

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

func mark() -> void:
	Session.state.log = []

func log_text() -> String:
	return "\n".join(Session.state.get("log", []).map(func(l): return str(l)))

func quiet(ch: Dictionary) -> Dictionary:
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		q[fid] = true
	ch["auto_fix"] = q
	return ch

func sheet(name: String, classes: Array, scores := {"str": 10, "dex": 14, "con": 12, "int": 16, "wis": 14, "cha": 16}, extra := {}) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": name, "race": "human", "background": "sage", "base_scores": scores, "classes": classes,
		"skills": ["perception", "arcana"], "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	ch.merge(extra, true)
	return quiet(ch)

func fresh() -> void:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false

func monster(at: Vector2i, mid := "goblin") -> Dictionary:
	req({"type": "dm_place_monster", "mid": mid, "at": at})
	var ms: Array = eng().all_combatants().filter(func(o): return o.kind == "monster" and o.pos == at)
	return ms[0] if not ms.is_empty() else {}

func _ready() -> void:
	_components()
	_spellbooks()
	_pact_boons()
	await _legendary()
	_drawing()
	_summons()
	print("DEFERRED2 DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ costly material components

func _components() -> void:
	print("== costly material components")
	fresh()
	var e := eng()
	check(int(Data.spell("revivify").get("cost_gp", 0)) == 300 and int(Data.spell("stoneskin").get("cost_gp", 0)) == 100, "Revivify (300 gp) and Stoneskin (100 gp) use up their components")
	check(str(Data.spell("chromatic_orb").get("focus_item", "")) == "diamond_50" and not Data.item("diamond_50").is_empty(), "Chromatic Orb needs a 50 gp diamond, kept")
	for sid in ["chromatic_orb", "identify", "warding_bond", "holy_aura", "summon_beast", "summon_fey", "summon_shadowspawn", "summon_undead",
			"summon_aberration", "summon_construct", "summon_elemental", "summon_celestial", "summon_fiend", "summon_draconic_spirit"]:
		var fid := str(Data.spell(sid).get("focus_item", ""))
		check(fid != "" and str(Data.item(fid).get("for", "")) == sid, "%s's component is an item (%s)" % [sid, fid])
	var pid := Session.add_character(sheet("Orbmaker", [{"id": "wizard", "level": 7, "subclass": ""}], {},
		{"spells": {"wizard": ["fire_bolt", "chromatic_orb", "magic_missile"]}, "spellbook": ["chromatic_orb", "magic_missile"]}), 1, Vector2i(3, 3))
	var c: Dictionary = e.C(pid)
	var gob := monster(Vector2i(6, 3))
	Inventory.list(c).clear()
	var a := e.find_action(c, "sp:chromatic_orb")
	check(not a.is_empty() and not a.enabled and "Diamond (50 gp)" in str(a.reason), "without a diamond Chromatic Orb is greyed out (%s)" % str(a.get("reason", "")))
	check(not e.execute(pid, "sp:chromatic_orb", {"targets": [gob.id], "slot": 1, "opts": {"dtype": "fire"}}), "and the engine refuses it")
	Inventory.add(c, "diamond_50", 1)
	a = e.find_action(c, "sp:chromatic_orb")
	check(a.enabled, "with one in the pack it can be cast (%s)" % str(a.get("reason", "")))
	check(e.execute(pid, "sp:chromatic_orb", {"targets": [gob.id], "slot": 1, "opts": {"dtype": "fire"}}), "cast")
	check(Inventory.has_item(c, "diamond_50"), "the diamond is not used up")
	# A monster casts from its stat block: no items needed.
	var mage := monster(Vector2i(10, 8), "mage")
	check(e.spell_focus_missing(mage, {}, Data.spell("chromatic_orb")) == "", "a monster needs no component items")
	check(e.spell_focus_missing(c, {"item_uid": "x"}, Data.spell("chromatic_orb")) == "", "nor does a scroll")
	# Used up: from the purse.
	c.coins = {"gp": 99}
	c.casting[0].spells.append("stoneskin")
	a = e.find_action(c, "sp:stoneskin")
	check(not a.is_empty() and not a.enabled and "100 gp" in str(a.reason), "Stoneskin needs 100 gp of diamond dust (%s)" % str(a.get("reason", "")))
	c.coins = {"gp": 150}
	mark()
	check(e.execute(pid, "sp:stoneskin", {"targets": [pid], "slot": 4}), "Stoneskin cast with the gold in hand")
	check(Inventory.wealth_cp(Inventory.coins(c)) == 5000 and "uses up 100 gp" in log_text(), "and 100 gp is used up")
	# Shops.
	var stock := Inventory.shop_stock("general")
	check("diamond_50" in stock and "pearl_100" in stock and "gilded_acorn" in stock, "the general store sells costly components")
	check("diamond_50" in Inventory.shop_stock("everything"), "and so does the Grand Bazaar")
	check(Inventory.buy_rate({"id": "diamond_50"}, {}) == 100, "a shop pays a component's full value (it is a gem)")
	# Hoards: some 100 gp gems are pearls.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pearls := 0
	for i in 400:
		for g in Inventory.roll_hoard_goods(rng, 1):
			if str(g.id) == "pearl_100":
				pearls += int(g.qty)
	check(pearls > 0, "hoards sometimes hold pearls (%d in 400 rolls)" % pearls)

# ================================================================ found spellbooks

func _spellbooks() -> void:
	print("== found spellbooks")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Copyist", [{"id": "wizard", "level": 5, "subclass": ""}], {},
		{"spells": {"wizard": ["fire_bolt", "magic_missile"]}, "spellbook": ["magic_missile", "shield"]}), 1, Vector2i(3, 3))
	var c: Dictionary = e.C(pid)
	c.coins = {"gp": 500}
	req({"type": "dm_give", "cids": [pid], "id": "spellbook", "book": ["sleep", "fireball", "cure_wounds", "shield", "cone_of_cold"], "owner": "Morgrave"})
	var books: Array = Inventory.list(c).filter(func(x): return x.get("book", null) is Array)
	check(books.size() == 1, "the DM gives a spellbook with spells in it")
	var bk: Dictionary = books[0] if not books.is_empty() else {}
	check(bk.get("book", []) == ["sleep", "fireball", "shield", "cone_of_cold"], "only wizard spells of 1st level or higher are written in it (%s)" % str(bk.get("book", [])))
	check(Inventory.display_name(bk) == "Morgrave's spellbook (4 spells)", "it is named for its owner (%s)" % Inventory.display_name(bk))
	check("Level 3: Fireball" in Inventory.describe(bk) and "2 hours and 50 gp" in Inventory.describe(bk), "its description lists the spells by level and how copying works")
	var sh: Dictionary = Session.sheets[pid]
	var uid := str(bk.get("uid", ""))
	check(Inventory.copy_problem(sh, c, bk, false, "shield").contains("already"), "a spell already in your book can't be copied again")
	check(Inventory.copy_problem(sh, c, bk, false, "cone_of_cold").contains("level 5"), "nor one of a level you have no slots for")
	check(Inventory.copy_problem(sh, c, bk, false, "misty_step").contains("isn't in the book"), "nor one that isn't in it")
	check(Inventory.copy_problem(sh, c, bk, true, "sleep").contains("fight"), "nor during a fight")
	mark()
	req({"type": "inv", "cid": pid, "op": "copy", "uid": uid, "spell": "fireball"})
	sh = Session.sheets[pid]
	check("fireball" in Rules.wizard_spellbook(sh), "Fireball is copied out of the found book")
	check(Inventory.wealth_cp(Inventory.coins(c)) == 35000, "for 150 gp (50 gp per level): %d cp left" % Inventory.wealth_cp(Inventory.coins(c)))
	check("6 hours" in log_text() and not "Arcana" in log_text(), "it takes 6 hours and needs no Arcana check")
	check(not Inventory.find(c, uid).is_empty(), "and the book is kept")
	req({"type": "inv", "cid": pid, "op": "copy", "uid": uid, "spell": "sleep"})
	check("sleep" in Rules.wizard_spellbook(Session.sheets[pid]), "another spell can be copied from it")
	# A random book.
	req({"type": "dm_give", "cids": [pid], "id": "spellbook", "book_n": 5, "book_level": 2})
	var rnd: Array = Inventory.list(c).filter(func(x): return x.get("book", null) is Array and str(x.get("owner", "")) == "")
	check(rnd.size() == 1 and rnd[0].book.size() == 5 and rnd[0].book.all(func(s): return int(Data.spell(str(s)).level) <= 2 and "wizard" in Data.spell(str(s)).classes), "a random book: 5 wizard spells up to level 2")
	req({"type": "dm_give", "cids": [pid], "id": "spellbook"})
	check(Inventory.list(c).any(func(x): return str(x.id) == "spellbook" and not x.has("book")), "a plain spellbook is still a blank book")
	check(ItemPicker.named_spells("Shield, sleep ,  Magic Missile, nonsense") == ["shield", "sleep", "magic_missile"], "the DM can name the spells (unknown names skipped)")
	# Enemy casters: only with the DM's switch, which is off by default.
	check(not Session.state.get("loot_spellbooks", false), "spellcasters carrying spellbooks is off by default")
	var mage := monster(Vector2i(4, 3), "mage")
	check(Inventory.monster_book(mage).has("fireball") and not Inventory.monster_book(mage).has("fire_bolt"), "a mage's book holds its levelled wizard spells")
	check(Inventory.monster_book(monster(Vector2i(8, 8), "priest")).is_empty(), "a priest (Wisdom caster) carries none")
	mage.hp = 0
	e._kill(mage, "test")
	var n_books := func() -> int: return Inventory.list(c).filter(func(x): return x.get("book", null) is Array).size()
	var before: int = n_books.call()
	_search(c, mage)
	check(n_books.call() == before, "with the switch off, searching a slain mage finds no spellbook")
	req({"type": "dm_loot_spellbooks", "on": true})
	check(Session.state.get("loot_spellbooks", false), "the DM switches it on")
	var mage2 := monster(Vector2i(12, 5), "mage")
	mage2.hp = 0
	e._kill(mage2, "test")
	_search(c, mage2)
	check(n_books.call() == before + 1, "now a slain mage carries its spellbook")

## Search Body on `body` as `c`, from the square beside it.
func _search(c: Dictionary, body: Dictionary) -> void:
	c.pos = body.pos + Vector2i(0, 1)
	eng().execute(c.id, "obj_search", {"cell": body.pos})

# ================================================================ pact boons

func lock(level: int, boon: String, invs: Array, extra := {}) -> Dictionary:
	var x := {"choices": {"pact_boon": boon}, "invocations": invs}
	x.merge(extra, true)
	if x.has("pact_weapon"):
		x.choices.pact_weapon = x.pact_weapon
		x.erase("pact_weapon")
	return sheet("Warlock %s" % boon, [{"id": "warlock", "level": level, "subclass": "fiend"}], {"str": 14, "dex": 12, "con": 12, "int": 10, "wis": 10, "cha": 16}, x)

func turn_of(c: Dictionary) -> void:
	var e := eng()
	if not Session.state.in_combat:
		e.start_combat()
	Session.state.turn = Session.state.order.find(c.id)
	e.begin_turn(c)

func _pact_boons() -> void:
	print("== pact boons")
	# Choices and prerequisites.
	var two := lock(2, "blade", [])
	check(not Progression.feature_choices(Rules.derive(two).features.keys()).any(func(r): return r.key == "pact_boon"), "no pact boon before 3rd level")
	var three := lock(3, "blade", [])
	var fc: Array = Progression.feature_choices(Rules.derive(three).features.keys())
	check(fc.any(func(r): return r.key == "pact_boon" and r.items.size() == 4), "at 3rd level the sheet offers four pact boons")
	var opts: Dictionary = Progression.option_limits(lock(5, "blade", [])).filter(func(o): return o.key == "invocations")[0].options
	check(opts.has("thirsting_blade") and opts.has("eldritch_smite") and not opts.has("book_of_ancient_secrets") and not opts.has("lifedrinker"),
		"a 5th-level blade warlock may take Thirsting Blade and Eldritch Smite, not tome invocations or Lifedrinker (12th)")
	opts = Progression.option_limits(lock(5, "tome", [])).filter(func(o): return o.key == "invocations")[0].options
	check(opts.has("book_of_ancient_secrets") and not opts.has("thirsting_blade"), "a tome warlock gets the tome's invocations")
	check(Progression.pact_boon_of(lock(3, "", [])) == "tome", "an unpicked pact boon reads as the Tome")
	# --- Pact of the Blade.
	var st := Rules.derive(lock(5, "blade", ["thirsting_blade"], {"pact_weapon": "glaive"}))
	var pw: Array = st.weapons.filter(func(w): return w.get("pact", false))
	check(pw.size() == 1 and pw[0].weapon == "glaive" and pw[0].magic and int(pw[0].to_hit) == 2 + 3, "the pact weapon: a magic glaive, proficient (+5) (%s)" % str(pw))
	check(int(st.vals.attacks) == 2, "Thirsting Blade: two attacks")
	check(int(Rules.derive(lock(5, "tome", ["thirsting_blade"])).vals.attacks) == 1, "Thirsting Blade does nothing without the blade")
	st = Rules.derive(lock(5, "blade", ["improved_pact_weapon"], {"pact_weapon": "longbow"}))
	pw = st.weapons.filter(func(w): return w.get("pact", false))
	check(pw.size() == 1 and pw[0].weapon == "longbow" and int(pw[0].to_hit) == 1 + 3 + 1 and "+1" in str(pw[0].name), "Improved Pact Weapon: a +1 longbow (%s)" % str(pw))
	st = Rules.derive(lock(5, "blade", [], {"pact_weapon": "longbow"}))
	check(st.weapons.filter(func(w): return w.get("pact", false))[0].weapon == "longsword", "without it a bow isn't allowed: a longsword")
	fresh()
	var e := eng()
	var bid := Session.add_character(lock(12, "blade", ["thirsting_blade", "eldritch_smite", "lifedrinker"], {"pact_weapon": "longsword"}), 1, Vector2i(3, 3))
	var b: Dictionary = e.C(bid)
	var ogre := monster(Vector2i(4, 3), "ogre")
	var patk: Dictionary = e.attacks_of(b).filter(func(w): return w.get("pact", false))[0]
	turn_of(b)
	var hc: Dictionary = e.hit_choices(b, patk)
	check(int(hc.get("eldritch_smite", 0)) == 1 + int(b.pact_level), "a pact weapon hit offers Eldritch Smite (%s)" % str(hc))
	b.toggles.eldritch_smite = true
	var used0: int = int(b.pact_used)
	var parts: Array = e.weapon_damage(b, ogre, patk, {"crit": false, "roll": 15}, {})
	check(parts.any(func(p): return p.type == "necrotic") , "Lifedrinker adds necrotic damage (%s)" % str(parts))
	check(parts.any(func(p): return p.type == "force") and int(b.pact_used) == used0 + 1, "Eldritch Smite spends a pact slot for force damage")
	check(e.has_cond(ogre, "prone"), "and knocks the Large ogre prone")
	check(not e.hit_choices(b, patk).has("eldritch_smite"), "once per turn")
	# --- Pact of the Chain.
	fresh()
	e = eng()
	var cid := Session.add_character(lock(5, "chain", ["investiture_of_the_chain_master", "gift_of_the_ever_living_ones"]), 1, Vector2i(3, 3))
	var c: Dictionary = e.C(cid)
	c.coins = {"gp": 50}
	var ff: Dictionary = e.find_action(c, "rit:find_familiar")
	check(not ff.is_empty() and ff.enabled, "a chain warlock casts Find Familiar as a ritual")
	check(c.casting[0].spells.has("find_familiar") and not Rules.derive(lock(5, "blade", [])).casting[0].spells.has("find_familiar"), "it is known (only with the chain)")
	check(["imp", "pseudodragon", "quasit", "sprite"].all(func(m): return ff.choices.any(func(r): return r[0] == m)), "the imp, pseudodragon, quasit and sprite are offered")
	check(e.execute(cid, "rit:find_familiar", {"cell": Vector2i(4, 3), "opts": {"form": "imp", "spirit": "fiend"}}), "an imp familiar is called")
	var imp: Dictionary = e.chain_familiar(c)
	check(not imp.is_empty() and imp.monster_id == "imp", "the imp serves the warlock")
	check(int(imp.fly) >= 40 and imp.get("magic_attacks", false) and int(imp.get("dc_override", 0)) == int(c.casting[0].dc), "Investiture: it flies 40 ft, strikes magically, uses the warlock's DC")
	check(e.ever_living_gift(c), "Gift of the Ever-Living Ones: the familiar is near")
	var gob := monster(Vector2i(5, 3), "goblin")
	turn_of(c)
	var cs: Dictionary = e.find_action(c, "chain_strike")
	check(not cs.is_empty() and cs.enabled and cs.cost == "attack", "the warlock can forgo an attack to let the imp strike")
	var hp0: int = int(gob.hp)
	mark()
	check(e.execute(cid, "chain_strike", {"targets": [gob.id]}), "the imp attacks")
	check(not e.can_react(imp) and "sends" in log_text(), "with its reaction")
	check(not e.find_action(c, "chain_command").get("enabled", true), "so it can't be commanded again this round")
	imp.turn.reaction = true
	var cc: Dictionary = e.find_action(c, "chain_command")
	check(cc.enabled and cc.cost == "bonus", "Investiture: a bonus action commands it to attack")
	# --- Pact of the Tome.
	fresh()
	e = eng()
	var tid := Session.add_character(lock(9, "tome", ["book_of_ancient_secrets", "gift_of_the_protectors"],
		{"spells": {"warlock": ["eldritch_blast", "hex"], "tome": ["sacred_flame", "guidance", "shillelagh", "fire_bolt"], "tome_rituals": ["detect_magic", "comprehend_languages", "fireball"]}}), 1, Vector2i(3, 3))
	var t: Dictionary = e.C(tid)
	var tome: Array = t.casting.filter(func(x): return x["class"] == "tome")
	check(tome.size() == 1 and tome[0].spells == ["sacred_flame", "guidance", "shillelagh"], "the Book of Shadows holds three cantrips from any class (%s)" % str(tome))
	check(not e.find_action(t, "sp:sacred_flame").is_empty() and not e.find_action(t, "sp:guidance").is_empty(), "a cleric cantrip can be cast")
	check(not e.find_action(t, "rit:detect_magic").is_empty() and e.find_action(t, "sp:detect_magic").is_empty(), "Book of Ancient Secrets: Detect Magic only as a ritual")
	check(e.find_action(t, "rit:fireball").is_empty(), "a non-ritual can't be written there")
	var ally := Session.add_character(sheet("Ally", [{"id": "fighter", "level": 3, "subclass": ""}]), 1, Vector2i(5, 5))
	var al: Dictionary = e.C(ally)
	al.hp = 5
	e.apply_damage(al, [{"amount": 12, "type": "slashing"}], {}, {})
	check(int(al.hp) == 1 and e.res_left(t, "gift_of_the_protectors") == 0, "Gift of the Protectors: the ally drops to 1 HP instead")
	e.apply_damage(al, [{"amount": 5, "type": "slashing"}], {}, {})
	check(int(al.hp) == 0, "only once per long rest")
	# --- Pact of the Talisman.
	fresh()
	e = eng()
	var wid := Session.add_character(lock(12, "talisman", ["protection_of_the_talisman", "rebuke_of_the_talisman", "bond_of_the_talisman"]), 1, Vector2i(3, 3))
	var w: Dictionary = e.C(wid)
	var fid := Session.add_character(sheet("Wearer", [{"id": "fighter", "level": 3, "subclass": ""}]), 1, Vector2i(4, 3))
	var fw: Dictionary = e.C(fid)
	check(e.talisman_wearer(w).id == wid, "the warlock wears the talisman to start with")
	check(e.execute(wid, "give_talisman", {"targets": [fid]}) and e.talisman_wearer(w).id == fid, "and hands it to an ally")
	var left: int = e.res_left(w, "talisman")
	check(e.talisman_d4(fw, 3) > 0 and e.res_left(w, "talisman") == left - 1, "a failed check by 3: the talisman adds a d4")
	check(e.talisman_d4(fw, 7) == 0, "not when a d4 can't help")
	check(e.talisman_d4(e.C(wid), 2) == 0, "and not for someone not wearing it")
	var pl: int = e.res_left(w, "talisman_protection")
	check(e.talisman_d4(fw, 2, true) > 0 and e.res_left(w, "talisman_protection") == pl - 1, "Protection of the Talisman: a d4 on a failed save")
	var orc := monster(Vector2i(5, 3), "orc")
	turn_of(orc)
	var orc_hp: int = int(orc.hp)
	var opos: Vector2i = orc.pos
	e._after_attack(orc, fw, {"hit": true})
	check(int(orc.hp) == orc_hp - int(w.prof) and orc.pos != opos, "Rebuke of the Talisman: psychic damage and a push (%d -> %d, %s)" % [orc_hp, int(orc.hp), str(orc.pos)])
	fw.pos = Vector2i(12, 8)
	turn_of(w)
	check(e.execute(wid, "bond_talisman", {}) and e.cheb(w.pos, fw.pos) <= 1, "Bond of the Talisman: the warlock teleports beside the wearer")
	# --- At-will invocations.
	fresh()
	e = eng()
	var aid := Session.add_character(lock(15, "chain", ["armor_of_shadows", "chains_of_carceri"]), 1, Vector2i(3, 3))
	var aw: Dictionary = e.C(aid)
	var ma: Dictionary = e.find_action(aw, "sp:mage_armor")
	check(not ma.is_empty() and ma.get("innate", false) or ma.get("slots", []).size() > 0, "Armor of Shadows: Mage Armor at will")
	var dev := monster(Vector2i(6, 3), "imp")
	var orc2 := monster(Vector2i(7, 5), "orc")
	turn_of(aw)
	check(not e.execute(aid, "sp:hold_monster", {"targets": [orc2.id], "slot": 5}), "Chains of Carceri won't bind an orc")
	check(e.execute(aid, "sp:hold_monster", {"targets": [dev.id], "slot": 5}), "but binds a fiend")
	check(aw.get("carceri", {}).has(str(dev.id)), "and remembers it until a long rest")

# ================================================================ monster editor: spells, reactions, legendary actions

func _legendary() -> void:
	print("== monster editor: spellcasting, reactions, legendary actions")
	var ui := Control.new()
	add_child(ui)
	var ed := MonsterEditor.new({})
	ui.add_child(ed)
	await get_tree().process_frame
	ed.d.name = "zz Legend Test Drake"
	ed.d.hp = 200
	ed.d.cr = 8
	ed.attacks[0].name = "Claw"
	ed.attacks[0].to_hit = 30
	var sweep: Dictionary = ed._new_save()
	sweep.name = "Tail Sweep"
	sweep.area = {"shape": "emanation", "size": 10}
	ed.save_acts.append(sweep)
	ed.spell_on = true
	ed.spell_txt = {"at_will": "Fire Bolt, nonsense spell", "spells": "Shield"}
	ed.d.spellcasting.slots = [2, 0, 0, 0, 0, 0, 0, 0, 0]
	ed.d.reactions = [{"name": "Parry", "kind": "parry", "ac": 3}, {"name": "Riposte", "kind": "retaliate", "action": "Claw"}]
	ed.d.legendary_count = 3
	ed.d.legendary_actions = [{"name": "Claw", "kind": "use", "action": "Claw", "cost": 1}, {"name": "Sweep", "kind": "use", "action": "Tail Sweep", "cost": 2},
		{"name": "Glide", "kind": "move", "cost": 1}, {"name": "Roar", "kind": "special", "desc": "Everyone hears it.", "cost": 1}]
	ed._fill_reactions()
	ed._fill_legendary()
	ed._save()
	check("nonsense spell" in ed.msg.text, "an unknown spell name is refused (%s)" % ed.msg.text)
	ed.spell_txt.at_will = "Fire Bolt"
	ed._save()
	var found := ""
	for id in Data.custom_monsters:
		if Data.custom_monsters[id].name == "zz Legend Test Drake":
			found = id
	check(found != "", "the monster saved")
	if found == "":
		ui.queue_free()
		return
	var m: Dictionary = Data.monster(found)
	check(m.get("spellcasting", {}).get("at_will", []) == ["fire_bolt"] and m.spellcasting.spells == ["shield"] and m.spellcasting.slots == [2], "spellcasting saved: at will, known, slots trimmed (%s)" % str(m.get("spellcasting", {})))
	check(m.reactions.size() == 2 and m.reactions[0].kind == "parry" and int(m.reactions[0].ac) == 3 and m.reactions[1].action == "Claw", "reactions saved")
	check(m.legendary_actions.size() == 4 and int(m.legendary_count) == 3 and int(m.legendary_actions[1].cost) == 2, "legendary actions saved")
	# Reopen: the editor shows it ticked.
	var ed2 := MonsterEditor.new(m)
	check(ed2.spell_on and ed2.spell_txt.at_will == "Fire Bolt" and ed2.d.legendary_actions.size() == 4, "the editor reopens it with its spells and legendary actions")
	ed2.free()
	ui.queue_free()
	# --- In play.
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Hero", [{"id": "fighter", "level": 5, "subclass": ""}]), 1, Vector2i(3, 3))
	var pc: Dictionary = e.C(pid)
	pc.hp = 500
	pc.max_hp = 500
	var dr := monster(Vector2i(4, 3), found)
	check(dr.get("legendary", {}).get("max", 0) == 3 and dr.legendary_acts.size() == 4, "the monster has 3 legendary actions")
	check(not e.find_action(dr, "sp:fire_bolt").is_empty(), "and casts Fire Bolt")
	check(e.parry_bonus(dr, pc) == 3, "Parry: +3 AC against the hero")
	req({"type": "dm_start_combat"})
	Session.auto_monsters = true
	# The hero's turn: the drake's legendary actions show for the DM while it isn't its turn. MM 11: one at the end of
	# another creature's turn; taken while the hero is busy (here, after a move), it waits for that turn to end.
	e.s.turn = e.s.order.find(pid)
	e.begin_turn(pc)
	pc.turn.moved = 5
	var la: Dictionary = e.find_action(dr, "leg:leg0")
	check(not la.is_empty() and la.enabled and la.cost == "legendary", "the DM can take a legendary action during the hero's turn")
	check(not e.find_action(dr, "leg:leg3").is_empty(), "including a text-only one")
	mark()
	check(e.execute(dr.id, "leg:leg0", {"targets": [pid]}) and int(dr.legendary.left) == 3 and "at the end of" in log_text(),
		"Claw as a legendary action: it waits for the end of the hero's turn")
	check(not e.find_action(dr, "leg:leg1").enabled, "one legendary action at the end of each turn")
	e._legendary_window(pc)   # the hero's turn ends
	check(int(dr.legendary.left) == 2 and "takes a legendary action: Claw" in log_text(), "as it ends, the Claw: one point spent (%d left)" % int(dr.legendary.left))
	# The hero's next turn: Tail Sweep at its end.
	e.begin_turn(pc)
	pc.turn.moved = 5
	check(e.execute(dr.id, "leg:leg1", {"targets": [pid], "cell": dr.pos}), "Tail Sweep, declared during the hero's next turn")
	e._legendary_window(pc)
	check(int(dr.legendary.left) == 0, "Tail Sweep costs two")
	check(not e.find_action(dr, "leg:leg0").enabled, "none left now")
	# Its own turn: the points come back, and legendary actions can't be taken then.
	e.s.turn = e.s.order.find(dr.id)
	e.begin_turn(dr)
	check(int(dr.legendary.left) == 3 and not e.find_action(dr, "leg:leg0").enabled, "they come back at the start of its turn, but not for use on it")
	# Automatic use at the end of the hero's turn (the game plays the monster).
	e.s.turn = e.s.order.find(pid)
	e.begin_turn(pc)
	Session.state.legendary_auto = true
	mark()
	e.end_turn()
	check("takes a legendary action" in log_text(), "at the end of the hero's turn the drake uses a legendary action by itself")
	# Retaliate.
	mark()
	dr.turn.reaction = true
	e._after_attack(pc, dr, {"hit": true})
	check("strikes back" in log_text(), "Riposte: hit in melee, it strikes back")
	# Parry in a real attack: some hits are turned aside.
	var parried := false
	var w: Dictionary = e.attacks_of(pc)[0].duplicate(true)
	w.to_hit = int(dr.ac) - 12
	for i in 120:
		dr.turn.reaction = true
		mark()
		e.roll_attack(pc, dr, w, {"melee": true})
		if "parries" in log_text():
			parried = true
			check(not e.can_react(dr), "a parry uses the reaction")
			break
	check(parried, "Parry turns some hits into misses")
	CharacterStore.delete_custom_monster(found)
	check(Data.monster(found).is_empty(), "the test monster is deleted")

# ================================================================ drawing on the map

func _drawing() -> void:
	print("== drawing on the map")
	fresh()
	req({"type": "draw", "pts": [1.0, 1.0, 3.5, 1.0, 3.5, 4.0], "col": "#ff6b6b", "w": 4})
	var dl: Array = Session.state.get("drawings", [])
	check(dl.size() == 1 and dl[0].who == "DM" and dl[0].col == "#ff6b6b" and dl[0].pts.size() == 6, "the DM draws a line (%s)" % str(dl))
	Session.players[7] = {"name": "Ann", "cids": []}
	Session._handle(7, {"type": "draw", "pts": [5, 5, 6, 6], "col": "nonsense"})
	dl = Session.state.drawings
	check(dl.size() == 2 and dl[1].who == "Ann" and dl[1].col == Drawings.COLORS[0], "a player draws too (a bad colour becomes gold)")
	Session._handle(7, {"type": "draw", "pts": [5, 5]})
	Session._handle(7, {"type": "draw", "pts": ["x", 1, 2, 3]})
	check(Session.state.drawings.size() == 2, "a line needs two points of numbers")
	Session._handle(7, {"type": "draw", "pts": [-50, -50, 999, 999]})
	var clamp_l: Dictionary = Session.state.drawings[-1]
	check(float(clamp_l.pts[0]) == 0.0 and float(clamp_l.pts[2]) == float(Session.state.w), "points are kept on the map")
	check(Session.request_problem({"type": "draw", "pts": "lots"}, 7) != "", "pts must be a list")
	var dm_id: int = int(Session.state.drawings[0].id)
	Session._handle(7, {"type": "draw_erase", "id": dm_id})
	check(not Drawings.find(Session.state, dm_id).is_empty(), "a player can't erase the DM's line")
	check(Drawings.nearest(Session.state, Vector2(3.5, 3.8), 0.6, "Ann", false).is_empty() and not Drawings.nearest(Session.state, Vector2(3.5, 3.8), 0.6, "DM", true).is_empty(),
		"only the lines you may erase are picked under the mouse")
	Session._handle(7, {"type": "draw_clear", "all": true})
	check(Session.state.drawings.size() == 1 and Session.state.drawings[0].who == "DM", "a player's Clear removes only their own lines")
	Session._handle(7, {"type": "draw", "pts": [8, 8, 9, 9]})
	req({"type": "draw_erase", "id": int(Session.state.drawings[-1].id)})
	check(Session.state.drawings.size() == 1, "the DM erases anyone's line")
	# Saved with the map / scene.
	var snap: Dictionary = Session.map_snapshot()
	check(snap.get("drawings", []).size() == 1, "drawings are saved with the map")
	req({"type": "dm_clear_map"})
	check(Session.state.drawings.is_empty(), "clearing the map clears them")
	req({"type": "dm_load_map", "map": snap})
	check(Session.state.drawings.size() == 1 and Session.state.drawings[0].col == "#ff6b6b", "and loading it brings them back")
	Drawings.shift(Session.state, Vector2i(2, 3))
	check(float(Session.state.drawings[0].pts[0]) == 3.0 and float(Session.state.drawings[0].pts[1]) == 4.0, "an endless map growing moves them along")
	req({"type": "draw_clear", "all": true})
	check(Session.state.drawings.is_empty(), "the DM clears every drawing")
	Session.players.erase(7)

# ================================================================ Tasha's summons and the Conjure spells

func _summons() -> void:
	print("== summon and conjure spells")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Summoner", [{"id": "wizard", "level": 11, "subclass": ""}], {},
		{"spells": {"wizard": ["summon_undead", "summon_fiend", "summon_beast", "summon_aberration"]}, "spellbook": ["summon_undead", "summon_fiend", "summon_beast", "summon_aberration"]}), 1, Vector2i(3, 3))
	var c: Dictionary = e.C(pid)
	for fid in ["gilded_skull", "ruby_vial", "gilded_acorn", "tentacle_vial"]:
		Inventory.add(c, fid, 1)
	var a: Dictionary = e.find_action(c, "sp:summon_undead")
	check(a.enabled and a.get("choice_key", "") == "kind" and a.choices.size() == 3, "Summon Undead offers ghostly, putrid and skeletal (%s)" % str(a.get("reason", "")))
	check(e.execute(pid, "sp:summon_undead", {"cell": Vector2i(5, 3), "slot": 5, "opts": {"kind": "skeletal"}}), "a skeletal spirit is summoned with a 5th-level slot")
	var sp: Array = e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == pid)
	var u: Dictionary = sp[0] if not sp.is_empty() else {}
	check(not u.is_empty() and int(u.ac) == 16 and int(u.max_hp) == 50 and int(u.vals.attacks) == 2, "AC 11 + 5, 30 HP + 10 per level above 3rd, two attacks (%s)" % str([u.get("ac"), u.get("max_hp")]))
	check(u.attacks[0].name == "Grave Bolt" and not u.attacks[0].melee and int(u.attacks[0].to_hit) == int(c.casting[0].attack) and "2d4+8" in str(u.attacks[0].damage[0].dice), "its Grave Bolt uses the caster's spell attack, 2d4 + 3 + 5")
	check("necrotic" in u.immune and str(u.type) == "undead", "an undead with its immunities")
	check(c.conc.get("spell", "") == "summon_undead", "the caster concentrates on it")
	e.end_concentration(c, true)
	e.purge_gone()
	check(e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == pid).is_empty(), "losing concentration ends it")
	check(e.execute(pid, "sp:summon_fiend", {"cell": Vector2i(6, 6), "slot": 6, "opts": {"kind": "devil"}}), "a devil spirit")
	var dv: Dictionary = e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == pid)[0]
	check(int(dv.max_hp) == 40 and int(dv.fly) == 60 and dv.tags.has("magic_resistance") and int(dv.sz) == 2, "a devil: 40 HP, flies 60 ft, Magic Resistance, Large")
	e.end_concentration(c, true)
	e.purge_gone()
	check(e.find_action(c, "sp:summon_beast").get("choice_key", "") == "beast", "Summon Beast now asks which spirit (air, land or water)")
	# Conjure Animals.
	var did := Session.add_character(sheet("Druid", [{"id": "druid", "level": 9, "subclass": "land"}], {"str": 10, "dex": 14, "con": 12, "int": 10, "wis": 16, "cha": 10},
		{"spells": {"druid": ["conjure_animals", "conjure_elemental"]}}), 1, Vector2i(10, 8))
	var d: Dictionary = e.C(did)
	var ca: Dictionary = e.find_action(d, "sp:conjure_animals")
	check(ca.enabled and ca.choices.any(func(r): return r[0] == "wolf" and "×8" in str(r[1])) and ca.choices.any(func(r): return r[0] == "polar_bear" and not "×" in str(r[1])), "Conjure Animals lists beasts with how many come (eight wolves, one polar bear)")
	check(not ca.choices.any(func(r): return r[0] == "giant_ape"), "nothing above CR 2")
	check(e.execute(did, "sp:conjure_animals", {"cell": Vector2i(12, 8), "slot": 3, "opts": {"form": "wolf"}}), "eight wolves are conjured")
	var wolves: Array = e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == did)
	check(wolves.size() == 8 and wolves.all(func(o): return o.monster_id == "wolf" and o.team == d.team and str(o.type) == "fey"), "eight fey wolves on the druid's side (%d)" % wolves.size())
	e.end_concentration(d, true)
	e.purge_gone()
	check(e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == did).is_empty(), "they vanish with the concentration")
	check(e.execute(did, "sp:conjure_animals", {"cell": Vector2i(12, 8), "slot": 5, "opts": {"form": "dire_wolf"}}), "a 5th-level slot doubles it")
	check(e.all_combatants().filter(func(o): return str(o.get("summoner", "")) == did).size() == 4, "four dire wolves (two × 2)")
	e.end_concentration(d, true)
	e.purge_gone()
	d.slots_used = [0, 0, 0, 0, 0]
	var ce: Dictionary = e.find_action(d, "sp:conjure_elemental")
	check(ce.choices.any(func(r): return r[0] == "fire_elemental") and e.execute(did, "sp:conjure_elemental", {"cell": Vector2i(14, 8), "slot": 5, "opts": {"form": "fire_elemental"}}), "Conjure Elemental: a fire elemental")
	check(not e.execute(did, "sp:conjure_elemental", {"cell": Vector2i(14, 8), "slot": 5, "opts": {"form": "wolf"}}) or e.all_combatants().filter(func(o): return o.get("monster_id", "") == "wolf").is_empty(), "a beast can't be called with it")
