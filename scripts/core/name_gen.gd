class_name NameGen
extends RefCounted
## Fantasy names for the map generator: people, towns, gods, shops and other places. Every function takes the
## generator's RandomNumberGenerator so a seed always gives the same names. Styles: "human", "dwarf", "elf", "northfolk",
## and (world generation 6) "halfling", "gnome", "orc", "dragonborn", "tiefling", "lizardfolk".

const FIRST := {
	"human": ["Hilda", "Bram", "Marta", "Osric", "Tamsin", "Gareth", "Wenna", "Rolf", "Elsie", "Dunstan", "Mabel", "Corwin", "Agatha",
		"Fenwick", "Ysolde", "Jory", "Beatrix", "Alaric", "Greta", "Hollis", "Imelda", "Cedric", "Nell", "Tobias"],
	"dwarf": ["Durgan", "Bruna", "Kargrim", "Torva", "Orsik", "Helja", "Brottin", "Dagna", "Rurik", "Gunnhild", "Morgra", "Balder",
		"Haldra", "Vondal", "Eldeth", "Tordek", "Kathra", "Barend"],
	"elf": ["Aelar", "Thalia", "Ilyndra", "Sylvar", "Caelynn", "Erevan", "Naivara", "Faelar", "Sariel", "Ithrin", "Vaelis", "Lia",
		"Theren", "Mirelle", "Quillan", "Shava"],
	"halfling": ["Pip", "Rosie", "Milo", "Tansy", "Wendel", "Cora", "Perrin", "Lavinia", "Merric", "Seraphina"],
	"gnome": ["Fizzwick", "Nissa", "Bimble", "Orryn", "Tana", "Zook", "Ellyjobell", "Wrenn"],
	"half-orc": ["Grukka", "Thokk", "Mhurren", "Ovak", "Shautha", "Krusk", "Volen", "Baggi"],
	"orc": ["Gruumsh", "Ogrash", "Vrakka", "Dench", "Yurk", "Shagga", "Holg", "Emen", "Kansif", "Sutha", "Baggi", "Ront"],
	"dragonborn": ["Arjhan", "Sora", "Medrash", "Kava", "Nadarr", "Biri", "Rhogar", "Harann", "Torinn", "Mishann", "Pandjed", "Thava"],
	"tiefling": ["Akmenos", "Kallista", "Damakos", "Nemeia", "Mordai", "Orianna", "Skamos", "Rieta", "Ekemon", "Bryseis", "Leucis", "Makaria"],
	"lizardfolk": ["Achuak", "Garurt", "Kepeshkmolik", "Othokent", "Sauriv", "Thurkear", "Usk", "Vyth", "Shuva", "Jhank"],
	"kobold": ["Meepo", "Kib", "Tixie", "Snig", "Varn"],
	"goblin": ["Snabble", "Gix", "Nott", "Spleek", "Yeemik"],
	"northfolk": ["Ingrid", "Bjorn", "Sigrun", "Torvald", "Astrid", "Halvar", "Runa", "Eirik", "Solveig", "Ulfar", "Hilde", "Ragnar",
		"Thyra", "Gunnar", "Liv", "Ketil", "Freydis", "Orm"],
	# World generation 9: the peoples of the Underdark.
	"drow": ["Jhaelra", "Sorvae", "Tirnak", "Vhelsa", "Ulvenn", "Xariel", "Dresmae", "Kalyth", "Ilvrae", "Nysstra", "Veldrin", "Zesyra"],
	"duergar": ["Thrund", "Grovna", "Krasska", "Murgut", "Vorga", "Durzak", "Helgra", "Skarn", "Brosk", "Ulgra"],
	"deep_gnome": ["Belwick", "Nissel", "Gemmlin", "Orbik", "Pebbla", "Sillik", "Thumbo", "Quarzle", "Fennet", "Drizzik"],
	# World generation 10: the peoples of the Feywild.
	"eladrin": ["Aerendyl", "Vaeryn", "Soliana", "Ithelion", "Mythrielle", "Caerwyn", "Elathra", "Faenor", "Lirael", "Thessaly", "Orivaen", "Seraphel"],
	"satyr": ["Pan", "Bramblehoof", "Lysander", "Thymo", "Kallias", "Merriwine", "Pholos", "Corymb", "Silenos", "Dapple"],
	"forest_gnome": ["Burdock", "Tibbel", "Mossy", "Pennywort", "Fernwick", "Acorn", "Thimble", "Bramwen", "Sorrel", "Nimbletoe"],
	"fairy": ["Dewdrop", "Thistlewing", "Bluebell", "Glimmer", "Peaseblossom", "Mote", "Wisteria", "Flit", "Moth", "Primrose"],
}
const LAST := {
	"human": ["Ashdown", "Brightwater", "Coldwell", "Thatcher", "Miller", "Hawthorne", "Greaves", "Underhill", "Blackwood", "Fairweather",
		"Penhallow", "Cobb", "Marsh", "Whitlock"],
	"dwarf": ["Ironfist", "Stonebeard", "Deepdelver", "Coppervein", "Ambershard", "Hammerfall", "Gravelgut", "Flintheart", "Battlehammer", "Goldbrow"],
	"elf": ["Moonwhisper", "Silverfrond", "Nightbreeze", "Liadon", "Galanodel", "Starbloom", "Amakiir", "Dawnpetal", "Holimion"],
	"halfling": ["Goodbarrel", "Tealeaf", "Thorngage", "Brushgather", "Highhill", "Underbough"],
	"gnome": ["Nackle", "Gearspring", "Beren", "Turen", "Fiddlewick", "Sparkpot"],
	"half-orc": ["the Quiet", "Two-Tusks", "Bonebreaker", "the Kind", "Ironhide", "the Patient"],
	"orc": ["Skullsplitter", "of the Burning Eye", "Tuskbreaker", "Bloodfang", "Ironjaw", "the Red"],
	"dragonborn": ["Clethtinthiallor", "Daardendrian", "Kerrhylon", "Myastan", "Nemmonis", "Prexijandilin", "Kimbatuul", "Yarjerit"],
	"tiefling": ["Ashgrave", "Hollowmere", "Nightvein", "Cinderwell", "Grimlantern", "Vesper"],
	"lizardfolk": ["of the Reeds", "Swiftscale", "of the Black Water", "Greentooth", "Mudback"],
	"kobold": ["Smalljaw", "Trapwright"],
	"goblin": ["Ratbiter", "Pothook"],
	"northfolk": ["Frostbeard", "Ulfsson", "Haldorsdottir", "Snowmane", "Ironside", "Wolfskin", "Ravenhair", "Bjornsson", "Stormborn", "Elkhorn"],
	"drow": ["of House Vrael", "of House Duskhallow", "of House Mylvae", "of House Orlyth", "of House Sszaril", "of House Zenthar"],
	"duergar": ["Ironsoul", "Greyforge", "Ashbeard", "Gloomhammer", "Coldvein", "Slagborn"],
	"deep_gnome": ["Stonewhisper", "Geodecutter", "Deepglimmer", "Shardkeeper", "Quietstep"],
	"eladrin": ["of the Spring Court", "of the Summer Court", "of the Autumn Court", "of the Winter Court", "Moonsilver", "Dawnthorn"],
	"satyr": ["Goatfoot", "Vinewreath", "Merrypipe", "Cloventoe", "Wineskin"],
	"forest_gnome": ["Rootwhistle", "Mosscap", "Acornshell", "Burrowhush", "Leafwhisper"],
	"fairy": ["of the Bower", "Dewglimmer", "Petalwing", "Starmote", "Thistledown"],
}
## Who runs things in each kind of town (race: weight).
const RACE_MIX := {
	"human": {"human": 55, "halfling": 15, "dwarf": 10, "half-orc": 8, "gnome": 7, "elf": 5},
	"dwarf": {"dwarf": 75, "gnome": 10, "human": 10, "halfling": 5},
	"elf": {"elf": 70, "human": 10, "halfling": 10, "gnome": 10},
	"northfolk": {"northfolk": 85, "dwarf": 6, "half-orc": 6, "halfling": 3},
	"halfling": {"halfling": 80, "human": 10, "gnome": 5, "dwarf": 5},
	"gnome": {"gnome": 75, "halfling": 10, "dwarf": 10, "human": 5},
	"orc": {"orc": 65, "half-orc": 25, "human": 5, "goblin": 5},
	"dragonborn": {"dragonborn": 80, "human": 10, "kobold": 5, "dwarf": 5},
	"tiefling": {"tiefling": 70, "human": 20, "half-orc": 5, "halfling": 5},
	"lizardfolk": {"lizardfolk": 85, "human": 10, "halfling": 5},
	"drow": {"drow": 80, "human": 10, "goblin": 10},
	"duergar": {"duergar": 80, "goblin": 10, "human": 10},
	"deep_gnome": {"deep_gnome": 80, "gnome": 10, "dwarf": 10},
	"eladrin": {"eladrin": 75, "gnome": 10, "halfling": 10, "human": 5},
	"satyr": {"satyr": 70, "eladrin": 10, "halfling": 10, "human": 10},
	"forest_gnome": {"forest_gnome": 80, "halfling": 10, "eladrin": 10},
	"fairy": {"fairy": 60, "forest_gnome": 15, "eladrin": 15, "halfling": 10},
}
const RACE_NAMES := {"human": "human", "dwarf": "dwarf", "elf": "elf", "halfling": "halfling", "gnome": "gnome", "half-orc": "half-orc", "northfolk": "human"}

