extends Node
## Loot tables, shops and the final item audit (armory chat 17): the DMG's Magic Item Tables A to I and treasure
## hoards by challenge rating roll at the book's odds (10,000 rolls each), Xanathar's and Tasha's items stand in by
## their share, lair hoards are graded by reach, shops sell by town size (common and uncommon in villages and
## towns, rare in cities and grand bazaars, very rare only at the season's travelling merchant, legendary never),
## and every item of the PHB, DMG, XGtE and TCoE is in the data (tests/data/book_items.txt) unless it's left out on
## purpose. Then the items this chat added: Iron Bands, Ring of the Ram, the Manual of Golems, the Scroll of
## Protection, poisons given by the dose, the Devotee's Censer.
## Run: Godot --headless --path . res://tests/treasure_tables_test.tscn   (exit code 1 on failure)

## Book entries the game leaves out on purpose, and why. (Whole kinds of things the list doesn't name at all:
## trade goods, lifestyle expenses, food, drink and lodging, services and spellcasting for hire, trinkets, siege
## equipment (armory chat 29), Renaissance, modern and futuristic firearms and explosives beyond the DMG firearm
## switch, gemstones and art objects named one by one (the game keeps them by value: gem_10, art_250...).)
const EXCLUDED := {
	"Feed (per day)": "a stable's service, paid at the stable, not an item",
	"Stabling (per day)": "a stable's service, paid at the stable, not an item",
}
const N := 10000

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	print("== treasure tables test")
	_audit()
	_tables()
	_hoards()
	_lairs()
	_shops()
	_items()
	print("treasure_tables_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ the audit

static func _norm(s: String) -> String:
	var t := s.to_lower().replace("'", "").replace("’", "")
	var out := ""
	var sp := false
	for ch in t:
		var ok := (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if ok:
			if sp and out != "":
				out += " "
			out += ch
			sp = false
		else:
			sp = true
	return out

func _audit() -> void:
	print("== the audit: every PHB, DMG, XGtE and TCoE item against the data")
	var f := FileAccess.open("res://tests/data/book_items.txt", FileAccess.READ)
	check(f != null, "the book list is there")
	if f == null:
		return
	var by_name := {}
	for d in Data.items.values():
		by_name[_norm(str(d.get("name", "")))] = str(d.id)
	var ids: Array = Data.items.keys()
	var book := ""
	var counts := {}
	var missing: Array = []
	var excluded_seen := 0
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		if line.begins_with("["):
			book = line.trim_prefix("[").trim_suffix("]")
			continue
		counts[book] = int(counts.get(book, 0)) + 1
		var nm := line
		var want := ""
		if " = " in line:
			nm = line.get_slice(" = ", 0)
			want = line.get_slice(" = ", 1)
		var ok := false
		if want != "":
			if "*" in want:
				var re := RegEx.create_from_string("^" + want.replace("*", ".*") + "$")
				ok = ids.any(func(i): return re.search(str(i)) != null)
			else:
				ok = Data.items.has(want)
		else:
			var id2 := _norm(nm).replace(" ", "_")
			ok = by_name.has(_norm(nm)) or Data.items.has(id2) or ids.any(func(i): return str(i).begins_with(id2 + "_"))
		if not ok:
			if EXCLUDED.has(nm):
				excluded_seen += 1
			else:
				missing.append("%s: %s" % [book, nm])
	check(int(counts.get("DMG", 0)) >= 280 and int(counts.get("PHB", 0)) >= 200 and int(counts.get("XGtE", 0)) >= 45 and int(counts.get("TCoE", 0)) >= 45,
		"the list covers the four books (%s)" % str(counts))
	check(missing.is_empty(), "the audit finds 0 missing items (%d: %s)" % [missing.size(), ", ".join(missing.slice(0, 12))])
	check(excluded_seen == EXCLUDED.size(), "and the %d left out on purpose are named with a reason" % EXCLUDED.size())
	# Rarity fixes found by the audit.
	check(str(Data.item("shield_plus_3").rarity) == "very_rare" and str(Data.item("slippers_of_spider_climbing").rarity) == "uncommon", "Shield +3 is very rare and Slippers of Spider Climbing uncommon (DMG)")
	var src_n := Data.items.values().filter(func(d): return str(d.get("src", "")) in ["xgte", "tcoe"]).size()
	check(src_n >= 110, "Xanathar's and Tasha's items are marked with their book (%d)" % src_n)

# ================================================================ Tables A to I

func _tables() -> void:
	print("== Magic Item Tables A to I")
	var mt := Inventory.magic_tables()
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var sizes := {"A": 8, "B": 35, "C": 28, "D": 16, "E": 7, "F": 60, "G": 88, "H": 69, "I": 53}
	for L in sizes:
		var rows: Array = mt.tables.get(L, [])
		var bad: Array = []
		for row in rows:
			var res := Inventory._resolve_pick(rng, row[1])
			if Data.item(str(res.get("id", ""))).is_empty():
				bad.append(str(row[1]))
		check(rows.size() == sizes[L] and not rows.is_empty() and int(rows[-1][0]) == 100 and bad.is_empty(), "Table %s: %d rows ending at 100, every row a real item %s" % [L, rows.size(), str(bad.slice(0, 4))])
	# Table A: 01-50 a potion of healing. Each XGtE/TCoE item of the table's kind is one more d100 row.
	var share_a := Inventory.book_share("A")
	var heal := 0
	for i in N:
		if str(Inventory.roll_table(rng, "A").id) == "potion_healing":
			heal += 1
	var want_heal := 0.5 * (1.0 - share_a)
	check(absf(float(heal) / N - want_heal) < 0.02, "Table A rolls a potion of healing %.1f%% of the time (book odds with the supplements' share: %.1f%%)" % [100.0 * heal / N, 100.0 * want_heal])
	# Table F: 01-15 weapon +1.
	var share_f := Inventory.book_share("F")
	var plus1 := 0
	var books := 0
	for i in N:
		var e := Inventory.roll_table(rng, "F")
		if str(e.id) == "weapon_plus_1":
			plus1 += 1
		if str(Data.item(str(e.id)).get("src", "")) in ["xgte", "tcoe"]:
			books += 1
		if i < 500 and str(e.get("table", "")) != "F":
			check(false, "a table roll is marked with its table")
	var want_p1 := 0.15 * (1.0 - share_f)
	check(absf(float(plus1) / N - want_p1) < 0.015, "Table F rolls a +1 weapon %.1f%% of the time (%.1f%%)" % [100.0 * plus1 / N, 100.0 * want_p1])
	check(absf(float(books) / N - share_f) < 0.02, "Xanathar's and Tasha's items stand in by their share on Table F (%.1f%%, share %.1f%% = %d items / %d)" % [100.0 * books / N, 100.0 * share_f, Inventory.book_pool("F").size(), 100 + Inventory.book_pool("F").size()])
	check(Inventory.book_pool("F").all(func(id): return str(Data.item(id).rarity) == "uncommon" and not Inventory.minor_item(Data.item(id))), "Table F's stand-ins are uncommon major items")
	check(Inventory.book_pool("A").all(func(id): return str(Data.item(id).rarity) == "common"), "Table A's stand-ins are commons")
	# Every table roll keeps to the table's rarity (a DMG row's own rarity for the few that differ: spell scrolls).
	var off := 0
	for L in ["B", "C", "G", "H", "I"]:
		for i in 300:
			var e := Inventory.roll_table(rng, L)
			var r := str(Data.item(str(e.id)).get("rarity", ""))
			if Inventory.RARITIES.find(r) > Inventory.RARITIES.find(str(Inventory.TABLE_RARITY[L])) + 1:
				off += 1
	check(off == 0, "no table rolls far above its rarity (%d)" % off)
	check(not range(500).any(func(_i): return str(Inventory.roll_table(rng, "I").id) == "sphere_of_annihilation"), "the Sphere of Annihilation's row is rolled again (never loot)")

# ================================================================ hoards by challenge rating

func _hoards() -> void:
	print("== treasure hoards by challenge rating (%d rolls a band)" % N)
	var mt := Inventory.magic_tables()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for band in 4:
		var h: Dictionary = mt.hoards[band]
		var cr: float = [2.0, 7.0, 13.0, 20.0][band]
		check(Inventory.hoard_band(cr) == band, "CR %d is hoard band %d" % [int(cr), band])
		# What the book says: each table's expected rolls a hoard, the chance of any magic, the average coins.
		var want := {}
		var any_magic := 0.0
		var prev := 0
		for row in h.rows:
			var w := float(int(row[0]) - prev) / 100.0
			prev = int(row[0])
			if not row[2].is_empty():
				any_magic += w
			for m in row[2]:
				want[str(m[1])] = float(want.get(str(m[1]), 0.0)) + w * Inventory._avg_dice(str(m[0]))
		var got := {}
		var had := 0
		var coin_sum := {}
		for i in N:
			var o := Inventory.roll_hoard(rng, cr)
			var mag := false
			for e in o.get("gear", []):
				if e.has("table"):
					got[str(e.table)] = int(got.get(str(e.table), 0)) + 1
					mag = true
			if mag:
				had += 1
			for k in Inventory.COINS:
				coin_sum[k] = int(coin_sum.get(k, 0)) + int(o.get(k, 0))
		var worst := ""
		for L in want:
			var g := float(got.get(L, 0)) / N
			var wv: float = want[L]
			if absf(g - wv) > maxf(0.015, wv * 0.08):
				worst += " %s %.3f vs %.3f" % [L, g, wv]
		for L in got:
			if not want.has(L):
				worst += " %s unexpected" % L
		check(worst == "", "band %d: rolls per table match the DMG odds%s (%s)" % [band, worst, ", ".join(want.keys().map(func(L): return "%s %.2f" % [L, float(got.get(L, 0)) / N]))])
		check(absf(float(had) / N - any_magic) < 0.02, "band %d: %.1f%% of hoards hold magic (book %.1f%%)" % [band, 100.0 * had / N, 100.0 * any_magic])
		var coin_bad := ""
		for k in h.coins:
			var avg := Inventory._avg_dice(str(h.coins[k][0])) * int(h.coins[k][1])
			var g := float(coin_sum.get(k, 0)) / N
			if absf(g - avg) > avg * 0.05:
				coin_bad += " %s %.0f vs %.0f" % [k, g, avg]
		check(coin_bad == "", "band %d: average coins match the book%s" % [band, coin_bad])
	# Gems: the DMG's 100 gp gems include pearls, Identify's component.
	var pearls := 0
	for i in 2000:
		for e in Inventory.roll_hoard(rng, 7.0).get("gear", []):
			if str(e.id) == "pearl_100":
				pearls += 1
	var gems := 0
	for i in 2000:
		for e in Inventory.roll_hoard(rng, 7.0).get("gear", []):
			if str(e.id) == "gem_100":
				gems += 1
	check(pearls > 0, "some 100 gp gems in hoards are pearls (%d pearls, %d gem lots)" % [pearls, gems])
	# Ordinary chests: their magic comes from the tables too.
	var tabled := 0
	var magic := 0
	for i in 2000:
		for e in MapObjects.roll_loot(rng, 6, true).get("gear", []):
			if Inventory.is_magic(Data.item(str(e.get("id", "")))) and not str(Data.item(str(e.id)).get("type", "")) in ["gem", "art"]:
				magic += 1
				if e.has("table"):
					tabled += 1
	check(magic > 0 and tabled == magic, "an ordinary chest's magic is rolled on Tables A to I (%d of %d)" % [tabled, magic])

# ================================================================ lair hoards by reach

func _lairs() -> void:
	print("== lair hoards")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var is_mag := func(e): return Inventory.is_magic(Data.item(str(e.get("id", "")))) and not str(e.id).begins_with("potion_")
	var exposed_ok := true
	var half_ok := true
	var full_ok := true
	var full_gp := 0
	var exp_gp := 0
	for i in 300:
		var a := Lairs.hoard(rng, 6, 0.2, false)
		exposed_ok = exposed_ok and a.get("gear", []).filter(is_mag).is_empty() and a.gear.any(func(e): return str(e.id) == "potion_healing")
		exp_gp += int(a.get("gp", 0))
		var b := Lairs.hoard(rng, 6, 0.5, false)
		half_ok = half_ok and b.get("gear", []).filter(func(e): return Inventory.is_magic(Data.item(str(e.id)))).size() <= 1
		var c := Lairs.hoard(rng, 6, 1.0, false)
		full_ok = full_ok and c.get("gear", []).any(func(e): return Inventory.is_magic(Data.item(str(e.id))))
		full_gp += int(c.get("gp", 0))
	check(exposed_ok, "an open lair whose guards can be shot from afar keeps only potions")
	check(half_ok, "a half-reachable lair keeps one magic item at most")
	check(full_ok, "a lair whose guards can reach the party always holds magic")
	check(full_gp > exp_gp * 2, "and far more coin than an exposed one (%d vs %d over 300)" % [full_gp, exp_gp])
	var g := Lairs.hoard(rng, 7, 1.0, true)
	check(int(Inventory.hoard_band(13.0)) == 2 and g.gear.any(func(e): return str(e.id) == "potion_greater_healing"), "a grand lair at danger 7 rolls the CR 11-16 hoard and leaves greater healing potions")

# ================================================================ shops by town size

func _shops() -> void:
	print("== shops by town size, and the season's travelling merchant")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": "forest", "seed": 7, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	st.on = false
	var by := {"village": [], "town": [], "city": []}
	for rx in range(-14, 15):
		for ry in range(-14, 15):
			var corner := Adventure.region_town(st, Vector2i(rx, ry))
			if corner != Adventure.NO_TOWN:
				by[Adventure.town_size(st, corner)].append(corner)
	var R := Inventory.RARITIES
	check(by.village.all(func(v): return R.find(Adventure.town_magic_max(st, v)) <= R.find("uncommon")) and by.town.all(func(v): return R.find(Adventure.town_magic_max(st, v)) <= R.find("uncommon")),
		"villages and towns sell common and uncommon magic only (%d villages, %d towns)" % [by.village.size(), by.town.size()])
	check(by.city.all(func(c): return Adventure.town_magic_max(st, c, true) == "rare" and R.find(Adventure.town_magic_max(st, c)) <= R.find("rare")), "cities and their grand bazaars sell up to rare (%d cities)" % by.city.size())
	check(by.city.any(func(c): return Adventure.town_magic_max(st, c) == "rare"), "a city further out has rare magic in its curio shop too")
	# Real shelves: walk into curio shops and bazaars.
	var top := {"village": -1, "town": -1, "city": -1}
	var bazaars: Array = []
	var shops_n := 0
	for size in by:
		for t in by[size].slice(0, 5):
			for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var ck: Vector2i = t + rel
				for cs in MapStream.chunk(st, ck.x, ck.y).get("sites", []):
					if not str(cs.get("shop", "")) in ["magic", "night", "smith", "alchemist", "runesmith"]:
						continue
					var site := _site(ck, cs)
					var sh := _open(s, site)
					if sh.is_empty():
						continue
					shops_n += 1
					if str(site.get("kind", "")) == "bazaar":
						bazaars.append([t, site])
					for id in sh.get("stock", []):
						if id in sh.get("vr_items", []):
							continue   # (the season's travelling merchant, checked below)
						top[size] = maxi(int(top[size]), R.find(str(Data.item(str(id)).get("rarity", "common"))) if Inventory.is_magic(Data.item(str(id))) else -1)
	check(shops_n > 10 and int(top.village) <= R.find("uncommon") and int(top.town) <= R.find("rare") and int(top.city) <= R.find("rare"),
		"no shop's shelves hold very rare or legendary magic (%d shops; best: village %s, town %s, city %s)" % [shops_n, _rn(top.village), _rn(top.town), _rn(top.city)])
	check(int(top.city) == R.find("rare"), "a city's shelves do hold rare magic")
	# The travelling merchant: one city with a grand bazaar in each stretch of country, every season a new pick.
	check(not bazaars.is_empty(), "the test found grand bazaars (%d)" % bazaars.size())
	if bazaars.is_empty():
		return
	var t0: Vector2i = bazaars[0][0]
	var picks := {}
	var hosted := -1
	for n in 12:
		var mc := Adventure.season_merchant(st, n, t0)
		if n < 2:
			check(mc == Adventure.NO_TOWN or Adventure.town_size(st, mc) == "city", "season %d's merchant is in a city" % n)
		picks[mc] = true
		if mc == t0 and hosted < 0:
			hosted = n
	var block_cities: Array = by.city.filter(func(c): return Adventure.season_merchant(st, 0, c) == Adventure.season_merchant(st, 0, t0))
	check(by.city.filter(func(c): return Adventure.season_merchant(st, 0, c) == c and block_cities.has(c)).size() == 1, "one city in its stretch of country hosts the merchant this season")
	check(picks.size() > 1 or block_cities.size() <= 1, "over twelve seasons the merchant moves between cities (%d hosts)" % picks.size())
	if hosted < 0:
		# Make this city's season come up: look further ahead.
		for n in range(12, 200):
			if Adventure.season_merchant(st, n, t0) == t0:
				hosted = n
				break
	check(hosted >= 0, "this city hosts the merchant some season (%d)" % hosted)
	if hosted < 0:
		return
	var sh := _open(s, bazaars[0][1])
	var days := GameCalendar.season_days(s)
	var cal := GameCalendar.cal_of(s)
	var off := int(cal.get("offset", GameCalendar.START_HOUR * GameCalendar.HOUR))
	s.clock = hosted * days * GameCalendar.DAY + GameCalendar.HOUR * 12 - off
	check(Adventure.season_no(s) == hosted, "the clock is in season %d" % hosted)
	sh = _open(s, bazaars[0][1])
	var vr: Array = sh.get("stock", []).filter(func(id): return str(Data.item(str(id)).get("rarity", "")) == "very_rare")
	check(sh.get("merchant", false) and vr.size() >= 3 and vr.size() <= 5 and vr.all(func(id): return int(sh.qty.get(id, 0)) == 1), "that season its bazaar has the merchant's 3 to 5 very rare items, one of each (%s)" % str(vr))
	check(vr.all(func(id): return not Data.item(str(id)).has("scroll") and Inventory.lootable(Data.item(str(id)))), "none of them scrolls or kept-out items")
	var price_ok := true
	for id in vr:
		price_ok = price_ok and Inventory.shop_price({"id": str(id)}, sh) >= int(Data.item(str(id)).get("price", 0)) and int(Data.item(str(id)).get("price", 0)) > 0
	check(price_ok and int(sh.get("markup", 100)) == 100, "at full price")
	check(not sh.get("stock", []).any(func(id): return str(Data.item(str(id)).get("rarity", "")) == "legendary"), "and never anything legendary")
	s.clock = int(s.clock) + days * GameCalendar.DAY
	sh = _open(s, bazaars[0][1])
	var still: Array = sh.get("stock", []).filter(func(id): return str(Data.item(str(id)).get("rarity", "")) == "very_rare")
	check(Adventure.season_merchant(st, hosted + 1, t0) == t0 or (still.is_empty() and not sh.get("merchant", false)), "next season the merchant has moved on and the wares are gone")
	s.clock = 0

func _rn(i) -> String:
	return Inventory.RARITIES[int(i)] if int(i) >= 0 else "none"

## A chunk's site in the form st.sites keeps (as MapStream does when the building comes onto the map).
func _site(ck: Vector2i, cs: Dictionary) -> Dictionary:
	var sr: Rect2i = cs.rect
	var wr := Rect2i(ck * MapStream.CHUNK + sr.position, sr.size)
	var out := {"key": "%d,%d,%s" % [ck.x, ck.y, str(cs.i)], "kind": str(cs.kind), "shop": str(cs.shop), "name": str(cs.name), "town": str(cs.town),
		"rect": [wr.position.x, wr.position.y, wr.size.x, wr.size.y]}
	if str(cs.get("people", "")) != "":
		out.people = str(cs.people)
	return out

## Opens the shop at `site` as if someone walked in.
func _open(s: Dictionary, site: Dictionary) -> Dictionary:
	var st: Dictionary = s.stream
	if not st.has("sites"):
		st.sites = []
	if not st.sites.any(func(x): return str(x.get("key", "")) == str(site.key)):
		st.sites.append(site)
	var r: Array = site.get("rect", [])
	if r.size() != 4:
		return {}
	var p := Vector2i(int(r[0]) + int(r[2]) / 2, int(r[1]) + int(r[3]) / 2) - Vector2i(int(st.ox), int(st.oy))
	var adv = st.get("adv", false)
	st.adv = true
	var sh := Adventure.shop_for(s, {"pos": p}, true)
	st.adv = adv
	return sh

# ================================================================ the new items

func mk(cls: String, lvl: int) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Test %s" % cls, "race": "human", "background": "sage", "base_scores": {"str": 12, "dex": 16, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": cls, "level": lvl, "subclass": ""}], "skills": ["arcana", "insight"],
		"spells": {"wizard": ["fire_bolt", "magic_missile", "shield", "fireball"]} if cls == "wizard" else {}, "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	return c

