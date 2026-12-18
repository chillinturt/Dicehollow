class_name CombatAI
extends RefCounted
## Plays a combatant's turn: scores every (action, target, position) by expected value, moves and acts.

var eng: CombatEngine

## When false the AI never spends spell slots or limited-use features (Rage, Second Wind, Ki...):
## it sticks to weapon attacks, cantrips and other free actions.
var use_resources := true
## When false the AI stays where it is (no moving, Dashing or repositioning).
var allow_move := true

func _init(engine: CombatEngine) -> void:
	eng = engine

## True if the action would burn a spell slot or a limited-use resource.
func _costs_resources(a: Dictionary) -> bool:
	if str(a.get("res", "")) != "":
		return true
	if a.kind == "spell" and not (a.slots as Array).is_empty() and int(a.slots[0]) > 0:
		return true
	return false

func run_turn(c: Dictionary) -> void:
	if not eng.alive(c) or c.hp <= 0 or eng.is_incapacitated(c):
		return
	if c.get("no_attack", false):
		_familiar_turn(c)
		return
	# A Beast Master's companion with no command moves up beside the nearest enemy and Dodges.
	if c.get("beast_companion", false) and eng.beast_commanded(c) == "":
		var foe = _nearest_enemy(c)
		if allow_move and not foe.is_empty() and eng.dist(c, foe) > 5 and eng.move_budget(c) > 0:
			_approach(c, foe)
		if eng.alive(c) and c.hp > 0 and eng.can_pay(c, "action"):
			eng.execute(c.id, "dodge", {})
		return
	_command_beast(c)
	# A phase spider that is out on the Ethereal Plane comes back first: there is nothing to bite from there.
	if eng.ethereal_jaunt_on(c):
		for a in eng.get_actions(c):
			if a.kind == "mjaunt" and a.enabled:
				eng.execute(c.id, a.id, {})
				break
	# Armory chat 29 (poll): a creature beside a siege engine of its own side works it, and stays at its post.
	if MapObjects.SIEGE.ai_turn(eng, c):
		return
	if use_resources:
		_pre_buffs(c)
	_match_height(c)
	for a in eng.get_actions(c):
		if a.id == "magic_stone_pickup" and a.enabled:
			var pick = _eval_feature(c, a, {})
			if not pick.is_empty():
				_do(c, pick)
			break
	var guard = 0
	while guard < 10:
		guard += 1
		if not eng.alive(c) or c.hp <= 0:
			return
		var plan = _best_plan(c, ["action", "attack"])
		if plan.is_empty():
			break
		if not _do(c, plan):
			break
	# Held (grapple, web, vines...) with nothing to hit: spend the action breaking free, then use the movement.
	if eng.can_pay(c, "action") and not eng.escape_effect(c).is_empty():
		eng.execute(c.id, "escape", {})
		if eng.escape_effect(c).is_empty():
			var plan2 = _best_plan(c, ["attack"])
			if not plan2.is_empty():
				_do(c, plan2)
			elif allow_move and eng.move_budget(c) > 0 and eng.eff_speed(c) > 0:
				var near0 = _nearest_enemy(c)
				if not near0.is_empty() and eng.dist(c, near0) > 5:
					_approach(c, near0)
	# Nobody in sight, but foes are holed up in a Rope Trick: wait under the rope for them.
	if allow_move and _nearest_enemy(c).is_empty() and eng.move_budget(c) > 0 and eng.eff_speed(c) > 0:
		_camp_rope(c)
	# A fortress bowman (c.ducks) holds the walls: no charging out; after shooting it steps back out of sight.
	var ducks: bool = c.get("ducks", false)
	if ducks and allow_move:
		_duck(c)
	# Couldn't reach anything: close the distance (Dash is pointless at speed 0).
	if not allow_move or ducks:
		pass
	elif eng.can_pay(c, "action") and _nearest_enemy(c).size() > 0 and eng.eff_speed(c) > 0:
		var near = _nearest_enemy(c)
		if eng.dist(c, near) > 5:
			eng.execute(c.id, "dash", {})
			_approach(c, near)
	elif eng.move_budget(c) > 0:
		_reposition(c)
	# Bonus actions.
	guard = 0
	while guard < 3 and eng.can_pay(c, "bonus"):
		guard += 1
		var bp = _best_plan(c, ["bonus"])
		if bp.is_empty() or not _do(c, bp):
			break

## A familiar can't attack. It takes the Help action against an enemy that an ally is fighting hand to hand:
## an owl (Flyby) flies in and back out again, anything else only helps if it is already beside that enemy.
## With nobody to help, it Dodges.
func _familiar_turn(c: Dictionary) -> void:
	if not eng.can_pay(c, "action"):
		return
	var flyby: bool = c.get("tags", {}).has("flyby") and int(c.get("fly", 0)) > 0
	var reach: Dictionary = eng.reachable(c, eng.move_budget(c)) if allow_move and flyby else {c.pos: {"cost": 0, "from": c.pos, "occupied": false}}
	var target: Dictionary = {}
	var spot: Vector2i = c.pos
	var cost: int = 99999
	for t in eng.enemies_of(c):
		if t.hp <= 0 or eng.has_tag(t, "helped"):
			continue
		if not eng.allies_of(c, false).any(func(a): return not a.get("no_attack", false) and a.hp > 0 and eng.dist(a, t) <= 5):
			continue
		for cell in reach:
			if reach[cell].get("occupied", false) and cell != c.pos:
				continue
			if eng._dist_from(c, cell, t) <= 1 and int(reach[cell].cost) < cost:
				target = t
				spot = cell
				cost = int(reach[cell].cost)
	if target.is_empty():
		eng.execute(c.id, "dodge", {})
		return
	var home: Vector2i = c.pos
	if spot != c.pos:
		eng.move(c, spot)
		if not eng.alive(c) or c.hp <= 0:
			return
	eng.execute(c.id, "help", {"targets": [target.id]})
	if spot != home and eng.move_budget(c) > 0:
		eng.move(c, home)

## A Beast Master sends its companion in when an enemy is within the beast's reach this turn (its speed plus
## 5 ft). From 5th level that costs one of the ranger's attacks, so it always pays; before that it costs the
## ranger's action, so only when the beast hits harder than the ranger's best attack.
func _command_beast(c: Dictionary) -> void:
	var o: Dictionary = eng.beast_companion_of(c) if c.get("features", {}).has("rangers_companion") else {}
	if o.is_empty() or o.hp <= 0:
		return
	var a: Dictionary = {}
	for x in eng.get_actions(c):
		if x.id == "beast_cmd_attack" and x.enabled:
			a = x
	if a.is_empty():
		return
	var foe = _nearest_enemy(o)
	if foe.is_empty() or eng.dist(o, foe) > eng.eff_speed(o) + 5:
		return
	if a.cost == "action":
		var mine := 0.0
		for atk in eng.attacks_of(c):
			mine = maxf(mine, _avg_parts(atk.get("damage", [])))
		var theirs := 0.0
		for atk in eng.attacks_of(o):
			theirs = maxf(theirs, _avg_parts(atk.get("damage", [])))
		if theirs < mine:
			return
	eng.execute(c.id, "beast_cmd_attack", {})