const TOWN_A := {
	"human": ["Oak", "Mill", "Ash", "Raven", "Stone", "Briar", "Wolf", "Thorn", "Elder", "Fox", "Kings", "Black", "Green", "Red", "Salt",
		"Bramble", "Cold", "High", "Marsh", "Copper", "Willow", "Hart", "Bell", "Amber"],
	"dwarf": ["Khaz", "Dun", "Bar", "Grim", "Kar", "Thol", "Mor", "Zul", "Brun", "Dur", "Gol", "Hron"],
	"elf": ["Syl", "Ael", "Lor", "Ith", "Cael", "Ely", "Fae", "Thal", "Myr", "Nim", "Vey", "Esh"],
	"halfling": ["Bramble", "Tuck", "Honey", "Clover", "Little", "Green", "Apple", "Hob", "Bywater", "Thistle", "Mellow", "Puddle"],
	"gnome": ["Tink", "Spark", "Cog", "Whistle", "Fizzle", "Gem", "Copper", "Bright", "Sprocket", "Glim"],
	"orc": ["Skull", "Blood", "Ash", "Gor", "Grim", "Black", "Broken", "Red", "Ur", "Thrak", "Iron", "Bone"],
	"dragonborn": ["Vor", "Kerr", "Thar", "Ix", "Draa", "Myas", "Sar", "Rhog", "Nem", "Yarj"],
	"tiefling": ["Ember", "Dusk", "Ash", "Hollow", "Cinder", "Raven", "Grey", "Sorrow", "Lantern", "Brim"],
	"lizardfolk": ["Reed", "Mud", "Black", "Green", "Still", "Fen", "Sunk", "Moss", "Scale", "Mire"],
	"northfolk": ["Frost", "Elk", "Wolf", "Raven", "Bjorn", "Ulf", "Ice", "Storm", "Grey", "Skald", "Rime", "Hrim"],
	"drow": ["Ched", "Ust", "Sshan", "Erelh", "Vel", "Zor", "Myr", "Ilth", "Quar", "Shyn"],
	"duergar": ["Grim", "Dun", "Gloom", "Ash", "Slag", "Iron", "Kor", "Thrud", "Grey", "Black"],
	"deep_gnome": ["Glim", "Shard", "Gem", "Quartz", "Mica", "Hush", "Spar", "Flint", "Opal", "Lumen"],
	"eladrin": ["Sil", "Aer", "Cael", "Ithil", "Myth", "Sol", "Thel", "Vae", "Lir", "Ora"],
	"satyr": ["Wine", "Pipe", "Revel", "Vine", "Merry", "Goat", "Honey", "Dance", "Reed", "Bramble"],
	"forest_gnome": ["Moss", "Fern", "Acorn", "Root", "Toad", "Hazel", "Burr", "Mushroom", "Hush", "Bracken"],
	"fairy": ["Dew", "Petal", "Glimmer", "Thistle", "Moth", "Blossom", "Star", "Bluebell", "Wisp", "Lily"],
}
const TOWN_B := {
	"human": ["brook", "ford", "wick", "ton", "haven", "bury", "field", "hollow", "stead", "vale", "cross", "moor", "well", "dale", "bridge", "gate"],
	"dwarf": ["dorn", "garad", "heim", "zan", "drak", "gol", "um", "mar", "grund", "bek", "torr", "kar"],
	"elf": ["wyn", "dell", "vael", "lune", "thas", "wen", "maris", "ora", "rien", "assa", "iel", "ethra"],
	"halfling": ["bottom", "burrow", "hollow", "hill", "dale", "brook", "mead", "bury", "wich", "cot"],
	"gnome": ["spindle", "works", "wheel", "burrow", "gear", "lamp", "kettle", "spring", "delve"],
	"orc": ["gash", "rok", "gul", "maw", "tusk", "grukk", "skar", "ruk", "fang", "dakk"],
	"dragonborn": ["thar", "inix", "aran", "ash", "orth", "ivex", "daar", "exis"],
	"tiefling": ["reach", "gate", "hold", "rest", "ward", "spire", "fall", "mere"],
	"lizardfolk": ["fen", "mire", "water", "reed", "pool", "bog", "wallow", "marsh"],
	"northfolk": ["heim", "vik", "stad", "fjord", "holm", "gard", "by", "thorp", "ness", "dal"],
	"drow": ["arra", "nadar", "drith", "lyl", "thae", "zar", "ryn", "shan"],
	"duergar": ["deep", "forge", "hold", "gate", "delve", "pit", "vault", "mar"],
	"deep_gnome": ["den", "stone", "burrow", "hollow", "glimmer", "delve", "cove", "vein"],
	"eladrin": ["mere", "lune", "thas", "ethra", "iel", "aris", "wyn", "ora"],
	"satyr": ["dell", "hollow", "glen", "knoll", "dale", "ring", "meadow", "vale"],
	"forest_gnome": ["hollow", "root", "burrow", "stump", "nook", "bottom", "den", "dell"],
	"fairy": ["bower", "dell", "glade", "pond", "hollow", "ring", "dingle", "nook"],
}
const TOWN_PATTERN := {"dwarf": ["%s", "%s", "Hold of %s", "%s Deep"], "elf": ["%s", "%s", "%s Glade", "%s Grove"], "human": ["%s", "%s", "%s", "%s Crossing"],
	"northfolk": ["%s", "%s", "%s", "%s Steading"], "halfling": ["%s", "%s", "%s", "%s End"], "gnome": ["%s", "%s", "%s Warren", "%s Works"],
	"orc": ["%s", "%s", "Fort %s", "%s Stronghold"], "dragonborn": ["%s", "Citadel %s", "%s Keep", "%s Spire"], "tiefling": ["%s", "%s", "Old %s", "%s Enclave"],
	"lizardfolk": ["%s", "%s", "%s Hatching", "%s Stilts"], "drow": ["%s", "%s", "%s Spires", "House-city of %s"],
	"duergar": ["%s", "%s", "Forgehold %s", "%s Deep"], "deep_gnome": ["%s", "%s", "%s Burrows", "Hidden %s"],
	"eladrin": ["%s", "Court of %s", "%s Court", "%s"], "satyr": ["%s", "%s", "%s Revel", "%s"], "forest_gnome": ["%s", "%s", "%s Hollow", "Hidden %s"],
	"fairy": ["%s", "%s", "%s Bower", "%s"]}

