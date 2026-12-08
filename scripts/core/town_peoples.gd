class_name TownPeoples
extends RefCounted
## The peoples who build Adventure towns (world generation 5): data/town_peoples.json, read once. Each people has
## its own layout (TownLayouts), building set, shop rules and townsfolk. See Adventure "the peoples" for who builds
## which town, and Inventory (vary_stock, town_extras, roll_scrolls, shop_price, buy_rate) for the shop rules.

static var _data := {}

static func data() -> Dictionary:
	if _data.is_empty():
		var txt := FileAccess.get_file_as_string("res://data/town_peoples.json")
		var parsed = JSON.parse_string(txt)
		if parsed is Dictionary:
			_data = Data.normalize(parsed)
		if _data.is_empty():
			push_error("TownPeoples: data/town_peoples.json missing or broken")
			_data = {"peoples": {"human": {"name": "Human", "style": "human", "layout": "crossroads"}}}
	return _data

## Every people id, in the file's order.
static func ids() -> Array:
	return (data().get("peoples", {}) as Dictionary).keys()

## The peoples who build towns in world generation `gen` (a people's "since", default 5): generation 5 has the
## first four, generation 6 adds halflings, gnomes, orcs, dragonborn, tieflings and lizardfolk.
static func ids_for(gen: int) -> Array:
	return ids().filter(func(id): return int(info(str(id)).get("since", 5)) <= gen and str(info(str(id)).get("realm", "")) == "")

## The peoples who build the towns of realm `realm` (world generation 9: drow, deep gnomes and duergar in the
## Underdark, both upper and lower).
static func ids_in(realm: String) -> Array:
	var key := "underdark" if realm in ["underdark", "deep"] else realm
	return ids().filter(func(id): return str(info(str(id)).get("realm", "")) == key and key != "")

## The townsperson who sells this people's services: a healer, or (lizardfolk) the shaman who keeps the hut.
static func service_role(id: String) -> String:
	return str(info(id).get("service_role", "healer"))

## The rarest magic its towns sell outside a grand bazaar ("" = no cap; halflings: uncommon).
static func max_rarity(id: String) -> String:
	return str(info(id).get("max_rarity", ""))

static func info(id: String) -> Dictionary:
	var p: Dictionary = data().get("peoples", {})
	return p.get(id, p.get("human", {}))

static func has(id: String) -> bool:
	return (data().get("peoples", {}) as Dictionary).has(id)

static func name_of(id: String) -> String:
	return str(info(id).get("name", id.capitalize()))

## The StructureBuilder / NameGen style its buildings and names use.
static func style_of(id: String) -> String:
	return str(info(id).get("style", "human"))

## "e" or "g" for a people run by one side of good and evil (drow and duergar: "e"), else "" (armory chat 3).
static func lean(id: String) -> String:
	return str(info(id).get("lean", "")) if has(id) else ""

static func has_rule(id: String, rule: String) -> bool:
	return rule in info(id).get("rules", [])

static func kin_discount() -> int:
	return int(data().get("kin_discount", 10))

static func outsider_markup() -> int:
	return int(data().get("outsider_markup", 10))

## Whether a character of race `race` (a races.json id) counts as kin in people `id`'s towns.
static func is_kin(id: String, race: String) -> bool:
	return race != "" and race in info(id).get("kin", [])

## What a building of `kind` becomes in this people's towns (a village's own rule first). `roll` (0..1) decides
## the [kind, chance, else] entries.
static func block_kind(id: String, kind: String, village: bool, roll: float) -> String:
	var b: Dictionary = info(id).get("blocks", {})
	var v = b.get("village:" + kind, null) if village else null
	if v == null:
		v = b.get(kind, null)
	if v == null:
		return kind
	if v is Array:
		return str(v[0]) if v.size() < 3 or roll < float(v[1]) else str(v[2])
	return str(v)

## Shop changes for Inventory shop kind `shop_kind` ({} when none).
static func shop_mods(id: String, shop_kind: String) -> Dictionary:
	var m: Dictionary = info(id).get("shops", {}).get(shop_kind, {}).duplicate(true)
	var buy: Dictionary = info(id).get("buy", {}).duplicate()
	# A shop's own buying rates (an orc trophy trader's 125% for venom) on top of the people's.
	if m.get("buy", null) is Dictionary:
		buy.merge(m.buy, true)
	if not buy.is_empty():
		m.buy = buy
	else:
		m.erase("buy")
	return m

## The pick weight of this people in biome `b`.
static func biome_weight(id: String, b: String) -> float:
	var w: Dictionary = info(id).get("biomes", {})
	return float(w.get(b, w.get("*", 0.0)))

## Spellcasting services sold in its towns: [{"id", "name", "gp", "text"}].
static func services(id: String) -> Array:
	return info(id).get("services", [])

static func service(id: String, sid: String) -> Dictionary:
	for s in services(id):
		if str(s.get("id", "")) == sid:
			return s
	return {}