func _do(c: Dictionary, plan: Dictionary) -> bool:
	if plan.has("cell") and plan.cell != c.pos and plan.get("move", true):
		eng.move(c, plan.cell)
		if not eng.alive(c) or c.hp <= 0:
			return false
	var params = {"targets": plan.get("targets", []), "cell": plan.get("aim", c.pos), "slot": plan.get("slot", 0), "opts": plan.get("opts", {})}
	return eng.execute(c.id, plan.aid, params)

## A flier meets its foe at its height (PHB p.191): up after one that flew out of reach, back down to fight one on
## the ground. Shooters stay where they are.
func _match_height(c: Dictionary) -> void:
	if not allow_move or c.has("mount") or not eng.can_fly_now(c):
		return
	var near: Dictionary = _nearest_enemy(c)
	if near.is_empty() or _prefers_range(c):
		return
	var want: int = clampi(eng.alt(near), 0, eng.alt_max())
	if want == eng.alt(c) or eng.fly_alt_cost(c, want) > eng.move_left(c):
		return
	eng.execute(c.id, "fly_alt", {"opts": {"alt": str(want)}})

func _nearest_enemy(c: Dictionary) -> Dictionary:
	var best = {}
	var bd = 99999
	for o in eng.enemies_of(c):
		if o.hp <= 0 and o.kind == "pc":
			continue
		var d = eng.dist(c, o)
		if d < bd:
			bd = d
			best = o
	return best

func _approach(c: Dictionary, t: Dictionary) -> void:
	var reach = eng.reachable(c, eng.move_budget(c))
	var best: Vector2i = c.pos
	var bd = eng.dist(c, t)
	var saved: Vector2i = c.pos
	for cell in reach:
		if reach[cell].get("occupied", false):
			continue
		c.pos = cell
		var d = eng.dist(c, t)
		if d < bd or (d == bd and reach[cell].cost < reach.get(best, {"cost": 9999}).cost):
			bd = d
			best = cell
	c.pos = saved
	if best != c.pos:
		eng.move(c, best)

## Move next to the nearest Rope Trick that hides conscious enemies. Anyone who drops out lands
## in reach, shoots at disadvantage, and provokes an opportunity attack climbing back up.
func _camp_rope(c: Dictionary) -> void:
	var rope: Dictionary = {}
	for r in eng.ropes():
		var foes: Array = eng.rope_occupants(str(r.src)).filter(func(o): return eng.hostile(c, o) and eng.conscious(o))
		if foes.is_empty():
			continue
		if rope.is_empty() or eng.dist_to_cell(c, r.pos) < eng.dist_to_cell(c, rope.pos):
			rope = r
	if rope.is_empty() or eng.dist_to_cell(c, rope.pos) <= 5:
		return
	var reach = eng.reachable(c, eng.move_budget(c))
	var best: Vector2i = c.pos
	var bd: int = eng.dist_to_cell(c, rope.pos)
	for cell in reach:
		if reach[cell].get("occupied", false):
			continue
		var d: int = eng._dist_from(c, cell, {"pos": rope.pos, "sz": 1}) * 5
		if d < bd or (d == bd and reach[cell].cost < reach.get(best, {"cost": 9999}).cost):
			bd = d
			best = cell
	if best != c.pos:
		eng.move(c, best)

func _reposition(c: Dictionary) -> void:
	# Ranged creatures step away from adjacent enemies when they still have movement.
	if not _prefers_range(c):
		return
	var threatened = false
	for o in eng.enemies_of(c):
		if eng.conscious(o) and eng.dist(c, o) <= 5:
			threatened = true
	if not threatened or c.turn.get("disengaged", false) == false and c.kind == "monster" and not c.tags.has("nimble_escape"):
		return
	var reach = eng.reachable(c, eng.move_budget(c))
	var saved: Vector2i = c.pos
	var best: Vector2i = c.pos
	var best_score = -1
	for cell in reach:
		if reach[cell].get("occupied", false):
			continue
		c.pos = cell
		var mind = 999
		for o in eng.enemies_of(c):
			mind = mini(mind, eng.dist(c, o))
		if mind > best_score and mind <= 60:
			best_score = mind
			best = cell
	c.pos = saved
	if best != c.pos:
		eng.move(c, best)

## Step to the nearest square no enemy can see (full cover behind a wall), with the movement left, unless an
## enemy is already beside it (it would only draw opportunity attacks) or none can see it now.
func _duck(c: Dictionary) -> void:
	if eng.move_budget(c) <= 0 or eng.eff_speed(c) <= 0:
		return
	var foes: Array = eng.enemies_of(c).filter(func(o): return eng.conscious(o) and o.has("pos"))
	if foes.is_empty() or foes.any(func(o): return eng.dist(c, o) <= 5):
		return
	var seen_by := func() -> bool:
		for o in foes:
			if eng.los(o, c):
				return true
		return false
	if not seen_by.call():
		return
	var reach = eng.reachable(c, eng.move_budget(c))
	var saved: Vector2i = c.pos
	var best: Vector2i = saved
	var best_d := INF
	for cell in reach:
		if reach[cell].get("occupied", false):
			continue
		var d := Vector2(cell - saved).length()
		if d >= best_d:
			continue
		c.pos = cell
		if not seen_by.call():
			best_d = d
			best = cell
	c.pos = saved
	if best != saved:
		eng.move(c, best)

func _prefers_range(c: Dictionary) -> bool:
	var melee = 0.0
	var ranged = 0.0
	for a in eng.attacks_of(c):
		var v = _avg_parts(a.get("damage", []))
		if a.get("melee", true):
			melee = maxf(melee, v)
		else:
			ranged = maxf(ranged, v)
	return ranged > melee or (c.casting.size() > 0 and melee < 6)

func _avg_parts(parts: Array) -> float:
	var t = 0.0
	for p in parts:
		t += Dice.average(p.dice)
	return t

# ---------------------------------------------------------------- pre-turn buffs

func _pre_buffs(c: Dictionary) -> void:
	var near = _nearest_enemy(c)
	if near.is_empty():
		return
	var close = eng.dist(c, near) <= eng.move_left(c) + 10
	for a in eng.get_actions(c):
		if not a.enabled or a.cost != "bonus":
			continue
		match a.id:
			"rage", "bladesong", "fighting_spirit", "radiant_soul", "living_legend", "giants_might", "zealous_presence", "astral_arms", "frost_rune", "hill_rune", "storm_rune", "unbreakable_majesty", "trance_of_order", "awakened_astral_self":
				if close:
					eng.execute(c.id, a.id, {})
					return
			# Echo Knight: an echo beside the nearest enemy, to strike from.
			"manifest_echo":
				if eng.echoes_of(c).is_empty() and eng.dist(c, near) <= 20:
					var spot := _echo_spot(c, near)
					if spot.x >= 0:
						eng.execute(c.id, a.id, {"cell": spot})
						return
			"vow_of_enmity", "hexblades_curse":
				if eng.dist(c, near) <= int(a.range):
					eng.execute(c.id, a.id, {"targets": [near.id]})
					return
			"sp:hunters_mark", "sp:hex":
				if c.conc.is_empty() and eng.dist(c, near) <= int(a.range):
					eng.execute(c.id, a.id, {"targets": [near.id], "slot": a.slots[0]})
					return
	# Paladins arm a smite when a slot is spare.
	if c.features.has("divine_smite") and int(c.toggles.get("smite", 0)) == 0 and eng.lowest_slot(c, 1) > 0 and near.hp > 10:
		c.toggles.smite = eng.lowest_slot(c, 1)