const DEITIES := {
	"human": ["the Dawnfather", "the Lady of Coins", "the Harvest Mother", "the Stormlord", "the Silent Watcher", "the Lantern Saint", "the Pale Shepherd"],
	"dwarf": ["the Forge Father", "the Stonemother", "the Deep Warden", "the Keeper of Oaths", "the Lord of the Hearth"],
	"elf": ["the Moon Weaver", "the Green Lady", "the Starsinger", "the Twilight Hunter", "the Dreaming Tree"],
	"halfling": ["the Hearth Keeper", "the Green Mother", "the Laughing Wanderer", "the Lady of Harvests"],
	"gnome": ["the Gem Father", "the Trickster of the Deep", "the Watchful Protector", "the Lord of Lanterns"],
	"orc": ["the One-Eyed God", "the Bloody Spear", "the Mother of Battle", "the Wolf in the Night"],
	"dragonborn": ["the Platinum Dragon", "the First Ancestors", "the Dragon of Justice", "the Wyrm of Dawn"],
	"tiefling": ["the Lord of the Nine", "the Ash Queen", "the Lady of Lost Bargains", "the Silver Tongue"],
	"lizardfolk": ["Semuanya", "the Great Egg", "the Swamp Mother", "the Coiled One"],
	"northfolk": ["the All-Father", "the Storm Bringer", "the Hearth Mother", "the Winter Wolf", "the One-Eyed Wanderer"],
	"drow": ["the Spider Queen", "the Masked Lord", "the Dark Maiden"],
	"duergar": ["the Grey Forgemaster", "the Lord of Toil", "the Iron Mother"],
	"deep_gnome": ["the Gem Father", "the Hidden One", "the Lord of Lanterns", "the Watchful Protector"],
	"eladrin": ["the Summer Queen", "the Queen of Air and Darkness", "the Moon Weaver", "the Archfey of Seasons"],
	"satyr": ["the Horned Piper", "the Lord of the Vine", "the Green Lady"],
	"forest_gnome": ["the Gem Father", "the Watchful Protector", "the Hidden One", "the Mother of Mosses"],
	"fairy": ["the Summer Queen", "the Lady of Blossoms", "the Dreaming Tree"],
}