func fight(ch: Dictionary) -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", ch, 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func foe(eng: CombatEngine, id: String, mid: String, x := 6, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func start_turn(eng: CombatEngine, h: Dictionary) -> void:
	eng.s.in_combat = true
	eng.s.order = [h.id]
	eng.s.turn = 0
	h.turn = eng.new_turn(h)

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

func act(eng: CombatEngine, c: Dictionary, prefix: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id).begins_with(prefix):
			return a
	return {}

func _items() -> void:
	print("== the items this chat added")
	for id in ["cap_of_water_breathing", "instrument_doss_lute", "instrument_ollamh_harp", "iron_bands_of_bilarro", "manual_of_clay_golems", "manual_of_iron_golems", "ring_of_the_ram",
			"saddle_of_the_cavalier", "scroll_of_protection", "sending_stones", "sword_of_vengeance", "tentacle_rod", "tome_of_the_stilled_tongue", "wind_fan",
			"alchemical_compendium", "astromancy_archive", "atlas_of_endless_horizons", "duplicitous_manuscript", "fulminating_treatise", "heart_weavers_primer",
			"libram_of_souls_and_flesh", "planecallers_codex", "protective_verses", "bell_branch", "devotees_censer", "emerald_pen", "revelers_concertina",
			"assassins_blood", "drow_poison", "midnight_tears", "truth_serum", "torpor", "abacus", "signet_ring"]:
		if Data.item(id).is_empty():
			check(false, "%s is in the data" % id)
	check(["flesh_golem", "clay_golem", "stone_golem", "iron_golem"].all(func(m): return not Data.monster(m).is_empty()), "the four golems are in the bestiary")
	check(Inventory.book_pool("F").has("atlas_of_endless_horizons") or Inventory.book_pool("B").has("atlas_of_endless_horizons") or str(Data.item("atlas_of_endless_horizons").rarity) != "uncommon", "Tasha's spellbooks roll in with the tables")
	# Iron Bands of Bilarro: a ranged attack, then restrained until a DC 20 Strength check.
	var w := mk("wizard", 10)
	Inventory.add(w, "iron_bands_of_bilarro", 1, {})
	var r := fight(w)
	var eng: CombatEngine = r[0]
	var h: Dictionary = r[1]
	var ogre := foe(eng, "o1", "ogre")
	var held := false
	for i in 25:
		start_turn(eng, h)
		var a := act(eng, h, "inv:fn:%s:bands" % uid_of(h, "iron_bands_of_bilarro"))
		if a.is_empty():
			break
		eng.execute(h.id, str(a.id), {"targets": [ogre.id]})
		if ogre.get("effects", []).any(func(x): return str(x.get("tag", "")) == "fn_bands"):
			held = true
			break
		Inventory.find(h, uid_of(h, "iron_bands_of_bilarro")).erase("fn_used")
	check(held and eng.has_cond(ogre, "restrained"), "Iron Bands wrap an ogre (restrained)")
	if held:
		var fx: Dictionary = ogre.effects.filter(func(x): return str(x.get("tag", "")) == "fn_bands")[0]
		check(int(fx.get("escape_dc", 0)) == 20, "DC 20 to burst them")
		start_turn(eng, h)
		var un := act(eng, h, "inv:fn:%s:unbind" % uid_of(h, "iron_bands_of_bilarro"))
		check(not un.is_empty() and eng.execute(h.id, str(un.id), {}) and not ogre.effects.any(func(x): return str(x.get("tag", "")) == "fn_bands"), "the command word lets go")
	# Ring of the Ram: charges spent by the choice.
	Inventory.add(w, "ring_of_the_ram", 1, {"eq": true, "att": true})
	r = fight(w)
	eng = r[0]
	h = r[1]
	ogre = foe(eng, "o1", "ogre")
	start_turn(eng, h)
	var ram := act(eng, h, "inv:fn:%s:ram" % uid_of(h, "ring_of_the_ram"))
	var ch0 := int(Inventory.find(h, uid_of(h, "ring_of_the_ram")).get("charges", 0))
	check(not ram.is_empty() and ram.get("choices", []).size() == 3 and ch0 == 3, "Ring of the Ram: 3 charges, spend 1 to 3")
	if not ram.is_empty():
		eng.execute(h.id, str(ram.id), {"targets": [ogre.id], "opts": {"n": "2"}})
		check(int(Inventory.find(h, uid_of(h, "ring_of_the_ram")).get("charges", 0)) == 1, "two charges spent")
	# Manual of Golems: the materials paid, the days on the calendar, the golem stands up as a companion.
	var wg := mk("wizard", 10)
	Inventory.add(wg, "manual_of_clay_golems", 1, {})
	Inventory.give_coins(wg, {"gp": 70000})
	r = fight(wg)
	eng = r[0]
	h = r[1]
	var cp0 := Inventory.wealth_cp(Inventory.coins(h))
	var clock0 := int(eng.s.get("clock", 0))
	var ga := act(eng, h, "inv:fn:%s:golem" % uid_of(h, "manual_of_clay_golems"))
	check(not ga.is_empty() and ga.get("enabled", true), "a 10th-level wizard with 65,000 gp can start a clay golem (%s)" % str(ga.get("reason", "")))
	if not ga.is_empty():
		eng.execute(h.id, str(ga.id), {"opts": {"days": "10"}})
		check(int(Inventory.find(h, uid_of(h, "manual_of_clay_golems")).get("golem_days", 0)) == 10 and cp0 - Inventory.wealth_cp(Inventory.coins(h)) == 6500000, "ten days' work, 65,000 gp of materials paid once")
		ga = act(eng, h, "inv:fn:%s:golem" % uid_of(h, "manual_of_clay_golems"))
		eng.execute(h.id, str(ga.id), {"opts": {"days": "all"}})
		var golem := {}
		for o in eng.all_combatants():
			if str(o.get("golem_of", "")) == str(h.id):
				golem = o
		check(not golem.is_empty() and str(golem.get("team", "")) == str(h.get("team", "")) and uid_of(h, "manual_of_clay_golems") == "", "after 30 days the clay golem stands up on the party's side and the manual is gone")
		check(int(eng.s.get("clock", 0)) - clock0 >= 30 * GameCalendar.DAY, "thirty days passed on the calendar (%d days)" % ((int(eng.s.get("clock", 0)) - clock0) / GameCalendar.DAY))
	var low := mk("wizard", 5)
	Inventory.add(low, "manual_of_flesh_golems", 1, {})
	r = fight(low)
	var la := act(r[0], r[1], "inv:fn:%s:golem" % uid_of(r[1], "manual_of_flesh_golems"))
	check(not la.is_empty() and not la.get("enabled", true), "a 5th-level wizard can't (two 5th-level slots needed)")
	# Scroll of Protection.
	var p := mk("fighter", 5)
	Inventory.add(p, "scroll_of_protection", 1, {})
	r = fight(p)
	eng = r[0]
	h = r[1]
	Inventory.find(h, uid_of(h, "scroll_of_protection")).ctype = "undead"
	start_turn(eng, h)
	var pa := act(eng, h, "inv:fn:%s:prot" % uid_of(h, "scroll_of_protection"))
	check(not pa.is_empty() and eng.execute(h.id, str(pa.id), {}) and h.effects.any(func(x): return str(x.get("tag", "")) == "fn_prot" and str(x.get("ptype", "")) == "undead") and uid_of(h, "scroll_of_protection") == "",
		"a Scroll of Protection from undead raises its barrier and is used up")
	# A zombie (Charisma 5) next to the reader is turned back: it would need a 15 on a DC 15 Charisma check.
	# (Charisma forced so the DC 15 check can't come out either way by luck.)
	var z := foe(eng, "z1", "zombie", 5, 8)
	z.mods.cha = -20
	var turned := 0
	for i in 10:
		if Inventory.FN.hit_defense(eng, z, h, {"melee": true}) != "":
			turned += 1
	check(turned == 10, "a zombie's blows are turned by the barrier (%d of 10)" % turned)
	var z2 := foe(eng, "z2", "zombie", 5, 9)
	z2.mods.cha = 20
	check(Inventory.FN.hit_defense(eng, z2, h, {"melee": true}) == "" and Inventory.FN.hit_defense(eng, z2, h, {"melee": true}) == "", "one that forces its way through (Charisma check) stays through")
	var gob0 := foe(eng, "g0", "goblin", 4, 9)
	check(Inventory.FN.hit_defense(eng, gob0, h, {"melee": true}) == "", "a goblin's aren't")
	# Poisons: a dose of assassin's blood is given and used up.
	var q := mk("rogue", 5)
	Inventory.add(q, "assassins_blood", 1, {})
	r = fight(q)
	eng = r[0]
	h = r[1]
	var gob := foe(eng, "g1", "goblin", 5, 8)
	var da := act(eng, h, "inv:dose:%s" % uid_of(h, "assassins_blood"))
	check(not da.is_empty() and eng.execute(h.id, str(da.id), {"targets": [gob.id]}) and uid_of(h, "assassins_blood") == "", "a dose of assassin's blood is slipped to a goblin and used up")
	check(Inventory.def({"id": "drow_poison"}).get("use", {}).get("type", "") == "coat", "drow poison coats a weapon")
	# The Devotee's Censer heals those near at the start of its bearer's turn.
	var cl := mk("cleric", 5)
	Inventory.add(cl, "devotees_censer", 1, {"eq": true, "att": true})
	Inventory.sync_equipment(cl)
	r = fight(cl)
	eng = r[0]
	h = r[1]
	start_turn(eng, h)
	var ca := act(eng, h, "inv:fn:%s:censer" % uid_of(h, "devotees_censer"))
	check(not ca.is_empty() and eng.execute(h.id, str(ca.id), {}), "the censer's incense is lit")
	h.hp = int(h.max_hp) - 6
	Inventory.FN.turn_start(eng, h)
	check(int(h.hp) > int(h.max_hp) - 6, "and it heals its bearer at the start of the turn (%d of %d)" % [int(h.hp), int(h.max_hp)])