# ---------------------------------------------------------------- planning

func _best_plan(c: Dictionary, costs: Array) -> Dictionary:
	# Weighing the options changes nothing (but the squares c is tried out on): a read-only spell, so the light
	# map, lines of sight and the squares' order are worked out once for all of them (EngineBase.memo_open).
	eng.memo_open(c)
	var best := _best_plan_in(c, costs)
	eng.memo_close()
	return best

func _best_plan_in(c: Dictionary, costs: Array) -> Dictionary:
	var actions = eng.get_actions(c)
	var reach = eng.reachable(c, eng.move_budget(c) if eng.s.in_combat and allow_move else 0)
	var best = {}
	var best_v = 0.5
	for a in actions:
		# Items from the pack (potions, scrolls, wand charges) are the player's to spend, not the AI's.
		# (Magic or silvered ammunition too: its own attack buttons carry "ammo_uid".)
		if not a.enabled or not a.cost in costs or a.kind in ["toggle", "mspecial", "mjaunt", "mshape", "meminence"] or (a.kind == "basic" and not a.id in ["stabilize", "b_help"]) or str(a.id).begins_with("inv:") or a.has("ammo_uid"):
			continue
		if not use_resources and _costs_resources(a):
			continue
		var plan = _evaluate(c, a, reach)
		if plan.is_empty():
			continue
		if plan.value > best_v:
			best_v = plan.value
			best = plan
	return best

func _candidate_cells(c: Dictionary, t: Dictionary, rng: int, reach: Dictionary, ranged: bool, sight := false) -> Dictionary:
	# Cheapest cell from which `t` is within range and visible. Ranged attackers avoid melee.
	# A cell's score doesn't depend on the target, so the cells are put in order of score once (_cells_by_score,
	# ties in the reach's own order) and the first that works is the one the plain search over every cell would
	# keep. A target too far from every cell for the range is passed over before any square is tried.
	var cells: Dictionary = _cells_by_score(c, reach, ranged)
	var order: Array = cells.order
	if order.is_empty() or (t.id != c.id and _gap(cells.box, _box(t)) * 5 > rng):
		return {}
	var tb := _box(t)
	var fs: int = cells.fs
	var saved: Vector2i = c.pos
	var best = {}
	for e in order:
		var cell: Vector2i = e[1]
		# (The squares c fills from there lie in this box: farther than `rng` from it, they are out of range.)
		if t.id != c.id and _gap(Rect2i(cell, Vector2i(fs, fs)), tb) * 5 > rng:
			continue
		c.pos = cell
		# Spells that need "a creature you can see" also need the target in sight from there (light, darkness).
		if eng.dist(c, t) <= rng and (t.id == c.id or eng.los(c, t)) and (not sight or t.id == c.id or eng.can_see(c, t)):
			if float(e[0]) < 999999.0:
				best = {"cell": cell, "cost": reach[cell].cost}
			break
	c.pos = saved
	return best

## The squares of `reach` c can stop on, by score: {"order": [[score, cell]...] lowest first (ties in the reach's
## order), "box": a Rect2i holding every square c would fill from any of them, "fs": c's footprint}. The score is
## the movement cost, and for a ranged attacker 40 more for each conscious enemy within 5 ft there. Reused within a
## read-only spell (the AI weighing its options) for the same reach.
func _cells_by_score(c: Dictionary, reach: Dictionary, ranged: bool) -> Dictionary:
	var key := ["cells_by_score", str(c.id), ranged]
	if eng.memo_depth > 0:
		var kept = eng.memo.get(key)
		if kept != null and is_same(kept.reach, reach):
			if EngineBase.memo_check:
				EngineBase.memo_verify("cell order", kept.out, _score_cells(c, reach, ranged))
			return kept.out
	var out := _score_cells(c, reach, ranged)
	if eng.memo_depth > 0:
		eng.memo[key] = {"reach": reach, "out": out}
	return out

func _score_cells(c: Dictionary, reach: Dictionary, ranged: bool) -> Dictionary:
	var fs: int = eng.foot_sz(c)
	var saved: Vector2i = c.pos
	# The enemies that could count against a square: what enemies_of(c) keeps, less the part that depends on
	# where c stands (a hidden one counts only if c's blindsense finds it from there).
	var near: Array = []
	var pit: bool = str(c.get("bout_vs", "")) != ""
	if ranged and not pit:
		var all_foes: bool = eng._sees_all_as_enemies(c)
		for o in eng.all_combatants():
			if eng.alive(o) and (o.team != c.team or (all_foes and o.id != c.id)) and eng.same_space(c, o) and eng.conscious(o):
				near.append([o, _box(o)])
	var order: Array = []
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := Vector2i(-(1 << 30), -(1 << 30))
	var i := 0
	for cell in reach:
		if reach[cell].get("occupied", false):
			continue
		var score: float = reach[cell].cost
		if ranged:
			c.pos = cell
			if pit:
				for o in eng.enemies_of(c):
					if eng.conscious(o) and eng.dist(c, o) <= 5:
						score += 40.0
			else:
				var cb := Rect2i(cell, Vector2i(fs, fs))
				for ob in near:
					var o: Dictionary = ob[0]
					if _gap(cb, ob[1]) <= 1 and eng.dist(c, o) <= 5 and (not o.get("hidden", false) or eng.blindsense_finds(c, o)):
						score += 40.0
		order.append([score, cell, i])
		i += 1
		lo = Vector2i(mini(lo.x, cell.x), mini(lo.y, cell.y))
		hi = Vector2i(maxi(hi.x, cell.x), maxi(hi.y, cell.y))
	c.pos = saved
	order.sort_custom(func(x, y): return x[0] < y[0] or (x[0] == y[0] and x[2] < y[2]))
	var box := Rect2i(lo, hi - lo + Vector2i(fs, fs)) if not order.is_empty() else Rect2i()
	return {"order": order, "box": box, "fs": fs}

## The box of squares creature `o` may fill (its footprint, mount included; walls can only shrink what it fills).
func _box(o: Dictionary) -> Rect2i:
	var sz: int = eng.foot_sz(o)
	return Rect2i(o.pos, Vector2i(sz, sz))

## Squares between two boxes (0 when they touch or overlap): no square of one is nearer than this to a square of the
## other, so eng.dist between creatures inside them is at least 5 times this.
static func _gap(a: Rect2i, b: Rect2i) -> int:
	var gx: int = maxi(0, maxi(b.position.x - (a.position.x + a.size.x - 1), a.position.x - (b.position.x + b.size.x - 1)))
	var gy: int = maxi(0, maxi(b.position.y - (a.position.y + a.size.y - 1), a.position.y - (b.position.y + b.size.y - 1)))
	return maxi(gx, gy)

## An open space within 15 ft of Echo Knight `c` and beside creature `t`, or (-1, -1).
func _echo_spot(c: Dictionary, t: Dictionary) -> Vector2i:
	var best := Vector2i(-1, -1)
	for q in eng.occupied_cells(t):
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var p: Vector2i = q + Vector2i(dx, dy)
				if not eng.in_bounds(p) or eng.blocks_move(p) or not eng.creature_at(p).is_empty() or eng.dist_to_cell(c, p) > 15:
					continue
				if best.x < 0 or eng.dist_to_cell(c, p) < eng.dist_to_cell(c, best):
					best = p
	return best