## Each deity's alignment (armory chat 3): what its temples' prices and its shrines' callings go by, and what a
## cleric's alignment is checked against (Rules.deity_warning). A name in DEITIES must have one here.
const DEITY_ALIGN := {
	"the Dawnfather": "lg", "the Lady of Coins": "nn", "the Harvest Mother": "ng", "the Stormlord": "cn", "the Silent Watcher": "ln",
	"the Lantern Saint": "lg", "the Pale Shepherd": "nn",
	"the Forge Father": "lg", "the Stonemother": "ng", "the Deep Warden": "ln", "the Keeper of Oaths": "lg", "the Lord of the Hearth": "ng",
	"the Moon Weaver": "cg", "the Green Lady": "cg", "the Starsinger": "cg", "the Twilight Hunter": "cn", "the Dreaming Tree": "nn",
	"the Hearth Keeper": "lg", "the Green Mother": "ng", "the Laughing Wanderer": "cg", "the Lady of Harvests": "ng",
	"the Gem Father": "ng", "the Trickster of the Deep": "cn", "the Watchful Protector": "lg", "the Lord of Lanterns": "ng",
	"the One-Eyed God": "ce", "the Bloody Spear": "ce", "the Mother of Battle": "le", "the Wolf in the Night": "cn",
	"the Platinum Dragon": "lg", "the First Ancestors": "ln", "the Dragon of Justice": "lg", "the Wyrm of Dawn": "ng",
	"the Lord of the Nine": "le", "the Ash Queen": "ce", "the Lady of Lost Bargains": "ln", "the Silver Tongue": "cn",
	"Semuanya": "nn", "the Great Egg": "nn", "the Swamp Mother": "nn", "the Coiled One": "ne",
	"the All-Father": "ng", "the Storm Bringer": "cn", "the Hearth Mother": "ng", "the Winter Wolf": "cn", "the One-Eyed Wanderer": "ng",
	"the Spider Queen": "ce", "the Masked Lord": "cn", "the Dark Maiden": "cg",
	"the Grey Forgemaster": "le", "the Lord of Toil": "le", "the Iron Mother": "le",
	"the Hidden One": "nn",
	"the Summer Queen": "ng", "the Queen of Air and Darkness": "ne", "the Archfey of Seasons": "cn",
	"the Horned Piper": "cn", "the Lord of the Vine": "cn",
	"the Mother of Mosses": "ng", "the Lady of Blossoms": "cg",
}

