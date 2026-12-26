extends RefCounted
## Where a test hero can walk to near a square: the nearest open floor it can reach on foot. (The nearest open floor
## alone may be inside a house with its door shut: the hero then stays where it is and an endless map never grows.)

static func near(hero: Dictionary, p: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state
	var w := int(st.w)
	p = Vector2i(clampi(p.x, 0, w - 1), clampi(p.y, 0, int(st.h) - 1))
	var reach := MapStream._flood(st, [hero.pos])
	var best: Vector2i = hero.pos
	var bd := INF
	for y in int(st.h):
		for x in w:
			var q := Vector2i(x, y)
			var d := float(maxi(absi(x - p.x), absi(y - p.y))) + Vector2(q - p).length() * 0.001
			if d < bd and reach[y * w + x] and Session.engine.cell(q) == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty() and MapObjects.at(st, q).is_empty():
				bd = d
				best = q
	return best

## Take every monster (and a town's watch) off the map and end the fight they started: foes in a fight keep the
## ground they stand on, so a hero walking away from one comes to the map's edge.
static func calm(hero: Dictionary) -> void:
	for c in Session.engine.all_combatants().duplicate():
		if c.id != hero.id and c.get("kind", "") != "pc":
			Session.state.combatants.erase(c.id)
	if Session.state.get("in_combat", false):
		Session.engine.end_combat()