## An attack made from an Echo Knight's echo: targets in reach of the echo, no moving.
func _eval_echo_attack(c: Dictionary, a: Dictionary) -> Dictionary:
	var best = {}
	for t in eng.enemies_of(c):
		if not eng._echo_reach_ok(c, t, a.atk):
			continue
		var e: Dictionary = eng.echo_of(c, t.pos)
		var saved: Vector2i = c.pos
		c.pos = e.pos
		var adv = eng.attack_advantage(c, t, a.atk.get("melee", true), a.atk)
		c.pos = saved
		var ev: float = eng.hit_chance(int(a.atk.get("to_hit", 0)), eng.eff_ac(t), adv) * _avg_parts(a.atk.get("damage", []))
		# A little less than the same attack from where the fighter stands, so it prefers its own space.
		ev = _target_value(c, t, ev) - 0.25
		if best.is_empty() or ev > best.value:
			best = {"aid": a.id, "value": ev, "targets": [t.id]}
	return best

## Spiritual Weapon: strike a creature the floating weapon can reach (20 ft flight, then 5 ft), from its square, no
## moving. Flying it without a strike ("spiritual_weapon_move") is left to the player.
func _eval_weapon_strike(c: Dictionary, a: Dictionary) -> Dictionary:
	if not a.has("atk"):
		return {}
	var best = {}
	for t in eng.enemies_of(c):
		var spot: Vector2i = eng.sw_strike_spot(c, t)
		if spot.x < 0:
			continue
		var od: Dictionary = eng.attack_odds_from(c, spot, t, a.atk, {"spell": true})
		var ev: float = _target_value(c, t, float(od.p) * _avg_parts(a.atk.get("damage", [])))
		if best.is_empty() or ev > best.value:
			best = {"aid": a.id, "value": ev, "targets": [t.id]}
	return best

func _evaluate(c: Dictionary, a: Dictionary, reach: Dictionary) -> Dictionary:
	match a.kind:
		"weapon":
			if a.get("from_echo", false):
				return _eval_echo_attack(c, a)
			return _eval_attack(c, a, reach, [a.atk])
		"multiattack":
			var atks: Array = []
			for name in a.m.get("sequence", []):
				for x in eng.attacks_of(c):
					if x.name == name:
						atks.append(x)
			if atks.is_empty():
				return {}
			return _eval_attack(c, a, reach, atks)
		"msave":
			# Frightful Presence comes free with a dragon's Multiattack: not worth a whole action on its own.
			for x in c.get("mactions", []):
				if str(x.get("kind", "")) == "multiattack" and str(a.m.get("name", "")) in x.get("sequence", []):
					return {}
			# A wail that drops whoever fails is worth far more than the damage a success takes.
			var mdmg: Array = [{"dice": "10d6", "type": "psychic"}] if a.m.get("drop_on_fail", false) else a.m.get("damage", [])
			return _eval_area(c, a, reach, mdmg, int(a.m.get("dc", 10)), a.m.get("save", "dex"), a.m.get("half_on_save", true), a.m.get("condition", ""))
		"spell":
			# Rituals are for players: the AI casts with slots (the quick ritual is kept for them too).
			if int(a.get("ritual", 0)) > 0:
				return {}
			return _eval_spell(c, a, reach)
		"feature":
			return _eval_feature(c, a, reach)
		"basic":
			if a.id == "stabilize":
				# First aid on a dying ally (a DC 10 Medicine check) when nothing better is on offer.
				for o in eng.allies_of(c, false):
					if eng.dying(o):
						var pos = _candidate_cells(c, o, 5, reach, false)
						if not pos.is_empty():
							return {"aid": a.id, "value": 9.0, "targets": [o.id], "cell": pos.cell}
			elif a.id == "b_help":
				return _eval_tactics_help(c, a, reach)
		"mswallow":
			# A giant toad swallows the creature it holds: the bite, then the acid every turn and the creature out of the fight.
			var held: Dictionary = eng.swallow_target(c, a.m)
			if held.is_empty():
				return {}
			var bite: Dictionary = {}
			for x in eng.attacks_of(c):
				if str(x.name) == str(a.m.get("attack", "Bite")):
					bite = x
			if bite.is_empty():
				return {}
			var p_hit: float = eng.hit_chance(int(bite.get("to_hit", 0)), eng.eff_ac(held), eng.attack_advantage(c, held, true, bite))
			var acid: float = _avg_parts([a.m.get("acid", {"dice": "3d6", "type": "acid"})])
			return {"aid": a.id, "value": p_hit * (_avg_parts(bite.get("damage", [])) + acid * 2.0) + 4.0, "targets": [held.id], "cell": c.pos}
		"meyes":
			var seen: Array = eng.enemies_of(c).filter(func(o): return int(o.hp) > 0 and eng.dist(c, o) <= int(a.range) and eng.can_see(c, o) and eng.los(c, o) and not eng.in_antimagic(o))
			if seen.is_empty():
				return {}
			seen.sort_custom(func(x, y): return int(x.hp) < int(y.hp))
			return {"aid": a.id, "value": 30.0, "targets": seen.slice(0, 3).map(func(o): return o.id), "cell": c.pos}
		"mprotector":
			var n = 0
			for o in eng.allies_of(c):
				if eng.dist(c, o) <= 10 and o.temp_hp == 0:
					n += 1
			return {"aid": a.id, "value": n * 3.0}
	return {}

func _target_value(c: Dictionary, t: Dictionary, dmg: float) -> float:
	# Prefer finishing blows and dangerous low-HP targets.
	var v = minf(dmg, float(t.hp) + 2.0)
	if dmg >= t.hp:
		v += 6.0
	if t.kind == "pc" and t.hp <= 0:
		return 0.5  # don't waste attacks on downed characters (mostly)
	# Libram of Souls and Flesh (armory chat 17): an undead takes the wizard for one of its own.
	if Inventory.FN.ai_ignores(c, t):
		return 0.0
	# Sanctuary: the attack only happens if the attacker passes its WIS save.
	for e in t.effects:
		if e.get("tag", "") == "sanctuary" and eng.hostile(c, t):
			v *= eng.save_chance(c, "wis", int(e.get("dc", 13)))
	return v

func _eval_attack(c: Dictionary, a: Dictionary, reach: Dictionary, atks: Array) -> Dictionary:
	var first: Dictionary = atks[0]
	var rng: int = int(first.reach) if first.get("melee", true) else int(first.get("range", 0))
	if first.get("melee", true) and c.tags.has("long_limbed"):
		rng += 5
	if rng <= 0:
		rng = int(first.get("long_range", 5))
	var best = {}
	# Enemies Abound: every creature looks like a foe and the target is picked at random.
	var confused: bool = eng._sees_all_as_enemies(c)
	for t in eng.enemies_of(c):
		if atks.size() == 1 and eng.attack_requirement(c, t, first) != "":
			continue
		var pos = _candidate_cells(c, t, rng, reach, not first.get("melee", true))
		if pos.is_empty():
			continue
		var saved: Vector2i = c.pos
		c.pos = pos.cell
		var adv = eng.attack_advantage(c, t, first.get("melee", true), first)
		c.pos = saved
		var ev = 0.0
		for atk in atks:
			var p = eng.hit_chance(int(atk.get("to_hit", 0)), eng.eff_ac(t), adv)
			ev += p * _avg_parts(atk.get("damage", []))
		ev = _target_value(c, t, ev) - float(pos.cost) * 0.01
		if confused:
			ev = randf_range(1.0, 10.0)
		if best.is_empty() or ev > best.value:
			best = {"aid": a.id, "value": ev, "targets": [t.id], "cell": pos.cell}
	return best