static func pick(rng: RandomNumberGenerator, a: Array):
	return a[rng.randi() % a.size()] if not a.is_empty() else ""

static func race_for(rng: RandomNumberGenerator, style: String) -> String:
	var mix: Dictionary = RACE_MIX.get(style, RACE_MIX.human)
	var total := 0
	for k in mix:
		total += int(mix[k])
	var roll := rng.randi_range(1, total)
	for k in mix:
		roll -= int(mix[k])
		if roll <= 0:
			return k
	return "human"

static func first_name(rng: RandomNumberGenerator, race: String) -> String:
	return pick(rng, FIRST.get(race, FIRST.human))

## {"name": "Bruna Coppervein", "first": "Bruna", "race": "dwarf"} for someone living in a `style` town.
static func person(rng: RandomNumberGenerator, style: String) -> Dictionary:
	var race := race_for(rng, style)
	var f := first_name(rng, race)
	return {"name": "%s %s" % [f, pick(rng, LAST.get(race, LAST.human))], "first": f, "race": race}

## The same, for someone of a people with its own race mix ({race: weight}, TownPeoples "races"). A human of a
## northfolk town has a northfolk name.
static func person_of(rng: RandomNumberGenerator, mix: Dictionary, style: String) -> Dictionary:
	var total := 0
	for k in mix:
		total += int(mix[k])
	var race := "human"
	var roll := rng.randi_range(1, maxi(1, total))
	for k in mix:
		roll -= int(mix[k])
		if roll <= 0:
			race = str(k)
			break
	var names := "northfolk" if race == "human" and style == "northfolk" else race
	var f := first_name(rng, names)
	return {"name": "%s %s" % [f, pick(rng, LAST.get(names, LAST.human))], "first": f, "race": race}