func _eval_area(c: Dictionary, a: Dictionary, reach: Dictionary, dmg: Array, dc: int, save: String, half: bool, cond: String) -> Dictionary:
	var area: Dictionary = a.get("area", {})
	var avg = _avg_parts(dmg)
	if area.is_empty():
		# Single-target save.
		var best1 = {}
		for t in eng.enemies_of(c):
			var pos = _candidate_cells(c, t, maxi(5, int(a.range)), reach, true, eng.sight_needed(a))
			if pos.is_empty():
				continue
			var fail = 1.0 if save == "" else 1.0 - eng.save_chance(t, save, dc)
			var ev = fail * avg + (1.0 - fail) * (avg / 2.0 if half else 0.0) + (fail * 12.0 if cond in ["paralyzed", "stunned", "incapacitated", "frightened", "restrained"] else 0.0)
			ev = _target_value(c, t, ev)
			if best1.is_empty() or ev > best1.value:
				best1 = {"aid": a.id, "value": ev, "targets": [t.id], "cell": pos.cell}
		return best1
	var from_self: bool = a.target in ["self_area", "self"]
	var best = {}
	var saved: Vector2i = c.pos
	var origins: Array = [c.pos]
	var near = _nearest_enemy(c)
	if not near.is_empty():
		var pc = _candidate_cells(c, near, maxi(5, int(area.get("size", 15)) - 5) if from_self else maxi(5, int(a.range)), reach, false)
		if not pc.is_empty():
			origins.append(pc.cell)
	for o_cell in origins:
		c.pos = o_cell
		var aims: Array = []
		# A point-aimed sphere starts at a grid corner: try each corner of every enemy's square.
		var corners: bool = EngineBase.corner_area(area, from_self)
		for t in eng.enemies_of(c):
			for k in ([Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)] if corners else [Vector2i.ZERO]):
				aims.append(t.pos + k)
		if area.get("shape", "") == "emanation":
			aims = [c.pos]
		for aim in aims:
			if not from_self and eng.dist_to_point(c, aim, area) > int(a.range):
				continue
			if not from_self and not eng.los_to_point(c.pos, aim, area):
				continue
			var cells = eng.area_cells(c, area, aim, from_self)
			var ev = 0.0
			for v in eng.creatures_in_cells(cells, c.id):
				var fail = 1.0 if save == "" else 1.0 - eng.save_chance(v, save, dc)
				var e = fail * avg + (1.0 - fail) * (avg / 2.0 if half else 0.0)
				if cond != "":
					e += fail * 8.0
				if eng.hostile(c, v):
					ev += minf(e, float(v.hp) + 4.0) if v.hp > 0 else 0.0
				else:
					ev -= e * 1.5
			if best.is_empty() or ev > best.value:
				best = {"aid": a.id, "value": ev, "aim": aim, "cell": o_cell}
	c.pos = saved
	return best

func _eval_spell(c: Dictionary, a: Dictionary, reach: Dictionary, override: Dictionary = {}) -> Dictionary:
	var sp = Data.spell(a.spell)
	var cb = sp.get("combat", null) if override.is_empty() else override
	if not cb is Dictionary:
		return {}
	var cbd: Dictionary = cb
	var slot: int = a.slots[0]
	# Using a spell that is already running (a repeat) costs no slot and keeps concentration.
	var repeat: bool = not override.is_empty()
	var cost_pen = 0.0 if repeat else float(slot) * (3.0 if c.kind == "pc" else 1.0)
	if not repeat and sp.get("concentration", false) and not c.conc.is_empty():
		return {}
	var dc: int = a.dc
	var dmg = _avg_parts(cbd.get("damage", []))
	# Damage over time on a failed save (Caustic Brew, Phantasmal Force): count a couple of turns of it.
	var eff0 = cbd.get("effect", null)
	if dmg <= 0 and eff0 is Dictionary and eff0.get("tick_damage", null) is Dictionary:
		dmg = Dice.average(str(eff0.tick_damage.get("dice", "1d6"))) * 2.0
		cbd = cbd.duplicate(true)
		cbd.damage = [{"dice": "%d" % int(dmg), "type": str(eff0.tick_damage.get("type", "force"))}]
	if int(sp.level) == 0 and cbd.get("cantrip_scaling", false):
		var cl = int(c.get("cl", c.level))
		dmg *= 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
	if cbd.get("upcast_dice", "") != "" and slot > int(sp.level):
		dmg += Dice.average(cbd.upcast_dice) * (slot - int(sp.level))
	if cbd.get("add_mod", false):
		dmg += float(caster_mod(c, a))
	var tgt: String = cbd.get("target", "self")
	# Animate Objects: ten Tiny objects next to the nearest enemy.
	if cbd.get("special", "") == "animate_objects":
		var foe = _nearest_enemy(c)
		if foe.is_empty() or eng.dist_to_cell(c, foe.pos) > int(a.range) or not eng.los_cells(c.pos, foe.pos):
			return {}
		var n: int = eng.animated_object_count("tiny", maxi(0, slot - int(sp.level)))
		return {"aid": a.id, "value": n * 4.0 - cost_pen, "aim": foe.pos, "slot": slot, "opts": {"obj_size": "tiny"}}
	# Magic Stone: casting it only readies stones (throwing them takes later actions), and recasting
	# would end the stones from the last casting that this caster or its allies still hold.
	if cbd.get("special", "") == "magic_stone":
		if eng.magic_stones_in_play(c.id) > 0 or _nearest_enemy(c).is_empty():
			return {}
		return {"aid": a.id, "value": dmg * 1.5 - cost_pen, "targets": [c.id], "slot": slot}
	# Healing.
	if cbd.has("heal"):
		var best_h = {}
		for o in eng.allies_of(c):
			var missing: int = o.max_hp - maxi(0, o.hp)
			if missing <= 0 or o.death.dead:
				continue
			var urgency = 3.0 if o.hp <= 0 else (1.5 if o.hp < o.max_hp * 0.35 else 0.4)
			var pos = _candidate_cells(c, o, maxi(5, int(a.range)), reach, false, eng.sight_needed(a))
			if pos.is_empty():
				continue
			var v = minf(Dice.average(cbd.heal) + float(caster_mod(c, a)), float(missing)) * urgency - cost_pen + (12.0 if o.hp <= 0 else 0.0)
			if best_h.is_empty() or v > best_h.value:
				best_h = {"aid": a.id, "value": v, "targets": [o.id], "cell": pos.cell, "slot": slot}
		return best_h
	# Damage / control.
	if cbd.get("attack", null) != null:
		var rays = int(cbd.get("rays", 1)) + int(cbd.get("rays_per_slot", 0)) * maxi(0, slot - int(sp.level))
		if cbd.get("beams_scale", false):
			var cl2 = int(c.get("cl", c.level))
			rays = 1 + (1 if cl2 >= 5 else 0) + (1 if cl2 >= 11 else 0) + (1 if cl2 >= 17 else 0)
		var atk = {"to_hit": int(a.spell_attack), "damage": [{"dice": "%d" % int(dmg), "type": "force"}], "melee": cbd.attack == "melee", "reach": int(a.range), "range": int(a.range)}
		var plan = _eval_attack(c, a, reach, [atk])
		if plan.is_empty():
			return {}
		plan.value = plan.value * rays - cost_pen
		plan.slot = slot
		return plan
	if int(cbd.get("darts", 0)) > 0 or cbd.get("special", "") == "magic_missile":
		var t = _nearest_enemy(c)
		if t.is_empty():
			return {}
		var pos = _candidate_cells(c, t, int(a.range), reach, true, eng.sight_needed(a))
		if pos.is_empty():
			return {}
		return {"aid": a.id, "value": 3.5 * (3 + slot - 1) - cost_pen, "targets": [t.id], "cell": pos.cell, "slot": slot}
	var cond: String = cbd.get("effect", {}).get("condition", "") if cbd.get("effect", null) is Dictionary else ""
	if cbd.get("save", null) != null and (dmg > 0 or cond != ""):
		var fake = a.duplicate()
		var plan2 = _eval_area(c, fake, reach, cbd.get("damage", []) if dmg > 0 else [], dc, cbd.save, cbd.get("half_on_save", false), cond)
		if plan2.is_empty():
			return {}
		if cond != "" and dmg <= 0:
			plan2.value += 4.0
		plan2.value -= cost_pen
		plan2.slot = slot
		if fake.area.is_empty() and a.target in ["enemy", "creature"]:
			pass
		return plan2
	# Lingering zones with no save on casting (Spike Growth, Cloudkill, Moonbeam, Cloud of Daggers):
	# value the creatures caught inside, counting a few turns of damage.
	if not cbd.get("zone", {}).is_empty() and not cbd.get("area", {}).is_empty():
		var z: Dictionary = cbd.zone
		var zparts: Array = (z.get("damage", []) as Array).duplicate(true)
		var zcond: String = z.get("effect", {}).get("condition", "") if z.get("effect", null) is Dictionary else ""
		if zparts.is_empty() and zcond == "":
			return {}
		if not zparts.is_empty() and cbd.get("upcast_dice", "") != "" and slot > int(sp.level):
			zparts[0].dice = Dice.add(str(zparts[0].dice), Dice.times(cbd.upcast_dice, slot - int(sp.level)))
		var zsave: String = str(z.get("save", ""))
		var zplan = _eval_area(c, a, reach, zparts, dc, zsave, z.get("half_on_save", false), zcond)
		if zplan.is_empty():
			return {}
		var turns: float = 2.0 if z.get("trigger", "start_turn") == "move" else 1.5
		zplan.value = zplan.value * turns - cost_pen
		zplan.slot = slot
		return zplan
	if not cbd.get("aura", {}).is_empty():
		var n = 0
		for o in eng.enemies_of(c):
			if eng.dist(c, o) <= int(cbd.aura.get("radius", 10)) + 15:
				n += 1
		# Circle of Power: worth it for the friends it covers, while foes are close.
		if cbd.aura.get("circle_of_power", false):
			var na: int = 1
			for o in eng.allies_of(c):
				if o.id != c.id and eng.dist(c, o) <= 30:
					na += 1
			return {"aid": a.id, "value": (na * 4.0 if n > 0 else 0.0) - cost_pen, "slot": slot}
		return {"aid": a.id, "value": n * Dice.average(cbd.aura.get("damage", [{"dice": "2d8"}])[0].dice) * 1.2 - cost_pen, "slot": slot}
	# Buffs on allies (Bless etc.) when enemies are near.
	# Skip buffs the engine can't make do anything (Guidance, effects without mods), and
	# throwaway concentration cantrips that would block a real concentration spell later.
	var eff = cbd.get("effect", null)
	var useful: bool = eff is Dictionary and (not eff.get("mods", {}).is_empty() or str(eff.get("condition", "")) != "" or cbd.get("special", "") == "heroism")
	if cbd.get("special", "") in ["guidance", "resistance", "true_strike"] or int(sp.level) == 0:
		useful = false
	if useful and tgt in ["ally", "creature"] and sp.get("concentration", false):
		var targets: Array = []
		for o in eng.allies_of(c):
			if eng.dist(c, o) <= int(a.range):
				targets.append(o.id)
		var mx: int = int(a.max_targets) + int(a.targets_per_slot) * maxi(0, slot - int(sp.level))
		targets = targets.slice(0, mx)
		if targets.is_empty() or _nearest_enemy(c).is_empty():
			return {}
		return {"aid": a.id, "value": 2.5 * targets.size() - cost_pen + 2.0, "targets": targets, "slot": slot}
	return {}

## A running spell's repeat action (Call Lightning's bolt, Flame Blade, Bigby's Hand...): valued like
## casting its sub-block, without the slot cost. Moving a zone or ending the spell early (Holy Weapon's
## burst, detonating Delayed Blast Fireball) is left to the player.
func _eval_repeat(c: Dictionary, a: Dictionary, reach: Dictionary) -> Dictionary:
	var e: Dictionary = eng._repeat_effect(c, str(a.get("eid", "")))
	if e.is_empty():
		return {}
	var sp = Data.spell(str(e.spell))
	var rp: Dictionary = sp.combat.repeat
	var sub: Dictionary = rp.get("combat", {})
	if rp.get("ends_spell", false):
		return {}
	if sub.get("move_zone", false):
		return {}
	if sub.get("weapon_attack", false):
		return _eval_attack(c, a, reach, [eng._conjured_weapon(c, sp, sub, int(e.upl))])
	var fake: Dictionary = {"id": a.id, "spell": sp.id, "slots": [int(e.slot)], "dc": int(e.dc), "spell_attack": int(e.attack), "class": str(e.get("class", "")),
		"range": int(a.range), "area": sub.get("area", {}), "target": str(sub.get("target", "enemy")), "max_targets": int(sub.get("max_targets", 1)),
		"targets_per_slot": 0, "level": int(sp.level), "cost": a.cost}
	var plan: Dictionary = _eval_spell(c, fake, reach, sub)
	if plan.is_empty():
		return {}
	plan.aid = a.id
	plan.erase("slot")
	return plan

func caster_mod(c: Dictionary, a: Dictionary) -> int:
	return int(eng.caster_entry(c, a.get("class", "")).get("mod", 0))