static func town_name(rng: RandomNumberGenerator, style: String) -> String:
	var st := style if TOWN_A.has(style) else "human"
	var base: String = pick(rng, TOWN_A[st]) + pick(rng, TOWN_B[st])
	return pick(rng, TOWN_PATTERN[st]) % base

static func deity(rng: RandomNumberGenerator, style: String) -> String:
	return pick(rng, DEITIES.get(style, DEITIES.human))

## A name for a building of `kind` (smithy, shop, apothecary, temple, guard, chapel, shrine, crypt, fort, tower).
static func place(rng: RandomNumberGenerator, kind: String, style: String) -> String:
	var owner := first_name(rng, race_for(rng, style))
	match kind:
		"smithy":
			if style == "dwarf" and rng.randf() < 0.5:
				return "The %s Anvil" % pick(rng, ["Ringing", "Red-Hot", "Iron", "Thundering", "Rune-Struck"])
			if rng.randf() < 0.7:
				return "%s's %s" % [owner, pick(rng, ["Forge", "Smithy"])]
			return "The %s Hammer" % pick(rng, ["Sparking", "Glowing", "Black", "Singing"])
		"shop":
			if rng.randf() < 0.5:
				return "%s's %s" % [owner, pick(rng, ["Goods", "Sundries", "Emporium", "Provisions", "Trading Post"])]
			return "The %s %s" % [pick(rng, ["Curious", "Copper", "Lucky", "Honest", "Dusty", "Golden", "Bottomless"]), pick(rng, ["Kettle", "Coin", "Lantern", "Satchel", "Scale", "Wagon", "Pack"])]
		"apothecary":
			if rng.randf() < 0.5:
				return "%s's Remedies" % owner
			return pick(rng, ["The Green Bottle", "The Bubbling Cauldron", "Mortar & Pestle", "The Healing Hand", "Herbs & Humours"])
		"temple":
			return "%s of %s" % [pick(rng, ["Temple", "Temple", "House", "Sanctum"]), deity(rng, style)]
		"chapel", "shrine":
			return "%s of %s" % [pick(rng, ["Shrine", "Chapel"]) if kind == "chapel" else "Shrine", deity(rng, style)]
		"guard":
			return {"dwarf": "Hold Guard", "elf": "Warden's Lodge"}.get(style, pick(rng, ["Watch House", "Guard Hall"]))
		"runesmith":
			if rng.randf() < 0.5:
				return "%s's Runeforge" % owner
			return "The %s Rune" % pick(rng, ["Graven", "Burning", "Deep", "Oath", "Silver", "Thunder"])
		"bowyer":
			if rng.randf() < 0.5:
				return "%s's Bows" % owner
			return "The %s" % pick(rng, ["Hawk and Arrow", "Silver Bowstring", "Fletcher's Glade", "Yew and Feather", "Swift Shaft"])
		"grove":
			return "Healers' Grove of %s" % deity(rng, style)
		"mead_hall":
			return "%s Mead Hall" % pick(rng, ["The Wolf's", "The Golden", "The Raven's", "The Elk", "The Frost-Bear", "The Thunder"])
		"outfitter":
			return "%s's Furs and Gear" % owner
		# World generation 6: the six newer peoples' own buildings.
		"tinker":
			if rng.randf() < 0.5:
				return "%s's Tinkery" % owner
			return "The %s" % pick(rng, ["Whirring Cog", "Clockwork Kettle", "Sprung Spring", "Brass Lantern", "Gadgeteer's Nook"])
		"siege_works":
			if rng.randf() < 0.5:
				return "%s's Siege Works" % owner
			return "The %s" % pick(rng, ["Ram and Rampart", "Wall-Breaker's Yard", "Stone and Sling", "Engine House", "Bolt and Beam"])
		"gunsmith":
			if rng.randf() < 0.5:
				return "%s's Powder & Shot" % owner
			return "The %s" % pick(rng, ["Smoking Barrel", "Black Powder Works", "Flintlock & Flask", "Thunder Forge", "Iron Cough"])
		"trophy":
			return pick(rng, ["%s's Trophies" % owner, "The Bone Pole", "Skull and Tusk", "The Hunter's Due"])
		"trader":
			return pick(rng, ["%s's Trade Hut" % owner, "The Reed Market", "Hides and Herbs"])
		"night_market":
			return pick(rng, ["The Night Market", "The Moonlit Bazaar", "The Lantern Market", "The Dusk Fair"])
		"ancestors":
			return "Hall of the %s Ancestors" % pick(rng, ["First", "Elder", "Wyrm-born", "Undying", "Honoured"])
		"shaman":
			return pick(rng, ["The Shaman's Hut", "Hut of the Great Egg", "The Healing Reeds"])
		"pit":
			return pick(rng, ["The Fighting Pit", "The Blood Pit", "The Pit of Champions"])
		"mill":
			return "%s's Mill" % owner
		"crypt":
			return "Crypt of the %s Family" % pick(rng, LAST.get(race_for(rng, style), LAST.human)).trim_prefix("the ").capitalize()
		"fort":
			return "Fort %s" % pick(rng, LAST.human)
		"tower":
			return pick(rng, ["Old Watchtower", "Watchtower", "%s's Tower" % owner, "The Lonely Tower"])
	return ""