## Master of Tactics (Mastermind 3rd): a bonus-action Help on an enemy within 30 ft that one of the mastermind's
## allies is fighting (beside it, or shooting at it), so that ally's next attack has advantage. Not on an enemy
## already helped against, and only where the enemy can see or hear the mastermind. Moves no further for it.
func _eval_tactics_help(c: Dictionary, a: Dictionary, _reach: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_v := 0.0
	for t in eng.enemies_of(c):
		if t.hp <= 0 or not eng.alive(t) or eng.dist(c, t) > int(a.range) or not eng.los(c, t):
			continue
		if t.get("effects", []).any(func(e): return e.get("tag", "") == "helped" and str(e.get("for_team", "")) == str(c.team)):
			continue
		if eng.dist(c, t) > 5 and not eng.can_see(t, c) and eng.has_cond(t, "deafened"):
			continue
		var v := 0.0
		for o in eng.allies_of(c, false):
			if o.id == c.id or o.get("no_attack", false) or o.hp <= 0 or eng.is_incapacitated(o):
				continue
			var melee_ok: bool = eng.dist(o, t) <= 5
			var shoots: bool = eng.dist(o, t) <= 80 and eng.attacks_of(o).any(func(x): return not x.get("melee", true))
			if melee_ok or shoots:
				# Advantage is worth more to a rogue (it turns on Sneak Attack).
				v = maxf(v, 4.0 if o.get("features", {}).has("sneak_attack") else 2.5)
		if v > best_v:
			best_v = v
			best = t
	if best.is_empty():
		return {}
	return {"aid": a.id, "value": best_v, "targets": [best.id]}

func _eval_feature(c: Dictionary, a: Dictionary, reach: Dictionary) -> Dictionary:
	if a.get("repeat", false):
		return _eval_repeat(c, a, reach)
	if a.id == "swift_quiver":
		return _eval_attack(c, a, reach, [a.atk, a.atk])
	if a.get("from_echo", false):
		return _eval_echo_attack(c, a)
	if a.get("via_weapon", false):
		return _eval_weapon_strike(c, a)
	if a.has("atk"):
		return _eval_attack(c, a, reach, [a.atk])
	match a.id:
		"magic_stone_pickup":
			# Grab a stone lying within reach while it's free (a thrown stone beats most slams at range).
			if a.cost == "free":
				for it in eng.ground_items():
					if it.get("kind", "") == "magic_stone" and eng.dist_to_cell(c, it.pos) <= 5:
						return {"aid": a.id, "value": 3.0, "aim": it.pos}
		"sustain_spell":
			var su: Dictionary = c.conc.get("sustain", {})
			var st = eng.C(su.get("target", ""))
			var sdata: Dictionary = Data.spell(su.get("spell", "")).get("combat", {}).get("sustain", {})
			if not st.is_empty() and eng.dist(c, st) <= int(sdata.get("range", 30)) and eng.los(c, st):
				return {"aid": a.id, "value": _target_value(c, st, _avg_parts(sdata.get("damage", [])))}
		"dragons_breath":
			for e in c.effects:
				if e.get("eid", "") == a.get("eid", ""):
					var br: Dictionary = e.get("breath", {})
					return _eval_area(c, a, reach, [{"dice": br.get("dice", "3d6"), "type": br.get("type", "fire")}], int(e.get("dc", 13)), str(br.get("save", "dex")), true, "")
		"second_wind":
			if c.hp < c.max_hp * 0.5:
				return {"aid": a.id, "value": 8.0}
		"lay_on_hands", "healing_hands", "hand_of_healing", "healing_light":
			for o in eng.allies_of(c):
				if (o.hp <= 0 or o.hp < o.max_hp * 0.3) and not o.death.dead and not (a.id == "lay_on_hands" and str(o.get("type", "")) in ["undead", "construct"]):
					var pos = _candidate_cells(c, o, maxi(5, int(a.range)), reach, false, eng.sight_needed(a))
					if not pos.is_empty():
						return {"aid": a.id, "value": 15.0 if o.hp <= 0 else 7.0, "targets": [o.id], "cell": pos.cell}
		"action_surge":
			if c.turn.get("action", 0) == 0 and _nearest_enemy(c).size() > 0 and eng.dist(c, _nearest_enemy(c)) <= 10:
				return {"aid": a.id, "value": 9.0}
		"flurry_of_blows":
			var t = _nearest_enemy(c)
			if not t.is_empty() and eng.dist(c, t) <= 5 and eng.res_left(c, "ki") >= 2:
				return {"aid": a.id, "value": 7.0, "targets": [t.id]}
		"turn_undead", "turn_the_unholy", "turn_the_faithless", "radiance_of_the_dawn", "conquering_presence", "fey_presence", "orders_demand":
			var kinds: Dictionary = {"turn_undead": ["undead"], "turn_the_unholy": ["fiend", "undead"], "turn_the_faithless": ["fey", "fiend"]}
			var n = 0
			for o in eng.enemies_of(c):
				if eng.dist(c, o) <= int(a.range) and o.hp > 0 and not eng.has_tag(o, "turned") and (not kinds.has(a.id) or str(o.get("type", "")) in kinds[a.id]):
					n += 1
			# Turning reaches every creature of the kind in range, the AI's own side's too: it doesn't turn its own.
			if kinds.has(a.id) and eng.all_combatants().any(func(o): return o.id != c.id and eng.alive(o) and o.hp > 0 and not eng.hostile(c, o) \
					and eng.dist(c, o) <= int(a.range) and str(o.get("type", "")) in kinds[a.id]):
				n = 0
			if n >= 2 or (n >= 1 and a.id == "radiance_of_the_dawn"):
				return {"aid": a.id, "value": 6.0 * n}
		"preserve_life", "balm_of_peace":
			var hurt = 0
			# Balm of Peace heals those the cleric passes within 5 ft of (the AI stays put).
			var heal_r: int = 5 if a.id == "balm_of_peace" else int(a.range)
			for o in eng.allies_of(c, a.id != "balm_of_peace"):
				if eng.dist(c, o) <= heal_r and o.hp < o.max_hp / 2:
					hurt += 1
			if hurt >= 2:
				return {"aid": a.id, "value": 7.0 * hurt}
		"twilight_sanctuary", "emboldening_bond":
			if not eng.has_tag(c, "twilight_sanctuary") and not eng.has_tag(c, "bonded"):
				return {"aid": a.id, "value": 10.0}
		"breath_weapon":
			var br: Dictionary = c.breath
			return _eval_area(c, a, reach, [{"dice": c.vals.breath_dice, "type": br.type}], int(c.vals.breath_dc), br.save, true, "")
		"momentary_stasis":
			var t2 = _nearest_enemy(c)
			if not t2.is_empty() and eng.dist(c, t2) <= 60:
				return {"aid": a.id, "value": 6.0, "targets": [t2.id]}
		"bardic_inspiration":
			for o in eng.allies_of(c, false):
				if eng.dist(c, o) <= 60 and not eng.has_tag(o, "bardic_inspiration") and o.kind == "pc":
					return {"aid": a.id, "value": 3.0, "targets": [o.id]}
		"defensive_field":
			if c.temp_hp == 0 and c.hp < c.max_hp:
				return {"aid": a.id, "value": 4.0}
		# Subclass actions from the 2026-11 audit.
		"bulwark_of_force":
			var under := 0
			for o in eng.allies_of(c):
				if eng.dist(c, o) <= 30 and o.hp > 0 and o.hp < o.max_hp * 0.6:
					under += 1
			if under >= 2 and not eng.has_tag(c, "bulwark_of_force"):
				return {"aid": a.id, "value": 3.0 * under}
		"wholeness_of_body", "unearthly_recovery", "indestructible_life", "empty_body":
			if c.hp < c.max_hp * 0.4:
				return {"aid": a.id, "value": 9.0}
		"whirlwind_attack", "storm_aura":
			var adj = 0
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= (5 if a.id == "whirlwind_attack" else 10):
					adj += 1
			if adj >= 2 or (adj >= 1 and a.id == "storm_aura"):
				var nt2 = _nearest_enemy(c)
				return {"aid": a.id, "value": 5.0 * adj, "targets": [nt2.id] if not nt2.is_empty() else []}
		"intimidating_presence", "hypnotic_gaze":
			var nt3 = _nearest_enemy(c)
			if not nt3.is_empty() and eng.dist(c, nt3) <= int(a.range) and not eng.has_cond(nt3, "frightened") and not eng.has_cond(nt3, "charmed") and nt3.hp >= 15:
				return {"aid": a.id, "value": 5.0, "targets": [nt3.id]}
		"quivering_palm_end":
			return {"aid": a.id, "value": 12.0}
		# Bard colleges and barbarian paths (2026-12 audit).
		"animating_performance":
			var nfoe: Dictionary = _nearest_enemy(c)
			if not nfoe.is_empty() and eng.companions_of(c).filter(func(o): return o.get("dancing", false)).is_empty():
				var aim: Vector2i = nfoe.pos if eng.dist(c, nfoe) <= 30 else c.pos
				return {"aid": a.id, "value": 8.0, "aim": aim}
		"shadow_lore":
			var big: Dictionary = {}
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= 30 and not eng.has_cond(o, "charmed") and (big.is_empty() or int(o.hp) > int(big.hp)):
					big = o
			if not big.is_empty() and int(big.hp) >= 30:
				return {"aid": a.id, "value": 7.0, "targets": [big.id]}
		# Warlock patrons (2026-12 audit).
		"dark_delirium":
			var dd: Dictionary = {}
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= 60 and eng.can_see(c, o) and not eng.has_cond(o, "charmed") and not eng.has_cond(o, "frightened") and (dd.is_empty() or int(o.hp) > int(dd.hp)):
					dd = o
			if not dd.is_empty() and int(dd.hp) >= 25 and c.conc.is_empty():
				return {"aid": a.id, "value": 7.0, "targets": [dd.id], "opts": {"mode": "charmed"}}
		"bolstering_magic":
			if not eng.has_tag(c, "bolstered") and not _nearest_enemy(c).is_empty():
				return {"aid": a.id, "value": 2.0, "targets": [c.id], "opts": {"mode": "bolster"}}
		# Wizard traditions (2026-12 audit).
		"event_horizon":
			var held := 0
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= 30:
					held += 1
			if held >= 2 and c.conc.is_empty():
				return {"aid": a.id, "value": 5.0 * held}
		"command_undead":
			var und: Dictionary = {}
			for o in eng.enemies_of(c):
				if o.hp >= 15 and str(o.get("type", "")) == "undead" and eng.dist(c, o) <= 60 and eng.can_see(c, o) and eng.los(c, o) and (und.is_empty() or o.hp > und.hp):
					und = o
			if not und.is_empty() and not eng.all_combatants().any(func(o): return o.get("effects", []).any(func(e): return e.get("cmd_undead", false) and str(e.get("src", "")) == c.id)):
				return {"aid": a.id, "value": 7.0, "targets": [und.id]}
		"mt_panacea":
			for o in eng.allies_of(c):
				if o.hp > 0 and o.hp < o.max_hp * 0.25 and eng.dist(c, o) <= 5:
					return {"aid": a.id, "value": 12.0, "targets": [o.id]}
		# Artificer specialists and sorcerous origins (2026-12 audit).
		"hound_of_ill_omen":
			if eng.all_combatants().any(func(o): return str(o.get("hound_of", "")) == str(c.id) and not o.dead):
				return {}
			var quarry: Dictionary = {}
			for o in eng.enemies_of(c):
				if o.hp >= 25 and eng.dist(c, o) <= 120 and eng.can_see(c, o) and (quarry.is_empty() or o.hp > quarry.hp):
					quarry = o
			if not quarry.is_empty():
				return {"aid": a.id, "value": 6.0, "targets": [quarry.id]}
		"umbral_form":
			var nu: Dictionary = _nearest_enemy(c)
			if c.hp < c.max_hp * 0.5 and not nu.is_empty() and eng.dist(c, nu) <= 30:
				return {"aid": a.id, "value": 8.0}
		"draconic_presence":
			var dn := 0
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= 60 and not "frightened" in o.get("cond_immune", []):
					dn += 1
			if dn >= 2 and c.conc.is_empty():
				return {"aid": a.id, "value": 4.0 * dn, "opts": {"mode": "fear"}}
		"bastion_of_law":
			if eng.all_combatants().any(func(o): return o.get("effects", []).any(func(e): return e.get("tag", "") == "bastion" and str(e.get("src", "")) == str(c.id))):
				return {}
			var ward: Dictionary = {}
			for o in eng.allies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= 30 and o.hp < o.max_hp * 0.6 and (ward.is_empty() or float(o.hp) / o.max_hp < float(ward.hp) / ward.max_hp):
					ward = o
			if not ward.is_empty() and eng.res_left(c, "sorcery_points") >= 2:
				return {"aid": a.id, "value": 5.0, "targets": [ward.id], "opts": {"dice": str(mini(3, eng.res_left(c, "sorcery_points")))}}
		"clockwork_cavalcade":
			var best_aim := Vector2i(-1, -1)
			var best_need := 0
			for o in eng.allies_of(c, false):
				if o.hp >= o.max_hp or eng.dist(c, o) > 30:
					continue
				var cells: Array = eng.area_cells(c, {"shape": "cube", "size": 30}, o.pos, true)
				var need := 0
				for v in eng.creatures_in_cells(cells, c.id):
					if not eng.hostile(c, v):
						need += maxi(0, int(v.max_hp) - maxi(0, int(v.hp)))
				if need > best_need:
					best_need = need
					best_aim = o.pos
			if best_need >= 40:
				return {"aid": a.id, "value": 3.0 + best_need / 10.0, "aim": best_aim}
		"detonate_cannon":
			for o in eng.companions_of(c):
				if str(o.get("cannon", "")) == "" or eng.dist(c, o) > 60:
					continue
				var foes := 0
				var friends := 0
				for v in eng.all_combatants():
					if v.id == o.id or not eng.alive(v) or not v.has("pos") or eng.dist(v, o) > 20:
						continue
					if eng.hostile(c, v):
						foes += 1
					else:
						friends += 1
				if foes >= 2 and friends == 0:
					return {"aid": a.id, "value": 5.0 * foes, "aim": o.pos}
		# Paladin capstones and Sacred Weapon: once a fight is close.
		"holy_nimbus", "elder_champion", "avenging_angel", "invincible_conqueror", "sacred_weapon":
			var nt = _nearest_enemy(c)
			if not nt.is_empty() and eng.dist(c, nt) <= 30 and not eng.has_tag(c, a.id):
				return {"aid": a.id, "value": 11.0 if a.id != "sacred_weapon" else 5.0}
		"abjure_enemy", "natures_wrath":
			# The toughest enemy in range that isn't held already.
			var best = {}
			for o in eng.enemies_of(c):
				if o.hp > 0 and eng.dist(c, o) <= int(a.range) and eng.can_see(c, o) and not eng.has_cond(o, "frightened") and not eng.has_cond(o, "restrained") \
						and (best.is_empty() or o.hp > best.hp):
					best = o
			if not best.is_empty() and best.hp >= 20:
				return {"aid": a.id, "value": 6.0, "targets": [best.id]}
		"cleansing_touch":
			for o in eng.allies_of(c):
				if eng.dist(c, o) <= 5 and o.hp > 0:
					var bad: Array = eng._cleansable(c, o)
					if not bad.is_empty() and str(bad[0].get("cond", "")) in ["paralyzed", "stunned", "petrified", "incapacitated", "charmed", "frightened", "restrained", "blinded"]:
						return {"aid": a.id, "value": 10.0, "targets": [o.id]}
	return {}
